import Cocoa
import OSLog
import SwiftUI

// MARK: - KeyableWindow

/// Custom NSWindow subclass that can become key and main (required for borderless windows).
class KeyableWindow: NSWindow {
    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        true
    }
}

// MARK: - SidePanelController

final class SidePanelController: NSWindowController {
    private(set) var isShown = false
    private var isAnimating = false {
        didSet {
            // Park the companion with the main window, preserving the user's toggle.
            outline.panelWindow = isShown && !isAnimating ? window : nil
        }
    }

    private var mouseExitedDuringAnimation = false
    private var animationGeneration = 0
    private var hideTimer: Timer?
    private var popupDismissTimer: Timer?
    private var dummyWindow: NSWindow?
    private var trackingArea: NSTrackingArea?
    private var previousApp: NSRunningApplication?
    /// Retained reference to the SwiftUI hosting view for layer updates.
    private var contentHostingView: NSView?
    /// Retained reference to the drag-to-resize handle for repositioning.
    private var resizeHandleView: ResizeHandleView?
    let edgeDetector: EdgeDetector
    let noteStore = NoteStore()
    let appSettings = AppSettings.shared
    private let peekCoordinator = PeekCoordinator()
    private let actionMenus = ActionMenuState()
    private let outline = DocumentOutlineState()
    let selectionBubbleTracker = SelectionBubbleTracker()

    // MARK: - Init

    init() {
        let visibleFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let panelWidth = PanelSettings.shared.panelWidth
        let side = PanelSettings.shared.edgeSide

        // Park the window far off-screen so it can't overlap any monitor.
        // Using a large negative coordinate is guaranteed to miss all monitor arrangements.
        let startX: CGFloat = -panelWidth - 1000

        let window = KeyableWindow(
            contentRect: NSRect(
                x: startX,
                y: visibleFrame.minY,
                width: panelWidth,
                height: visibleFrame.height,
            ),
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false,
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .floating
        window.hasShadow = true
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.isMovableByWindowBackground = false

        // Container view — sits between the window and the SwiftUI hosting view so we can
        // layer the resize handle on top without interfering with SwiftUI layout.
        let containerView = NSView(frame: NSRect(x: 0, y: 0, width: panelWidth, height: visibleFrame.height))

        // Host SwiftUI content — fills the container
        let hostingView = NSHostingView(
            rootView: ContentView()
                .environment(noteStore)
                .environment(appSettings)
                .environment(peekCoordinator)
                .environment(actionMenus)
                .environment(outline)
                .environment(selectionBubbleTracker)
                .environment(L10n.shared),
        )
        hostingView.frame = containerView.bounds
        hostingView.autoresizingMask = [.width, .height]
        hostingView.wantsLayer = true
        hostingView.layer?.cornerRadius = Self.windowCornerRadius(using: appSettings)
        hostingView.layer?.maskedCorners = Self.maskedCorners(for: side)
        hostingView.layer?.masksToBounds = true
        containerView.addSubview(hostingView)

        // Resize handle — thin strip on the inner edge
        let handle = ResizeHandleView()
        handle.side = side
        handle.frame = Self.resizeHandleFrame(for: side, containerWidth: panelWidth, height: visibleFrame.height)
        handle.autoresizingMask = Self.resizeHandleAutoresizing(for: side)
        containerView.addSubview(handle)

        window.contentView = containerView

        edgeDetector = EdgeDetector()

        super.init(window: window)

        contentHostingView = hostingView
        resizeHandleView = handle

        handle.onDrag = { [weak self] newWidth, startFrame in
            self?.panelDidResize(to: newWidth, from: startFrame)
        }
        handle.onDragEnded = { [weak self] finalWidth in self?.panelResizeEnded(width: finalWidth) }

        // Order the window off-screen immediately so it joins all Spaces.
        // We never orderOut — the window stays ordered (off-screen when hidden)
        // to maintain its .canJoinAllSpaces membership across desktop switches.
        window.orderBack(nil)
        // Start invisible and non-interactive. The parking position for a right-edge panel
        // on screen A lands inside an adjacent screen B's coordinate space — both alpha=0
        // (no visual ghost) and ignoresMouseEvents=true (no click swallowing) are needed.
        window.alphaValue = 0
        window.ignoresMouseEvents = true

        setupDummyWindow()
        setupTrackingArea()

        edgeDetector.onEdgeActivated = { [weak self] screen in
            guard let self else { return }
            // Edge-toggle: a re-touch while shown dismisses. The activation-delay
            // dwell already elapsed before we get here (EdgeDetector fires
            // onEdgeActivated only after the timer), so a flick through the edge
            // doesn't kill the panel — only a deliberate push-and-hold does.
            // Auto mode: a re-touch while shown is a no-op (showPanel early-returns).
            if PanelSettings.shared.dismissalMode == .toggle, isShown {
                hidePanel()
            } else {
                showPanel(on: screen)
            }
        }
        edgeDetector.startMonitoring()

        // In Edge-toggle mode, a re-touch while shown is a dismiss — use the
        // (floored) toggle-dismiss delay instead of the show activation delay,
        // so a brush across the edge can't instantly kill the panel.
        edgeDetector.activationDelayProvider = { [weak self] in
            guard let self else { return PanelSettings.shared.activationDelay }
            let s = PanelSettings.shared
            if s.dismissalMode == .toggle, isShown {
                return max(s.toggleDismissDelay, 0.05)
            }
            return s.activationDelay
        }

        // Click-outside dismissal
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            guard let self, isShown, !self.isMouseInPanel(),
                  PanelSettings.shared.hideOnClickOutside,
                  PanelSettings.shared.dismissalMode == .auto,
                  !PanelSettings.shared.isPanelPinned else { return }
            // Don't restore previousApp on click-outside — the click itself is moving
            // focus to the clicked app; re-activating previousApp would yank focus back
            // and race the click, so the user had to click several times (#58).
            hidePanel(restoreFocus: false)
        }

        // Bare Escape key dismissal
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard !ShortcutManager.shared.isRecordingShortcut else { return event }
            if event.keyCode == 53,
               KeyboardShortcut.carbonModifiers(for: event) == 0,
               self?.isShown == true
            {
                if self?.actionMenus.dismiss() == true { return nil }
                if let fr = self?.window?.firstResponder as? NSTextView, fr.isFieldEditor {
                    return event
                }
                // Dismiss an active slash command popup before other overlays or hiding the panel.
                if let store = self?.noteStore, store.dismissEditorSlashCommand() {
                    return nil
                }
                // Dismiss the floating formatting toolbar before hiding the panel.
                if let tracker = self?.selectionBubbleTracker, tracker.dismissForEscape() {
                    return nil
                }
                if let self, outline.isOpen, noteStore.selectedNote != nil, !noteStore.showTrash {
                    outline.isOpen = false
                    return nil
                }
                // Selection takes priority over panel-hide: clear it instead of hiding.
                if let store = self?.noteStore, !store.selection.isEmpty {
                    store.clearSelection()
                    return nil
                }
                self?.hidePanel()
            }
            return event
        }

