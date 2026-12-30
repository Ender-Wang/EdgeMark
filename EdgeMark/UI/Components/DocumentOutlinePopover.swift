import Combine
import SwiftUI

/// Visibility belongs to the panel session. Editing and transient menus do not change it.
@Observable
final class DocumentOutlineState {
    private static let readingInset: CGFloat = 16

    var isOpen = false {
        didSet { if !isOpen { cancelScroll() } }
    }

    weak var panelWindow: NSWindow?
    var editorTopInset: CGFloat?
    var headings: [MarkdownHeadingItem] = [] {
        didSet {
            if headings != oldValue {
                cancelScroll()
                preferredSize = DocumentOutlinePlacement.preferredSize(for: headings)
            }
        }
    }

    private(set) var preferredSize = DocumentOutlinePlacement.preferredSize(for: [])
    private(set) var activeHeadingID: String?
    @ObservationIgnored private weak var textView: NSTextView?
    @ObservationIgnored private weak var scrollingClip: NSClipView?
    @ObservationIgnored private var jumpPosition: CGFloat?
    @ObservationIgnored private var scrollGeneration = 0

    func trackViewport(in editor: NSTextView?) {
        if textView !== editor {
            cancelScroll()
            textView = editor
        }
        guard scrollingClip == nil else { return }

        var offset = 0
        if let editor, !headings.isEmpty, let scroll = editor.enclosingScrollView {
            let clip = scroll.contentView
            // A click near the end may be clamped. Keep that heading until the view moves.
            if let jumpPosition, abs(clip.bounds.minY - jumpPosition) < 1 { return }
            jumpPosition = nil

            // Hit-test the same reading line used by jump(to:), through the engine's
            // wrapping document view. The caret can be anywhere in the note.
            let top = clip.bounds.minY + scroll.contentInsets.top + Self.readingInset
            let y = editor.convert(NSPoint(x: clip.bounds.midX, y: top), from: clip).y
            offset = editor.characterIndexForInsertion(at: NSPoint(x: editor.textContainerOrigin.x + 1, y: y))
            guard offset != NSNotFound else { return }
        }
        let id = MarkdownOutlineParser.activeHeadingID(for: offset, in: headings)
        if activeHeadingID != id { activeHeadingID = id }
    }

    func reset() {
        editorTopInset = nil
        headings = []
        trackViewport(in: nil)
    }

    func interruptScroll() {
        guard scrollingClip != nil else { return }
        cancelScroll()
        // Clicking mid-jump can stop scrolling without another bounds notification.
        trackViewport(in: textView)
    }

    private func cancelScroll() {
        jumpPosition = nil
        guard let clip = scrollingClip else { return }
        scrollGeneration &+= 1
        scrollingClip = nil
        // Replace the running AppKit animation at its current position so the
        // next frame cannot override a manual scroll.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            clip.animator().setBoundsOrigin(clip.bounds.origin)
        }
    }

    func jump(to heading: MarkdownHeadingItem, reduceMotion: Bool) {
        guard let textView else { return }
        let offset = heading.utf16Range.location
        guard offset >= 0, offset < (textView.string as NSString).length else { return }

        cancelScroll()
        textView.window?.makeFirstResponder(textView)
        let caret = NSRange(location: offset, length: 0)
        textView.setSelectedRange(caret)
        activeHeadingID = heading.id

        // TextKit 2 can move the selection without scrolling an offscreen fragment.
        // Resolve the heading in the document's clip coordinates, including the
        // engine's wrapping document view and text container insets.
        guard let layout = textView.textLayoutManager,
              let scrollView = textView.enclosingScrollView,
              let location = layout.location(layout.documentRange.location, offsetBy: offset)
        else {
            textView.scrollRangeToVisible(caret)
            return
        }

        if let prefix = NSTextRange(location: layout.documentRange.location, end: location) {
            layout.ensureLayout(for: prefix)
        }
        let clip = scrollView.contentView
        layout.enumerateTextLayoutFragments(from: location, options: [.ensuresLayout]) { fragment in
            let origin = textView.textContainerOrigin
            let rect = fragment.layoutFragmentFrame.offsetBy(dx: origin.x, dy: origin.y)
            let headingTop = textView.convert(rect, to: clip).minY
            var target = clip.bounds
            target.origin.y = headingTop - scrollView.contentInsets.top - Self.readingInset
            let destination = clip.constrainBoundsRect(target).origin
            self.jumpPosition = destination.y
            if reduceMotion || abs(destination.y - clip.bounds.minY) < 1 {
                clip.scroll(to: destination)
                scrollView.reflectScrolledClipView(clip)
            } else {
                self.scrollingClip = clip
                let generation = self.scrollGeneration
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.24
                    context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    clip.animator().setBoundsOrigin(destination)
                } completionHandler: { [weak self, weak clip] in
                    guard let self, let clip, scrollGeneration == generation, scrollingClip === clip else { return }
                    scrollingClip = nil
                    clip.enclosingScrollView?.reflectScrolledClipView(clip)
                }
            }
            return false
        }
    }
}

