import CoreGraphics
import Foundation
import XCTest
@testable import EdgeMark

final class SelectionBubbleTests: XCTestCase {
    // MARK: - Helpers

    private func range(of substring: String, in text: String) -> NSRange {
        let nsText = text as NSString
        let result = nsText.range(of: substring)
        XCTAssertNotEqual(result.location, NSNotFound, "Could not find '\(substring)' in '\(text)'")
        return result
    }

    // MARK: - Block Context Detection

    func testBlockContextDetectsHeadingsAndBlockquotes() {
        let markdown = "# One\n## Two\n### Three\n#### Four\nPlain\n> Quote 1\n> Quote 2"

        XCTAssertEqual(SelectionBubbleLayout.blockContext(in: markdown, selection: range(of: "One", in: markdown)).headingLevel, 1)
        XCTAssertEqual(SelectionBubbleLayout.blockContext(in: markdown, selection: range(of: "Two", in: markdown)).headingLevel, 2)
        XCTAssertEqual(SelectionBubbleLayout.blockContext(in: markdown, selection: range(of: "Three", in: markdown)).headingLevel, 3)
        XCTAssertEqual(SelectionBubbleLayout.blockContext(in: markdown, selection: range(of: "Four", in: markdown)).headingLevel, 0)
        XCTAssertEqual(SelectionBubbleLayout.blockContext(in: markdown, selection: range(of: "Plain", in: markdown)).headingLevel, 0)

        let quoteCtx = SelectionBubbleLayout.blockContext(in: markdown, selection: range(of: "Quote 1\n> Quote 2", in: markdown))
        XCTAssertTrue(quoteCtx.isBlockquote)
        XCTAssertEqual(quoteCtx.headingLevel, 0)
    }

    func testBlockContextHandlesChainedFormattingPartialSelectionAndUnicode() {
        let text = "## 🚀 你好 **EdgeMark** 测试\r\nPlain line"
        let partialRange = range(of: "EdgeMark", in: text)
        let ctx = SelectionBubbleLayout.blockContext(in: text, selection: partialRange)
        XCTAssertEqual(ctx.headingLevel, 2)
        XCTAssertFalse(ctx.isBlockquote)

        let emojiRange = range(of: "🚀 你好", in: text)
        let emojiCtx = SelectionBubbleLayout.blockContext(in: text, selection: emojiRange)
        XCTAssertEqual(emojiCtx.headingLevel, 2)

        let trailingNewline = "> quoted line\nPlain line"
        let quotedCtx = SelectionBubbleLayout.blockContext(in: trailingNewline, selection: NSRange(location: 0, length: 14))
        XCTAssertTrue(quotedCtx.isBlockquote)
    }

    func testBlockContextHandlesUnderscoreIdentifiersAndInvalidRanges() {
        let codeIdentifier = "check order_item_id value"
        let idCtx = SelectionBubbleLayout.blockContext(in: codeIdentifier, selection: range(of: "item", in: codeIdentifier))
        XCTAssertEqual(idCtx.headingLevel, 0)
        XCTAssertFalse(idCtx.isBlockquote)

        XCTAssertEqual(SelectionBubbleLayout.blockContext(in: "# Title", selection: NSRange(location: 2, length: 0)).headingLevel, 0)
        XCTAssertEqual(SelectionBubbleLayout.blockContext(in: "# Title", selection: NSRange(location: 0, length: 99)).headingLevel, 0)
        XCTAssertEqual(SelectionBubbleLayout.blockContext(in: "# Title", selection: NSRange(location: NSNotFound, length: 2)).headingLevel, 0)
    }

    // MARK: - Positioning & Tooltip Clamping