        // List keyboard navigation: ↑ / ↓ / ⇧↑ / ⇧↓ / Return.
        // Runs before any SwiftUI .onKeyPress so it wins over default focus traversal.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard !ShortcutManager.shared.isRecordingShortcut, let self, isShown else { return event }
            // Skip while editing text or browsing Trash. A wide Column layout
            // keeps the browser active beside the editor, so its non-text focus
            // may continue to drive list navigation while a note is open.
            if let fr = window.firstResponder as? NSTextView, fr.isFieldEditor {
                return event
            }
            if noteStore.showTrash {
                return event
            }
            if noteStore.selectedNote != nil {
                let keepsBrowserVisible = AppSettings.shared.noteViewMode == .column
                    && window.frame.width >= PanelLayoutMetrics.columnBreakpoint
                if !keepsBrowserVisible || window.firstResponder is NSTextView {
                    return event
                }
            }
            let shift = event.modifierFlags.contains(.shift)
            switch event.keyCode {
            case 125: // ↓
                guard noteStore.moveSelection(direction: 1, extending: shift) else { return event }
                refreshPeekForSelection()
                return nil
            case 126: // ↑
                guard noteStore.moveSelection(direction: -1, extending: shift) else { return event }
                refreshPeekForSelection()
                return nil
            case 36, 76: // Return / numpad Enter
                return noteStore.openSelectedItem() ? nil : event
            case 49: // Space — Quick Look preview
                return handleSpacePeek() ? nil : event
            default:
                return event
            }
        }

        // Configurable local shortcuts
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard !ShortcutManager.shared.isRecordingShortcut, let self, isShown else { return event }
            let s = ShortcutSettings.shared
            if s.searchShortcut?.matches(event) == true {
                // Trash overlay: pass through (navigateToHome while Trash is active leaves
                // pendingSearchOnHome stuck).
                if noteStore.showTrash {
                    return event
                }
                // Note open: show the in-editor find bar instead of navigating to search.
                if noteStore.selectedNote != nil {
                    noteStore.pendingEditorFind = true
                    return nil
                }
                noteStore.searchReturnFolder = noteStore.selectedFolder
                noteStore.pendingSearchOnHome = true
                noteStore.navigateToHome()
                return nil
            }
            if s.pinShortcut?.matches(event) == true {
                PanelSettings.shared.isPanelPinned.toggle()
                return nil
            }
            if s.newNoteShortcut?.matches(event) == true {
                let note = noteStore.createNote(in: noteStore.selectedFolder?.name ?? "")
                noteStore.pendingRenameNote = note
                return nil
            }
            if s.newFolderShortcut?.matches(event) == true {
                // Only trigger when a list view is mounted. Editor and Trash both have
                // selectedNote == nil but no consumer, so pending would get stuck.
                guard noteStore.selectedNote == nil, !noteStore.showTrash else { return event }
                noteStore.pendingNewFolder = true
                return nil
            }
            let isWideColumn = AppSettings.shared.noteViewMode == .column
                && window.frame.width >= PanelLayoutMetrics.columnBreakpoint
            let fieldEditorFocused = (window.firstResponder as? NSTextView)?.isFieldEditor == true
            let matchesOtherCustomShortcut = s.previousNoteShortcut?.matches(event) == true
                || s.nextNoteShortcut?.matches(event) == true
            switch Self.resolveBrowserOrOutlineShortcut(
                hasSelectedNote: noteStore.selectedNote != nil,
                isShowingTrash: noteStore.showTrash,
                isWideColumnLayout: isWideColumn,
                isEditorFocused: isEditorFocused,
                isFieldEditorFocused: fieldEditorFocused,
                hasBrowserSelection: !noteStore.selection.isEmpty,
                matchesCopyPathsShortcut: s.copySelectedPathsShortcut?.matches(event) == true,
                matchesOutlineShortcut: s.toggleOutlineShortcut?.matches(event) == true,
                matchesOtherConfigurableShortcut: matchesOtherCustomShortcut,
            ) {
            case .copySelectedPaths:
                noteStore.copySelectedPaths()
                return nil
            case .toggleOutline:
                outline.isOpen.toggle()
                return nil
            case .passThrough:
                break
            }
            return event
        }

        // Clear previousApp on desktop switch so we don't yank the user back
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleSpaceChange),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
        )

        // Update previousApp when user switches apps while panel is shown
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleAppActivation(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil,
        )

        // Listen for settings changes (e.g. edge side) to reconfigure the panel
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSettingsChanged),
            name: .shortcutSettingsChanged,
            object: nil,
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleLiquidGlassSettingChanged),
            name: .liquidGlassSettingChanged,
            object: nil,
        )

        // Listen for pin state changes to toggle window draggability
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePinStateChanged),
            name: .panelPinStateChanged,
            object: nil,
        )
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Settings Change

    @objc private func handleLiquidGlassSettingChanged() {
        contentHostingView?.layer?.cornerRadius = Self.windowCornerRadius(using: appSettings)
    }

    @objc private func handleSettingsChanged() {
        guard let window, let containerView = window.contentView else { return }

        // Update corner radius for new edge side
        let side = PanelSettings.shared.edgeSide
        Log.window.info("[SidePanelController] settings changed — edge: \(side.rawValue, privacy: .public)")
        contentHostingView?.layer?.maskedCorners = Self.maskedCorners(for: side)

        // Reposition resize handle for new edge side
        let panelWidth = PanelSettings.shared.panelWidth
        resizeHandleView?.side = side
        resizeHandleView?.autoresizingMask = Self.resizeHandleAutoresizing(for: side)
        resizeHandleView?.frame = Self.resizeHandleFrame(for: side, containerWidth: panelWidth, height: containerView.bounds.height)

        // If panel is visible, hide it — user re-triggers to see it on the new edge
        peekCoordinator.dismissNow()
        if isShown {
            hidePanel()
        } else {
            // Reposition to safe parked location (edge may have changed so old position is stale)
            window.setFrame(parkedFrame(panelWidth: panelWidth), display: false)
        }
    }

    // MARK: - Pin State Change

    @objc private func handlePinStateChanged() {
        guard let window else { return }
        let pinned = PanelSettings.shared.isPanelPinned
        // Allow dragging the panel by its header background when pinned.
        // NSView.mouseDownCanMoveWindow = false on buttons and scroll views ensures
        // existing controls remain fully interactive — only background areas drag.
        window.isMovableByWindowBackground = pinned
        if !pinned {
            snapToEdge()
        }
    }

    /// Animate the panel back to its configured edge position after unpinning.
    /// If the panel is already at the edge frame, skips the animation.
    private func snapToEdge() {
        guard let window, isShown else { return }
        let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first!
        let side = PanelSettings.shared.edgeSide
        let (edgeFrame, _) = panelFrames(visibleFrame: screen.visibleFrame, side: side)

        // Already at the edge — nothing to animate
        guard window.frame != edgeFrame else { return }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            window.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            guard let self else { return }
            window.setFrame(edgeFrame, display: true)
            contentHostingView?.layer?.maskedCorners = Self.maskedCorners(for: side)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                window.animator().alphaValue = 1
            }
        }
    }

    // MARK: - Space Change

    @objc private func handleSpaceChange() {
        Log.window.debug("[SidePanelController] space changed")
        // Clear previousApp so hidePanel() doesn't activate an app on a
        // different Space and yank the user back.
        previousApp = nil

        // If the panel is shown and the mouse is outside, restart the auto-hide
        // timer with a short delay so the animation plays after the Space
        // transition settles (animations don't render mid-transition).
        guard isShown, !PanelSettings.shared.isPanelPinned,
              PanelSettings.shared.dismissalMode == .auto else { return }
        cancelHideTimer()
        if !isMouseInPanel() {
            let delay = max(PanelSettings.shared.hideDelay, 0.5)
            startHideTimer(delay: delay)
        }
    }

    // MARK: - App Activation

    @objc private func handleAppActivation(_ notification: Notification) {
        guard isShown,
              let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
              as? NSRunningApplication,
              app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }

        let name = app.localizedName ?? "unknown"
        Log.window.debug(
            "[SidePanelController] app activated while panel shown — updating previousApp to \(name, privacy: .public)",
        )
        previousApp = app
    }

    // MARK: - Dummy Window

    /// A 1×1 invisible window used as a focus chain anchor so the panel can resign
    /// key status without the system sending focus to a random window.
    private func setupDummyWindow() {
        let dummy = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1, height: 1),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false,
        )
        dummy.isOpaque = false
        dummy.backgroundColor = .clear
        dummy.alphaValue = 0
        dummy.ignoresMouseEvents = true
        dummy.level = .floating
        dummy.collectionBehavior = [.stationary, .ignoresCycle]
        dummy.orderBack(nil)
        dummyWindow = dummy
    }

    // MARK: - Tracking Area (auto-hide)

    private func setupTrackingArea() {
        guard let contentView = window?.contentView else { return }
        trackingArea = NSTrackingArea(
            rect: contentView.bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil,
        )
        contentView.addTrackingArea(trackingArea!)
    }

    override func mouseExited(with _: NSEvent) {
        guard isShown else { return }
        if isAnimating {
            mouseExitedDuringAnimation = true
            return
        }
        scheduleAutoHideIfNeeded()
    }

    override func mouseEntered(with _: NSEvent) {
        mouseExitedDuringAnimation = false
        cancelPopupDismissWatch()
        cancelHideTimer()
    }

    private func scheduleAutoHideIfNeeded() {
        guard isShown, !isAnimating, !isEditorFocused,
              PanelSettings.shared.autoHideOnMouseExit,
              PanelSettings.shared.dismissalMode == .auto,
              !PanelSettings.shared.isPanelPinned
        else { return }
        if hasActivePopupOrMenuWindow {
            watchForPopupDismissal()
            return
        }
        guard !isCursorInOtherStandardWindow() else { return }
        cancelPopupDismissWatch()
        let delay = PanelSettings.shared.hideDelay
        if delay == 0 {
            hidePanel(restoreFocus: !hasOtherVisibleStandardWindow)
        } else {
            Log.window.debug("[SidePanelController] mouseExited — hide timer (\(delay)s)")
            startHideTimer(delay: delay)
        }
    }

    enum PopupDismissWatchAction: Equatable {
        case keepWatching
        case cancelWatch
        case triggerAutoHide
    }

    /// Evaluates what `watchForPopupDismissal()` should do on each tick.
    ///
    /// Moving from the panel into a child popup must keep the watch alive rather than
    /// cancelling it, so that moving outside both and letting the popup dismiss itself
    /// still triggers auto-hide. Only returning to the main panel frame cancels early.
    static func evaluatePopupDismissWatch(
        isShown: Bool,
        isCursorInMainPanelFrame: Bool,
        hasActivePopupOrMenu: Bool,
        isCursorInPanelOrPeek: Bool,
        isCursorInOtherStandardWindow: Bool,
    ) -> PopupDismissWatchAction {
        guard isShown, !isCursorInMainPanelFrame else { return .cancelWatch }
        if hasActivePopupOrMenu {
            return .keepWatching
        }
        if isCursorInPanelOrPeek || isCursorInOtherStandardWindow {
            return .cancelWatch
        }
        return .triggerAutoHide
    }

    /// When the cursor leaves the panel while a popup/menu (e.g. header popover,
    /// context menu, or slash-command window) is open, wait until that transient
    /// window closes and re-evaluate auto-hide so the panel doesn't stay stuck open.
    private func watchForPopupDismissal() {
        guard popupDismissTimer == nil else { return }
        popupDismissTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self else { return }
            let isCursorInMainPanelFrame = window?.frame.contains(NSEvent.mouseLocation) == true
            switch Self.evaluatePopupDismissWatch(
                isShown: isShown,
                isCursorInMainPanelFrame: isCursorInMainPanelFrame,
                hasActivePopupOrMenu: hasActivePopupOrMenuWindow,
                isCursorInPanelOrPeek: isMouseInPanel(),
                isCursorInOtherStandardWindow: isCursorInOtherStandardWindow(),
            ) {
            case .keepWatching:
                break
            case .cancelWatch:
                cancelPopupDismissWatch()
            case .triggerAutoHide:
                cancelPopupDismissWatch()
                scheduleAutoHideIfNeeded()
            }
        }
    }

    private func cancelPopupDismissWatch() {
        popupDismissTimer?.invalidate()
        popupDismissTimer = nil
    }

    // MARK: - Show / Hide

    func showPanel(on screen: NSScreen? = nil) {
        guard let window, !isShown else { return }
        let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first!
        let visibleFrame = targetScreen.visibleFrame
        let side = PanelSettings.shared.edgeSide
        Log.window.info("[SidePanelController] showPanel (\(side.rawValue, privacy: .public) edge)")

        // Check for external file changes every time the panel becomes visible
        noteStore.checkForExternalChanges()

        isShown = true
        mouseExitedDuringAnimation = false
        cancelPopupDismissWatch()
        let gen = animationGeneration &+ 1
        animationGeneration = gen

        let (shownFrame, _) = panelFrames(visibleFrame: visibleFrame, side: side)

        // Save the frontmost app so we can restore focus when hiding
        let frontmost = NSWorkspace.shared.frontmostApplication
        if frontmost?.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousApp = frontmost
        }

        if isAnimating {
            // Interrupt hide animation — snap to shown position instantly
            Log.window.debug("[SidePanelController] showPanel interrupted hide animation")
            isAnimating = false
            peekCoordinator.suppressPeek = false
            window.setFrame(shownFrame, display: true)
            window.alphaValue = 1
            window.ignoresMouseEvents = false
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        } else {
            isAnimating = true
            peekCoordinator.suppressPeek = true
            window.ignoresMouseEvents = false
            window.makeKeyAndOrderFront(nil)

            if PanelSettings.shared.animationStyle == .slide {
                // Slide: teleport to the off-screen start position, then animate the frame inward.
                // Note: on multi-monitor setups the start position may overlap the adjacent display,
                // causing a brief ghost during the 0.2s travel. Use Fade in Settings to avoid this.
                let (_, startFrame) = panelFrames(visibleFrame: visibleFrame, side: side)
                window.setFrame(startFrame, display: true)
                window.alphaValue = 1

                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.2
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    window.animator().setFrame(shownFrame, display: false)
                } completionHandler: { [weak self] in
                    guard let self, animationGeneration == gen else { return }
                    isAnimating = false
                    peekCoordinator.suppressPeek = false
                    if mouseExitedDuringAnimation, !isMouseInPanel() {
                        mouseExitedDuringAnimation = false
                        scheduleAutoHideIfNeeded()
                    } else {
                        mouseExitedDuringAnimation = false
                    }
                }
            } else {
                // Fade: position at the final frame while invisible, then animate alpha 0 → 1.
                // The window never moves off the triggering screen — no adjacent monitor bleed.
                window.setFrame(shownFrame, display: true)
                window.alphaValue = 0

                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.2
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    window.animator().alphaValue = 1
                } completionHandler: { [weak self] in
                    guard let self, animationGeneration == gen else { return }
                    isAnimating = false
                    peekCoordinator.suppressPeek = false
                    if mouseExitedDuringAnimation, !isMouseInPanel() {
                        mouseExitedDuringAnimation = false
                        scheduleAutoHideIfNeeded()
                    } else {
                        mouseExitedDuringAnimation = false
                    }
                }
            }

            // Activate after animation is submitted to Core Animation
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func hidePanel(restoreFocus: Bool = true) {
        guard let window, isShown else { return }
        Log.window.info("[SidePanelController] hidePanel")
        actionMenus.dismiss()
        noteStore.saveDirtyNotes()
        peekCoordinator.dismissNow()
        selectionBubbleTracker.hide()
        isShown = false
        let gen = animationGeneration &+ 1
        animationGeneration = gen
        cancelPopupDismissWatch()
        cancelHideTimer()
        edgeDetector.pauseDetection()

        let panelWidth = window.frame.width
        let targetScreen = window.screen ?? NSScreen.main ?? NSScreen.screens.first!
        let visibleFrame = targetScreen.visibleFrame
        let side = PanelSettings.shared.edgeSide
        let (_, hiddenFrame) = panelFrames(visibleFrame: visibleFrame, side: side)

        if isAnimating {
            // Interrupt show animation — snap to parked position instantly
            Log.window.debug("[SidePanelController] hidePanel interrupted show animation")
            isAnimating = false
            window.alphaValue = 0
            window.ignoresMouseEvents = true
            window.setFrame(parkedFrame(panelWidth: panelWidth), display: false)
            if restoreFocus {
                restorePreviousApp()
            }
            edgeDetector.resumeDetection()
        } else {
            isAnimating = true
            window.ignoresMouseEvents = true

            if PanelSettings.shared.animationStyle == .slide {
                // Slide out, then park far off-screen so the invisible window can't block clicks.
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.2
                    context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                    window.animator().setFrame(hiddenFrame, display: false)
                } completionHandler: { [weak self] in
                    guard let self, animationGeneration == gen else { return }
                    window.alphaValue = 0
                    window.setFrame(parkedFrame(panelWidth: panelWidth), display: false)
                    isAnimating = false
                    if restoreFocus {
                        restorePreviousApp()
                    }
                    edgeDetector.resumeDetection()
                }
            } else {
                // Fade out in place, then park. Window never moves off the current screen.
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.2
                    context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                    window.animator().alphaValue = 0
                } completionHandler: { [weak self] in
                    guard let self, animationGeneration == gen else { return }
                    window.setFrame(parkedFrame(panelWidth: panelWidth), display: false)
                    isAnimating = false
                    if restoreFocus {
                        restorePreviousApp()
                    }
                    edgeDetector.resumeDetection()
                }
            }
        }
    }

    func togglePanel() {
        let state = isShown ? "shown" : "hidden"
        Log.window.debug("[SidePanelController] togglePanel (currently \(state, privacy: .public))")
        if isShown {
            hidePanel()
        } else {
            showPanel()
        }
    }

    // MARK: - Resize

    private func panelDidResize(to newWidth: CGFloat, from startFrame: NSRect) {
        guard let window, isShown else { return }
        let side = PanelSettings.shared.edgeSide
        let targetScreen = window.screen ?? NSScreen.main ?? NSScreen.screens.first!
        let maxWidth = targetScreen.visibleFrame.width - 100
        let clampedWidth = min(max(newWidth, PanelLayoutMetrics.minimumWidth), maxWidth)

        // Hold the edge where it was when the user grabbed the handle, even if
        // AppKit adjusts an intermediate frame while the pointer is moving.
        var frame = startFrame
        if side == .right {
            frame.origin.x = startFrame.maxX - clampedWidth
        }
        frame.size.width = clampedWidth
        guard frame != window.frame else { return }
        window.setFrame(frame, display: true)
    }

    private func panelResizeEnded(width: CGFloat) {
        PanelSettings.shared.panelWidth = window?.frame.width ?? width
        Log.window.info("[SidePanelController] panel resized to \(PanelSettings.shared.panelWidth, privacy: .public)pt")
    }

    // MARK: - Frame Calculation

    /// A safe off-screen parking position that can't overlap any monitor in any arrangement.
    /// The window is invisible (alphaValue = 0) and ignoresMouseEvents when parked here.
    private func parkedFrame(panelWidth: CGFloat) -> NSRect {
        NSRect(x: -panelWidth - 1000, y: -10000, width: panelWidth, height: 100)
    }

    /// Returns (shown, hidden) frames for the given edge side using the persisted panel width.
    private func panelFrames(visibleFrame: NSRect, side: EdgeSide) -> (shown: NSRect, hidden: NSRect) {
        let width = PanelSettings.shared.panelWidth
        let shown: NSRect
        let hidden: NSRect
        switch side {
        case .right:
            shown = NSRect(x: visibleFrame.maxX - width, y: visibleFrame.minY,
                           width: width, height: visibleFrame.height)
            hidden = NSRect(x: visibleFrame.maxX, y: visibleFrame.minY,
                            width: width, height: visibleFrame.height)
        case .left:
            shown = NSRect(x: visibleFrame.minX, y: visibleFrame.minY,
                           width: width, height: visibleFrame.height)
            hidden = NSRect(x: visibleFrame.minX - width, y: visibleFrame.minY,
                            width: width, height: visibleFrame.height)
        }
        return (shown, hidden)
    }

    /// Match the shell to the active macOS appearance generation.
    private static func windowCornerRadius(using settings: AppSettings) -> CGFloat {
        settings.usesLiquidGlass
            ? SurfaceMetrics.liquidGlassWindowCornerRadius
            : SurfaceMetrics.classicWindowCornerRadius
    }

    /// Corner mask for the given edge side.
    private static func maskedCorners(for side: EdgeSide) -> CACornerMask {
        switch side {
        case .right:
            // Right edge → round left corners
            [.layerMinXMinYCorner, .layerMinXMaxYCorner]
        case .left:
            // Left edge → round right corners
            [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        }
    }

    /// Frame of the resize handle within the container view.
    /// Centered on the visible content-surface boundary (PageLayout uses 12pt horizontal padding).
    private static func resizeHandleFrame(for side: EdgeSide, containerWidth: CGFloat, height: CGFloat) -> NSRect {
        // The visible surface edge is 12pt from the window edge (PageLayout.padding(.horizontal, 12)).
        // Center the handle on that boundary so the cursor appears on the visible border.
        let surfaceInset: CGFloat = 12
        let w = ResizeHandleView.handleWidth
        switch side {
        case .right:
            return NSRect(x: surfaceInset - w / 2, y: 0, width: w, height: height)
        case .left:
            return NSRect(x: containerWidth - surfaceInset - w / 2, y: 0, width: w, height: height)
        }
    }

    /// Autoresizing mask for the resize handle so it stays on the inner edge as the container resizes.
    private static func resizeHandleAutoresizing(for side: EdgeSide) -> NSView.AutoresizingMask {
        switch side {
        case .right: [.height, .maxXMargin] // stays glued to left edge
        case .left: [.height, .minXMargin] // stays glued to right edge
        }
    }

    // MARK: - Helpers

    enum BrowserOrOutlineAction: Equatable {
        case copySelectedPaths
        case toggleOutline
        case passThrough
    }

    /// Resolves whether a shortcut event should invoke Copy Paths, toggle the in-editor
    /// document outline, or pass through to another handler.
    ///
    /// - User-rebound configurable shortcuts (such as Previous/Next Note) always take priority.
    /// - If both use the same binding, Copy Paths wins in wide Column mode when
    ///   the browser has focus and an active selection.
    static func resolveBrowserOrOutlineShortcut(
        hasSelectedNote: Bool,
        isShowingTrash: Bool,
        isWideColumnLayout: Bool,
        isEditorFocused: Bool,
        isFieldEditorFocused: Bool,
        hasBrowserSelection: Bool,
        matchesCopyPathsShortcut: Bool,
        matchesOutlineShortcut: Bool,
        matchesOtherConfigurableShortcut: Bool,
    ) -> BrowserOrOutlineAction {
        guard !isShowingTrash, !isFieldEditorFocused else { return .passThrough }
        if matchesOtherConfigurableShortcut {
            return .passThrough
        }
        if matchesCopyPathsShortcut {
            if !hasSelectedNote {
                return .copySelectedPaths
            }
            if isWideColumnLayout, !isEditorFocused, hasBrowserSelection {
                return .copySelectedPaths
            }
        }
        if hasSelectedNote, matchesOutlineShortcut {
            return .toggleOutline
        }
        return .passThrough
    }

    private var hasOtherVisibleStandardWindow: Bool {
        NSApp.windows.contains {
            $0 !== window && $0 !== dummyWindow && $0.isVisible && !$0.isMiniaturized && $0.alphaValue > 0 && $0.level == .normal
        }
    }

    private func isCursorInOtherStandardWindow() -> Bool {
        let cursor = NSEvent.mouseLocation
        return NSApp.windows.contains {
            $0 !== window && $0 !== dummyWindow && $0.isVisible && !$0.isMiniaturized && $0.alphaValue > 0
                && $0.level == .normal && $0.frame.contains(cursor)
        }
    }

    private var hasActivePopupOrMenuWindow: Bool {
        if window?.childWindows?.contains(where: { child in
            guard child.isVisible else { return false }
            // A persistent outline should defer auto-hide only while the pointer
            // is over it or crossing the gap, unlike a transient menu.
            guard child is PeekWindow else { return true }
            return child.frame.insetBy(dx: -PeekWindowController.gap, dy: 0).contains(NSEvent.mouseLocation)
        }) == true {
            return true
        }
        return NSApp.windows.contains {
            $0 !== window && $0 !== dummyWindow && $0.isVisible && $0.alphaValue > 0
                && $0.level.rawValue >= NSWindow.Level.popUpMenu.rawValue
        }
    }

    /// Reactivate the app that was frontmost before the panel appeared,
    /// so its mouse events go through the global monitor again.
    /// Skips restoration if another EdgeMark window (e.g. Settings, Update) is open or key.
    private func restorePreviousApp() {
        let hasOtherKeyWindow = NSApp.windows.contains { $0 !== window && $0.isKeyWindow }
        if !hasOtherKeyWindow, !hasOtherVisibleStandardWindow {
            if let app = previousApp {
                let name = app.localizedName ?? "unknown"
                Log.window.debug("[SidePanelController] restoring focus to \(name, privacy: .public)")
            } else {
                Log.window.debug("[SidePanelController] no previousApp to restore")
            }
            previousApp?.activate()
        }
        previousApp = nil
    }

    private func isMouseInPanel() -> Bool {
        guard let window else { return false }
        let cursor = NSEvent.mouseLocation
        // 1. Inside the panel window itself or an attached popup (e.g. slash-command list)
        if window.frame.contains(cursor) {
            return true
        }
        if window.childWindows?.contains(where: { $0.isVisible && $0.frame.contains(cursor) }) == true {
            return true
        }
        // 2. Inside the peek preview window or 12pt gap strip (only when actually visible)
        if let peekFrame = peekCoordinator.peekWindowFrame {
            if peekFrame.contains(cursor) {
                return true
            }
            let gap = PeekWindowController.gap
            let side = PanelSettings.shared.edgeSide
            let gapStrip = switch side {
            case .right:
                NSRect(x: window.frame.minX - gap, y: window.frame.minY,
                       width: gap, height: window.frame.height)
            case .left:
                NSRect(x: window.frame.maxX, y: window.frame.minY,
                       width: gap, height: window.frame.height)
            }
            if gapStrip.contains(cursor) {
                return true
            }
        }
        return false
    }

    private func startHideTimer(delay: Double) {
        cancelHideTimer()
        hideTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            guard let self, isShown, !isEditorFocused else { return }
            if hasActivePopupOrMenuWindow {
                if window?.frame.contains(NSEvent.mouseLocation) != true {
                    watchForPopupDismissal()
                }
                return
            }
            guard !isMouseInPanel(), !isCursorInOtherStandardWindow() else { return }
            hidePanel(restoreFocus: !hasOtherVisibleStandardWindow)
        }
    }

    private func cancelHideTimer() {
        hideTimer?.invalidate()
        hideTimer = nil
    }

    /// Whether an NSTextView in the panel is the first responder (user is editing).
    /// Keeping the panel open while editing is intentional (see #58) so accidentally
    /// brushing the mouse outside doesn't dismiss an active note; clicking outside still hides it.
    private var isEditorFocused: Bool {
        window?.firstResponder is NSTextView
    }

    /// Handle Space-to-preview (Quick Look). Returns true if the event was consumed.
    private func handleSpacePeek() -> Bool {
        guard !outline.isOpen || noteStore.selectedNote == nil,
              AppSettings.shared.spaceToPreviewEnabled, !peekCoordinator.suppressPeek,
              !noteStore.pendingEditorFind, noteStore.selection.count == 1, let win = window
        else { return false }
        let panelFrame = win.convertToScreen(win.contentView?.bounds ?? win.frame)

        let item = noteStore.selection.first!
        let content: PeekContent
        switch item {
        case let .folder(name):
            guard let folder = noteStore.folders.first(where: { $0.name == name }) else { return false }
            content = .folder(folder, noteStore.subfolders(of: folder), noteStore.recentNotes(in: folder))
        case let .note(id):
            guard let note = noteStore.notes.first(where: { $0.id == id }) else { return false }
            content = .note(note)
        }
        peekCoordinator.triggerPeek(content: content, panelFrame: panelFrame)
        return true
    }

    /// If the peek preview was keyboard-triggered and showing, update its
    /// content to match the new selection after arrow-key navigation.
    private func refreshPeekForSelection() {
        guard peekCoordinator.isKeyboardTriggered, noteStore.selection.count == 1 else { return }
        let item = noteStore.selection.first!
        let content: PeekContent
        switch item {
        case let .folder(name):
            guard let folder = noteStore.folders.first(where: { $0.name == name }) else { return }
            content = .folder(folder, noteStore.subfolders(of: folder), noteStore.recentNotes(in: folder))
        case let .note(id):
            guard let note = noteStore.notes.first(where: { $0.id == id }) else { return }
            content = .note(note)
        }
        peekCoordinator.updateForSelectionChange(content: content)
    }
}