/// Keep Peek's horizontal gap and align the outline with the editor body.
struct DocumentOutlinePlacement {
    static let minimumWidth: CGFloat = 144
    static let levelWidth: CGFloat = 18
    static let indent: CGFloat = 10

    let frame: CGRect
    let insets: EdgeInsets

    static func preferredSize(for headings: [MarkdownHeadingItem]) -> CGSize {
        guard !headings.isEmpty else { return CGSize(width: minimumWidth, height: 76) }

        // Measure every title in bold so moving the caret never resizes the window.
        let font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        let rowInsets: CGFloat = 2 * (6 + 10) + levelWidth + 8
        let scroller = headings.count > 10 ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: NSScroller.preferredScrollerStyle) : 0
        var width = minimumWidth
        for heading in headings {
            let titleWidth = (heading.title as NSString).size(withAttributes: [.font: font]).width
            let indentation = CGFloat(heading.level - 1) * indent
            width = max(width, ceil(rowInsets + indentation + titleWidth + scroller))
            if width >= 320 { break }
        }
        return CGSize(width: min(width, 320), height: CGFloat(min(10, headings.count)) * 32 + 10)
    }

    init(panel: CGRect, screen: CGRect, side: EdgeSide, editorTopInset: CGFloat, preferredSize: CGSize) {
        let gap = PeekWindowController.gap
        let left = panel.minX - screen.minX
        let right = screen.maxX - panel.maxX
        let minimum = Self.minimumWidth
        // A pinned panel may have been dragged to the other side of the screen.
        let preferredSpace = side == .right ? left : right
        let onLeft = preferredSpace >= minimum + gap || left == right ? side == .right : left > right
        let available = (onLeft ? left : right) - gap
        let preferred = min(preferredSize.width, max(minimum, floor(panel.width * 0.65)))
        let width = min(preferred, max(minimum, available))
        let x = onLeft ? max(screen.minX, panel.minX - gap - width) : min(screen.maxX - width, panel.maxX + gap)

        // SwiftUI measures down from the top. AppKit screen coordinates grow upward.
        let desiredHeight = preferredSize.height
        let top = min(screen.maxY, max(screen.minY + min(76, desiredHeight), panel.maxY - editorTopInset))
        let height = min(desiredHeight, top - screen.minY)
        frame = CGRect(x: x, y: top - height, width: width, height: height)

        // When the panel occupies nearly the whole display, reserve just the
        // missing space in the layout. Never cover the note or change its saved width.
        let reserved = max(0, width - available)
        insets = EdgeInsets(top: 0, leading: onLeft ? reserved : 0, bottom: 0, trailing: onLeft ? 0 : reserved)
    }
}

struct DocumentOutlinePanel: ViewModifier {
    let hasNote: Bool
    @Environment(DocumentOutlineState.self) private var outline
    @Environment(AppSettings.self) private var settings
    @Environment(L10n.self) private var l10n
    @Environment(PeekCoordinator.self) private var peek
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var child: PeekWindow?
    @State private var insets = EdgeInsets()

    func body(content: Content) -> some View {
        content
            .padding(insets)
            .background {
                if hasNote, outline.isOpen, outline.editorTopInset != nil, let parent = outline.panelWindow {
                    let center = NotificationCenter.default
                    Color.clear
                        .allowsHitTesting(false)
                        .onAppear {
                            peek.dismissNow()
                            present(beside: parent)
                        }
                        .onChange(of: outline.preferredSize) { reposition(beside: parent) }
                        .onChange(of: outline.editorTopInset) { reposition(beside: parent) }
                        .onChange(of: settings.usesLiquidGlass) { installContent() }
                        .onReceive(center.publisher(for: NSWindow.didMoveNotification, object: parent)
                            .merge(with: center.publisher(for: NSWindow.didResizeNotification, object: parent),
                                   center.publisher(for: NSApplication.didChangeScreenParametersNotification)))
                        { _ in
                            reposition(beside: parent)
                        }
                        .onDisappear(perform: dismiss)
                }
            }
    }