    func testBubbleAnchorPointPrefersAboveAndFlipsBelowVisibleTop() {
        let bubbleSize = CGSize(width: 384, height: 36)
        let windowSize = CGSize(width: 520, height: 600)
        let visibleBounds = CGRect(x: 12, y: 64, width: 496, height: 524)

        let above = SelectionBubbleLayout.bubbleAnchorPoint(
            selectionRect: CGRect(x: 220, y: 220, width: 80, height: 20),
            fallbackBelowRect: CGRect(x: 220, y: 220, width: 80, height: 20),
            windowSize: windowSize,
            visibleBounds: visibleBounds,
            bubbleSize: bubbleSize,
        )
        XCTAssertNotNil(above)
        XCTAssertEqual(above?.x ?? 0, 260, accuracy: 0.5)
        XCTAssertEqual(above?.y ?? 0, 220 - 8 - 18, accuracy: 0.5)

        let flipped = SelectionBubbleLayout.bubbleAnchorPoint(
            selectionRect: CGRect(x: 220, y: 74, width: 80, height: 20),
            fallbackBelowRect: CGRect(x: 220, y: 74, width: 80, height: 20),
            windowSize: windowSize,
            visibleBounds: visibleBounds,
            bubbleSize: bubbleSize,
        )
        XCTAssertNotNil(flipped)
        XCTAssertEqual(flipped?.y ?? 0, 94 + 8 + 18, accuracy: 0.5)
    }

    func testBubbleAnchorPointAllowsColumnModeOverflowWithinWindowEdges() {
        let bubbleSize = CGSize(width: 384, height: 36)
        let windowSize = CGSize(width: 640, height: 600)
        let editorBounds = CGRect(x: 260, y: 64, width: 368, height: 524)

        let leftOverflow = SelectionBubbleLayout.bubbleAnchorPoint(
            selectionRect: CGRect(x: 270, y: 240, width: 40, height: 20),
            fallbackBelowRect: CGRect(x: 270, y: 240, width: 40, height: 20),
            windowSize: windowSize,
            visibleBounds: editorBounds,
            bubbleSize: bubbleSize,
        )
        XCTAssertNotNil(leftOverflow)
        XCTAssertEqual(leftOverflow?.x ?? 0, 290, accuracy: 0.5)

        let rightClamped = SelectionBubbleLayout.bubbleAnchorPoint(
            selectionRect: CGRect(x: 590, y: 240, width: 30, height: 20),
            fallbackBelowRect: CGRect(x: 590, y: 240, width: 30, height: 20),
            windowSize: windowSize,
            visibleBounds: editorBounds,
            bubbleSize: bubbleSize,
        )
        XCTAssertNotNil(rightClamped)
        XCTAssertEqual(rightClamped?.x ?? 0, 640 - 192 - 8, accuracy: 0.5)

        let narrow400 = SelectionBubbleLayout.bubbleAnchorPoint(
            selectionRect: CGRect(x: 30, y: 240, width: 40, height: 20),
            fallbackBelowRect: CGRect(x: 30, y: 240, width: 40, height: 20),
            windowSize: CGSize(width: 400, height: 500),
            visibleBounds: CGRect(x: 12, y: 64, width: 376, height: 424),
            bubbleSize: bubbleSize,
        )
        XCTAssertNotNil(narrow400)
        XCTAssertEqual(narrow400?.x ?? 0, 200, accuracy: 0.5)
    }

    func testClampedTooltipXStaysWithinBarBounds() {
        XCTAssertEqual(SelectionBubbleLayout.clampedTooltipX(targetX: 190, tooltipWidth: 80, barWidth: 384), 190, accuracy: 0.5)
        XCTAssertEqual(SelectionBubbleLayout.clampedTooltipX(targetX: 18, tooltipWidth: 80, barWidth: 384), 40, accuracy: 0.5)
        XCTAssertEqual(SelectionBubbleLayout.clampedTooltipX(targetX: 368, tooltipWidth: 120, barWidth: 384), 324, accuracy: 0.5)
        XCTAssertEqual(SelectionBubbleLayout.clampedTooltipX(targetX: 50, tooltipWidth: 420, barWidth: 384), 192, accuracy: 0.5)
    }

    // MARK: - Tracker Lifecycle & Engine Bus State

