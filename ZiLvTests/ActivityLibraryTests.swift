import XCTest
import HealthKit
import SwiftData
@testable import ZiLv

/// 动作库：「健康」的运动类型都有对应动作；三大类 / 有氧小类分得对；球类能当有氧选；「记为有氧」按有氧日标准算
@MainActor
final class ActivityLibraryTests: XCTestCase {
    /// HealthKit 里 iOS 可用、没弃用的运动类型（Xcode 27.2 SDK 的 HKWorkoutActivityType.h）。
    /// 不含 .transition（铁人三项里的换项，只出现在多项目训练内部）和 .other（兜底「其他运动」）
    private let healthTypes: [HKWorkoutActivityType] = [
        .americanFootball, .archery, .australianFootball, .badminton, .baseball, .basketball, .bowling, .boxing,
        .climbing, .cricket, .crossTraining, .curling, .cycling, .elliptical, .equestrianSports, .fencing, .fishing,
        .functionalStrengthTraining, .golf, .gymnastics, .handball, .hiking, .hockey, .hunting, .lacrosse,
        .martialArts, .mindAndBody, .paddleSports, .play, .preparationAndRecovery, .racquetball, .rowing, .rugby,
        .running, .sailing, .skatingSports, .snowSports, .soccer, .softball, .squash, .stairClimbing, .surfingSports,
        .swimming, .tableTennis, .tennis, .trackAndField, .traditionalStrengthTraining, .volleyball, .walking,
        .waterFitness, .waterPolo, .waterSports, .wrestling, .yoga, .barre, .coreTraining, .crossCountrySkiing,
        .downhillSkiing, .flexibility, .highIntensityIntervalTraining, .jumpRope, .kickboxing, .pilates,
        .snowboarding, .stairs, .stepTraining, .wheelchairWalkPace, .wheelchairRunPace, .taiChi, .mixedCardio,
        .handCycling, .discSports, .fitnessGaming, .cardioDance, .socialDance, .pickleball, .cooldown,
        .swimBikeRun, .underwaterDiving,
    ]

    func testEveryHealthTypeHasAnExercise() {
        let covered = Set(ExerciseLibrary.all.map(\.healthType))
        let missing = healthTypes.filter { !covered.contains($0) && $0 != .functionalStrengthTraining && $0 != .traditionalStrengthTraining }
        XCTAssertTrue(missing.isEmpty, "动作库缺这些「健康」运动类型：\(missing.map(\.rawValue))")
        // 力量两类导入时都对应「力量训练（综合）」
        XCTAssertEqual(ExerciseLibrary.fromHealth(.functionalStrengthTraining).name, "力量训练（综合）")
    }

    func testHealthImportsLandOnTheRightExercise() {
        XCTAssertEqual(ExerciseLibrary.fromHealth(.basketball).name, "篮球")
        XCTAssertEqual(ExerciseLibrary.fromHealth(.crossCountrySkiing).name, "越野滑雪", "不能对到健身房的滑雪机")
        XCTAssertEqual(ExerciseLibrary.fromHealth(.stairs).name, "爬楼梯（真实楼梯）")
        XCTAssertEqual(ExerciseLibrary.fromHealth(.other).name, "其他运动")
    }

    func testBallSportsAreAerobicAndPickableForCardio() {
        let basketball = ExerciseLibrary.named("篮球")!
        XCTAssertEqual(basketball.category, .cardio)
        XCTAssertEqual(basketball.libraryClass, .cardio)
        XCTAssertEqual(basketball.cardioGroup, .ball)
        let options = CardioPick.options(recent: []).map(\.name)
        for n in ["篮球", "足球", "游泳", "高山滑雪", "拳击 / 搏击"] {
            XCTAssertTrue(options.contains(n), "开始有氧时应能选「\(n)」")
        }
        XCTAssertFalse(options.contains("瑜伽"), "瑜伽不算有氧")
        XCTAssertFalse(options.contains("家务"), "日常活动不算有氧")
    }

