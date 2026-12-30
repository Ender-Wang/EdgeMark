import AppKit
import SwiftUI
import XCTest
@testable import EdgeMark

final class PanelInteractionTests: XCTestCase {
    // MARK: - EdgeDetector

    @MainActor
    func testSingleDisplayTreatsBothEdgesAsExterior() {
        let main = CGRect(x: 0, y: 0, width: 1440, height: 900)
        XCTAssertFalse(EdgeDetector.isInteriorEdge(cursorY: 450, screenFrame: main, otherScreenFrames: [], side: .left))
        XCTAssertFalse(EdgeDetector.isInteriorEdge(cursorY: 450, screenFrame: main, otherScreenFrames: [], side: .right))
    }

    @MainActor
    func testAlignedDualDisplaysMarkSharedSeamAsInterior() {
        let left = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let right = CGRect(x: 1440, y: 0, width: 1920, height: 1080)

        XCTAssertTrue(EdgeDetector.isInteriorEdge(cursorY: 450, screenFrame: left, otherScreenFrames: [right], side: .right))
        XCTAssertFalse(EdgeDetector.isInteriorEdge(cursorY: 450, screenFrame: left, otherScreenFrames: [right], side: .left))
        XCTAssertTrue(EdgeDetector.isInteriorEdge(cursorY: 450, screenFrame: right, otherScreenFrames: [left], side: .left))
        XCTAssertFalse(EdgeDetector.isInteriorEdge(cursorY: 450, screenFrame: right, otherScreenFrames: [left], side: .right))
    }

    @MainActor
    func testOffsetDualDisplaysKeepExposedEdgeSegmentsExterior() {
        let left = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let right = CGRect(x: 1440, y: 400, width: 1920, height: 1080)

        // Shared seam between y = 400 and y = 900 is interior on both facing edges.
        XCTAssertTrue(EdgeDetector.isInteriorEdge(cursorY: 650, screenFrame: left, otherScreenFrames: [right], side: .right))
        XCTAssertTrue(EdgeDetector.isInteriorEdge(cursorY: 650, screenFrame: right, otherScreenFrames: [left], side: .left))

        // Exposed lower edge of left screen (y < 400) and exposed upper edge of right screen (y > 900) stay exterior.
        XCTAssertFalse(EdgeDetector.isInteriorEdge(cursorY: 200, screenFrame: left, otherScreenFrames: [right], side: .right))
        XCTAssertFalse(EdgeDetector.isInteriorEdge(cursorY: 1200, screenFrame: right, otherScreenFrames: [left], side: .left))
    }

    @MainActor
    func testVerticallyStackedDisplaysKeepHorizontalEdgesExterior() {
        let bottom = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let top = CGRect(x: 0, y: 900, width: 1440, height: 900)

        XCTAssertFalse(EdgeDetector.isInteriorEdge(cursorY: 450, screenFrame: bottom, otherScreenFrames: [top], side: .left))
        XCTAssertFalse(EdgeDetector.isInteriorEdge(cursorY: 450, screenFrame: bottom, otherScreenFrames: [top], side: .right))
        XCTAssertFalse(EdgeDetector.isInteriorEdge(cursorY: 1350, screenFrame: top, otherScreenFrames: [bottom], side: .left))
        XCTAssertFalse(EdgeDetector.isInteriorEdge(cursorY: 1350, screenFrame: top, otherScreenFrames: [bottom], side: .right))
    }

    // MARK: - Peek Window & Coordinator

    @MainActor
    func testPeekCoordinatorClearsFrameWhenHidden() {
        let coordinator = PeekCoordinator()
        XCTAssertNil(coordinator.peekWindowFrame)
        XCTAssertFalse(coordinator.isMouseInUnion())
    }

    @MainActor
    func testPeekWindowControllerIgnoresMouseEventsAndParksOffscreenWhenHidden() throws {
        let controller = PeekWindowController()
        let window = try XCTUnwrap(controller.window)

        XCTAssertFalse(controller.isShowing)
        XCTAssertTrue(window.ignoresMouseEvents)

        window.ignoresMouseEvents = false
        window.setFrameOrigin(NSPoint(x: 200, y: 200))
        controller.hideImmediately()

        XCTAssertFalse(controller.isShowing)
        XCTAssertTrue(window.ignoresMouseEvents)
        XCTAssertEqual(window.frame.origin, NSPoint(x: -10000, y: -10000))
    }

    // MARK: - Document Outline

