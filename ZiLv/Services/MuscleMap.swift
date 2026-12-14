import Foundation

enum Muscle: String, CaseIterable, Identifiable {
    case chest, shoulders, biceps, triceps, forearms, abs, obliques
    case traps, lats, lowerBack, glutes, quads, hamstrings, calves
    var id: String { rawValue }
    var title: String {
        switch self {
        case .chest: return "胸"
        case .shoulders: return "肩"
        case .biceps: return "肱二头"
        case .triceps: return "肱三头"
        case .forearms: return "前臂"
        case .abs: return "腹肌"
        case .obliques: return "腹斜肌"
        case .traps: return "斜方肌"
        case .lats: return "背阔肌"
        case .lowerBack: return "下背"
        case .glutes: return "臀"
        case .quads: return "大腿前侧"
        case .hamstrings: return "大腿后侧"
        case .calves: return "小腿"
        }
    }
}

/// 动作 → 主要/次要发力肌群。数组第一个视为主要肌群（权重 1.0），其余为次要（0.6）
enum MuscleMap {
    private static let table: [String: [Muscle]] = [
        "跑步": [.quads, .hamstrings, .calves, .glutes],
        "慢跑": [.quads, .hamstrings, .calves, .glutes],
        "跑步机": [.quads, .hamstrings, .calves, .glutes],
        "快走": [.quads, .calves, .glutes],
        "散步": [.calves, .quads],
        "徒步登山": [.quads, .glutes, .hamstrings, .calves],
        "骑行（户外）": [.quads, .glutes, .calves],
        "骑行": [.quads, .glutes, .calves],
        "动感单车": [.quads, .glutes, .calves],
        "通勤骑车": [.quads, .calves],
        "椭圆机": [.quads, .glutes, .hamstrings, .shoulders],
        "划船机": [.lats, .quads, .traps, .biceps, .glutes, .hamstrings],
        "爬楼梯 / 楼梯机": [.glutes, .quads, .calves],
        "跳绳": [.calves, .quads, .shoulders],
        "游泳（自由泳）": [.lats, .shoulders, .triceps, .chest, .abs],
        "游泳": [.lats, .shoulders, .triceps, .chest, .abs],
        "游泳（蛙泳）": [.chest, .quads, .glutes, .shoulders],
        "HIIT": [.quads, .glutes, .abs, .shoulders, .chest, .calves],
        "有氧操 / 跳操": [.quads, .calves, .glutes, .abs],
        "开合跳": [.calves, .quads, .shoulders],
        "波比跳": [.quads, .chest, .triceps, .abs, .shoulders],
        "登山跑": [.abs, .shoulders, .quads, .obliques],
        "跳舞": [.quads, .calves, .glutes],
        "深蹲": [.quads, .glutes, .hamstrings],
        "硬拉": [.hamstrings, .glutes, .lowerBack, .traps, .forearms, .quads],
        "卧推": [.chest, .triceps, .shoulders],
        "哑铃卧推": [.chest, .triceps, .shoulders],
        "俯卧撑": [.chest, .triceps, .shoulders, .abs],
        "引体向上": [.lats, .biceps, .forearms],
        "高位下拉": [.lats, .biceps],
        "坐姿划船": [.lats, .traps, .biceps],
        "哑铃划船": [.lats, .traps, .biceps],
        "杠铃划船": [.lats, .traps, .biceps, .lowerBack],
        "推举": [.shoulders, .triceps, .traps],
        "哑铃推举": [.shoulders, .triceps],
        "侧平举": [.shoulders],
        "二头弯举": [.biceps, .forearms],
        "三头臂屈伸": [.triceps],
        "双杠臂屈伸": [.triceps, .chest, .shoulders],
        "腿举": [.quads, .glutes],
        "弓步蹲": [.quads, .glutes, .hamstrings],
        "保加利亚分腿蹲": [.quads, .glutes, .hamstrings],
        "臀桥": [.glutes, .hamstrings],
        "罗马尼亚硬拉": [.hamstrings, .glutes, .lowerBack],
        "平板支撑": [.abs, .obliques, .shoulders],
        "卷腹": [.abs],
        "俄罗斯转体": [.obliques, .abs],
        "壶铃摇摆": [.glutes, .hamstrings, .lowerBack, .shoulders],
        "飞鸟": [.chest, .shoulders],
        "面拉": [.shoulders, .traps],
        "提踵": [.calves],
        "篮球": [.quads, .calves, .glutes, .shoulders],
        "足球": [.quads, .hamstrings, .calves, .glutes],
        "羽毛球": [.shoulders, .quads, .forearms, .calves],
        "乒乓球": [.forearms, .shoulders, .quads],
        "网球": [.shoulders, .forearms, .quads, .obliques],
        "排球": [.shoulders, .quads, .calves],
        "匹克球": [.shoulders, .forearms, .quads],
        "瑜伽": [.abs, .lowerBack, .hamstrings],
        "流瑜伽": [.abs, .shoulders, .hamstrings, .glutes],
        "普拉提": [.abs, .obliques, .glutes],
        "太极拳": [.quads, .glutes],
        "拳击 / 搏击": [.shoulders, .chest, .triceps, .obliques, .abs]
    ]

    static func muscles(forExercise name: String) -> [Muscle] { table[name] ?? [] }

    /// 一条运动记录练到的肌群及强度（0-1）。
    /// 训练计划生成的记录名称是课程名，具体动作写在备注里，因此也扫描备注。
    static func muscles(for record: WorkoutRecord) -> [Muscle: Double] {
        if !record.musclesRaw.isEmpty {
            var out: [Muscle: Double] = [:]
            for (i, raw) in record.musclesRaw.enumerated() {
                if let m = Muscle(rawValue: raw) { out[m] = i == 0 ? 1.0 : 0.6 }
            }
            return out
        }
        var names = [record.exerciseName]
        if table[record.exerciseName] == nil {
            names += table.keys.filter { record.note.contains($0) }
        }
        var result: [Muscle: Double] = [:]
        for name in names {
            for (i, m) in muscles(forExercise: name).enumerated() {
                result[m] = max(result[m] ?? 0, i == 0 ? 1.0 : 0.6)
            }
        }
        return result
    }

    static func merge(_ maps: [[Muscle: Double]]) -> [Muscle: Double] {
        var out: [Muscle: Double] = [:]
        for map in maps {
            for (m, v) in map { out[m] = (out[m] ?? 0) + v }
        }
        return out
    }
}
