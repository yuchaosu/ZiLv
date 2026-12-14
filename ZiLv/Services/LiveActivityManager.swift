import Foundation
import ActivityKit
import SwiftData

/// 锁屏 / 灵动岛实时活动：训练进行中显示当前动作、组数、休息倒计时
@MainActor
enum LiveActivityManager {
    private static var current: Activity<WorkoutActivityAttributes>?
    private static var lastState: WorkoutActivityAttributes.ContentState?

    static var enabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    /// 已结束的训练：结束过程是异步的（要等健康数据、保存记录），期间界面还会刷新，
    /// 不能让这些迟到的刷新重新弹出一个锁屏实时活动
    private static var finishedIDs: Set<String> = []

    static func update(id: String? = nil, title: String, state: WorkoutActivityAttributes.ContentState) {
        guard enabled, state != lastState else { return }
        if let id, finishedIDs.contains(id) { return }
        lastState = state
        let content = ActivityContent(state: state, staleDate: nil)
        if let a = current, a.activityState == .active {
            Task { await a.update(content) }
        } else {
            current = try? Activity.request(attributes: WorkoutActivityAttributes(title: title), content: content, pushType: nil)
        }
    }

    /// 结束锁屏 / 灵动岛实时活动。把本 App 所有的实时活动都结束掉，
    /// 包括 App 被关闭重开后内存里已经找不到的那个
    static func end(id: String? = nil) {
        if let id { finishedIDs.insert(id) }
        current = nil
        lastState = nil
        let all = Activity<WorkoutActivityAttributes>.activities
        Task { for a in all { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    /// 回到前台 / 启动时调用：清掉残留的实时活动。
    /// 本进程里正在用的（current）一定保留；App 被关掉重开、训练还在进行时接管一个接着用，其余都结束
    static func endOrphans(trainingInProgress: Bool) {
        var all = Activity<WorkoutActivityAttributes>.activities
        if current == nil, trainingInProgress, let first = all.first(where: { $0.activityState == .active }) {
            current = first
        }
        all.removeAll { $0.id == current?.id }
        guard !all.isEmpty else { return }
        Task { for a in all { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    /// iPhone 力量训练的状态
    static func strengthState(_ exercises: [SessionExercise], startedAt: Date, restEnd: Date?,
                              sideSwitch: Bool = false) -> WorkoutActivityAttributes.ContentState {
        let (c, cs) = PhoneSessionBridge.current(exercises)
        let total = exercises.reduce(0) { $0 + $1.sets.count }
        let done = exercises.reduce(0) { $0 + $1.sets.filter(\.done).count }
        var line1 = "训练完成，记得结束"
        var line2 = "\(done) 组"
        if exercises.indices.contains(c), exercises[c].sets.indices.contains(cs), done < total {
            let e = exercises[c]
            // 逐边：标出正在做哪一侧
            let side = e.sideMode == .sideBySide && e.recordType != .distanceTime ? (e.sets[cs].leftDone == true ? " · 右侧" : " · 左侧") : ""
            line1 = "\(e.displayName) · 第 \(cs + 1)/\(e.sets.count) 组" + side
            line2 = e.summary(e.sets[cs]) + " · 共完成 \(done)/\(total) 组"
        }
        return .init(kind: "strength", line1: line1, line2: line2, restEnd: restEnd, startedAt: startedAt,
                     progress: total > 0 ? Double(done) / Double(total) : 0,
                     restLabel: sideSwitch && restEnd != nil ? SideSwitch.title : nil)
    }
}

/// 今天的摘要：发给手表（表盘复杂功能）
@MainActor
enum TodaySummary {
    @MainActor
    static func make(_ context: ModelContext, now: Date = .now) -> TodaySnapshot? {
        guard let profile = (try? context.fetch(FetchDescriptor<UserProfile>()))?.first else { return nil }
        let start = Calendar.current.startOfDay(for: now)
        let foods = (try? context.fetch(FetchDescriptor<FoodEntry>(predicate: #Predicate { $0.date >= start }))) ?? []
        let workouts = (try? context.fetch(FetchDescriptor<WorkoutRecord>(predicate: #Predicate { $0.date >= start }))) ?? []
        let dietDay = DietPlanner.day(for: profile, on: now)
        let t = dietDay.targets
        let counts = UserDefaults.standard.object(forKey: "ring_counts_exercise") as? Bool ?? true
        let bonus = ActivityEnergy.todayBonus(profile: profile, workouts: workouts,
                                              samples: HealthKitManager.shared.todayEnergySamples, date: now)
        let budget = t.calories + (counts ? workouts.reduce(0) { $0 + $1.calories } + bonus : 0)
        let intake = foods.reduce(0) { $0 + $1.calories }
        let plan = ((try? context.fetch(FetchDescriptor<WorkoutPlan>(predicate: #Predicate { $0.isActive }))) ?? [])
            .max { $0.createdAt < $1.createdAt }
        let day = plan?.day(for: now)
        var snap = TodaySnapshot(date: now, remainingKcal: budget - intake, budgetKcal: budget, intakeKcal: intake,
                                 proteinG: foods.reduce(0) { $0 + $1.protein }, proteinTargetG: t.protein,
                                 workoutTitle: (day?.isRest ?? true) ? nil : day?.title)
        // 饮食模式（借用已有的「今天」摘要同步到手表表盘）
        switch dietDay.mode {
        case .timeRestricted:
            switch profile.dietSettings.window.state(at: now) {
            case .eating(let end): snap.windowEnd = end; snap.dietLine = "\(profile.fastingSchedule.title) 进食中"
            case .fasting(let open): snap.windowOpen = open; snap.dietLine = "\(profile.fastingSchedule.title) 断食中"
            }
        case .fiveTwo, .alternateDay, .carbCycling:
            snap.dietLine = dietDay.mode.title + " · " + dietDay.kind.title
        case .lowCarb, .keto:
            snap.dietLine = "\(dietDay.mode.title) 碳水剩 \(Int(max(0, t.carbs - foods.reduce(0) { $0 + $1.carbs }))) 克"
        case .vlcd:
            if case .active(let d, let total) = VLCDPlan.status(start: profile.vlcdStartDate, plannedWeeks: profile.vlcdPlannedWeeks, now: now) {
                snap.dietLine = "液断 第 \(d)/\(total) 天"
            }
        default: break
        }
        return snap
    }
}
