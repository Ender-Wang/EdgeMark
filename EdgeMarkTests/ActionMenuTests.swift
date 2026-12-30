import XCTest
@testable import EdgeMark

@MainActor
final class ActionMenuTests: XCTestCase {
    func testClickKeepsHoverMenuOpenUntilNextClick() {
        let menus = ActionMenuState()
        let id = UUID()
        menus.hover(id, inside: true, enabled: true)
        menus.finishDelay(for: id, from: .waitingToOpen)
        XCTAssertTrue(menus.phase(for: id).isPresented)

        menus.click(id)
        menus.hover(id, inside: false, enabled: true)
        XCTAssertEqual(menus.phase(for: id), .clicked)
        menus.click(id)
        XCTAssertEqual(menus.phase(for: id), .closed)
    }

    func testClickOnlyIgnoresHoverAndCancelsPendingReveal() {
        let menus = ActionMenuState()
        let id = UUID()
        menus.hover(id, inside: true, enabled: true)
        menus.hover(id, inside: false, enabled: false)
        menus.finishDelay(for: id, from: .waitingToOpen)
        menus.hover(id, inside: true, enabled: false)
        XCTAssertEqual(menus.phase(for: id), .closed)

        menus.click(id)
        menus.hover(id, inside: false, enabled: false)
        XCTAssertEqual(menus.phase(for: id), .clicked)
        XCTAssertTrue(menus.dismiss())
        XCTAssertFalse(menus.dismiss())
    }

    func testCrossingIntoPopoverCancelsHoverDismissal() {
        let menus = ActionMenuState()
        let id = UUID()
        menus.hover(id, inside: true, enabled: true)
        menus.finishDelay(for: id, from: .waitingToOpen)
        menus.hover(id, inside: false, enabled: true)
        XCTAssertTrue(menus.phase(for: id).isPresented)
        menus.hover(id, inside: true, enabled: true)
        menus.finishDelay(for: id, from: .waitingToClose)
        XCTAssertEqual(menus.phase(for: id), .hovered)

        menus.hover(id, inside: false, enabled: true)
        menus.finishDelay(for: id, from: .waitingToClose)
        XCTAssertEqual(menus.phase(for: id), .closed)
    }

    func testDelayedEventsCannotReplaceAClickedMenu() {
        let menus = ActionMenuState()
        let sort = UUID()
        let settings = UUID()
        menus.hover(sort, inside: true, enabled: true)
        menus.click(sort)
        menus.finishDelay(for: sort, from: .waitingToOpen)
        XCTAssertEqual(menus.phase(for: sort), .clicked)

        menus.click(settings)
        menus.dismiss(sort)
        menus.hover(sort, inside: true, enabled: true)
        XCTAssertEqual(menus.phase(for: sort), .closed)
        XCTAssertEqual(menus.phase(for: settings), .clicked)
    }

    func testPanelHideCancelsPendingReveal() {
        let menus = ActionMenuState()
        let id = UUID()
        menus.hover(id, inside: true, enabled: true)
        XCTAssertFalse(menus.dismiss())
        menus.finishDelay(for: id, from: .waitingToOpen)
        XCTAssertEqual(menus.phase(for: id), .closed)
    }
}
