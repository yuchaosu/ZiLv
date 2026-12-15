import Foundation
import HealthKit

enum SpeedModel: String, Codable { case none, running, walking, cycling }

/// 训练部位（动作库的一级分类）
enum BodyPart: String, Codable, CaseIterable, Identifiable {
    // 原始值保存在自建动作里，不能改；新增的部位只往后加原始值（显示顺序按 allCases）
    case chest, back, shoulders, legs, glutes, arms, core, neck, fullBody, cardio, sports, warmup, flexibility, daily
    var id: String { rawValue }
    var title: String {
        switch self {
        case .chest: return "胸"
        case .back: return "背"
        case .shoulders: return "肩"
        case .legs: return "腿"
        case .glutes: return "臀"
        case .arms: return "手臂"
        case .core: return "核心"
        case .neck: return "颈部"
        case .fullBody: return "全身"
        case .cardio: return "有氧"
        case .sports: return "球类"
        case .warmup: return "热身"
        case .flexibility: return "拉伸/身心"
        case .daily: return "日常"
        }
    }
    var isStrength: Bool { [.chest, .back, .shoulders, .legs, .glutes, .arms, .core, .neck, .fullBody].contains(self) }
    /// 旧版本不认识的原始值（或以后新增的）按「全身」处理
    static func from(_ raw: String) -> BodyPart { BodyPart(rawValue: raw) ?? .fullBody }
}

enum Equipment: String, Codable, CaseIterable, Identifiable {
    case barbell, dumbbell, machine, plateLoaded, cable, smith, kettlebell, bodyweight, band, trx, other, none
    var id: String { rawValue }
    var title: String {
        switch self {
        case .barbell: return "杠铃"
        case .dumbbell: return "哑铃"
        case .machine: return "器械"
        case .plateLoaded: return "悍马机"
        case .cable: return "绳索"
        case .smith: return "史密斯"
        case .kettlebell: return "壶铃"
        case .bodyweight: return "自重"
        case .band: return "弹力带"
        case .trx: return "TRX/吊环"
        case .other: return "其他"
        case .none: return "无"
        }
    }
}

/// 每组记录什么
enum RecordType: String, Codable, CaseIterable, Identifiable {
    case weightReps, reps, time, distanceTime
    var id: String { rawValue }
    var title: String {
        switch self {
        case .weightReps: return "重量 × 次数"
        case .reps: return "次数（自重）"
        case .time: return "时长"
        case .distanceTime: return "距离 + 时长"
        }
    }
}

struct Exercise: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let category: ExerciseCategory
    /// 代谢当量，取自 2011/2024 Compendium of Physical Activities
    let met: Double
    let healthType: HKWorkoutActivityType
    var usesDistance: Bool = false
    var speedModel: SpeedModel = .none
    var bodyPart: BodyPart = .fullBody
    var equipment: Equipment = .none
    var recordType: RecordType = .time
    /// 内置动作的目标肌群（第一个为主要肌群）
    var builtinMuscles: [Muscle] = []
    /// 自定义动作附带的信息（内置动作为 nil，指导内容见 ExerciseGuides）
    var custom: CustomExercise? = nil
    /// 从动作库选中时一并选好的变体（搜索变体名、点变体行时带出；不参与相等比较）
    var pickedVariant: String? = nil

    var isStrength: Bool { category == .strength }
    var isCustom: Bool { custom != nil }
    /// 动作库默认的左右记录方式（不看用户按动作记住的）：自建动作手动指定的优先，否则按名字 / 器械推断
    var baseSideMode: SideMode {
        if let m = custom?.sideModeDefault { return m }
        let inferred = SideMode.infer(name: name, equipment: equipment.rawValue,
                                      listedUnilateral: ExerciseLibrary.unilateralNames.contains(name) || ExerciseLibrary.unilateralAdded.contains(name))
        // 旧版自建动作明确选了「不分左右」：不按名字推成交替 / 逐边
        if custom?.unilateralDefault == false, inferred.recordsSides { return .bilateral }
        return inferred
    }
    /// 选了某个变体时的默认方式（不看用户记住的）：变体名带「交替」→ 交替，「单臂 / 单腿…」→ 逐边，「哑铃」→ 双手各一个
    func defaultSideMode(variant: String?) -> SideMode {
        let base = baseSideMode
        guard let v = variant, !v.isEmpty else { return base }
        if v.contains("交替") || v.contains("轮换") { return .alternating }
        if UnilateralNames.matches(v) { return .sideBySide }
        if SingleImplementNames.matches(v) || ["杠铃", "器械", "绳索", "史密斯", "悍马"].contains(where: { v.contains($0) }) { return base == .dual ? .bilateral : base }
        if v.contains("哑铃") { return .dual }
        return base
    }
    /// 实际用的方式：用户在训练 / 计划 / 动作组里改过（按动作记住）的优先，否则按动作库默认
    func sideMode(variant: String?) -> SideMode {
        SideModePrefs.get(name, variant: variant) ?? defaultSideMode(variant: variant)
    }
    /// 每组左右分开记录次数（交替、逐边：保加利亚分腿蹲、单臂划船等）
    var isUnilateral: Bool { sideMode(variant: nil).recordsSides }
    /// 选了某个变体时是否左右分开记录
    func isUnilateral(variant: String?) -> Bool { sideMode(variant: variant).recordsSides }
    /// 这个动作可选的变体：自建动作用自己填的；内置动作用内置变体
    var variants: [String] {
        if let custom { return custom.variants }
        return ExerciseLibrary.builtinVariants(of: name)
    }
    /// 别名：自建动作用自己填的；内置动作用名称表里的
    var aliases: [String] {
        if let custom { return custom.aliases }
        return ExerciseLibrary.aliasesByName[name] ?? []
    }

    var muscles: [Muscle] {
        if let custom { return custom.muscles }
        if !builtinMuscles.isEmpty { return builtinMuscles }
        return MuscleMap.muscles(forExercise: name)
    }

    static func == (l: Exercise, r: Exercise) -> Bool { l.name == r.name && l.isCustom == r.isCustom }
    func hash(into h: inout Hasher) { h.combine(name); h.combine(isCustom) }
}