    @MainActor
    func testOutlineFitsHeadingTextAndIndentationWithoutResizingOnSelection() {
        let outline = DocumentOutlineState()
        let editor = NSTextView(usingTextLayoutManager: true)
        editor.string = "# The call\n### Yes!"
        outline.headings = MarkdownOutlineParser.parseHeadings(in: editor.string)
        let compact = outline.preferredSize
        XCTAssertEqual(compact, CGSize(width: 144, height: 74))

        editor.setSelectedRange(NSRange(location: 13, length: 0))
        outline.trackViewport(in: editor)
        XCTAssertEqual(outline.activeHeadingID, outline.headings.first?.id)
        XCTAssertEqual(outline.preferredSize, compact)

        outline.headings = MarkdownOutlineParser.parseHeadings(in: "# The call\n## Project overview")
        let wider = outline.preferredSize
        XCTAssertGreaterThan(wider.width, compact.width)
        XCTAssertEqual(wider.height, compact.height)
        outline.headings = MarkdownOutlineParser.parseHeadings(in: "# The call\n#### Project overview")
        XCTAssertEqual(outline.preferredSize.width, wider.width + 2 * DocumentOutlinePlacement.indent)
        outline.headings = MarkdownOutlineParser.parseHeadings(in: "# " + String(repeating: "💜", count: 80))
        XCTAssertEqual(outline.preferredSize.width, 320)
    }

    @MainActor
    func testOutlineOpensInwardOnEitherSideOfAnOffsetDisplay() {
        let screen = CGRect(x: -1440, y: 200, width: 1440, height: 900)
        let left = DocumentOutlinePlacement(
            panel: CGRect(x: -1440, y: 200, width: 400, height: 900), screen: screen, side: .left,
            editorTopInset: 74, preferredSize: CGSize(width: 144, height: 74),
        )
        XCTAssertEqual(left.frame.minX, -1040 + PeekWindowController.gap)
        XCTAssertEqual(left.frame.maxY, screen.maxY - 74)
        XCTAssertEqual(left.frame.size, CGSize(width: 144, height: 74))
        XCTAssertEqual(left.insets, EdgeInsets())

        let right = DocumentOutlinePlacement(
            panel: CGRect(x: -800, y: 200, width: 800, height: 900), screen: screen, side: .right,
            editorTopInset: 96, preferredSize: CGSize(width: 320, height: 330),
        )
        XCTAssertEqual(right.frame.maxX, -800 - PeekWindowController.gap)
        XCTAssertEqual(right.frame.maxY, screen.maxY - 96)
        XCTAssertEqual(right.frame.size, CGSize(width: 320, height: 330))
        XCTAssertEqual(right.insets, EdgeInsets())
    }

    @MainActor
    func testOutlineGrowsDownFromTheEditorBodyAndStaysOnScreen() {
        let screen = CGRect(x: 0, y: 100, width: 1440, height: 900)
        let panel = CGRect(x: 1040, y: -500, width: 400, height: 900)
        for count in [0, 1, 3, 20] {
            let headings = MarkdownOutlineParser.parseHeadings(in: String(repeating: "# A\n", count: count))
            let placement = DocumentOutlinePlacement(
                panel: panel, screen: screen, side: .right, editorTopInset: 80,
                preferredSize: DocumentOutlinePlacement.preferredSize(for: headings),
            )
            XCTAssertEqual(placement.frame.maxY, panel.maxY - 80)
            XCTAssertTrue(screen.contains(placement.frame))
            if count == 20 { XCTAssertEqual(placement.frame.minY, screen.minY) }
        }
    }

    @MainActor
    func testOutlineReservesOnlyMissingSpaceOnWidePanels() {
        let screen = CGRect(x: 0, y: 0, width: 1200, height: 900)
        for side in [EdgeSide.left, .right] {
            for space in [0, 60, 144, 148, 300, 400] as [CGFloat] {
                let panel = CGRect(x: side == .right ? space : 0, y: 0, width: screen.width - space, height: 900)
                let placement = DocumentOutlinePlacement(
                    panel: panel, screen: screen, side: side, editorTopInset: 74,
                    preferredSize: DocumentOutlinePlacement.preferredSize(for: []),
                )
                XCTAssertTrue(screen.contains(placement.frame))
                let inset = placement.insets.leading + placement.insets.trailing
                XCTAssertEqual(inset, max(0, 144 + PeekWindowController.gap - space))
                if side == .right {
                    XCTAssertEqual(placement.frame.maxX + PeekWindowController.gap, panel.minX + placement.insets.leading)
                } else {
                    XCTAssertEqual(placement.frame.minX - PeekWindowController.gap, panel.maxX - placement.insets.trailing)
                }
            }
        }
    }