    @MainActor
    func testTrackerReappearsOnScrollBackAndReusesCachedFormattingState() {
        let tracker = SelectionBubbleTracker()
        let owner = UUID()
        tracker.start(ownerID: owner, textViewProvider: { nil }, onAction: { _ in })
        defer { tracker.stop(ownerID: owner) }

        let windowSize = CGSize(width: 520, height: 600)
        let visibleBounds = CGRect(x: 12, y: 64, width: 496, height: 524)
        var blockComputeCount = 0

        // Simulate engine state arriving for a chained H2 + Bold selection.
        tracker.applyEngineSelectionState(isBold: true, isItalic: false, isHighlight: false)
        tracker.updateWithGeometry(
            selectionRect: CGRect(x: 200, y: 200, width: 80, height: 20),
            fallbackBelowRect: CGRect(x: 200, y: 200, width: 80, height: 20),
            windowSize: windowSize,
            visibleBounds: visibleBounds,
            recomputeFormatting: true,
        ) {
            blockComputeCount += 1
            return (headingLevel: 2, isBlockquote: false)
        }
        XCTAssertTrue(tracker.state.isVisible)
        XCTAssertEqual(tracker.state.formatting.headingLevel, 2)
        XCTAssertTrue(tracker.state.formatting.isBold)
        XCTAssertEqual(blockComputeCount, 1)

        // Scroll selection above visible bounds — hides temporarily.
        tracker.updateWithGeometry(
            selectionRect: CGRect(x: 200, y: 10, width: 80, height: 20),
            fallbackBelowRect: CGRect(x: 200, y: 10, width: 80, height: 20),
            windowSize: windowSize,
            visibleBounds: visibleBounds,
            recomputeFormatting: false,
        ) {
            blockComputeCount += 1
            return (headingLevel: 0, isBlockquote: false)
        }
        XCTAssertFalse(tracker.state.isVisible)
        XCTAssertEqual(blockComputeCount, 1)

        // Scroll back into view — reappears and reuses cached heading + bold state.
        tracker.updateWithGeometry(
            selectionRect: CGRect(x: 200, y: 260, width: 80, height: 20),
            fallbackBelowRect: CGRect(x: 200, y: 260, width: 80, height: 20),
            windowSize: windowSize,
            visibleBounds: visibleBounds,
            recomputeFormatting: false,
        ) {
            blockComputeCount += 1
            return (headingLevel: 0, isBlockquote: false)
        }
        XCTAssertTrue(tracker.state.isVisible)
        XCTAssertEqual(tracker.state.formatting.headingLevel, 2)
        XCTAssertTrue(tracker.state.formatting.isBold)
        XCTAssertEqual(blockComputeCount, 1)
    }

    @MainActor
    func testTrackerEscapeDismissalAndOwnerIsolation() {
        let tracker = SelectionBubbleTracker()
        let noteA = UUID()
        let noteB = UUID()

        tracker.start(ownerID: noteA, textViewProvider: { nil }, onAction: { _ in })
        tracker.updateWithGeometry(
            selectionRect: CGRect(x: 200, y: 200, width: 80, height: 20),
            fallbackBelowRect: CGRect(x: 200, y: 200, width: 80, height: 20),
            windowSize: CGSize(width: 520, height: 600),
            visibleBounds: CGRect(x: 12, y: 64, width: 496, height: 524),
            recomputeFormatting: true,
        ) {
            (headingLevel: 1, isBlockquote: false)
        }
        XCTAssertTrue(tracker.state.isVisible)
        XCTAssertTrue(tracker.dismissForEscape())
        XCTAssertFalse(tracker.state.isVisible)
        XCTAssertFalse(tracker.dismissForEscape())

        // Switching to noteB must ignore stale teardown from noteA.
        tracker.start(ownerID: noteB, textViewProvider: { nil }, onAction: { _ in })
        XCTAssertTrue(tracker.isOwner(noteB))
        tracker.stop(ownerID: noteA)
        XCTAssertTrue(tracker.isOwner(noteB))
        tracker.stop(ownerID: noteB)
        XCTAssertFalse(tracker.isOwner(noteB))
    }

