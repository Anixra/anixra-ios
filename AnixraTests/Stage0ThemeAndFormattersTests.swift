import XCTest
@testable import Anixra

final class Stage0ThemeAndFormattersTests: XCTestCase {
    func testClockFormatsMinutesAndHours() {
        XCTAssertEqual(AnixraFormatters.clock(0), "0:00")
        XCTAssertEqual(AnixraFormatters.clock(-5), "0:00")
        XCTAssertEqual(AnixraFormatters.clock(.nan), "0:00")
        XCTAssertEqual(AnixraFormatters.clock(65), "1:05")
        XCTAssertEqual(AnixraFormatters.clock(3661), "1:01:01")
    }

    @MainActor
    func testRelativeDateHandlesZeroTimestamp() {
        XCTAssertEqual(AnixraFormatters.relativeDate(unixSeconds: 0), "")
        XCTAssertFalse(AnixraFormatters.relativeDate(unixSeconds: 1_700_000_000).isEmpty)
    }
}
