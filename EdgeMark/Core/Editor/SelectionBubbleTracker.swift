import AppKit
import Observation

struct SelectionBubbleState: Equatable {
    var isVisible = false
    var anchorPoint: CGPoint = .zero
    var formatting = SelectionFormattingState()
}

@MainActor
@Observable
final class SelectionBubbleTracker {
    var state = SelectionBubbleState()
    var isHovering = false

    var isSuppressed = false {
        didSet {
            guard isSuppressed != oldValue else { return }
            if isSuppressed {
                hide()
            } else if !dismissedByEscape {
                refreshNow(recomputeFormatting: true)
            }
        }
    }

    @ObservationIgnored
    var onAction: ((SelectionBubbleBar.Action) -> Void)?

    private let debounceDelay: TimeInterval = 0.12
    private var activeOwnerID: UUID?
    private var windowSize: CGSize = .zero
    private var lastContentHeight: CGFloat = 0
    private var bubbleSize = CGSize(width: 384, height: 36)
    private var textViewProvider: (() -> NSTextView?)?

    private var engineIsBold = false
    private var engineIsItalic = false
    private var engineIsHighlight = false

    private var isHiddenByViewport = false
    private var dismissedByEscape = false
    private var lastSelectionRange: NSRange?

    @ObservationIgnored
    private nonisolated(unsafe) var observers: [NSObjectProtocol] = []

    @ObservationIgnored
    private nonisolated(unsafe) var pendingUpdateWorkItem: DispatchWorkItem?

    @ObservationIgnored
    private nonisolated(unsafe) var mouseUpMonitor: Any?

    deinit {
        pendingUpdateWorkItem?.cancel()
        if let mouseUpMonitor {
            NSEvent.removeMonitor(mouseUpMonitor)
        }
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func start(
        ownerID: UUID,
        textViewProvider: @escaping () -> NSTextView?,
        onAction: @escaping (SelectionBubbleBar.Action) -> Void,
    ) {
        activeOwnerID = ownerID
        self.textViewProvider = textViewProvider
        self.onAction = onAction
        engineIsBold = false
        engineIsItalic = false
        engineIsHighlight = false
        dismissedByEscape = false
        lastSelectionRange = nil
        hide()

        guard observers.isEmpty else { return }

        let center = NotificationCenter.default
        let selectionObserver = center.addObserver(
            forName: NSTextView.didChangeSelectionNotification,
            object: nil,
            queue: .main,
        ) { [weak self] notification in
            guard let textView = notification.object as? NSTextView else { return }
            MainActor.assumeIsolated {
                self?.handleSelectionChange(in: textView)
            }
        }

        let resignKeyObserver = center.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: nil,
            queue: .main,
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleWindowDidResignKey()
            }
        }

