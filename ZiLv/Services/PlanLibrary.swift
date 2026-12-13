import Foundation
import SwiftData

/// 已有的训练计划：可以有多个，只有「使用中」的那个驱动首页、手表和排程
@MainActor
enum PlanLibrary {
    /// 使用中的计划（多个都标了使用中时取最新的，兼容旧数据）
    static func active(in ctx: ModelContext) -> WorkoutPlan? {
        let list = (try? ctx.fetch(FetchDescriptor<WorkoutPlan>(predicate: #Predicate { $0.isActive }))) ?? []
        return list.max { $0.createdAt < $1.createdAt }
    }

    /// 设为使用中：其它计划都停用
    static func activate(_ plan: WorkoutPlan, in ctx: ModelContext) {
        for p in (try? ctx.fetch(FetchDescriptor<WorkoutPlan>())) ?? [] where p !== plan { p.isActive = false }
        plan.isActive = true
        commit(ctx)
    }

    /// 加入一个新计划（使用中时其它计划停用）
    static func add(_ plan: WorkoutPlan, activate: Bool, in ctx: ModelContext) {
        ctx.insert(plan)
        if activate {
            self.activate(plan, in: ctx)
        } else {
            plan.isActive = false
            commit(ctx)
        }
    }

    /// 删除计划；删的是使用中的计划时可指定改用哪个（nil = 暂不使用任何计划）
    static func delete(_ plan: WorkoutPlan, replacement: WorkoutPlan? = nil, in ctx: ModelContext) {
        let wasActive = plan.isActive
        ctx.delete(plan)
        if wasActive, let replacement, replacement !== plan {
            activate(replacement, in: ctx)
        } else {
            commit(ctx)
        }
    }

    /// 复制：内容和安排一样，记录（完成 / 休息等标记）不带过去，不设为使用中
    @discardableResult
    static func duplicate(_ plan: WorkoutPlan, in ctx: ModelContext) -> WorkoutPlan {
        let copy = WorkoutPlan(goal: plan.goal, title: plan.title + "（副本）", summary: plan.summary,
                               days: plan.days.map { d in var d = d; d.id = UUID(); return d })
        var s = plan.rollingSettings
        s.cycleStart = nil
        if plan.scheduleData != nil { copy.rollingSettings = s }
        copy.isActive = false
        ctx.insert(copy)
        commit(ctx)
        return copy
    }

    private static func commit(_ ctx: ModelContext) {
        try? ctx.save()
        WatchSync.shared.pushPlan(context: ctx)
    }
}

/// 自定义计划的起点模板
enum SplitTemplate: String, CaseIterable, Identifiable {
    case blank, ppl, upperLower, fullBody, fiveSplit
    var id: String { rawValue }
    var title: String {
        switch self {
        case .blank: return "空白"
        case .ppl: return "推拉腿"
        case .upperLower: return "上下肢"
        case .fullBody: return "全身"
        case .fiveSplit: return "五分化"
        }
    }
    var detail: String {
        switch self {
        case .blank: return "一个空的训练日，自己加动作"
        case .ppl: return "推 / 拉 / 腿，3 天循环"
        case .upperLower: return "上肢 / 下肢，2 天循环"
        case .fullBody: return "全身 A / B / C，3 天循环"
        case .fiveSplit: return "胸 / 背 / 腿 / 肩 / 手臂，5 天循环"
        }
    }
    /// 默认每周休息几天（滚动）
    var restBudget: Int {
        switch self {
        case .blank, .ppl: return 1
        case .upperLower, .fiveSplit: return 2
        case .fullBody: return 3
        }
    }
}

extension RollingPlanner {
    /// 模板的循环日（动作按个人资料里的经验 / 器械 / 时长生成，之后都能改）
    static func template(_ t: SplitTemplate, profile: UserProfile) -> [PlanDay] {
        func generated(_ goal: FitnessGoal, days: Int, level: ExperienceLevel) -> [PlanDay] {
            generate(options: PlanOptions(goal: goal, experience: level, daysPerWeek: days,
                                          minutesPerSession: profile.minutesPerSession, hasGym: profile.hasGymAccess),
                     profile: profile, mode: .rolling, cardio: AddOnRule(kind: .cardio)).cycleDays
        }
        let level = profile.experience == .beginner ? ExperienceLevel.intermediate : profile.experience
        let days: [PlanDay]
        switch t {
        case .blank:
            var d = PlanDay(weekdayIndex: 0, title: "训练日 A", focus: "", isRest: false, exercises: [])
            d.kind = .strength
            days = [d]
        case .ppl: days = generated(.gainMuscle, days: 6, level: level)
        case .upperLower: days = generated(.gainMuscle, days: 4, level: level)
        case .fullBody: days = generated(.gainMuscle, days: 3, level: .beginner)
        case .fiveSplit:
            let gym = profile.hasGymAccess
            let split: [(String, String, [String])] = [
                ("胸", "胸大肌、三角肌前束", gym ? ["卧推", "哑铃卧推", "飞鸟", "双杠臂屈伸"] : ["俯卧撑", "哑铃卧推"]),
                ("背", "背阔肌、斜方肌、竖脊肌", gym ? ["高位下拉", "坐姿划船", "杠铃划船", "引体向上"] : ["引体向上", "哑铃划船"]),
                ("腿", "股四头肌、臀腿后侧、小腿", gym ? ["深蹲", "罗马尼亚硬拉", "腿举", "提踵"] : ["深蹲", "保加利亚分腿蹲", "臀桥", "提踵"]),
                ("肩", "三角肌前中后束", gym ? ["推举", "侧平举", "面拉"] : ["哑铃推举", "侧平举"]),
                ("手臂", "肱二头肌、肱三头肌", ["二头弯举", "三头臂屈伸"]),
            ]
            days = split.enumerated().map { i, s in
                var d = PlanDay(weekdayIndex: i, title: s.0, focus: s.1, isRest: false,
                                exercises: s.2.compactMap { ExerciseLibrary.named($0).map { PlanExercise(from: $0) } })
                d.kind = .strength
                return d
            }
        }
        return renumber(days.map { d in var d = d; d.id = UUID(); return d })
    }
}