// MARK: - ResizeHandleView

/// Invisible 8pt-wide strip centered on the panel's content-surface edge. Dragging it resizes the panel.
private final class ResizeHandleView: NSView {
    static let handleWidth: CGFloat = 8

    var side: EdgeSide = .right
    var onDrag: ((CGFloat, NSRect) -> Void)?
    var onDragEnded: ((CGFloat) -> Void)?

    private var dragStartX: CGFloat = 0
    private var dragStartFrame: NSRect?

    override var mouseDownCanMoveWindow: Bool {
        false
    }

    override func mouseDown(with _: NSEvent) {
        guard let frame = window?.frame else { return }
        dragStartX = NSEvent.mouseLocation.x
        dragStartFrame = frame
        let w = frame.width
        let s = side.rawValue
        Log.window.debug("[ResizeHandleView] drag began — startWidth: \(w, privacy: .public)pt side: \(s, privacy: .public)")
    }

    override func mouseDragged(with _: NSEvent) {
        guard let dragStartFrame else { return }
        let deltaX = NSEvent.mouseLocation.x - dragStartX
        let newWidth: CGFloat = switch side {
        case .right:
            // Left edge draggable: moving left (negative deltaX) widens the panel
            dragStartFrame.width - deltaX
        case .left:
            // Right edge draggable: moving right (positive deltaX) widens the panel
            dragStartFrame.width + deltaX
        }
        onDrag?(newWidth, dragStartFrame)
    }

    override func mouseUp(with _: NSEvent) {
        guard let startFrame = dragStartFrame else { return }
        dragStartFrame = nil
        let finalFrame = window?.frame ?? startFrame
        let finalWidth = finalFrame.width
        let anchorDelta = side == .right ? finalFrame.maxX - startFrame.maxX : finalFrame.minX - startFrame.minX
        Log.window.debug("[ResizeHandleView] drag ended — finalWidth: \(finalWidth, privacy: .public)pt anchorDelta: \(anchorDelta, privacy: .public)pt")
        onDragEnded?(finalWidth)
        NSCursor.arrow.set()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for ta in trackingAreas {
            removeTrackingArea(ta)
        }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil,
        ))
    }

    override func cursorUpdate(with _: NSEvent) {
        NSCursor.resizeLeftRight.set()
    }
}
