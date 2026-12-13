import XCTest
@testable import ZiLv

/// 分析时显示全部标准：开关、三行摘要（主标准在前并标「主」）、每个标准的结论挑选、微量营养素三列参考值、每日目标不受影响
final class AllStandardsDisplayTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let name = "allstd-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    // MARK: 开关

    func testToggleDefaultsOnAndOrder() {
        let d = defaults()
        XCTAssertTrue(AnalysisDisplay.showAll(in: d), "默认打开")
        AnalysisDisplay.setShowAll(false, in: d)
        XCTAssertFalse(AnalysisDisplay.showAll(in: d))
        for p in HealthStandard.allCases {
            let all = AnalysisDisplay.standards(primary: p, showAll: true)
            XCTAssertEqual(all.first, p, "主标准排第一")
            XCTAssertEqual(Set(all), Set(HealthStandard.allCases))
            XCTAssertEqual(all.count, 3)
            XCTAssertEqual(AnalysisDisplay.standards(primary: p, showAll: false), [p])
        }
        XCTAssertEqual(AnalysisDisplay.standards(primary: .fda, showAll: true), [.fda, .china, .eu], "其余按固定顺序")
    }

    // MARK: 视图模型

    func testModelRowsOnOff() {
        let edit = ProductHealthDemo.edit
        for p in HealthStandard.allCases {
            let on = edit.healthModel(primary: p, showAll: true)
            XCTAssertEqual(on.reports.map(\.standard), AnalysisDisplay.standards(primary: p, showAll: true))
            XCTAssertEqual(on.rows.count, 3)
            XCTAssertEqual(on.rows.first?.standard, p)
            XCTAssertEqual(on.rows.filter(\.isPrimary).map(\.standard), [p], "只有主标准标「主」")
            XCTAssertEqual(on.primaryReport.standard, p)
            for row in on.rows {
                XCTAssertFalse(row.findings.isEmpty, "\(p) \(row.standard)")
                XCTAssertLessThanOrEqual(row.findings.count, StandardSummary.maxFindings)
                XCTAssertEqual(row.grade, on.report(row.standard)?.grade)
            }
            let off = edit.healthModel(primary: p, showAll: false)
            XCTAssertTrue(off.rows.isEmpty, "关闭时没有摘要")
            XCTAssertEqual(off.reports.map(\.standard), [p], "关闭时只算主标准")
            XCTAssertFalse(off.isEmpty)
        }
        // 主标准的完整报告和单独分析一致
        let m = edit.healthModel(primary: .eu, showAll: true)
        XCTAssertEqual(m.primaryReport.reasons.map(\.id), edit.healthReport(standard: .eu).reasons.map(\.id))
    }

    // MARK: 每个标准的结论

    func testFindingsPerStandard() {
        let m = ProductHealthDemo.edit.healthModel(primary: .china, showAll: true)
        let china = StandardSummary.findings(m.report(.china)!)
        XCTAssertEqual(china.first, "高脂、高饱和脂肪、高糖", "\(china)")
        let eu = StandardSummary.findings(m.report(.eu)!)
        XCTAssertTrue(eu.first?.hasPrefix("营养评分 ") ?? false, "\(eu)")
        XCTAssertTrue(eu.contains("脂肪、饱和脂肪、糖红灯"), "\(eu)")
        // FDA：每份 30 g 没有偏高项 → 补上占比最高的“中”
        let fdaDemo = StandardSummary.findings(m.report(.fda)!)
        XCTAssertEqual(fdaDemo.first, "饱和脂肪 15% DV（中）", "\(fdaDemo)")
        XCTAssertGreaterThanOrEqual(fdaDemo.count, 2)
        // FDA：每份 %DV
        let n = HealthNutrition(fat: 30, saturatedFat: 2, sugar: 1, sodiumMg: 50, kcal: 400, protein: 5, serving: 100)
        let fda = StandardSummary.findings(ProductHealth.analyze(ingredients: nil, nutrition: n, standard: .fda))
        XCTAssertEqual(fda.first, "脂肪 38% DV（高）", "\(fda)")
        // 没有偏高项：给出声称或“低…”
        let lean = HealthNutrition(fat: 0.3, saturatedFat: 0.05, sugar: 0.2, sodiumMg: 3, kcal: 30, protein: 1)
        let cn = StandardSummary.findings(ProductHealth.analyze(ingredients: nil, nutrition: lean, standard: .china))
        XCTAssertTrue(cn.contains("无脂") && cn.contains("无糖"), "\(cn)")
        XCTAssertLessThanOrEqual(cn.count, 4)
        XCTAssertFalse(cn.contains { $0.contains("高") })
        // 声称解析
        XCTAssertEqual(StandardSummary.claimList("符合欧盟“低糖、低钠”条件"), ["低糖", "低钠"])
        XCTAssertNil(StandardSummary.claimList("低脂肪"))
    }

    /// 添加剂的地区差异：同一个配料在不同标准下的结论不同
    func testRegionalAdditiveFinding() {
        let text = "配料：小麦粉、白砂糖、二氧化钛"
        let m = ProductHealth.model(ingredients: text, nutrition: nil, primary: .china, showAll: true)
        let eu = StandardSummary.findings(m.report(.eu)!)
        let fda = StandardSummary.findings(m.report(.fda)!)
        XCTAssertNotEqual(eu, fda, "欧盟禁用二氧化钛，美国许可")
    }

    // MARK: 缓存

    func testCacheReusesReports() {
        ProductHealthCache.shared.removeAll()
        let edit = ProductHealthDemo.edit
        _ = edit.healthModel(primary: .china, showAll: true)
        let misses = ProductHealthCache.shared.misses
        XCTAssertEqual(misses, 3)
        for _ in 0..<20 { _ = edit.healthModel(primary: .eu, showAll: true) }
        XCTAssertEqual(ProductHealthCache.shared.misses, misses, "同一输入不再重算")
        XCTAssertGreaterThanOrEqual(ProductHealthCache.shared.hits, 60)
        var other = edit; other.sugar = 3
        _ = other.healthModel(primary: .eu, showAll: false)
        XCTAssertEqual(ProductHealthCache.shared.misses, misses + 1, "输入变了重新算")
        // 速度：三种标准 × 200 次（缓存命中）
        let t0 = Date()
        for _ in 0..<200 { _ = edit.healthModel(primary: .china, showAll: true) }
        XCTAssertLessThan(Date().timeIntervalSince(t0), 1.0)
    }

    // MARK: 微量营养素三列

    func testMicroReferenceThreeColumns() {
        let all = MicroReferenceTable.targets(sex: .male, age: 30, kcal: 2000)
        XCTAssertEqual(Set(all.keys), Set(HealthStandard.allCases))
        let row = MicroReferenceTable.row(.calcium, intake: 500, all: all, primary: .fda)
        XCTAssertEqual(row.columns.map(\.standard), [.china, .fda, .eu], "固定顺序：中国 / 美国 / 欧盟")
        XCTAssertEqual(row.columns.filter(\.isPrimary).map(\.standard), [.fda])
        XCTAssertEqual(row.columns.map(\.value), [800, 1000, 950])
        XCTAssertEqual(row.columns.map(\.upper), [2000, 2500, 2500])
        XCTAssertEqual(row.ratio ?? 0, 0.5, accuracy: 1e-9, "占比只按主标准")
        XCTAssertFalse(row.overUL)
        // 超过主标准的 UL（中国碘 UL 600，美国 1100）
        let iodine = MicroReferenceTable.row(.iodine, intake: 800, all: all, primary: .china)
        XCTAssertTrue(iodine.overUL)
        XCTAssertFalse(MicroReferenceTable.row(.iodine, intake: 800, all: all, primary: .fda).overUL)
        // 欧盟没有铬的参考值
        let cr = MicroReferenceTable.row(.chromium, intake: 20, all: all, primary: .eu)
        XCTAssertNil(cr.columns[2].value)
        XCTAssertNil(cr.ratio)
        XCTAssertNotNil(cr.columns[0].value)
        // 没有摄入数据
        XCTAssertNil(MicroReferenceTable.row(.zinc, intake: nil, all: all, primary: .china).ratio)
    }

    // MARK: 每日目标只按主标准

    func testDailyTargetsIgnoreToggle() {
        let d = UserDefaults.standard
        let oldStd = d.string(forKey: HealthStandard.storageKey)
        let oldShow = d.object(forKey: AnalysisDisplay.showAllKey)
        defer {
            if let oldStd { d.set(oldStd, forKey: HealthStandard.storageKey) } else { d.removeObject(forKey: HealthStandard.storageKey) }
            if let oldShow { d.set(oldShow, forKey: AnalysisDisplay.showAllKey) } else { d.removeObject(forKey: AnalysisDisplay.showAllKey) }
        }
        for s in HealthStandard.allCases {
            HealthStandard.set(s)
            AnalysisDisplay.setShowAll(true)
            let on = MicroReference.targets(sex: .female, age: 40, kcal: 1800)
            let curOn = HealthStandard.current
            AnalysisDisplay.setShowAll(false)
            let off = MicroReference.targets(sex: .female, age: 40, kcal: 1800)
            XCTAssertEqual(curOn, s)
            XCTAssertEqual(HealthStandard.current, s)
            XCTAssertEqual(on.mapValues(\.value), off.mapValues(\.value))
            XCTAssertEqual(on.mapValues(\.value), MicroReference.targets(sex: .female, age: 40, kcal: 1800, standard: s).mapValues(\.value))
        }
    }

    /// 卡片上不再有改全局设置的标准选择器
    func testNoPerCardStandardPicker() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        for f in ["ZiLv/Views/Diet/ProductHealthViews.swift", "ZiLv/Views/Diet/LabelScanViews.swift"] {
            let text = try String(contentsOf: root.appendingPathComponent(f), encoding: .utf8)
            XCTAssertFalse(text.contains("Picker(\"营养标准\""), f)
            XCTAssertFalse(text.contains("\"health.standard\"") || text.contains("\"label.standard\""), f)
        }
    }
}