        let becomeKeyObserver = center.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main,
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleWindowDidBecomeKey()
            }
        }

        let boundsObserver = center.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: nil,
            queue: .main,
        ) { [weak self] notification in
            guard let clipView = notification.object as? NSClipView else { return }
            MainActor.assumeIsolated {
                self?.handleViewportChange(for: clipView)
            }
        }

        let frameObserver = center.addObserver(
            forName: NSView.frameDidChangeNotification,
            object: nil,
            queue: .main,
        ) { [weak self] notification in
            guard let clipView = notification.object as? NSClipView else { return }
            MainActor.assumeIsolated {
                self?.handleViewportChange(for: clipView)
            }
        }

        let endLiveScrollObserver = center.addObserver(
            forName: NSScrollView.didEndLiveScrollNotification,
            object: nil,
            queue: .main,
        ) { [weak self] notification in
            guard let scrollView = notification.object as? NSScrollView else { return }
            MainActor.assumeIsolated {
                self?.handleViewportChange(for: scrollView.contentView)
            }
        }

        let boldObserver = center.addObserver(
            forName: .editorSelectionBoldDidChange,
            object: nil,
            queue: .main,
        ) { [weak self] notification in
            let isBold = notification.userInfo?["isBold"] as? Bool
            MainActor.assumeIsolated {
                self?.applyEngineSelectionState(isBold: isBold)
            }
        }

        let italicObserver = center.addObserver(
            forName: .editorSelectionItalicDidChange,
            object: nil,
            queue: .main,
        ) { [weak self] notification in
            let isItalic = notification.userInfo?["isItalic"] as? Bool
            MainActor.assumeIsolated {
                self?.applyEngineSelectionState(isItalic: isItalic)
            }
        }

        let highlightObserver = center.addObserver(
            forName: .editorSelectionHighlightDidChange,
            object: nil,
            queue: .main,
        ) { [weak self] notification in
            let isHighlight = notification.userInfo?["isHighlight"] as? Bool
            MainActor.assumeIsolated {
                self?.applyEngineSelectionState(isHighlight: isHighlight)
            }
        }

        observers = [
            selectionObserver,
            resignKeyObserver,
            becomeKeyObserver,
            boundsObserver,
            frameObserver,
            endLiveScrollObserver,
            boldObserver,
            italicObserver,
            highlightObserver,
        ]
    }

    func stop(ownerID: UUID) {
        guard activeOwnerID == ownerID else { return }
        cancelPending()
        removeMouseUpMonitor()
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        activeOwnerID = nil
        textViewProvider = nil
        onAction = nil
        engineIsBold = false
        engineIsItalic = false
        engineIsHighlight = false
        dismissedByEscape = false
        lastSelectionRange = nil
        hide()
    }

    func isOwner(_ ownerID: UUID) -> Bool {
        activeOwnerID == ownerID
    }

    func updateWindowSize(_ size: CGSize) {
        windowSize = size
        if size.height > 0 {
            lastContentHeight = size.height
        }
        guard state.isVisible || isHiddenByViewport,
              !isSuppressed,
              !dismissedByEscape,
              let textView = activeTargetTextView()
        else {
            return
        }
        updateBubble(for: textView, recomputeFormatting: false)
    }

    func updateBubbleSize(_ size: CGSize) {
        guard size.width > 0,
              size.height > 0,
              abs(bubbleSize.width - size.width) > 0.5 || abs(bubbleSize.height - size.height) > 0.5
        else {
            return
        }
        bubbleSize = size
        guard state.isVisible || isHiddenByViewport,
              !isSuppressed,
              !dismissedByEscape,
              let textView = activeTargetTextView()
        else {
            return
        }
        updateBubble(for: textView, recomputeFormatting: false)
    }

    func hide(preserveViewportHidden: Bool = false) {
        cancelPending()
        removeMouseUpMonitor()
        isHovering = false
        if !preserveViewportHidden {
            isHiddenByViewport = false
        }
        if state.isVisible {
            state.isVisible = false
        }
    }

    func markHiddenByViewport() {
        hide(preserveViewportHidden: true)
        isHiddenByViewport = true
    }

    func containsAppKitWindowPoint(_ point: CGPoint) -> Bool {
        guard state.isVisible,
              lastContentHeight > 0,
              bubbleSize.width > 0,
              bubbleSize.height > 0
        else {
            return false
        }
        let swiftUIPoint = CGPoint(x: point.x, y: lastContentHeight - point.y)
        let bubbleRect = CGRect(
            x: state.anchorPoint.x - bubbleSize.width / 2,
            y: state.anchorPoint.y - bubbleSize.height / 2,
            width: bubbleSize.width,
            height: bubbleSize.height,
        )
        return bubbleRect.insetBy(dx: -4, dy: -4).contains(swiftUIPoint)
    }

    func restoreArrowCursorIfPointerInside(window: NSWindow?) {
        let pointerInside = window.map { containsAppKitWindowPoint($0.mouseLocationOutsideOfEventStream) } ?? false
        guard isHovering || pointerInside else { return }
        NSCursor.arrow.set()
    }

    @discardableResult
    func dismissForEscape() -> Bool {
        guard state.isVisible else { return false }
        dismissedByEscape = true
        hide()
        return true
    }

    func refreshNow(recomputeFormatting: Bool = true) {
        cancelPending()
        removeMouseUpMonitor()
        guard !isSuppressed,
              !dismissedByEscape,
              let textView = activeTargetTextView()
        else {
            hide()
            return
        }
        updateBubble(for: textView, recomputeFormatting: recomputeFormatting)
    }

    // MARK: - Internal State Transitions (unit-testable)

    func applyEngineSelectionState(
        isBold: Bool? = nil,
        isItalic: Bool? = nil,
        isHighlight: Bool? = nil,
    ) {
        if let isBold {
            engineIsBold = isBold
        }
        if let isItalic {
            engineIsItalic = isItalic
        }
        if let isHighlight {
            engineIsHighlight = isHighlight
        }
        guard state.isVisible || isHiddenByViewport else { return }
        var updated = state.formatting
        updated.isBold = engineIsBold
        updated.isItalic = engineIsItalic
        updated.isHighlight = engineIsHighlight
        if state.formatting != updated {
            state.formatting = updated
        }
    }

    func updateWithGeometry(
        selectionRect: CGRect,
        fallbackBelowRect: CGRect,
        windowSize: CGSize,
        visibleBounds: CGRect,
        recomputeFormatting: Bool,
        blockContextProvider: () -> (headingLevel: Int, isBlockquote: Bool),
    ) {
        guard let anchor = SelectionBubbleLayout.bubbleAnchorPoint(
            selectionRect: selectionRect,
            fallbackBelowRect: fallbackBelowRect,
            windowSize: windowSize,
            visibleBounds: visibleBounds,
            bubbleSize: bubbleSize,
        ) else {
            markHiddenByViewport()
            return
        }

        isHiddenByViewport = false

        var formatting = state.formatting
        if recomputeFormatting {
            let block = blockContextProvider()
            formatting.headingLevel = block.headingLevel
            formatting.isBlockquote = block.isBlockquote
        }
        formatting.isBold = engineIsBold
        formatting.isItalic = engineIsItalic
        formatting.isHighlight = engineIsHighlight

        var next = SelectionBubbleState(
            isVisible: true,
            anchorPoint: anchor,
            formatting: formatting,
        )
        if state.isVisible,
           abs(state.anchorPoint.x - next.anchorPoint.x) < 0.5,
           abs(state.anchorPoint.y - next.anchorPoint.y) < 0.5
        {
            next.anchorPoint = state.anchorPoint
        }
        if state != next {
            state = next
        }
    }

    func handleDebouncedSelection(in textView: NSTextView, ownerID: UUID?) {
        guard activeOwnerID == ownerID,
              !isSuppressed,
              !dismissedByEscape,
              textView === activeTargetTextView()
        else {
            if activeOwnerID == ownerID {
                hide()
            }
            return
        }
        if (NSEvent.pressedMouseButtons & 1) != 0 {
            installMouseUpMonitor(ownerID: ownerID)
            return
        }
        updateBubble(for: textView, recomputeFormatting: true)
    }

    func handleMouseUp(ownerID: UUID?) {
        removeMouseUpMonitor()
        guard activeOwnerID == ownerID else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, activeOwnerID == ownerID else { return }
            refreshNow(recomputeFormatting: true)
        }
    }

    // MARK: - Event Handling

    private func activeTargetTextView() -> NSTextView? {
        guard let textView = textViewProvider?(),
              !textView.isFieldEditor,
              textView.isEditable,
              let window = textView.window,
              window === NSApp.keyWindow
        else {
            return nil
        }
        return textView
    }

    private func handleSelectionChange(in textView: NSTextView) {
        cancelPending()
        guard !isSuppressed,
              textView === activeTargetTextView()
        else {
            hide()
            return
        }

        let selectedRange = textView.selectedRange()
        if selectedRange != lastSelectionRange {
            lastSelectionRange = selectedRange
            dismissedByEscape = false
        }

        guard selectedRange.length > 0 else {
            hide()
            return
        }

        guard !dismissedByEscape else { return }

        let expectedOwnerID = activeOwnerID
        if (NSEvent.pressedMouseButtons & 1) != 0 {
            installMouseUpMonitor(ownerID: expectedOwnerID)
            return
        }

        let workItem = DispatchWorkItem { [weak self, weak textView] in
            MainActor.assumeIsolated {
                guard let textView else { return }
                self?.handleDebouncedSelection(in: textView, ownerID: expectedOwnerID)
            }
        }
        pendingUpdateWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + debounceDelay, execute: workItem)
    }

    private func handleWindowDidResignKey() {
        hide()
    }

    private func handleWindowDidBecomeKey() {
        guard !isSuppressed,
              !dismissedByEscape,
              let textView = activeTargetTextView(),
              textView.selectedRange().length > 0
        else {
            return
        }
        updateBubble(for: textView, recomputeFormatting: true)
    }

    private func handleViewportChange(for clipView: NSClipView) {
        guard state.isVisible || isHiddenByViewport,
              !isSuppressed,
              !dismissedByEscape,
              let textView = activeTargetTextView(),
              clipView === textView.enclosingScrollView?.contentView
        else {
            return
        }
        updateBubble(for: textView, recomputeFormatting: false)
    }

    private func installMouseUpMonitor(ownerID: UUID?) {
        removeMouseUpMonitor()
        mouseUpMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleMouseUp(ownerID: ownerID)
            }
            return event
        }
    }

    private func removeMouseUpMonitor() {
        if let mouseUpMonitor {
            NSEvent.removeMonitor(mouseUpMonitor)
            self.mouseUpMonitor = nil
        }
    }

    private func cancelPending() {
        pendingUpdateWorkItem?.cancel()
        pendingUpdateWorkItem = nil
    }

    private func updateBubble(for textView: NSTextView, recomputeFormatting: Bool) {
        guard !isSuppressed,
              !dismissedByEscape,
              let window = textView.window,
              window === NSApp.keyWindow,
              let clipView = textView.enclosingScrollView?.contentView
        else {
            hide()
            return
        }

        let selectedRange = textView.selectedRange()
        lastSelectionRange = selectedRange
        guard selectedRange.length > 0 else {
            hide()
            return
        }

        let contentSize = window.contentView?.bounds.size ?? window.frame.size
        let resolvedWindowSize = windowSize.width > 0 && windowSize.height > 0
            ? windowSize
            : contentSize
        let contentHeight = contentSize.height
        lastContentHeight = contentHeight
        guard resolvedWindowSize.width > 0, resolvedWindowSize.height > 0, contentHeight > 0 else {
            hide()
            return
        }

        let firstScreenRect = textView.firstRect(forCharacterRange: selectedRange, actualRange: nil)
        guard firstScreenRect != .zero else {
            // TextKit 2 returns .zero when the selected fragment is scrolled out
            // of the laid-out viewport; keep isHiddenByViewport armed so scrolling
            // back brings the toolbar up again with cached formatting intact.
            markHiddenByViewport()
            return
        }

        let lastCharRange = NSRange(location: max(selectedRange.location, NSMaxRange(selectedRange) - 1), length: 1)
        let lastScreenRect = textView.firstRect(forCharacterRange: lastCharRange, actualRange: nil)

        let firstWindowRect = convertAppKitWindowRectToSwiftUI(
            window.convertFromScreen(firstScreenRect),
            contentHeight: contentHeight,
        )
        let lastWindowRect = lastScreenRect != .zero
            ? convertAppKitWindowRectToSwiftUI(
                window.convertFromScreen(lastScreenRect),
                contentHeight: contentHeight,
            )
            : firstWindowRect

        let visibleBoundsInAppKit = clipView.convert(clipView.bounds, to: nil)
        let editorVisibleRect = convertAppKitWindowRectToSwiftUI(
            visibleBoundsInAppKit,
            contentHeight: contentHeight,
        )

        updateWithGeometry(
            selectionRect: firstWindowRect,
            fallbackBelowRect: lastWindowRect,
            windowSize: resolvedWindowSize,
            visibleBounds: editorVisibleRect,
            recomputeFormatting: recomputeFormatting,
            blockContextProvider: {
                SelectionBubbleLayout.blockContext(in: textView.string, selection: selectedRange)
            },
        )
    }

    private func convertAppKitWindowRectToSwiftUI(
        _ rect: CGRect,
        contentHeight: CGFloat,
    ) -> CGRect {
        CGRect(
            x: rect.minX,
            y: contentHeight - rect.maxY,
            width: rect.width,
            height: rect.height,
        )
    }
}
