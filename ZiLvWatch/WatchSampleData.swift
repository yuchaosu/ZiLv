#if DEBUG
import Foundation
import HealthKit

/// 调试用示例计划（启动参数 `-watchSamplePlan YES`）
enum WatchSampleData {
    static func plan() -> WatchPlanPayload {
        let strength = HKWorkoutActivityType.traditionalStrengthTraining.rawValue
        func lift(_ name: String, _ sets: Int, _ reps: Int, rest: Int = 90, step: Double = 2.5) -> WatchPlanExercise {
            WatchPlanExercise(name: name, recordType: .weightReps, sets: sets, reps: reps, seconds: 0, restSeconds: rest,
                              met: 5, isStrength: true, weightStep: step, healthActivityRaw: strength,
                              prescription: "\(sets) 组 × \(reps)-\(reps + 2) 次  · 休息 \(rest) 秒")
        }
        let plank = WatchPlanExercise(name: "平板支撑", recordType: .time, sets: 3, reps: 0, seconds: 45, restSeconds: 30,
                                      met: 3.8, isStrength: true,
                                      healthActivityRaw: HKWorkoutActivityType.functionalStrengthTraining.rawValue,
                                      prescription: "3 组 × 45 秒  · 休息 30 秒")
        let pushup = WatchPlanExercise(name: "俯卧撑", recordType: .reps, sets: 3, reps: 12, seconds: 0, restSeconds: 60,
                                       met: 3.8, isStrength: true,
                                       healthActivityRaw: HKWorkoutActivityType.functionalStrengthTraining.rawValue,
                                       prescription: "3 组 × 12-15 次  · 休息 60 秒")
        let run = WatchPlanExercise(name: "跑步", recordType: .distanceTime, sets: 0, reps: 0, seconds: 1200, restSeconds: 0,
                                    met: 9.8, isStrength: false,
                                    healthActivityRaw: HKWorkoutActivityType.running.rawValue,
                                    prescription: "20 分钟 · 舒适偏难的持续配速")
        let days = [
            WatchPlanDay(weekdayIndex: 0, title: "上肢推", focus: "胸、肩、三头", isRest: false,
                         exercises: [lift("卧推", 4, 8, rest: 120), lift("哑铃推举", 3, 10, step: 1), pushup]),
            WatchPlanDay(weekdayIndex: 1, title: "下肢", focus: "股四头、臀、腘绳", isRest: false,
                         exercises: [lift("深蹲", 4, 6, rest: 120), lift("罗马尼亚硬拉", 3, 10), plank]),
            WatchPlanDay(weekdayIndex: 2, title: "休息", focus: "", isRest: true, exercises: []),
            WatchPlanDay(weekdayIndex: 3, title: "上肢拉", focus: "背、二头", isRest: false,
                         exercises: [WatchPlanExercise(name: "引体向上", recordType: .reps, sets: 3, reps: 8, seconds: 0, restSeconds: 90, met: 8, isStrength: true, healthActivityRaw: HKWorkoutActivityType.functionalStrengthTraining.rawValue, prescription: "3 组 × 8-10 次  · 休息 90 秒"), lift("杠铃划船", 3, 10), lift("二头弯举", 3, 12, rest: 60, step: 1)]),
            WatchPlanDay(weekdayIndex: 4, title: "有氧 + 核心", focus: "心肺、核心", isRest: false, exercises: [run, plank]),
            WatchPlanDay(weekdayIndex: 5, title: "全身", focus: "复合动作", isRest: false,
                         exercises: [lift("深蹲", 3, 8), lift("卧推", 3, 8), lift("杠铃划船", 3, 8)]),
            WatchPlanDay(weekdayIndex: 6, title: "休息", focus: "", isRest: true, exercises: []),
        ]
        let prev: [String: [WatchSetDTO]] = [
            "卧推": [WatchSetDTO(kind: .warmup, weight: 40, reps: 10, done: true),
                     WatchSetDTO(weight: 60, reps: 8, done: true), WatchSetDTO(weight: 60, reps: 8, done: true),
                     WatchSetDTO(weight: 62.5, reps: 6, done: true)],
            "深蹲": [WatchSetDTO(weight: 80, reps: 6, done: true), WatchSetDTO(weight: 80, reps: 6, done: true)],
        ]
        return WatchPlanPayload(planTitle: "增肌 · 每周 5 练", generatedAt: .now, days: days, previousSets: prev)
    }

    /// 示例户外路线：与 iPhone 演示数据相同的香山环线
    static func route() -> OutdoorRoutePayload {
        let n = 120
        let pts = (0...n).map { i -> GeoPoint in
            let t = Double(i) / Double(n)
            let a = 2 * Double.pi * t
            let w = 0.0012 * sin(7 * a)
            return GeoPoint(lat: 39.9920 + 0.0095 * sin(a) + w, lon: 116.1880 + 0.0130 * (1 - cos(a)) + w,
                            ele: 130 + 420 * pow(sin(Double.pi * t), 2) + 8 * sin(11 * a))
        }
        let c = GeoMath.elevationChange(pts.compactMap(\.ele))
        return OutdoorRoutePayload(id: "demo", name: "香山环线（示例）", mode: .loop, points: pts, distanceM: GeoMath.length(pts),
                                   ascentM: c.up, descentM: c.down, turnaroundIndex: nil, activityRaw: 24)
    }
}
#endif
