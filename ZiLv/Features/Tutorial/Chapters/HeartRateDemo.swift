import Foundation

/// 心率区间的示例数据（使用指南 / 截图）：只在内存里，从不 `context.insert`、不读「健康」
extension TourDemo {
    /// 示例的区间模型：最大 190、静息 60（心率储备法）
    static let heartRateModel = HeartRateZoneModel(maxHR: 190, restingHR: 60)

    /// 合成一场训练的心率（每 5 秒一个）：力量 = 做组升到 140–160、休息回落到 105 左右；有氧 = 稳定在 Z2–Z3；
    /// HIIT = 30 秒冲刺 / 60 秒恢复
    static func heartRateSamples(start: Date, minutes: Double, kind: HeartRateWorkoutKind) -> [HeartRateSample] {
        let n = Int(minutes * 60 / 5)
        return (0..<n).map { i in
            let t = Double(i) * 5
            let warm = min(1, t / 300)
            var bpm: Double
            switch kind {
            case .strength:
                // 每 2.5 分钟一组：前 45 秒用力，之后休息
                let phase = t.truncatingRemainder(dividingBy: 150)
                let set = Double(Int(t / 150) % 4)
                bpm = phase < 45 ? 122 + phase / 45 * (40 + set * 5) : 162 + set * 5 - min(1, (phase - 45) / 70) * (38 + set * 4)
            case .cardio:
                bpm = 144 + 8 * sin(t / 400) + (t > minutes * 60 - 420 ? 18 : 0)
            case .hiit:
                let phase = t.truncatingRemainder(dividingBy: 90)
                bpm = phase < 30 ? 140 + phase / 30 * 38 : 178 - min(1, (phase - 30) / 50) * 45
            }
            bpm = 85 + (bpm - 85) * warm + 3 * sin(Double(i) * 1.7)
            return HeartRateSample(time: start.addingTimeInterval(t), bpm: bpm.rounded())
        }
    }

    static func heartRateZones(start: Date, minutes: Double, kind: HeartRateWorkoutKind) -> HeartRateZoneSummary? {
        HeartRateZoneSummary.compute(samples: heartRateSamples(start: start, minutes: max(minutes, 5), kind: kind), start: start,
                                     end: start.addingTimeInterval(max(minutes, 5) * 60), model: heartRateModel, source: .demo)
    }

    /// 统计页的示例：近 4 周每周一次力量 + 两次有氧
    @MainActor static let heartRateHistory: [(date: Date, zones: HeartRateZoneSummary)] = (0..<4).flatMap { w -> [(date: Date, zones: HeartRateZoneSummary)] in
        let day = Date.now.adding(days: -7 * w).startOfDay.addingTimeInterval(18 * 3600)
        let start = min(day, .now.addingTimeInterval(-7200))
        let runs = [(start, 60.0, HeartRateWorkoutKind.strength), (start.addingTimeInterval(-86400 * 2), 40.0 + Double(w) * 5, .cardio),
                    (start.addingTimeInterval(-86400 * 4), 25.0, .hiit)]
        return runs.compactMap { d, m, k in heartRateZones(start: d, minutes: m, kind: k).map { (d, $0) } }
    }
}
