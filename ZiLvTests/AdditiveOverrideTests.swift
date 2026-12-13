import XCTest
@testable import ZiLv

/// 人工核实的地区状态覆盖生成数据；用户可见说明里不出现标准编号
final class AdditiveOverrideTests: XCTestCase {
    func testAzodicarbonamideBannedInChina() throws {
        let r = try XCTUnwrap(AdditiveDatabase.shared.records.first { $0.en?.lowercased() == "azodicarbonamide" })
        XCTAssertEqual(r.status(.china), .banned)
        XCTAssertTrue(r.regionalNote(.china).note.contains("不许可"))
    }

    func testRegionalNotesHaveNoStandardNumbers() {
        for code in ["211", "202", "951", "927a", "171", "129"] {
            guard let r = AdditiveDatabase.shared.record(code: code) else { continue }
            for s in [HealthStandard.china, .fda, .eu] {
                let n = r.regionalNote(s).note
                XCTAssertFalse(n.contains("GB "), n)
                XCTAssertFalse(n.contains("CFR"), n)
            }
        }
    }
}