    @MainActor
    func testTrackerRecoversAfterOffscreenZeroRectAndKeepsCachedFormatting() {
        let tracker = SelectionBubbleTracker()
        let owner = UUID()
        tracker.start(ownerID: owner, textViewProvider: { nil }, onAction: { _ in })
        defer { tracker.stop(ownerID: owner) }

        let windowSize = CGSize(width: 520, height: 600)
        let visibleBounds = CGRect(x: 12, y: 64, width: 496, height: 524)
        var blockComputeCount = 0

        tracker.applyEngineSelectionState(isBold: true)
        tracker.updateWithGeometry(
            selectionRect: CGRect(x: 200, y: 220, width: 80, height: 20),
            fallbackBelowRect: CGRect(x: 200, y: 220, width: 80, height: 20),
            windowSize: windowSize,
            visibleBounds: visibleBounds,
            recomputeFormatting: true,
        ) {
            blockComputeCount += 1
            return (headingLevel: 2, isBlockquote: false)
        }
        XCTAssertTrue(tracker.state.isVisible)

        // Simulate TextKit 2 returning .zero while the selection fragment is off-screen.
        tracker.markHiddenByViewport()
        XCTAssertFalse(tracker.state.isVisible)

        // When scrolled back into view, formatting state is reused and toolbar reappears.
        tracker.updateWithGeometry(
            selectionRect: CGRect(x: 200, y: 240, width: 80, height: 20),
            fallbackBelowRect: CGRect(x: 200, y: 240, width: 80, height: 20),
            windowSize: windowSize,
            visibleBounds: visibleBounds,
            recomputeFormatting: false,
        ) {
            blockComputeCount += 1
            return (headingLevel: 0, isBlockquote: false)
        }
        XCTAssertTrue(tracker.state.isVisible)
        XCTAssertEqual(tracker.state.formatting.headingLevel, 2)
        XCTAssertTrue(tracker.state.formatting.isBold)
        XCTAssertEqual(blockComputeCount, 1)
    }

    @MainActor
    func testContainsAppKitWindowPointMatchesBubbleFrameWithInset() {
        let tracker = SelectionBubbleTracker()
        let owner = UUID()
        tracker.start(ownerID: owner, textViewProvider: { nil }, onAction: { _ in })
        defer { tracker.stop(ownerID: owner) }

        let windowSize = CGSize(width: 520, height: 600)
        tracker.updateWindowSize(windowSize)
        tracker.updateWithGeometry(
            selectionRect: CGRect(x: 220, y: 220, width: 80, height: 20),
            fallbackBelowRect: CGRect(x: 220, y: 220, width: 80, height: 20),
            windowSize: windowSize,
            visibleBounds: CGRect(x: 12, y: 64, width: 496, height: 524),
            recomputeFormatting: true,
        ) {
            (headingLevel: 0, isBlockquote: false)
        }
        XCTAssertTrue(tracker.state.isVisible)

        // Convert SwiftUI anchor back to AppKit bottom-left coordinates.
        let appKitCenter = CGPoint(x: tracker.state.anchorPoint.x, y: windowSize.height - tracker.state.anchorPoint.y)
        XCTAssertTrue(tracker.containsAppKitWindowPoint(appKitCenter))
        XCTAssertFalse(tracker.containsAppKitWindowPoint(CGPoint(x: appKitCenter.x, y: appKitCenter.y - 80)))

        tracker.hide()
        XCTAssertFalse(tracker.containsAppKitWindowPoint(appKitCenter))
    }

    @MainActor
    func testNoteStoreSlashCommandDismisserRespectsOwnerIsolation() {
        let store = NoteStore()
        let noteA = UUID()
        let noteB = UUID()
        var dismissed: [String] = []

        store.registerSlashCommandDismisser(ownerID: noteA) {
            dismissed.append("A")
            return true
        }
        store.registerSlashCommandDismisser(ownerID: noteB) {
            dismissed.append("B")
            return true
        }

        // Unregistering stale noteA must not drop noteB's dismisser.
        store.unregisterSlashCommandDismisser(ownerID: noteA)
        XCTAssertTrue(store.dismissEditorSlashCommand())
        XCTAssertEqual(dismissed, ["B"])

        store.unregisterSlashCommandDismisser(ownerID: noteB)
        XCTAssertFalse(store.dismissEditorSlashCommand())
    }

    @MainActor
    func testSlashCommandHandlerEmitsActiveChangeCallbackOnDismiss() {
        let handler = SlashCommandHandler()
        var events: [Bool] = []
        handler.onActiveChange = { events.append($0) }
        handler.dismiss()
        XCTAssertTrue(events.isEmpty)
    }
}