// MARK: - 构造辅助

/// 力量动作
private func S(_ name: String, _ part: BodyPart, _ eq: Equipment, _ met: Double, _ muscles: [Muscle],
               _ record: RecordType? = nil, hk: HKWorkoutActivityType = .traditionalStrengthTraining) -> Exercise {
    ExerciseLibrary.make(name, part, eq, met, muscles, record, hk: hk)
}

/// 有氧/球类/柔韧/日常。球类也是有氧：分类记为有氧、放在动作库「有氧 → 球类」里（小类见 CardioGroup）
private func C(_ name: String, _ cat: ExerciseCategory, _ met: Double, _ hk: HKWorkoutActivityType,
               distance: Bool = false, speed: SpeedModel = .none) -> Exercise {
    let category: ExerciseCategory = cat == .ball ? .cardio : cat
    let part: BodyPart = [.cardio: .cardio, .flexibility: .flexibility, .daily: .daily][category] ?? .cardio
    return Exercise(name: name, category: category, met: met, healthType: hk, usesDistance: distance, speedModel: speed,
                    bodyPart: part, equipment: .none, recordType: distance ? .distanceTime : .time)
}

enum ExerciseLibrary {
    static let all: [Exercise] = [
        // 有氧
        C("跑步", .cardio, 9.8, .running, distance: true, speed: .running),
        C("慢跑", .cardio, 7.0, .running, distance: true, speed: .running),
        C("跑步机", .cardio, 8.3, .running, distance: true, speed: .running),
        C("跑步机爬坡走", .cardio, 6.0, .walking),
        C("快走", .cardio, 4.3, .walking, distance: true, speed: .walking),
        C("散步", .cardio, 3.0, .walking, distance: true, speed: .walking),
        C("徒步登山", .cardio, 6.0, .hiking, distance: true),
        C("骑行", .cardio, 7.5, .cycling, distance: true, speed: .cycling),
        C("骑行（户外）", .cardio, 7.5, .cycling, distance: true, speed: .cycling),
        C("动感单车", .cardio, 8.5, .cycling),
        C("椭圆机", .cardio, 5.0, .elliptical),
        C("划船机", .cardio, 7.0, .rowing, distance: true),
        C("爬楼梯 / 楼梯机", .cardio, 9.0, .stairClimbing),
        C("跳绳", .cardio, 11.0, .jumpRope),
        C("游泳", .cardio, 7.0, .swimming, distance: true),
        C("游泳（自由泳）", .cardio, 8.3, .swimming, distance: true),
        C("游泳（蛙泳）", .cardio, 5.3, .swimming, distance: true),
        C("HIIT", .cardio, 8.0, .highIntensityIntervalTraining),
        C("有氧操 / 跳操", .cardio, 7.3, .cardioDance),
        C("开合跳", .cardio, 8.0, .highIntensityIntervalTraining),
        C("波比跳", .cardio, 8.0, .highIntensityIntervalTraining),
        C("登山跑", .cardio, 8.0, .highIntensityIntervalTraining),
        C("跳舞", .cardio, 5.5, .socialDance),

        // 胸
        S("卧推", .chest, .barbell, 5.0, [.chest, .triceps, .shoulders]),
        S("上斜卧推", .chest, .barbell, 5.0, [.chest, .shoulders, .triceps]),
        S("下斜卧推", .chest, .barbell, 5.0, [.chest, .triceps]),
        S("史密斯卧推", .chest, .smith, 5.0, [.chest, .triceps, .shoulders]),
        S("哑铃卧推", .chest, .dumbbell, 5.0, [.chest, .triceps, .shoulders]),
        S("上斜哑铃卧推", .chest, .dumbbell, 5.0, [.chest, .shoulders, .triceps]),
        S("器械推胸", .chest, .machine, 4.5, [.chest, .triceps]),
        S("飞鸟", .chest, .dumbbell, 3.5, [.chest, .shoulders]),
        S("蝴蝶机夹胸", .chest, .machine, 3.5, [.chest]),
        S("绳索夹胸", .chest, .cable, 3.5, [.chest, .shoulders]),
        S("俯卧撑", .chest, .bodyweight, 3.8, [.chest, .triceps, .shoulders, .abs]),
        S("上斜俯卧撑", .chest, .bodyweight, 3.5, [.chest, .triceps]),
        S("钻石俯卧撑", .arms, .bodyweight, 4.0, [.triceps, .chest]),   // 主要练肱三头
        S("双杠臂屈伸", .chest, .bodyweight, 6.0, [.chest, .triceps, .shoulders]),

        // 背
        S("硬拉", .back, .barbell, 6.0, [.hamstrings, .glutes, .lowerBack, .traps, .forearms, .quads]),
        S("引体向上", .back, .bodyweight, 8.0, [.lats, .biceps, .forearms]),
        S("辅助引体向上", .back, .machine, 5.0, [.lats, .biceps]),
        S("高位下拉", .back, .cable, 5.0, [.lats, .biceps]),
        S("反握高位下拉", .back, .cable, 5.0, [.lats, .biceps]),
        S("坐姿划船", .back, .cable, 5.0, [.lats, .traps, .biceps]),
        S("杠铃划船", .back, .barbell, 6.0, [.lats, .traps, .biceps, .lowerBack]),
        S("T杠划船", .back, .barbell, 6.0, [.lats, .traps, .biceps]),
        S("哑铃划船", .back, .dumbbell, 5.0, [.lats, .traps, .biceps]),
        S("器械划船", .back, .machine, 4.5, [.lats, .traps, .biceps]),
        S("直臂下压", .back, .cable, 3.5, [.lats]),
        S("反向划船", .back, .bodyweight, 4.5, [.lats, .traps, .biceps]),
        S("山羊挺身", .back, .bodyweight, 3.5, [.lowerBack, .glutes, .hamstrings]),
        S("杠铃耸肩", .back, .barbell, 3.5, [.traps, .forearms]),
        S("哑铃耸肩", .back, .dumbbell, 3.5, [.traps, .forearms]),

        // 肩
        S("推举", .shoulders, .barbell, 5.0, [.shoulders, .triceps, .traps]),
        S("哑铃推举", .shoulders, .dumbbell, 5.0, [.shoulders, .triceps]),
        S("阿诺德推举", .shoulders, .dumbbell, 5.0, [.shoulders, .triceps]),
        S("器械推肩", .shoulders, .machine, 4.5, [.shoulders, .triceps]),
        S("史密斯推肩", .shoulders, .smith, 5.0, [.shoulders, .triceps]),
        S("侧平举", .shoulders, .dumbbell, 3.5, [.shoulders]),
        S("绳索侧平举", .shoulders, .cable, 3.5, [.shoulders]),
        S("前平举", .shoulders, .dumbbell, 3.5, [.shoulders]),
        S("俯身飞鸟", .shoulders, .dumbbell, 3.5, [.shoulders, .traps]),
        S("器械反向飞鸟", .shoulders, .machine, 3.5, [.shoulders, .traps]),
        S("面拉", .shoulders, .cable, 3.5, [.shoulders, .traps]),
        S("直立划船", .shoulders, .barbell, 4.0, [.shoulders, .traps]),

        // 腿
        S("深蹲", .legs, .barbell, 5.0, [.quads, .glutes, .hamstrings]),
        S("前蹲", .legs, .barbell, 5.5, [.quads, .glutes, .abs]),
        S("高脚杯深蹲", .legs, .dumbbell, 5.0, [.quads, .glutes]),
        S("史密斯深蹲", .legs, .smith, 5.0, [.quads, .glutes]),
        S("哈克深蹲", .legs, .machine, 5.0, [.quads, .glutes]),
        S("腿举", .legs, .machine, 5.0, [.quads, .glutes]),
        S("腿屈伸", .legs, .machine, 3.5, [.quads]),
        S("坐姿腿弯举", .legs, .machine, 3.5, [.hamstrings]),
        S("俯卧腿弯举", .legs, .machine, 3.5, [.hamstrings]),
        S("弓步蹲", .legs, .dumbbell, 4.0, [.quads, .glutes, .hamstrings]),
        S("箭步走", .legs, .dumbbell, 5.0, [.quads, .glutes, .hamstrings]),
        S("保加利亚分腿蹲", .legs, .dumbbell, 5.0, [.quads, .glutes, .hamstrings]),
        S("罗马尼亚硬拉", .legs, .barbell, 5.0, [.hamstrings, .glutes, .lowerBack]),
        S("早安式", .legs, .barbell, 4.5, [.hamstrings, .lowerBack, .glutes]),
        S("提踵", .legs, .machine, 3.0, [.calves]),
        S("坐姿提踵", .legs, .machine, 3.0, [.calves]),
        S("深蹲跳", .legs, .bodyweight, 8.0, [.quads, .glutes, .calves]),
        S("跳箱", .legs, .bodyweight, 8.0, [.quads, .glutes, .calves]),

        // 臀
        S("臀桥", .glutes, .bodyweight, 3.5, [.glutes, .hamstrings]),
        S("单腿臀桥", .glutes, .bodyweight, 3.5, [.glutes, .hamstrings]),
        S("杠铃臀推", .glutes, .barbell, 5.0, [.glutes, .hamstrings]),
        S("器械臀推", .glutes, .machine, 4.5, [.glutes, .hamstrings]),
        S("相扑硬拉", .glutes, .barbell, 6.0, [.glutes, .quads, .hamstrings, .lowerBack]),
        S("相扑深蹲", .glutes, .dumbbell, 5.0, [.glutes, .quads]),
        S("绳索后踢腿", .glutes, .cable, 3.5, [.glutes]),
        S("髋外展机", .glutes, .machine, 3.0, [.glutes]),
        S("髋内收机", .legs, .machine, 3.0, [.quads]),   // 练大腿内侧
        S("蚌式开合", .glutes, .band, 2.8, [.glutes], .reps),
        S("驴踢腿", .glutes, .bodyweight, 3.0, [.glutes, .hamstrings]),

        // 手臂
        S("二头弯举", .arms, .dumbbell, 3.5, [.biceps, .forearms]),
        S("杠铃弯举", .arms, .barbell, 3.5, [.biceps, .forearms]),
        S("锤式弯举", .arms, .dumbbell, 3.5, [.biceps, .forearms]),
        S("牧师凳弯举", .arms, .barbell, 3.5, [.biceps]),
        S("绳索弯举", .arms, .cable, 3.5, [.biceps]),
        S("集中弯举", .arms, .dumbbell, 3.0, [.biceps]),
        S("三头臂屈伸", .arms, .dumbbell, 3.5, [.triceps]),
        S("绳索下压", .arms, .cable, 3.5, [.triceps]),
        S("仰卧臂屈伸", .arms, .barbell, 3.5, [.triceps]),
        S("窄距卧推", .arms, .barbell, 5.0, [.triceps, .chest]),
        S("腕弯举", .arms, .dumbbell, 2.5, [.forearms]),

        // 核心
        S("平板支撑", .core, .bodyweight, 3.8, [.abs, .obliques, .shoulders], .time),
        S("侧平板支撑", .core, .bodyweight, 3.8, [.obliques, .abs], .time),
        S("卷腹", .core, .bodyweight, 3.8, [.abs]),
        S("绳索卷腹", .core, .cable, 3.8, [.abs]),
        S("俄罗斯转体", .core, .bodyweight, 3.8, [.obliques, .abs]),
        S("悬垂举腿", .core, .bodyweight, 4.5, [.abs, .obliques, .forearms]),
        S("仰卧举腿", .core, .bodyweight, 3.8, [.abs]),
        S("健腹轮", .core, .bodyweight, 4.5, [.abs, .lats, .shoulders]),
        S("死虫", .core, .bodyweight, 3.0, [.abs]),
        S("鸟狗式", .core, .bodyweight, 3.0, [.lowerBack, .abs, .glutes]),

        // 全身
        S("力量训练（综合）", .fullBody, .none, 5.0, [], .time),
        S("壶铃摇摆", .fullBody, .kettlebell, 9.8, [.glutes, .hamstrings, .lowerBack, .shoulders]),
        S("土耳其起立", .fullBody, .kettlebell, 6.0, [.shoulders, .abs, .glutes]),
        S("高翻", .fullBody, .barbell, 6.0, [.hamstrings, .glutes, .traps, .quads, .shoulders]),
        S("抓举", .fullBody, .barbell, 6.0, [.shoulders, .traps, .glutes, .quads, .hamstrings]),
        S("挺举", .fullBody, .barbell, 6.0, [.quads, .glutes, .shoulders, .triceps, .traps]),
        S("农夫行走", .fullBody, .dumbbell, 6.0, [.forearms, .traps, .abs], .time),
        S("战绳", .fullBody, .none, 8.0, [.shoulders, .forearms, .abs], .time),
        S("药球砸地", .fullBody, .none, 7.0, [.lats, .abs, .shoulders], .reps),

        // 球类
        C("篮球", .ball, 6.5, .basketball),
        C("足球", .ball, 7.0, .soccer),
        C("羽毛球", .ball, 5.5, .badminton),
        C("乒乓球", .ball, 4.0, .tableTennis),
        C("网球", .ball, 7.3, .tennis),
        C("排球", .ball, 4.0, .volleyball),
        C("匹克球", .ball, 4.5, .pickleball),

        // 柔韧 / 身心
        C("瑜伽", .flexibility, 2.8, .yoga),
        C("流瑜伽", .flexibility, 4.0, .yoga),
        C("普拉提", .flexibility, 3.0, .pilates),
        C("拉伸", .flexibility, 2.3, .flexibility),
        C("泡沫轴放松", .flexibility, 2.0, .flexibility),
        C("太极拳", .flexibility, 3.0, .taiChi),
        C("拳击 / 搏击", .cardio, 7.8, .boxing),

        // 日常
        C("家务", .daily, 3.3, .other),
        C("通勤骑车", .daily, 6.8, .cycling, distance: true, speed: .cycling),
        C("带娃 / 遛狗", .daily, 3.0, .walking),
        C("园艺", .daily, 3.8, .other)
    ] + added + addedByPart + healthActivities