    @MainActor
    func testOutlineDoesNotCloseWhenEditingOrSwitchingMenus() {
        let outline = DocumentOutlineState()
        let menus = ActionMenuState()
        outline.isOpen = true
        let editor = NSTextView(usingTextLayoutManager: true)
        editor.string = "# A\n## B"
        outline.headings = MarkdownOutlineParser.parseHeadings(in: editor.string)
        editor.setSelectedRange(NSRange(location: 5, length: 0))
        outline.trackViewport(in: editor)
        menus.click(UUID())
        menus.dismiss()
        XCTAssertTrue(outline.isOpen)
        XCTAssertEqual(outline.activeHeadingID, outline.headings.first?.id)
        outline.reset()
        XCTAssertTrue(outline.isOpen)
        XCTAssertTrue(outline.headings.isEmpty)
    }

    @MainActor
    func testOutlineFollowsVisibleSectionWithoutMovingTheCaret() throws {
        let (editor, scroll) = makeOutlineEditor()
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 30, left: 0, bottom: 0, right: 0)
        let outline = DocumentOutlineState()
        outline.headings = MarkdownOutlineParser.parseHeadings(in: editor.string)
        let layout = try XCTUnwrap(editor.textLayoutManager)
        layout.ensureLayout(for: layout.documentRange)
        let clip = scroll.contentView
        let caret = NSRange(location: outline.headings[80].utf16Range.location, length: 0)
        editor.setSelectedRange(caret)

        // Open midway through a note, then scroll across a heading in both directions.
        let heading = outline.headings[18]
        let location = try XCTUnwrap(layout.location(layout.documentRange.location, offsetBy: heading.utf16Range.location))
        let fragment = try XCTUnwrap(layout.textLayoutFragment(for: location))
        let y = fragment.layoutFragmentFrame.minY + editor.textContainerOrigin.y - scroll.contentInsets.top - 16
        for (delta, index) in [(-2, 17), (0, 18), (20, 18), (-2, 17)] {
            clip.scroll(to: NSPoint(x: 0, y: y + CGFloat(delta)))
            outline.trackViewport(in: editor)
            XCTAssertEqual(outline.activeHeadingID, outline.headings[index].id)
            XCTAssertEqual(editor.selectedRange(), caret)
        }

