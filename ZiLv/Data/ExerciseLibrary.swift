import Foundation
import HealthKit

enum SpeedModel: String, Codable { case none, running, walking, cycling }

/// 训练部位（动作库的一级分类）
enum BodyPart: String, Codable, CaseIterable, Identifiable {
    case chest, back, shoulders, legs, glutes, arms, core, fullBody, cardio, sports, flexibility, daily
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
        case .fullBody: return "全身"
        case .cardio: return "有氧"
        case .sports: return "球类"
        case .flexibility: return "拉伸/身心"
        case .daily: return "日常"
        }
    }
    var isStrength: Bool { [.chest, .back, .shoulders, .legs, .glutes, .arms, .core, .fullBody].contains(self) }
}

enum Equipment: String, Codable, CaseIterable, Identifiable {
    case barbell, dumbbell, machine, plateLoaded, cable, smith, kettlebell, bodyweight, band, none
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

    var isStrength: Bool { category == .strength }
    var isCustom: Bool { custom != nil }
    /// 单侧动作：每组左右分开记录（保加利亚分腿蹲、单臂划船等）；自建动作按名字判断
    var isUnilateral: Bool { ExerciseLibrary.unilateralNames.contains(name) || UnilateralNames.matches(name) }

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
    let r = record ?? (eq == .bodyweight ? .reps : .weightReps)
    return Exercise(name: name, category: .strength, met: met, healthType: eq == .bodyweight ? .functionalStrengthTraining : hk,
                    bodyPart: part, equipment: eq, recordType: r, builtinMuscles: muscles)
}

