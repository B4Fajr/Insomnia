import XCTest
@testable import Insomnia

final class DurationParserTests: XCTestCase {
    func testChargingDurationInputUsesHours() {
        let locale = Locale(identifier: "en_CA")
        XCTAssertEqual(DurationParser.seconds(fromHours: "18", locale: locale), 64_800)
        XCTAssertEqual(DurationParser.seconds(fromHours: "1.5", locale: locale), 5_400)
        XCTAssertEqual(DurationParser.seconds(fromHours: "8.3333", locale: locale), 30_000)
        XCTAssertEqual(DurationParser.seconds(fromHours: "1,5", locale: Locale(identifier: "fr_CA")), 5_400)
        XCTAssertNil(DurationParser.seconds(fromHours: "30m", locale: locale))
        XCTAssertNil(DurationParser.seconds(fromHours: "inf", locale: locale))
        XCTAssertNil(DurationParser.seconds(fromHours: "0", locale: locale))
    }

    // MARK: DurationParser (settings presets)

    func testParserUnits() {
        XCTAssertEqual(DurationParser.seconds(from: "30m"), 1_800)
        XCTAssertEqual(DurationParser.seconds(from: "2h"), 7_200)
        XCTAssertEqual(DurationParser.seconds(from: "3d"), 3 * 86_400)
        XCTAssertEqual(DurationParser.seconds(from: "1h30m"), 5_400)
        XCTAssertEqual(DurationParser.seconds(from: " 1d 2h 3m "), 86_400 + 7_200 + 180)
        XCTAssertEqual(DurationParser.seconds(from: "45"), 45 * 60, "bare numbers are minutes")
        XCTAssertEqual(DurationParser.seconds(from: "2H"), 7_200)
    }

    func testParserRejectsGarbage() {
        XCTAssertNil(DurationParser.seconds(from: ""))
        XCTAssertNil(DurationParser.seconds(from: "abc"))
        XCTAssertNil(DurationParser.seconds(from: "0m"))
        XCTAssertNil(DurationParser.seconds(from: "0"))
        XCTAssertNil(DurationParser.seconds(from: "2x"))
        XCTAssertNil(DurationParser.seconds(from: "h"))
        XCTAssertNil(DurationParser.seconds(from: "2h5"))
    }

    func testParserRejectsOverflowInsteadOfTrapping() {
        let huge = String(Int.max)
        XCTAssertNil(DurationParser.seconds(from: huge))          // bare minutes × 60
        XCTAssertNil(DurationParser.seconds(from: huge + "d"))    // unit multiply
        XCTAssertNil(DurationParser.seconds(from: "9223372036854775d 1d")) // addition
        XCTAssertNil(DurationParser.seconds(from: "99999999999999999999h")) // Int(...) fails
        XCTAssertEqual(DurationParser.seconds(from: "1d 2h"), 93_600)
    }
}
