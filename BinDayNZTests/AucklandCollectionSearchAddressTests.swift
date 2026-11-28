import XCTest
@testable import BinDayNZ

final class AucklandCollectionSearchAddressTests: XCTestCase {
    func testKeepsStreetAndSuburb() {
        XCTAssertEqual(AucklandCollectionSearchAddress.text(for: "14 Valley Road, Mount Eden, Auckland 1024"),
                       "14 Valley Road, Mount Eden")
    }

    func testKeepsStreetWithoutASuburb() {
        XCTAssertEqual(AucklandCollectionSearchAddress.text(for: "14 Valley Road, Auckland 1024"), "14 Valley Road")
        XCTAssertEqual(AucklandCollectionSearchAddress.text(for: "14 Valley Road"), "14 Valley Road")
    }

    func testDropsTheTrailingCountry() {
        XCTAssertEqual(AucklandCollectionSearchAddress.text(for: "14 Valley Road, Mount Eden, Auckland 1024, New Zealand"),
                       "14 Valley Road, Mount Eden")
        XCTAssertEqual(AucklandCollectionSearchAddress.text(for: "14 Valley Road, Mount Eden New Zealand"),
                       "14 Valley Road, Mount Eden")
    }

    func testKeepsSuburbWhenPostcodeIsInTheSamePart() {
        XCTAssertEqual(AucklandCollectionSearchAddress.text(for: "14 Valley Road, Mount Eden 1024"),
                       "14 Valley Road, Mount Eden")
    }

    func testEmptyAddressStaysEmpty() {
        XCTAssertEqual(AucklandCollectionSearchAddress.text(for: nil), "")
        XCTAssertEqual(AucklandCollectionSearchAddress.text(for: ""), "")
        XCTAssertEqual(AucklandCollectionSearchAddress.text(for: "  \n "), "")
    }
}
