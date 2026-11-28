import XCTest
@testable import LensCore

/// Fails until a translator has filled in every catalogue text in all five languages. Excluded from the
/// engineering runs with `swift test --skip LocalizationCompletenessTests`.
final class LocalizationCompletenessTests: XCTestCase {
    func testEveryTextHasAllFiveLanguages() {
        let text = LensEngine.shared.catalog.file.text
        for language in LensLanguage.allCases {
            let missing = text.filter { ($0.value[language.rawValue] ?? "").isEmpty }.map(\.key).sorted()
            XCTAssertTrue(missing.isEmpty, "\(missing.count) of \(text.count) texts lack \(language.rawValue), first: \(missing.prefix(5).joined(separator: ", "))")
        }
    }
}