        editor.setSelectedRange(NSRange(location: 0, length: 0))
        outline.trackViewport(in: editor)
        XCTAssertEqual(outline.activeHeadingID, outline.headings[17].id)
    }

    @MainActor
    func testInterruptingOutlineJumpRestoresVisibleSection() {
        let (editor, scroll) = makeOutlineEditor()
        let outline = DocumentOutlineState()
        outline.headings = MarkdownOutlineParser.parseHeadings(in: editor.string)
        outline.trackViewport(in: editor)
        let target = outline.headings[85]
        outline.jump(to: target, reduceMotion: false)
        XCTAssertEqual(outline.activeHeadingID, target.id)

        // Stop before the target arrives. No further bounds change is required.
        scroll.contentView.scroll(to: .zero)
        outline.interruptScroll()
        XCTAssertEqual(outline.activeHeadingID, outline.headings.first?.id)
        XCTAssertEqual(editor.selectedRange().location, target.utf16Range.location)
    }

    @MainActor
    func testOutlineKeepsClickedHeadingWhenLastSectionCannotReachTheTop() throws {
        let (editor, scroll) = makeOutlineEditor()
        let layout = try XCTUnwrap(editor.textLayoutManager)
        layout.ensureLayout(for: layout.documentRange)
        let outline = DocumentOutlineState()
        outline.headings = MarkdownOutlineParser.parseHeadings(in: editor.string)
        let last = try XCTUnwrap(outline.headings.last)
        let location = try XCTUnwrap(layout.location(layout.documentRange.location, offsetBy: last.utf16Range.location))
        let fragment = try XCTUnwrap(layout.textLayoutFragment(for: location))
        scroll.documentView?.setFrameSize(NSSize(width: 400, height: fragment.layoutFragmentFrame.maxY + 80))
        outline.trackViewport(in: editor)
        outline.jump(to: last, reduceMotion: true)
        outline.trackViewport(in: editor)
        XCTAssertEqual(outline.activeHeadingID, last.id)
        scroll.contentView.scroll(to: .zero)
        outline.trackViewport(in: editor)
        XCTAssertEqual(outline.activeHeadingID, outline.headings.first?.id)
    }

    @MainActor
    private func makeOutlineEditor() -> (NSTextView, NSScrollView) {
        // The engine places the editor inside a flipped document view.
        final class DocumentView: NSView {
            override var isFlipped: Bool { true }
        }
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 440))
        let document = DocumentView(frame: NSRect(x: 0, y: 0, width: 400, height: 12000))
        let editor = NSTextView(usingTextLayoutManager: true)
        editor.frame = document.bounds
        editor.textContainerInset = NSSize(width: 16, height: 12)
        editor.string = (0 ..< 100).map { "## Heading \($0)\nBody 💜\n\n" }.joined()
        document.addSubview(editor)
        scroll.documentView = document
        scroll.layoutSubtreeIfNeeded()
        return (editor, scroll)
    }

    @MainActor
    func testOutlineJumpScrollsWrappedTextKitEditorInBothDirections() throws {
        let (editor, scroll) = makeOutlineEditor()
        let outline = DocumentOutlineState()
        outline.headings = MarkdownOutlineParser.parseHeadings(in: editor.string)
        outline.trackViewport(in: editor)
        let layout = try XCTUnwrap(editor.textLayoutManager)
        let clip = scroll.contentView
        for index in [90, 12, 13, 0] {
            let heading = outline.headings[index]
            outline.jump(to: heading, reduceMotion: true)
            XCTAssertEqual(editor.selectedRange(), NSRange(location: heading.utf16Range.location, length: 0))
            XCTAssertEqual(outline.activeHeadingID, heading.id)
            let location = try XCTUnwrap(layout.location(layout.documentRange.location, offsetBy: heading.utf16Range.location))
            let fragment = try XCTUnwrap(layout.textLayoutFragment(for: location))
            let y = fragment.layoutFragmentFrame.minY + editor.textContainerOrigin.y
            let visibleY = editor.convert(NSPoint(x: 0, y: y), to: clip).y - clip.bounds.minY
            XCTAssertEqual(visibleY, index == 0 ? 12 : 16, accuracy: 1)
        }
    }

    // MARK: - Popup Dismissal Auto-Hide

    @MainActor
    func testPopupDismissWatchHandlesPanelToPopupToOutsideFlow() {
        // 1. Panel → child popup: cursor is inside the attached popup (so isCursorInPanelOrPeek is true),
        //    but outside the main panel frame while the popup is open — keep watching.
        XCTAssertEqual(
            SidePanelController.evaluatePopupDismissWatch(
                isShown: true,
                isCursorInMainPanelFrame: false,
                hasActivePopupOrMenu: true,
                isCursorInPanelOrPeek: true,
                isCursorInOtherStandardWindow: false,
            ),
            .keepWatching,
        )

        // 2. Popup → outside both while popup is still open — keep watching.
        XCTAssertEqual(
            SidePanelController.evaluatePopupDismissWatch(
                isShown: true,
                isCursorInMainPanelFrame: false,
                hasActivePopupOrMenu: true,
                isCursorInPanelOrPeek: false,
                isCursorInOtherStandardWindow: false,
            ),
            .keepWatching,
        )

        // 3. Popup self-dismisses while cursor stays outside both — trigger auto-hide.
        XCTAssertEqual(
            SidePanelController.evaluatePopupDismissWatch(
                isShown: true,
                isCursorInMainPanelFrame: false,
                hasActivePopupOrMenu: false,
                isCursorInPanelOrPeek: false,
                isCursorInOtherStandardWindow: false,
            ),
            .triggerAutoHide,
        )

        // 4. Cursor returns to the main panel frame while popup is open — cancel watch.
        XCTAssertEqual(
            SidePanelController.evaluatePopupDismissWatch(
                isShown: true,
                isCursorInMainPanelFrame: true,
                hasActivePopupOrMenu: true,
                isCursorInPanelOrPeek: true,
                isCursorInOtherStandardWindow: false,
            ),
            .cancelWatch,
        )

        // 5. Popup dismisses while cursor is over Settings (standard window) — cancel watch.
        XCTAssertEqual(
            SidePanelController.evaluatePopupDismissWatch(
                isShown: true,
                isCursorInMainPanelFrame: false,
                hasActivePopupOrMenu: false,
                isCursorInPanelOrPeek: false,
                isCursorInOtherStandardWindow: true,
            ),
            .cancelWatch,
        )
    }
}