    static func byCategory(_ c: ExerciseCategory) -> [Exercise] { all.filter { $0.category == c } }
    /// 动作库里某一类的内置动作（旧的「球类」并进「有氧」）
    static func byPart(_ p: BodyPart) -> [Exercise] { all.filter { $0.libraryPart == p } }

    static let healthPreferred: [HKWorkoutActivityType: String] = [.crossCountrySkiing: "越野滑雪"]

    /// 从"健康"导入的体能训练类型 → 本地名称与 MET
    static func fromHealth(_ type: HKWorkoutActivityType) -> Exercise {
        if type == .traditionalStrengthTraining || type == .functionalStrengthTraining {
            return named("力量训练（综合）")!
        }
        // 同一类型有多个动作时，「健康」导入优先用的那个（滑雪机和越野滑雪都记为越野滑雪）
        if let n = healthPreferred[type], let e = named(n) { return e }
        if type != .other, let match = all.first(where: { $0.healthType == type }) { return match }
        return Exercise(name: "其他运动", category: .cardio, met: 4.0, healthType: type)
    }
}

// MARK: - 补充动作、别名、单侧动作

extension ExerciseLibrary {
    /// 补充的动作（训练模板和常见动作库里有、原来没有的）
    static let added: [Exercise] = [
        // 热身
        Exercise(name: "弹力带肩部热身拉伸", category: .flexibility, met: 2.8, healthType: .preparationAndRecovery,
                 bodyPart: .warmup, equipment: .band, recordType: .time, builtinMuscles: [.shoulders, .traps]),

        // 胸：杠铃 / 史密斯
        S("杠铃片夹胸", .chest, .barbell, 3.5, [.chest, .shoulders]),
        S("上斜史密斯卧推", .chest, .smith, 5.0, [.chest, .shoulders, .triceps]),
        S("下斜史密斯卧推", .chest, .smith, 5.0, [.chest, .triceps]),
        // 胸：哑铃
        S("下斜哑铃卧推", .chest, .dumbbell, 5.0, [.chest, .triceps]),
        S("哑铃地板卧推", .chest, .dumbbell, 4.5, [.chest, .triceps]),
        S("哑铃挤压式卧推", .chest, .dumbbell, 4.5, [.chest, .triceps]),
        S("上斜哑铃飞鸟", .chest, .dumbbell, 3.5, [.chest, .shoulders]),
        S("下斜哑铃飞鸟", .chest, .dumbbell, 3.5, [.chest, .shoulders]),
        S("哑铃低位飞鸟", .chest, .dumbbell, 3.5, [.chest, .shoulders]),
        S("仰卧屈臂上拉", .chest, .dumbbell, 3.5, [.chest, .lats, .triceps]),
        // 胸：壶铃
        S("壶铃地板卧推", .chest, .kettlebell, 4.5, [.chest, .triceps]),
        S("壶铃地板飞鸟", .chest, .kettlebell, 3.5, [.chest, .shoulders]),
        // 胸：绳索
        // 胸：器械 / 悍马机
        S("上斜器械推胸", .chest, .machine, 4.5, [.chest, .shoulders, .triceps]),
        S("悍马机推胸", .chest, .plateLoaded, 4.5, [.chest, .triceps, .shoulders]),
        S("上斜悍马机推胸", .chest, .plateLoaded, 4.5, [.chest, .shoulders, .triceps]),
        S("下斜悍马机推胸", .chest, .plateLoaded, 4.5, [.chest, .triceps]),
        S("器械坐姿下夹胸", .chest, .machine, 4.5, [.chest, .triceps]),
        S("辅助双杠臂屈伸", .chest, .machine, 4.5, [.chest, .triceps, .shoulders]),
        // 胸：弹力带
        S("弹力带夹胸", .chest, .band, 3.5, [.chest, .shoulders], .reps),
        S("弹力带推胸", .chest, .band, 3.5, [.chest, .triceps, .shoulders], .reps),
        S("弹力带俯卧撑", .chest, .band, 4.0, [.chest, .triceps, .shoulders, .abs], .reps),
        // 胸：自重
        S("负重俯卧撑", .chest, .bodyweight, 4.5, [.chest, .triceps, .shoulders, .abs], .weightReps),
        S("负重双杠臂屈伸", .chest, .bodyweight, 6.0, [.chest, .triceps, .shoulders], .weightReps),
        S("跪姿俯卧撑", .chest, .bodyweight, 3.0, [.chest, .triceps, .shoulders]),
        S("靠墙俯卧撑", .chest, .bodyweight, 2.8, [.chest, .triceps]),
        S("下斜俯卧撑", .chest, .bodyweight, 4.0, [.chest, .shoulders, .triceps]),
        S("深度俯卧撑", .chest, .bodyweight, 4.0, [.chest, .triceps, .shoulders]),
        S("鼓掌俯卧撑", .chest, .bodyweight, 8.0, [.chest, .triceps, .shoulders]),
        S("单手俯卧撑", .chest, .bodyweight, 5.0, [.chest, .triceps, .abs, .obliques]),
        S("射手俯卧撑", .chest, .bodyweight, 4.5, [.chest, .triceps, .shoulders]),
        S("侧姿俯卧撑", .arms, .bodyweight, 3.0, [.triceps, .chest]),   // 主要练肱三头
        S("触肩俯卧撑", .chest, .bodyweight, 4.0, [.chest, .abs, .shoulders, .obliques]),
        S("伪俄挺俯卧撑", .shoulders, .bodyweight, 5.0, [.shoulders, .chest, .triceps, .abs]),   // 主要练肩
        S("眼镜蛇俯卧撑", .chest, .bodyweight, 4.5, [.chest, .shoulders, .triceps]),
        S("地板飞鸟", .chest, .bodyweight, 4.0, [.chest, .shoulders, .abs]),
        S("吊环俯卧撑", .chest, .trx, 4.5, [.chest, .triceps, .abs]),
        S("吊环夹胸", .chest, .trx, 4.5, [.chest, .shoulders, .abs]),
        S("吊环臂屈伸", .chest, .trx, 7.0, [.chest, .triceps, .shoulders]),

        // 背：杠铃 / 史密斯
        S("潘德雷划船", .back, .barbell, 6.0, [.lats, .traps, .biceps, .lowerBack]),
        S("海豹划船", .back, .barbell, 5.0, [.lats, .traps, .biceps]),
        S("单臂地雷杆划船", .back, .barbell, 5.0, [.lats, .traps, .biceps]),
        S("史密斯划船", .back, .smith, 5.0, [.lats, .traps, .biceps]),
        // 背：哑铃 / 壶铃
        S("俯身哑铃划船", .back, .dumbbell, 5.0, [.lats, .traps, .biceps, .lowerBack]),
        S("俯卧哑铃划船", .back, .dumbbell, 4.5, [.lats, .traps, .biceps]),
        S("俯卧撑划船", .back, .dumbbell, 6.0, [.lats, .abs, .shoulders, .chest]),
        S("壶铃单臂划船", .back, .kettlebell, 5.0, [.lats, .traps, .biceps]),
        S("俯身壶铃划船", .back, .kettlebell, 5.0, [.lats, .traps, .biceps, .lowerBack]),
        // 背：绳索
        S("绳索俯身划船", .back, .cable, 5.0, [.lats, .traps, .biceps, .lowerBack]),
        // 背：器械 / 悍马机
        S("悍马机划船", .back, .plateLoaded, 4.5, [.lats, .traps, .biceps]),
        S("器械高位划船", .back, .machine, 4.5, [.lats, .traps, .biceps]),
        S("器械下拉", .back, .machine, 4.5, [.lats, .biceps]),
        S("器械直臂下拉", .back, .machine, 3.5, [.lats]),
        S("器械背屈伸", .back, .machine, 3.5, [.lowerBack, .glutes]),
        // 背：TRX / 弹力带
        S("TRX 划船", .back, .trx, 4.0, [.lats, .traps, .biceps, .abs]),
        S("TRX 下拉", .back, .trx, 4.0, [.lats, .biceps, .abs]),
        S("弹力带划船", .back, .band, 3.5, [.lats, .traps, .biceps], .reps),
        S("弹力带下拉", .back, .band, 3.5, [.lats, .biceps], .reps),
        S("弹力带早安式", .legs, .band, 3.5, [.hamstrings, .glutes, .lowerBack], .reps),
        // 背：自重
        S("双力臂", .back, .bodyweight, 8.0, [.lats, .chest, .triceps, .biceps]),
        S("负重引体向上", .back, .bodyweight, 8.0, [.lats, .biceps, .forearms], .weightReps),
        S("反向挺身", .glutes, .bodyweight, 3.5, [.glutes, .lowerBack, .hamstrings]),
        S("毛巾划船", .back, .bodyweight, 3.0, [.lats, .traps, .biceps]),
        S("肩胛屈伸", .back, .bodyweight, 2.8, [.traps, .lats]),
        C("背部拉伸", .flexibility, 2.3, .flexibility),
        // 肩
        S("派克俯卧撑", .shoulders, .bodyweight, 4.5, [.shoulders, .triceps]),
        S("吊环反向飞鸟", .shoulders, .trx, 4.0, [.shoulders, .traps]),
        S("单边绳索侧拉", .shoulders, .cable, 3.5, [.shoulders, .traps]),
        // 手臂
        S("单臂牧师凳弯举", .arms, .dumbbell, 3.5, [.biceps]),
        S("凳上臂屈伸", .arms, .bodyweight, 4.0, [.triceps, .chest, .shoulders]),
        // 核心
        S("Pallof 推", .core, .band, 3.0, [.obliques, .abs], .reps),
    ]

    /// 默认左右分开记录的内置动作（名字里带「单臂 / 单腿 / 单边…」的会自动识别，不必列在这里）
    static let unilateralNames: Set<String> = [
        "保加利亚分腿蹲", "哑铃划船", "绳索侧平举", "集中弯举", "侧平板支撑", "绳索后踢腿", "驴踢腿", "蚌式开合",
        "土耳其起立", "射手俯卧撑", "侧姿俯卧撑", "Pallof 推",
    ]
}
