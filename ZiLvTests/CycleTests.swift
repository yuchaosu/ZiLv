import XCTest
import SwiftUI
import SwiftData
@testable import ZiLv

final class CycleTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func d(_ s: String) -> Date {
        let parts = s.split(separator: "-").map { Int($0)! }
        return cal.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))!
    }

    /// 按给定开始日生成经期，每次 `length` 天中等经量
    private func days(starts: [Date], length: Int = 5) -> [(date: Date, flow: FlowLevel)] {
        starts.flatMap { s in (0..<length).map { (cal.date(byAdding: .day, value: $0, to: s)!, FlowLevel.medium) } }
    }

    private func starts(from first: Date, lengths: [Int]) -> [Date] {
        var result = [first]
        for l in lengths { result.append(cal.date(byAdding: .day, value: l, to: result.last!)!) }
        return result
    }

    private func predictor(_ flow: [(date: Date, flow: FlowLevel)], today: String,
                           defaultCycle: Int = 28, ended: Date? = nil) -> CyclePredictor {
        CyclePredictor(flowDays: flow, today: d(today), defaultCycleLength: defaultCycle,
                       defaultPeriodLength: 5, endedPeriodStart: ended, calendar: cal)
    }

    // MARK: - 固定周期长度

    func testFixedCycleLengthOverridesHistory() {
        // 记录是 32 天周期；固定成 30 天后一直按 30 天预测
        let s = starts(from: d("2025-01-01"), lengths: [32, 32, 32])
        let auto = predictor(days(starts: s), today: "2025-04-10")
        XCTAssertEqual(auto.averageCycleLength, 32)
        let fixed = CyclePredictor(flowDays: days(starts: s), today: d("2025-04-10"), defaultCycleLength: 30,
                                   defaultPeriodLength: 5, fixedCycleLength: 30, calendar: cal)
        XCTAssertEqual(fixed.averageCycleLength, 30)
        XCTAssertEqual(fixed.nextPeriodStart, cal.date(byAdding: .day, value: 30, to: s.last!))
    }

    // MARK: - 规律 28 天

    func testRegular28DayCycles() {
        let s = starts(from: d("2025-01-01"), lengths: [28, 28, 28])   // 1/1, 1/29, 2/26, 3/26
        let p = predictor(days(starts: s), today: "2025-04-02")
        XCTAssertEqual(p.periods.count, 4)
        XCTAssertEqual(p.averageCycleLength, 28)
        XCTAssertEqual(p.averagePeriodLength, 5)
        XCTAssertFalse(p.isIrregular)
        XCTAssertFalse(p.isPeriodOngoing)
        XCTAssertEqual(p.nextPeriodStart, d("2025-04-23"))
        XCTAssertEqual(p.daysUntilNextPeriod, 21)
        XCTAssertEqual(p.predictedStarts(count: 3), [d("2025-04-23"), d("2025-05-21"), d("2025-06-18")])

        let today = p.info(on: d("2025-04-02"))!
        XCTAssertEqual(today.phase, .follicular)
        XCTAssertEqual(today.cycleDay, 8)
        XCTAssertEqual(today.cycleLength, 28)
        XCTAssertEqual(today.ovulationDay, d("2025-04-09"))
        XCTAssertEqual(p.nextOvulationDay, d("2025-04-09"))
    }

    func testPhaseClassificationOnSpecificDates() {
        let s = starts(from: d("2025-01-01"), lengths: [28, 28, 28])
        let p = predictor(days(starts: s), today: "2025-04-02")

        // 已记录经期
        let recorded = p.info(on: d("2025-03-28"))!
        XCTAssertEqual(recorded.phase, .menstrual)
        XCTAssertTrue(recorded.isRecordedFlow)
        XCTAssertFalse(recorded.isPredicted)
        // 经期结束后到易孕期前
        XCTAssertEqual(p.phase(on: d("2025-03-31")), .follicular)
        XCTAssertEqual(p.phase(on: d("2025-04-03")), .follicular)
        // 易孕期：排卵日 4/9 的 −5 … +1
        XCTAssertEqual(p.phase(on: d("2025-04-04")), .fertile)
        XCTAssertEqual(p.phase(on: d("2025-04-10")), .fertile)
        let ov = p.info(on: d("2025-04-09"))!
        XCTAssertTrue(ov.isOvulationDay)
        XCTAssertTrue(ov.isPredicted)
        XCTAssertFalse(p.info(on: d("2025-04-08"))!.isOvulationDay)
        // 黄体期
        XCTAssertEqual(p.phase(on: d("2025-04-11")), .luteal)
        XCTAssertEqual(p.phase(on: d("2025-04-22")), .luteal)
        // 预测经期
        let next = p.info(on: d("2025-04-23"))!
        XCTAssertEqual(next.phase, .menstrual)
        XCTAssertTrue(next.isPredicted)
        XCTAssertEqual(next.cycleDay, 1)
        XCTAssertEqual(p.phase(on: d("2025-04-27")), .menstrual)
        XCTAssertEqual(p.phase(on: d("2025-04-28")), .follicular)
        // 再下一个周期
        XCTAssertEqual(p.phase(on: d("2025-05-21")), .menstrual)
        XCTAssertTrue(p.info(on: d("2025-05-07"))!.isOvulationDay)   // 5/21 − 14
        // 历史周期：用实际下次开始日回推排卵日（2/26 − 14 = 2/12）
        XCTAssertTrue(p.info(on: d("2025-02-12"))!.isOvulationDay)
        XCTAssertFalse(p.info(on: d("2025-02-12"))!.isPredicted)
        XCTAssertEqual(p.phase(on: d("2025-02-20")), .luteal)
        // 第一次记录之前没有信息
        XCTAssertNil(p.info(on: d("2024-12-20")))
    }

    // MARK: - 32 天周期

    func test32DayCycles() {
        let s = starts(from: d("2025-01-01"), lengths: [32, 32, 32, 32])  // 1/1, 2/2, 3/6, 4/7, 5/9
        XCTAssertEqual(s.last, d("2025-05-09"))
        let p = predictor(days(starts: s, length: 4), today: "2025-05-18")
        XCTAssertEqual(p.averageCycleLength, 32)
        XCTAssertEqual(p.averagePeriodLength, 4)
        XCTAssertEqual(p.nextPeriodStart, d("2025-06-10"))
        let info = p.info(on: d("2025-05-18"))!
        XCTAssertEqual(info.cycleDay, 10)
        XCTAssertEqual(info.daysUntilNextPeriod, 23)
        // 排卵日 = 6/10 − 14 = 5/27，即周期第 19 天
        let ov = p.info(on: d("2025-05-27"))!
        XCTAssertTrue(ov.isOvulationDay)
        XCTAssertEqual(ov.cycleDay, 19)
        XCTAssertEqual(p.phase(on: d("2025-05-21")), .follicular)
        XCTAssertEqual(p.phase(on: d("2025-05-22")), .fertile)
        XCTAssertEqual(p.phase(on: d("2025-05-29")), .luteal)
    }

    // MARK: - 不规律

    func testIrregularCycles() {
        let s = starts(from: d("2025-01-01"), lengths: [22, 38, 25, 40, 24])
        let p = predictor(days(starts: s), today: s.last!.addingTimeInterval(86_400 * 3).formattedUTC)
        XCTAssertEqual(p.usedCycleLengths, [22, 38, 25, 40, 24])
        XCTAssertEqual(p.averageCycleLength, 30)          // 149 / 5 = 29.8
        XCTAssertEqual(p.cycleLengthStdDev!, 7.6, accuracy: 0.01)
        XCTAssertTrue(p.isIrregular)

        let regular = predictor(days(starts: starts(from: d("2025-01-01"), lengths: [27, 29, 28, 30])),
                                today: "2025-05-01")
        XCTAssertFalse(regular.isIrregular)
        XCTAssertEqual(regular.averageCycleLength, 29)    // 114 / 4 = 28.5 → 29
    }

    // MARK: - 无历史

    func testNoHistory() {
        let p = predictor([], today: "2025-04-02")
        XCTAssertFalse(p.hasHistory)
        XCTAssertEqual(p.averageCycleLength, 28)
        XCTAssertEqual(p.averagePeriodLength, 5)
        XCTAssertNil(p.nextPeriodStart)
        XCTAssertNil(p.daysUntilNextPeriod)
        XCTAssertNil(p.info(on: d("2025-04-02")))
        XCTAssertNil(p.cycleLengthStdDev)
        XCTAssertFalse(p.isIrregular)
        XCTAssertTrue(p.predictedStarts().isEmpty)
    }

    func testSinglePeriodUsesDefaults() {
        let p = predictor(days(starts: [d("2025-03-01")]), today: "2025-03-10", defaultCycle: 30)
        XCTAssertEqual(p.averageCycleLength, 30)
        XCTAssertEqual(p.nextPeriodStart, d("2025-03-31"))
        XCTAssertEqual(p.info(on: d("2025-03-10"))?.cycleDay, 10)
        XCTAssertTrue(p.info(on: d("2025-03-17"))!.isOvulationDay)   // 3/31 − 14
    }

    // MARK: - 异常值

    func testOutlierExclusion() {
        // 60 天（漏记）和 15 天的周期不计入平均
        let s = starts(from: d("2024-06-01"), lengths: [28, 60, 30, 15, 29])
        let p = predictor(days(starts: s, length: 3), today: s.last!.formattedUTC)
        XCTAssertEqual(p.allCycleLengths, [28, 60, 30, 15, 29])
        XCTAssertEqual(p.usedCycleLengths, [28, 30, 29])
        XCTAssertEqual(p.averageCycleLength, 29)
    }

    func testOnlyLastSixCyclesUsed() {
        let s = starts(from: d("2024-01-01"), lengths: [40, 40, 28, 28, 28, 28, 28, 28])
        let p = predictor(days(starts: s), today: "2024-12-31")
        XCTAssertEqual(p.usedCycleLengths.count, 6)
        XCTAssertEqual(p.averageCycleLength, 28)
    }

    // MARK: - 经期推导

    func testPeriodGroupingAndSpotting() {
        var flow: [(date: Date, flow: FlowLevel)] = [
            (d("2025-01-01"), .heavy), (d("2025-01-02"), .medium), (d("2025-01-04"), .light),  // 间隔 1 天，仍是同一次
            (d("2025-01-15"), .spotting),                                                        // 点滴不开始经期
            (d("2025-01-29"), .medium), (d("2025-01-30"), .medium),
            (d("2025-02-02"), .light),                                                           // 间隔 2 天 → 新经期
        ]
        flow.append((d("2025-01-20"), .none))
        let p = predictor(flow, today: "2025-02-10")
        XCTAssertEqual(p.periods.map(\.start), [d("2025-01-01"), d("2025-01-29"), d("2025-02-02")])
        XCTAssertEqual(p.periods[0].length, 4)
        XCTAssertEqual(p.phase(on: d("2025-01-03")), .menstrual)     // 经期中间未记录的一天
        XCTAssertFalse(p.info(on: d("2025-01-15"))!.isRecordedFlow)
        XCTAssertEqual(CyclePredictor.groupPeriods([1, 2, 4, 7, 8]).map(\.start), [1, 7])
    }

    // MARK: - 推迟与进行中

    func testLatePeriod() {
        let p = predictor(days(starts: [d("2025-01-01")]), today: "2025-02-05")
        XCTAssertEqual(p.daysLate, 7)                         // 预计 1/29
        XCTAssertEqual(p.nextPeriodStart, d("2025-02-06"))
        let info = p.info(on: d("2025-02-05"))!
        XCTAssertEqual(info.cycleDay, 36)
        XCTAssertEqual(info.phase, .luteal)
        XCTAssertEqual(info.daysUntilNextPeriod, 1)
    }

    func testOngoingPeriodExtendsUntilEnded() {
        let s = starts(from: d("2025-01-01"), lengths: [28, 28])   // 1/1, 1/29, 2/26
        var flow = days(starts: Array(s.dropLast()))
        flow.append((d("2025-02-26"), .medium))
        flow.append((d("2025-02-27"), .heavy))
        let p = predictor(flow, today: "2025-02-27")
        XCTAssertTrue(p.isPeriodOngoing)
        XCTAssertEqual(p.averagePeriodLength, 5)          // 进行中的经期不计入
        let future = p.info(on: d("2025-03-01"))!
        XCTAssertEqual(future.phase, .menstrual)
        XCTAssertTrue(future.isPredicted)
        XCTAssertEqual(p.phase(on: d("2025-03-03")), .follicular)

        let ended = predictor(flow, today: "2025-02-27", ended: d("2025-02-26"))
        XCTAssertFalse(ended.isPeriodOngoing)
        XCTAssertEqual(ended.phase(on: d("2025-03-01")), .follicular)
    }

    func testTips() {
        for phase in CyclePhase.allCases {
            let tip = CycleTips.tip(for: phase)
            XCTAssertFalse(tip.training.isEmpty)
            XCTAssertFalse(tip.diet.isEmpty)
        }
        XCTAssertTrue(CycleTips.disclaimer.contains("避孕"))
    }

    // MARK: - 界面截图（写入临时目录便于目视检查）

    @MainActor
    func testRenderCycleCards() throws {
        let container = try ModelContainer(for: PeriodDay.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        CyclePreviewData.seed(container.mainContext)
        let records = CycleStore.allDays(container.mainContext)
        XCTAssertFalse(records.isEmpty)
        let p = CyclePredictor(flowDays: records.map { ($0.date, $0.flow) })
        XCTAssertNotNil(p.info(on: .now))

        for scheme in [ColorScheme.light, .dark] {
            let view = VStack(spacing: 16) {
                CycleTodayCard(predictor: p)
                Card {
                    CycleMonthCalendar(predictor: p, records: records, month: .constant(.now)) { _ in }
                }
                CyclePhaseLabel(info: p.info(on: .now)!)
                CycleTipsCard(phase: p.phase(on: .now)!)
                CycleStatsCard(predictor: p)
            }
            .padding()
            .frame(width: 393)
            .background(Color(.systemGroupedBackground))
            .environment(\.colorScheme, scheme)

            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.uiImage)
            let url = URL(fileURLWithPath: NSTemporaryDirectory())
                .appendingPathComponent("cycle_\(scheme == .dark ? "dark" : "light").png")
            try XCTUnwrap(image.pngData()).write(to: url)
            print("经期截图：\(url.path)")
        }
    }
}

private extension Date {
    /// UTC 下的 yyyy-MM-dd
    var formattedUTC: String {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        let p = c.dateComponents([.year, .month, .day], from: self)
        return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!)
    }
}