    private func present(beside parent: NSWindow) {
        if child == nil {
            let window = PeekWindow(
                contentRect: .zero, styleMask: [.borderless, .fullSizeContentView],
                backing: .buffered, defer: false,
            )
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = true
            window.alphaValue = 0
            window.level = parent.level
            window.collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
            child = window
        }
        guard let child else { return }
        child.ignoresMouseEvents = false
        reposition(beside: parent)
        if !(child.contentView is AppKitGlassSurface) { installContent() }
        if child.parent == nil { parent.addChildWindow(child, ordered: .above) }
        child.orderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = reduceMotion ? 0 : 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            child.animator().alphaValue = 1
        }
    }

    private func installContent() {
        guard let child else { return }
        let host = NSHostingView(rootView: DocumentOutlineList()
            .environment(outline)
            .environment(settings)
            .environment(l10n))
        host.sizingOptions = []
        child.contentView = AppKitGlassSurface(
            frame: CGRect(origin: .zero, size: child.frame.size),
            contentView: host,
            cornerRadius: settings.usesLiquidGlass ? SurfaceMetrics.liquidGlassControlCornerRadius : SurfaceMetrics.classicWindowCornerRadius,
        )
    }

    private func reposition(beside parent: NSWindow) {
        guard let child, let screen = parent.screen, let editorTopInset = outline.editorTopInset else { return }
        let placement = DocumentOutlinePlacement(
            panel: parent.frame, screen: screen.visibleFrame,
            side: PanelSettings.shared.edgeSide, editorTopInset: editorTopInset, preferredSize: outline.preferredSize,
        )
        if insets != placement.insets { insets = placement.insets }
        if child.frame != placement.frame { child.setFrame(placement.frame, display: true) }
    }

    private func dismiss() {
        guard let child else { return }
        child.ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = reduceMotion ? 0 : 0.14
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            child.animator().alphaValue = 0
        } completionHandler: {
            // A second toggle can reverse the fade before this callback arrives.
            guard child.ignoresMouseEvents else { return }
            child.parent?.removeChildWindow(child)
            child.orderOut(nil)
            self.child = nil
            insets = EdgeInsets()
        }
    }
}

private struct DocumentOutlineList: View {
    @Environment(DocumentOutlineState.self) private var outline
    @Environment(L10n.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if outline.headings.isEmpty {
                Text(l10n["editor.outline.empty"])
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
            } else {
                headingList
            }
        }
        .padding(6)
        .accessibilityLabel(l10n["editor.outline.title"])
    }

    private var headingList: some View {
        let activeID = outline.activeHeadingID
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(outline.headings) { heading in
                        let isActive = heading.id == activeID
                        ActionMenuRow(action: {
                            outline.jump(to: heading, reduceMotion: reduceMotion)
                        }) {
                            Text("H\(heading.level)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: DocumentOutlinePlacement.levelWidth)
                                .padding(.leading, CGFloat(heading.level - 1) * DocumentOutlinePlacement.indent)
                            Text(verbatim: heading.title)
                                .fontWeight(isActive ? .bold : .regular)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                // Crossfading different glyph widths doubles the text.
                                // Let the old heading settle slightly ahead of the new one.
                                .contentTransition(.interpolate)
                                .animation(reduceMotion ? nil : .easeInOut(duration: isActive ? 0.18 : 0.14), value: isActive)
                        }
                        .help(heading.title)
                        .accessibilityAddTraits(isActive ? .isSelected : [])
                        .id(heading.id)
                    }
                }
            }
            .onAppear {
                if let activeID { proxy.scrollTo(activeID, anchor: .center) }
            }
            .onChange(of: activeID) { _, id in
                guard let id else { return }
                // With no anchor, SwiftUI moves only as far as needed to reveal the row.
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                    proxy.scrollTo(id)
                }
            }
        }
    }
}
