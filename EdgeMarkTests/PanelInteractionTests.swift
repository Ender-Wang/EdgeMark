import AppKit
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
}