    func testClassesAndGroups() {
        func cls(_ n: String) -> LibraryClass? { ExerciseLibrary.named(n)?.libraryClass }
        func grp(_ n: String) -> CardioGroup? { ExerciseLibrary.named(n)?.cardioGroup }
        XCTAssertEqual(cls("杠铃卧推"), .strength)
        XCTAssertEqual(cls("瑜伽"), .recovery)
        XCTAssertEqual(cls("家务"), .recovery)
        XCTAssertEqual(cls("弹力带肩部热身拉伸"), .recovery)
        XCTAssertEqual(ExerciseLibrary.named("弹力带肩部热身拉伸")?.bodyPart, .warmup)
        XCTAssertEqual(grp("滑雪机"), .machine, "滑雪机是健身房器械")
        XCTAssertEqual(grp("越野滑雪"), .winter)
        XCTAssertEqual(grp("游泳"), .water)
        XCTAssertEqual(grp("拳击 / 搏击"), .combat)
        XCTAssertEqual(grp("跑步"), .runWalk)
        XCTAssertNil(grp("瑜伽"))
        // 按主要肌群纠正过的部位
        XCTAssertEqual(ExerciseLibrary.named("站姿提膝")?.bodyPart, .core)
        XCTAssertEqual(ExerciseLibrary.named("伪俄挺俯卧撑")?.bodyPart, .shoulders)
        XCTAssertEqual(ExerciseLibrary.named("钻石俯卧撑")?.bodyPart, .arms)
        XCTAssertEqual(ExerciseLibrary.named("髋内收机")?.bodyPart, .legs)
        // 每个内置动作恰好在一个小类里
        for e in ExerciseLibrary.all {
            XCTAssertEqual(LibrarySection.all.filter { $0.contains(e) }.count, 1, "不在恰好一个小类里：\(e.name)")
        }
    }

    func testOldSportsBodyPartShowsUnderCardioBall() {
        let old = Exercise(name: "旧版自建球类", category: .ball, met: 5, healthType: .other, bodyPart: .sports)
        XCTAssertEqual(old.libraryPart, .cardio)
        XCTAssertEqual(old.cardioGroup, .ball)
        XCTAssertFalse(BodyPart.libraryParts.contains(.sports))
    }

    // MARK: 有氧日

    private func record(_ name: String, _ cat: ExerciseCategory, minutes: Double, cardio: Bool = false, day: Int = 0) -> WorkoutRecord {
        let r = WorkoutRecord(date: Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(day) * 86_400 + 3_600 * 10),
                              exerciseName: name, category: cat, durationMinutes: minutes, met: 5, calories: 200,
                              importedFromHealth: true)
        r.countsAsCardio = cardio
        return r
    }

    func testMarkedAsCardioCountsOnlyWhenLongEnough() throws {
        let c = try ModelContainer(for: WorkoutRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = c.mainContext
        let short = record("其他运动", .daily, minutes: 30, cardio: true, day: -2)
        let long = record("其他运动", .daily, minutes: 50, cardio: true, day: -1)
        let unmarked = record("功能性训练", .daily, minutes: 60, cardio: false, day: 0)
        for r in [short, long, unmarked] { ctx.insert(r) }
        let dates = RollingPlanner.addOnDates(records: [short, long, unmarked], sessions: [], cardioMinimum: 45)[.cardio] ?? []
        let cal = Calendar.current
        XCTAssertTrue(dates.contains { cal.isDate($0, inSameDayAs: long.date) }, "记为有氧且满 45 分钟：算有氧日")
        XCTAssertFalse(dates.contains { cal.isDate($0, inSameDayAs: short.date) }, "记为有氧但不够 45 分钟：不算")
        XCTAssertFalse(dates.contains { cal.isDate($0, inSameDayAs: unmarked.date) }, "没记为有氧：不算")
    }

    func testOldBallRecordsCountAsCardio() throws {
        let c = try ModelContainer(for: WorkoutRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let r = record("篮球", .ball, minutes: 60)
        c.mainContext.insert(r)
        XCTAssertTrue(r.isAerobic)
        let dates = RollingPlanner.addOnDates(records: [r], sessions: [], cardioMinimum: 45)[.cardio] ?? []
        XCTAssertEqual(dates.count, 1, "以前存成「球类」的篮球也算有氧日")
    }
}
