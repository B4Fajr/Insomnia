import AppKit
import XCTest
@testable import Insomnia

final class StatusItemEventTests: XCTestCase {
    @MainActor
    func testHostingViewLeavesTheEntireStatusButtonToAppKit() {
        let harness = Harness()
        defer { harness.home.destroy() }
        let root = StatusRootView(model: MenuBarModel(), manager: harness.makeManager(), onWidthChange: { _ in })
        let host = StatusHostingView(rootView: root)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        XCTAssertGreaterThan(host.frame.width, StatusQuickAction.targetWidth)
        for x in [CGFloat(10), host.frame.midX, host.frame.maxX - 10] {
            XCTAssertNil(host.hitTest(NSPoint(x: x, y: host.frame.midY)))
        }
    }

    func testTheOneHourButtonIsPresentWithAndWithoutASession() {
        XCTAssertEqual(StatusQuickAction.at(x: 42, width: 58, sessionActive: false), .addHour)
        XCTAssertEqual(StatusQuickAction.at(x: 63, width: 100, sessionActive: true), .addHour)
        XCTAssertEqual(StatusQuickAction.at(x: 85, width: 100, sessionActive: true), .holdToEnd)
        XCTAssertEqual(StatusQuickAction.at(x: 28, width: 100, sessionActive: true), .editor)
    }

    func testTheEndRingReachesFullOnlyAfterAHold() {
        XCTAssertEqual(StatusQuickAction.progress(elapsed: 0), 0)
        XCTAssertEqual(StatusQuickAction.progress(elapsed: StatusQuickAction.holdDuration / 2), 0.5)
        XCTAssertEqual(StatusQuickAction.progress(elapsed: StatusQuickAction.holdDuration), 1)
        XCTAssertEqual(StatusQuickAction.progress(elapsed: StatusQuickAction.holdDuration + 1), 1)
    }

    func testDurationEntryAcceptsMinutesAndMultipleUnits() {
        let cap: TimeInterval = 30 * 86400
        XCTAssertEqual(TimerDurationEntry.duration(text: "35", defaultDuration: nil, maximum: cap), 2100)
        XCTAssertEqual(TimerDurationEntry.duration(text: "1h 30m", defaultDuration: nil, maximum: cap), 5400)
        XCTAssertEqual(TimerDurationEntry.duration(text: " ", defaultDuration: 240, maximum: cap), 240)
        XCTAssertNil(TimerDurationEntry.duration(text: "", defaultDuration: nil, maximum: cap))
        XCTAssertNil(TimerDurationEntry.duration(text: "0", defaultDuration: 240, maximum: cap))
        XCTAssertNil(TimerDurationEntry.duration(text: "31d", defaultDuration: 240, maximum: cap))
        let duration: TimeInterval = 86400 + 3600 + 900
        XCTAssertEqual(TimerDurationEntry.duration(
            text: TimerDurationEntry.label(duration), defaultDuration: nil, maximum: cap
        ), duration)
    }

    @MainActor
    func testANativeSetControlCommitsTheSpecifiedDuration() {
        let controller = TimerDurationViewController()
        var sent: TimeInterval?
        controller.onSet = { sent = $0 }
        controller.prepare(text: "35m", defaultDuration: nil, maximum: 7200, error: nil)
        let layout = controller.view as? NSStackView
        let row = layout?.arrangedSubviews.first as? NSStackView
        let buttons = row?.arrangedSubviews.compactMap { $0 as? NSButton }
        XCTAssertEqual(buttons?.map(\.title), ["−", "+", "Set"])
        buttons?.first { $0.title == "+" }?.performClick(nil)
        buttons?.first { $0.title == "Set" }?.performClick(nil)
        XCTAssertEqual(sent, 2400)
    }
}