/// 有氧/球类/柔韧/日常
private func C(_ name: String, _ cat: ExerciseCategory, _ met: Double, _ hk: HKWorkoutActivityType,
               distance: Bool = false, speed: SpeedModel = .none) -> Exercise {
    let part: BodyPart = [.cardio: .cardio, .ball: .sports, .flexibility: .flexibility, .daily: .daily][cat] ?? .cardio
    return Exercise(name: name, category: cat, met: met, healthType: hk, usesDistance: distance, speedModel: speed,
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
        C("骑行（户外）", .cardio, 7.5, .cycling, distance: true, speed: .cycling),
        C("动感单车", .cardio, 8.5, .cycling),
        C("椭圆机", .cardio, 5.0, .elliptical),
        C("划船机", .cardio, 7.0, .rowing, distance: true),
        C("爬楼梯 / 楼梯机", .cardio, 9.0, .stairClimbing),
        C("跳绳", .cardio, 11.0, .jumpRope),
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
        S("钻石俯卧撑", .chest, .bodyweight, 4.0, [.triceps, .chest]),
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
        S("髋内收机", .glutes, .machine, 3.0, [.quads]),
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
        C("拳击 / 搏击", .flexibility, 7.8, .boxing),

        // 日常
        C("家务", .daily, 3.3, .other),
        C("通勤骑车", .daily, 6.8, .cycling, distance: true, speed: .cycling),
        C("带娃 / 遛狗", .daily, 3.0, .walking),
        C("园艺", .daily, 3.8, .other)
    ] + added

    private static let index: [String: Exercise] = Dictionary(all.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })

    /// 按名字找动作；别名（其他 App / 训练模板里的叫法）返回对应的标准动作
    static func named(_ name: String) -> Exercise? { index[name] ?? aliases[name].flatMap { index[$0] } }

    /// 别名 → 标准名
    static func canonicalName(_ name: String) -> String { index[name] != nil ? name : (aliases[name] ?? name) }

    /// 某个动作的全部别名（用于搜索）
    static let aliasesByName: [String: [String]] = Dictionary(grouping: aliases.keys, by: { aliases[$0]! })

    /// 搜索：名字或任一别名包含关键词
    static func matches(_ e: Exercise, query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return true }
        let norm: (String) -> String = { $0.lowercased().replacingOccurrences(of: " ", with: "") }
        let nq = norm(q)
        return norm(e.name).contains(nq) || (aliasesByName[e.name] ?? []).contains { norm($0).contains(nq) }
    }

    static func byCategory(_ c: ExerciseCategory) -> [Exercise] { all.filter { $0.category == c } }
    static func byPart(_ p: BodyPart) -> [Exercise] { all.filter { $0.bodyPart == p } }

    /// 从"健康"导入的体能训练类型 → 本地名称与 MET
    static func fromHealth(_ type: HKWorkoutActivityType) -> Exercise {
        if type == .traditionalStrengthTraining || type == .functionalStrengthTraining {
            return named("力量训练（综合）")!
        }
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
                 bodyPart: .flexibility, equipment: .band, recordType: .time, builtinMuscles: [.shoulders, .traps]),

        // 胸：杠铃 / 史密斯
        S("暂停卧推", .chest, .barbell, 5.0, [.chest, .triceps, .shoulders]),
        S("宽距卧推", .chest, .barbell, 5.0, [.chest, .shoulders, .triceps]),
        S("抬腿卧推", .chest, .barbell, 5.0, [.chest, .triceps, .shoulders]),
        S("杠铃片夹胸", .chest, .barbell, 3.5, [.chest, .shoulders]),
        S("上斜史密斯卧推", .chest, .smith, 5.0, [.chest, .shoulders, .triceps]),
        S("下斜史密斯卧推", .chest, .smith, 5.0, [.chest, .triceps]),
        // 胸：哑铃
        S("下斜哑铃卧推", .chest, .dumbbell, 5.0, [.chest, .triceps]),
        S("窄距哑铃卧推", .chest, .dumbbell, 5.0, [.chest, .triceps, .shoulders]),
        S("反手哑铃卧推", .chest, .dumbbell, 5.0, [.chest, .shoulders, .triceps]),
        S("锤式哑铃卧推", .chest, .dumbbell, 5.0, [.chest, .triceps, .shoulders]),
        S("哑铃地板卧推", .chest, .dumbbell, 4.5, [.chest, .triceps]),
        S("哑铃挤压式卧推", .chest, .dumbbell, 4.5, [.chest, .triceps]),
        S("上斜哑铃飞鸟", .chest, .dumbbell, 3.5, [.chest, .shoulders]),
        S("下斜哑铃飞鸟", .chest, .dumbbell, 3.5, [.chest, .shoulders]),
        S("哑铃低位飞鸟", .chest, .dumbbell, 3.5, [.chest, .shoulders]),
        S("仰卧屈臂上拉", .chest, .dumbbell, 3.5, [.chest, .lats, .triceps]),
        // 胸：壶铃
        S("壶铃地板卧推", .chest, .kettlebell, 4.5, [.chest, .triceps]),
        S("单臂壶铃地板卧推", .chest, .kettlebell, 4.5, [.chest, .triceps, .abs]),
        S("反手壶铃卧推", .chest, .kettlebell, 4.5, [.chest, .shoulders, .triceps]),
        S("壶铃地板飞鸟", .chest, .kettlebell, 3.5, [.chest, .shoulders]),
        // 胸：绳索
        S("平板绳索夹胸", .chest, .cable, 3.5, [.chest, .shoulders]),
        S("上斜绳索夹胸", .chest, .cable, 3.5, [.chest, .shoulders]),
        S("下斜绳索夹胸", .chest, .cable, 3.5, [.chest]),
        // 胸：器械 / 悍马机
        S("上斜器械推胸", .chest, .machine, 4.5, [.chest, .shoulders, .triceps]),
        S("单臂器械推胸", .chest, .machine, 4.5, [.chest, .triceps]),
        S("悍马机推胸", .chest, .plateLoaded, 4.5, [.chest, .triceps, .shoulders]),
        S("上斜悍马机推胸", .chest, .plateLoaded, 4.5, [.chest, .shoulders, .triceps]),
        S("下斜悍马机推胸", .chest, .plateLoaded, 4.5, [.chest, .triceps]),
        S("器械坐姿下夹胸", .chest, .machine, 4.5, [.chest, .triceps]),
        S("辅助双杠臂屈伸", .chest, .machine, 4.5, [.chest, .triceps, .shoulders]),
        // 胸：弹力带
        S("弹力带夹胸", .chest, .band, 3.5, [.chest, .shoulders], .reps),
        S("弹力带低位飞鸟", .chest, .band, 3.5, [.chest, .shoulders], .reps),
        S("弹力带推胸", .chest, .band, 3.5, [.chest, .triceps, .shoulders], .reps),
        S("弹力带上斜推胸", .chest, .band, 3.5, [.chest, .shoulders, .triceps], .reps),
        S("弹力带俯卧撑", .chest, .band, 4.0, [.chest, .triceps, .shoulders, .abs], .reps),
        // 胸：自重
        S("负重俯卧撑", .chest, .bodyweight, 4.5, [.chest, .triceps, .shoulders, .abs], .weightReps),
        S("负重双杠臂屈伸", .chest, .bodyweight, 6.0, [.chest, .triceps, .shoulders], .weightReps),
        S("跪姿俯卧撑", .chest, .bodyweight, 3.0, [.chest, .triceps, .shoulders]),
        S("靠墙俯卧撑", .chest, .bodyweight, 2.8, [.chest, .triceps]),
        S("宽距俯卧撑", .chest, .bodyweight, 3.8, [.chest, .shoulders]),
        S("窄距俯卧撑", .chest, .bodyweight, 3.8, [.triceps, .chest]),
        S("反手俯卧撑", .chest, .bodyweight, 3.8, [.chest, .biceps, .triceps]),
        S("下斜俯卧撑", .chest, .bodyweight, 4.0, [.chest, .shoulders, .triceps]),
        S("深度俯卧撑", .chest, .bodyweight, 4.0, [.chest, .triceps, .shoulders]),
        S("鼓掌俯卧撑", .chest, .bodyweight, 8.0, [.chest, .triceps, .shoulders]),
        S("单手俯卧撑", .chest, .bodyweight, 5.0, [.chest, .triceps, .abs, .obliques]),
        S("射手俯卧撑", .chest, .bodyweight, 4.5, [.chest, .triceps, .shoulders]),
        S("侧姿俯卧撑", .chest, .bodyweight, 3.0, [.triceps, .chest]),
        S("触肩俯卧撑", .chest, .bodyweight, 4.0, [.chest, .abs, .shoulders, .obliques]),
        S("伪俄挺俯卧撑", .chest, .bodyweight, 5.0, [.shoulders, .chest, .triceps, .abs]),
        S("眼镜蛇俯卧撑", .chest, .bodyweight, 4.5, [.chest, .shoulders, .triceps]),
        S("地板飞鸟", .chest, .bodyweight, 4.0, [.chest, .shoulders, .abs]),
        S("吊环俯卧撑", .chest, .bodyweight, 4.5, [.chest, .triceps, .abs]),
        S("吊环夹胸", .chest, .bodyweight, 4.5, [.chest, .shoulders, .abs]),
        S("吊环臂屈伸", .chest, .bodyweight, 7.0, [.chest, .triceps, .shoulders]),

        // 背：杠铃 / 史密斯
        S("反手杠铃划船", .back, .barbell, 6.0, [.lats, .traps, .biceps, .lowerBack]),
        S("潘德雷划船", .back, .barbell, 6.0, [.lats, .traps, .biceps, .lowerBack]),
        S("海豹划船", .back, .barbell, 5.0, [.lats, .traps, .biceps]),
        S("单臂地雷杆划船", .back, .barbell, 5.0, [.lats, .traps, .biceps]),
        S("半程硬拉", .back, .barbell, 6.0, [.lowerBack, .traps, .glutes, .hamstrings, .forearms]),
        S("史密斯划船", .back, .smith, 5.0, [.lats, .traps, .biceps]),
        // 背：哑铃 / 壶铃
        S("俯身哑铃划船", .back, .dumbbell, 5.0, [.lats, .traps, .biceps, .lowerBack]),
        S("俯卧哑铃划船", .back, .dumbbell, 4.5, [.lats, .traps, .biceps]),
        S("俯卧撑划船", .back, .dumbbell, 6.0, [.lats, .abs, .shoulders, .chest]),
        S("壶铃单臂划船", .back, .kettlebell, 5.0, [.lats, .traps, .biceps]),
        S("俯身壶铃划船", .back, .kettlebell, 5.0, [.lats, .traps, .biceps, .lowerBack]),
        // 背：绳索
        S("V把下拉", .back, .cable, 5.0, [.lats, .biceps]),
        S("颈后下拉", .back, .cable, 5.0, [.lats, .traps, .biceps]),
        S("单臂高位下拉", .back, .cable, 4.5, [.lats, .biceps]),
        S("单臂绳索划船", .back, .cable, 4.5, [.lats, .traps, .biceps]),
        S("绳索俯身划船", .back, .cable, 5.0, [.lats, .traps, .biceps, .lowerBack]),
        // 背：器械 / 悍马机
        S("悍马机划船", .back, .plateLoaded, 4.5, [.lats, .traps, .biceps]),
        S("器械高位划船", .back, .machine, 4.5, [.lats, .traps, .biceps]),
        S("器械下拉", .back, .machine, 4.5, [.lats, .biceps]),
        S("器械直臂下拉", .back, .machine, 3.5, [.lats]),
        S("单臂器械划船", .back, .machine, 4.5, [.lats, .traps, .biceps]),
        S("器械背屈伸", .back, .machine, 3.5, [.lowerBack, .glutes]),
        // 背：TRX / 弹力带
        S("TRX 划船", .back, .bodyweight, 4.0, [.lats, .traps, .biceps, .abs]),
        S("TRX 下拉", .back, .bodyweight, 4.0, [.lats, .biceps, .abs]),
        S("弹力带划船", .back, .band, 3.5, [.lats, .traps, .biceps], .reps),
        S("弹力带单臂划船", .back, .band, 3.5, [.lats, .traps, .biceps], .reps),
        S("弹力带下拉", .back, .band, 3.5, [.lats, .biceps], .reps),
        S("弹力带早安式", .legs, .band, 3.5, [.hamstrings, .glutes, .lowerBack], .reps),
        // 背：自重
        S("双力臂", .back, .bodyweight, 8.0, [.lats, .chest, .triceps, .biceps]),
        S("负重引体向上", .back, .bodyweight, 8.0, [.lats, .biceps, .forearms], .weightReps),
        S("反手引体向上", .back, .bodyweight, 8.0, [.lats, .biceps, .forearms]),
        S("对握引体向上", .back, .bodyweight, 8.0, [.lats, .biceps, .forearms]),
        S("反向挺身", .glutes, .bodyweight, 3.5, [.glutes, .lowerBack, .hamstrings]),
        S("毛巾划船", .back, .bodyweight, 3.0, [.lats, .traps, .biceps]),
        S("肩胛屈伸", .back, .bodyweight, 2.8, [.traps, .lats]),
        C("背部拉伸", .flexibility, 2.3, .flexibility),
        // 肩
        S("派克俯卧撑", .shoulders, .bodyweight, 4.5, [.shoulders, .triceps]),
        S("吊环反向飞鸟", .shoulders, .bodyweight, 4.0, [.shoulders, .traps]),
        S("单边绳索侧拉", .shoulders, .cable, 3.5, [.shoulders, .traps]),
        // 手臂
        S("单臂绳索下压", .arms, .cable, 3.5, [.triceps]),
        S("单臂牧师凳弯举", .arms, .dumbbell, 3.5, [.biceps]),
        S("凳上臂屈伸", .arms, .bodyweight, 4.0, [.triceps, .chest, .shoulders]),
        // 核心
        S("Pallof 推", .core, .band, 3.0, [.obliques, .abs], .reps),
    ]

    /// 别名 → 标准动作名（训练模板、其他 App 动作库里的叫法；同一动作的「版本 2」、握法微调等也归到一起）
    static let aliases: [String: String] = [
        // 训练模板里的叫法
        "椭圆机（计时）": "椭圆机", "杠铃卧推": "卧推", "平板卧推": "卧推", "哑铃推肩": "哑铃推举",
        "绳索侧平举（单边）": "绳索侧平举", "单臂绳索侧平举": "绳索侧平举", "单臂侧姿绳索下压": "单臂绳索下压",
        "宽距高位下拉": "高位下拉", "V-bar 下拉": "V把下拉", "V-bar下拉": "V把下拉", "窄距对握下拉": "V把下拉",
        "单臂哑铃划船": "哑铃划船", "坐姿单手牧师凳弯举": "单臂牧师凳弯举", "引体向上（辅助）": "辅助引体向上",
        "哑铃保加利亚蹲": "保加利亚分腿蹲", "保加利亚蹲": "保加利亚分腿蹲", "保加利亚单腿蹲": "保加利亚分腿蹲",
        "坐姿器械提踵": "坐姿提踵", "坐姿髋外展": "髋外展机", "坐姿髋内收": "髋内收机", "腿弯举": "坐姿腿弯举",
        "单边绳索侧平拉": "单边绳索侧拉",
        // 胸：杠铃
        "宽距杠铃卧推": "宽距卧推", "上斜杠铃卧推": "上斜卧推", "下斜杠铃卧推": "下斜卧推", "抬腿杠铃卧推": "抬腿卧推",
        // 胸：哑铃
        "平躺哑铃卧推": "哑铃卧推", "哑铃窄距卧推": "窄距哑铃卧推", "哑铃飞鸟": "飞鸟", "平躺哑铃飞鸟": "飞鸟",
        "健身球哑铃飞鸟": "飞鸟", "仰卧旋转屈臂上拉": "仰卧屈臂上拉", "哑铃仰卧上拉": "仰卧屈臂上拉",
        "上斜哑铃飞鸟（锤式）": "上斜哑铃飞鸟", "健身球上斜哑铃飞鸟": "上斜哑铃飞鸟", "哑铃下斜扭转飞鸟": "下斜哑铃飞鸟",
        "反手上斜哑铃卧推": "上斜哑铃卧推", "上斜哑铃锤式推举": "上斜哑铃卧推", "掌心向内上斜哑铃卧推": "上斜哑铃卧推",
        "哑铃卧推（锤式）": "锤式哑铃卧推", "仰卧哑铃锤式卧推_版本2": "锤式哑铃卧推",
        "地板哑铃卧推（锤式）": "哑铃地板卧推", "地板反手哑铃卧推": "哑铃地板卧推", "地板哑铃卧推": "哑铃地板卧推",
        // 胸：壶铃
        "地板交替壶铃卧推": "壶铃地板卧推", "平躺地板壶铃卧推": "壶铃地板卧推", "单臂地板壶铃卧推": "单臂壶铃地板卧推",
        "地板反手壶铃卧推": "反手壶铃卧推", "地板壶铃飞鸟": "壶铃地板飞鸟", "壶铃深度俯卧撑": "深度俯卧撑",
        // 胸：绳索
        "绳索十字夹胸": "绳索夹胸", "绳索飞鸟": "绳索夹胸", "绳索下斜飞鸟": "下斜绳索夹胸", "坐姿绳索向上夹胸": "上斜绳索夹胸",
        // 胸：悍马机 / 器械 / 史密斯
        "悍马机卧推": "悍马机推胸", "悍马机推胸（版本2）": "悍马机推胸", "悍马机推胸（版本3）": "悍马机推胸",
        "悍马多连杆卧推": "悍马机推胸", "塔式平板卧推": "悍马机推胸", "上斜悍马机推胸2": "上斜悍马机推胸",
        "塔式上斜卧推": "上斜悍马机推胸", "杠杆式上斜推胸": "上斜悍马机推胸", "下斜悍马机推胸（版本2）": "下斜悍马机推胸",
        "上斜悍马机飞鸟": "蝴蝶机夹胸", "侧身单边悍马机推胸": "单臂器械推胸", "单边悍马机推胸": "单臂器械推胸",
        "器械单臂胸推": "单臂器械推胸", "器械上斜单臂胸部推举": "单臂器械推胸",
        "史密斯机卧推": "史密斯卧推", "上斜史密斯机卧推": "上斜史密斯卧推", "下斜史密斯机卧推": "下斜史密斯卧推",
        "史密斯 V-bar 卧推": "史密斯卧推",
        "器械推胸（版本2）": "器械推胸", "器械推胸（版本3）": "器械推胸", "器械推胸（版本4）": "器械推胸",
        "器械胸部推举": "器械推胸", "对握式器械推胸": "器械推胸", "收拢式器械推胸": "器械推胸",
        "直立器械推胸": "器械推胸", "直立器械推胸（版本2）": "器械推胸",
        "蝴蝶机飞鸟": "蝴蝶机夹胸", "把手式蝴蝶机飞鸟": "蝴蝶机夹胸", "蝴蝶机夹胸（版本2）": "蝴蝶机夹胸", "杠杆夹胸": "蝴蝶机夹胸",
        "站姿器械下夹": "器械坐姿下夹胸", "双杠臂屈伸（辅助）": "辅助双杠臂屈伸", "辅助器下压（含胸）": "辅助双杠臂屈伸",
        // 胸：弹力带
        "弹力绳-十字飞鸟": "弹力带夹胸", "弹力绳-高位飞鸟": "弹力带夹胸", "弹力带站姿高位飞鸟": "弹力带夹胸",
        "弹力绳-低位飞鸟": "弹力带低位飞鸟", "弹力绳-前推": "弹力带推胸", "弹力带-坐姿前推": "弹力带推胸",
        "弹力绳-卧推": "弹力带推胸", "弹力绳-上推": "弹力带上斜推胸", "弹力绳-阻力俯卧撑": "弹力带俯卧撑",
        "弹力带pallof推": "Pallof 推", "弹力带 Pallof 推": "Pallof 推", "抗旋转推": "Pallof 推",
        // 胸：自重
        "双杠臂屈伸（负重）": "负重双杠臂屈伸", "俯卧撑（负重）": "负重俯卧撑", "反手俯卧撑（负重）": "负重俯卧撑",
        "下斜俯卧撑（负重）": "负重俯卧撑", "臂屈伸式俯卧撑（负重）": "负重俯卧撑", "地板飞鸟（负重）": "地板飞鸟",
        "地板飞鸟（中难度）": "地板飞鸟", "臂屈伸式俯卧撑": "窄距俯卧撑", "上台阶俯卧撑": "深度俯卧撑",
        "俯卧撑-把柄": "俯卧撑", "俯卧撑_支撑球": "俯卧撑", "俯卧撑进阶推展_胸部训练": "俯卧撑",
        "窄距跪姿俯卧撑": "跪姿俯卧撑", "跪姿俯卧撑接婴儿式": "跪姿俯卧撑", "跪姿旋转俯卧撑": "跪姿俯卧撑",
        "跪姿俯卧撑划船": "跪姿俯卧撑", "墙式俯卧撑_进阶版": "靠墙俯卧撑", "墙式俯卧撑": "靠墙俯卧撑",
        "靠墙下斜俯卧撑": "下斜俯卧撑", "箱上跪姿下斜俯卧撑": "下斜俯卧撑", "吊环下斜俯卧撑": "下斜俯卧撑",
        "单侧射手俯卧撑": "射手俯卧撑", "派克转眼镜蛇俯卧撑": "眼镜蛇俯卧撑", "伪俄式挺身俯卧撑": "伪俄挺俯卧撑",
        "下斜凳交替触肩俯卧撑": "触肩俯卧撑", "上斜触肩俯卧撑": "触肩俯卧撑", "凳上派克式俯卧撑_版本2": "派克俯卧撑",
        "吊环反身俯卧撑": "吊环俯卧撑", "吊环俯卧撑转侧平板": "吊环俯卧撑", "吊环双杠臂屈伸": "吊环臂屈伸",
        "椅子双臂臂屈伸": "凳上臂屈伸", "仰卧泡沫轴开胸放松": "泡沫轴放松",
        // 背：杠铃 / 史密斯
        "地雷杆单手划船": "单臂地雷杆划船", "海豹杠铃划船": "海豹划船", "俯卧杠铃划船": "海豹划船",
        "俯卧杠铃反手划船": "海豹划船", "海豹器械划船": "海豹划船", "T杆划船（窄）": "T杠划船", "T杆划船（宽）": "T杠划船",
        "反向T杆划船": "T杠划船", "俯卧T-bar划船": "T杠划船", "俯卧 T-bar 划船": "T杠划船", "史密斯反手划船": "史密斯划船",
        "架上拉": "半程硬拉", "T杆划船": "T杠划船",
        // 背：哑铃 / 壶铃
        "哑铃靠背屈臂上拉": "仰卧屈臂上拉", "平躺哑铃过头拉": "仰卧屈臂上拉", "平凳仰卧壶铃直臂上拉": "仰卧屈臂上拉",
        "单腿臀桥壶铃直臂上拉": "仰卧屈臂上拉", "仰卧屈膝壶铃直臂上拉": "仰卧屈臂上拉",
        "哑铃划船（手扶）": "哑铃划船", "站姿哑铃划船": "俯身哑铃划船", "站姿旋转划船": "俯身哑铃划船",
        "哑铃反握划船": "俯身哑铃划船", "俯卧哑铃划船（锤式）": "俯卧哑铃划船", "俯卧反手哑铃划船": "俯卧哑铃划船",
        "上斜俯卧划船": "俯卧哑铃划船", "哑铃上斜仰卧耸肩": "哑铃耸肩",
        "哑铃俯身划船_平板支撑式": "俯卧撑划船", "哑铃俯卧撑划船": "俯卧撑划船", "壶铃交替叛逆划船": "俯卧撑划船",
        "叛逆划船": "俯卧撑划船", "单臂支撑壶铃划船": "壶铃单臂划船", "单臂支撑壶铃后束划船": "壶铃单臂划船",
        "俯身交替转体壶铃划船": "俯身壶铃划船", "俯身交替壶铃划船": "俯身壶铃划船", "俯身双臂壶铃划船": "俯身壶铃划船",
        // 背：绳索
        "窄距下拉": "高位下拉", "窄距正手下拉": "高位下拉", "坐姿绳索双边下拉": "高位下拉", "绳索高位下拉": "高位下拉",
        "站姿绳索高位下拉": "高位下拉", "窄握把手下拉": "V把下拉", "对握高位下拉": "V把下拉",
        "窄握反手下拉": "反握高位下拉", "宽握反手下拉": "反握高位下拉", "反握器械高位下拉": "反握高位下拉",
        "绳索直臂下压": "直臂下压", "铁杆直臂下压": "直臂下压", "绳索直臂下拉II": "直臂下压", "弹力绳-直臂下拉": "直臂下压",
        "拉杆坐姿划船(宽握)": "坐姿划船", "拉杆坐姿划船（宽握）": "坐姿划船", "对握坐姿划船_中距": "坐姿划船",
        "拉杆坐姿划船(窄握)": "坐姿划船", "拉杆坐姿划船（窄握）": "坐姿划船", "坐姿拉杆反手划船": "坐姿划船",
        "V-bar划船": "坐姿划船", "竖直坐姿绳索划船": "坐姿划船", "绳索直背坐姿划船": "坐姿划船",
        "绳索坐姿划船（单手）": "单臂绳索划船", "坐姿单手划船": "单臂绳索划船", "绳索站姿旋转划船": "单臂绳索划船",
        "绳索单边俯身划船": "单臂绳索划船", "单手下拉": "单臂高位下拉", "坐地单手反握下拉": "单臂高位下拉",
        "弹力绳-单手下拉": "单臂高位下拉", "单手悍马机下拉": "单臂高位下拉",
        "正手绳索俯身划船": "绳索俯身划船", "反手绳索俯身划船": "绳索俯身划船",
        // 背：悍马机 / 器械
        "悍马机划船(v1)": "悍马机划船", "悍马机划船（版本2）": "悍马机划船", "反握式悍马划船": "悍马机划船",
        "悍马俯身划船": "悍马机划船", "支撑式悍马俯身划船": "悍马机划船", "挂片器划船": "悍马机划船", "轨道划船器划船": "悍马机划船",
        "分动式高位划船": "器械高位划船", "分动式高位划船2": "器械高位划船", "分动式高位划船3": "器械高位划船",
        "悍马机正手下拉": "器械下拉", "悍马机下拉（版本2）": "器械下拉", "器械下拉（版本2）": "器械下拉",
        "悍马机大剪刀": "器械直臂下拉", "器械大剪刀": "器械直臂下拉", "悍马机-鹦鹉螺": "器械直臂下拉",
        "单边大剪刀划船": "单臂器械划船", "单手坐姿悍马机划船": "单臂器械划船", "单手悍马机划船": "单臂器械划船",
        "单手支撑式悍马俯身划船": "单臂器械划船", "器械划船1": "器械划船", "器械划船2": "器械划船",
        "器械坐姿划船": "器械划船", "杠杆式坐姿划船": "器械划船", "器械绳索划船": "器械划船",
        "坐姿器械背屈伸": "器械背屈伸", "窄距引体向上（辅助）": "辅助引体向上", "凳上辅助引体向上": "辅助引体向上",
        "弹力带辅助引体向上": "辅助引体向上", "坐姿等长引体": "辅助引体向上",
        // 背：TRX / 弹力带
        "TRX-坐姿下拉": "TRX 下拉", "TRX-坐姿下拉（负重）": "TRX 下拉", "TRX-水平划船": "TRX 划船",
        "TRX-水平划船（中难度）": "TRX 划船", "TRX-水平划船（负重）": "TRX 划船", "悬带反握划船": "TRX 划船",
        "弹力带上斜凳反向挺身": "反向挺身", "上斜凳反向挺身": "反向挺身",
        "弹力绳-俯身划船": "弹力带划船", "弹力绳-坐姿划船": "弹力带划船", "弹力带坐姿划船": "弹力带划船",
        "跪姿弹力带划船": "弹力带划船", "弹力绳-坐姿直立划船": "弹力带划船", "弹力绳-站姿直立划船": "弹力带划船",
        "弹力绳-单手划船": "弹力带单臂划船", "弹力带单臂扭转坐姿划船": "弹力带单臂划船",
        "弹力绳-跪姿下拉": "弹力带下拉", "弹力绳-反手下拉": "弹力带下拉", "弹力绳-高位下拉": "弹力带下拉",
        "弹力绳-反向早安": "弹力带早安式",
        // 背：自重
        "单杠双力臂": "双力臂", "引体向上(负重)": "负重引体向上", "引体向上（负重）": "负重引体向上",
        "反手引体向上（负重）": "负重引体向上", "窄距平行握引体向上_V把": "对握引体向上", "窄距引体向上": "引体向上",
        "肩宽握引体向上_中握距": "引体向上", "宽握颈后引体向上": "引体向上", "弹跳引体": "引体向上",
        "吊环引体向上": "引体向上", "反手吊环引体向上": "反手引体向上", "45度罗马椅反向挺身": "山羊挺身",
        "澳式引体": "反向划船", "椅子反身划船": "反向划船", "椅间屈膝反向划船": "反向划船", "椅间屈膝窄握反向引体": "反向划船",
        "吊环宽握反身划船": "反向划船", "吊环屈膝反身划船": "反向划船", "吊环膝触划船": "反向划船", "吊环高位划船": "反向划船",
        "平板手肘撑": "平板支撑",
        "毛巾超人划船": "毛巾划船", "毛巾滑动地面下拉": "毛巾划船", "屈膝仰卧地板划船": "毛巾划船",
        "坐姿毛巾划船": "毛巾划船", "俯身毛巾划船": "毛巾划船", "俯卧脉冲俯身划船": "毛巾划船",
        "猫式伸展": "背部拉伸", "脊柱拉伸": "背部拉伸", "跪姿背阔肌拉伸": "背部拉伸", "仰卧下背拉伸": "背部拉伸",
        "仰卧下背拉伸_屈膝": "背部拉伸", "背部胸肌拉伸": "背部拉伸", "自主辅助反向过顶拉伸": "背部拉伸",
    ]

    /// 默认左右分开记录的内置动作（名字里带「单臂 / 单腿 / 单边…」的会自动识别，不必列在这里）
    static let unilateralNames: Set<String> = [
        "保加利亚分腿蹲", "哑铃划船", "绳索侧平举", "集中弯举", "侧平板支撑", "绳索后踢腿", "驴踢腿", "蚌式开合",
        "土耳其起立", "射手俯卧撑", "侧姿俯卧撑", "Pallof 推",
    ]
}
