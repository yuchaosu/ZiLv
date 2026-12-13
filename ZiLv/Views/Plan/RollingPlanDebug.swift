#if DEBUG
import SwiftUI
import SwiftData

/// 调试截图：滚动计划示例（内存数据库，不动真实数据）。
/// `-debugScreen rollingtoday`：首页卡片；`rollingplan`：计划页；`rollingtravel`：出行中；`rollingsettings`：安排设置；
/// `rollingpast`：调整过去的日子；`customplan`：自定义计划编辑页；`rollingjoin`：接入现在的进度（刚生成的计划，本周有几条运动记录）
enum RollingPlanDemo {
    @MainActor static let container: ModelContainer = {
        let schema = Schema([UserProfile.self, FoodEntry.self, WorkoutRecord.self, WeightRecord.self, WorkoutPlan.self,
                             CustomFood.self, Recipe.self, RecipeBatch.self, CustomExercise.self, WorkoutSession.self,
                             BarPathSession.self, PeriodDay.self, OutdoorRoute.self, BodyMeasurement.self, ExerciseGroup.self])
        let c = try! ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        seed(c.mainContext, travelToday: false)
        return c
    }()

    @MainActor static let travelContainer: ModelContainer = {
        let schema = Schema([UserProfile.self, FoodEntry.self, WorkoutRecord.self, WeightRecord.self, WorkoutPlan.self,
                             CustomFood.self, Recipe.self, RecipeBatch.self, CustomExercise.self, WorkoutSession.self,
                             BarPathSession.self, PeriodDay.self, OutdoorRoute.self, BodyMeasurement.self, ExerciseGroup.self])
        let c = try! ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        seed(c.mainContext, travelToday: true)
        return c
    }()

    /// 刚生成的计划（还没有任何标记），本周前几天在别处练过：用来看「接入现在的进度」
    @MainActor static let joinContainer: ModelContainer = {
        let schema = Schema([UserProfile.self, FoodEntry.self, WorkoutRecord.self, WeightRecord.self, WorkoutPlan.self,
                             CustomFood.self, Recipe.self, RecipeBatch.self, CustomExercise.self, WorkoutSession.self,
                             BarPathSession.self, PeriodDay.self, OutdoorRoute.self, BodyMeasurement.self, ExerciseGroup.self])
        let c = try! ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = c.mainContext
        let profile = UserProfile()
        ctx.insert(profile)
        let plan = RollingPlanner.generate(options: PlanOptions(goal: .gainMuscle, experience: .intermediate, daysPerWeek: 6,
                                                                minutesPerSession: 60, hasGym: true),
                                           profile: profile, mode: .rolling,
                                           cardio: AddOnRule(kind: .cardio, frequency: .everyNDays, n: 1, placement: .afterStrength,
                                                             exerciseName: "椭圆机"))
        plan.title = "三分化 · 隔日有氧"
        var st = plan.rollingSettings
        st.restWeekdays = [5]   // 默认周六休息
        plan.rollingSettings = st
        ctx.insert(plan)
        let cal = Calendar.mondayFirst
        let monday = cal.dateInterval(of: .weekOfYear, for: .now)!.start
        for (offset, name, cat) in [(0, "杠铃卧推", ExerciseCategory.strength), (1, "引体向上", .strength), (3, "深蹲", .strength), (3, "椭圆机", .cardio)]
        where monday.adding(days: offset) < cal.startOfDay(for: .now) {
            ctx.insert(WorkoutRecord(date: monday.adding(days: offset).addingTimeInterval(18 * 3600), exerciseName: name, category: cat,
                                     durationMinutes: 45, met: 5, calories: 280))
        }
        try? ctx.save()
        return c
    }()

    @MainActor static func plan(in c: ModelContainer) -> WorkoutPlan? {
        try? c.mainContext.fetch(FetchDescriptor<WorkoutPlan>()).first
    }

    /// 三分化 + 隔日有氧 + 每周休 1 天：本周一推、周二拉、周三（浮动）休息、周四腿 + 有氧，下周二到周四出行
    @MainActor private static func seed(_ ctx: ModelContext, travelToday: Bool) {
        let profile = UserProfile()
        ctx.insert(profile)
        let plan = RollingPlanner.generate(options: PlanOptions(goal: .gainMuscle, experience: .intermediate, daysPerWeek: 6,
                                                                minutesPerSession: 60, hasGym: true),
                                           profile: profile, mode: .rolling,
                                           cardio: AddOnRule(kind: .cardio, frequency: .everyNDays, n: 1, placement: .afterStrength,
                                                             exerciseName: "椭圆机"))
        plan.title = "三分化 · 隔日有氧"
        let cal = Calendar.mondayFirst
        let today = cal.startOfDay(for: .now)
        let monday = cal.dateInterval(of: .weekOfYear, for: today)!.start
        var s = plan.rollingSettings
        s.cycleStart = monday.adding(days: -7)
        let nextMonday = monday.adding(days: 7)
        s.travel = travelToday
            ? [TravelRange(start: today.adding(days: -1), end: today.adding(days: 2), note: "上海")]
            : [TravelRange(start: nextMonday.adding(days: 1), end: nextMonday.adding(days: 3), note: "上海")]
        plan.rollingSettings = s
        plan.createdAt = monday.adding(days: -7)
        let cycle = plan.cycleDays
        let noon: (Date) -> Date = { $0.addingTimeInterval(12 * 3600) }
        // 上周一路练下来（周日休息）
        var events: [CycleEvent] = []
        for i in 0..<6 { events.append(CycleEvent(kind: .completed, date: noon(monday.adding(days: i - 7)), dayID: cycle[i % 3].id)) }
        // 本周：周一推、周二拉、周三休息、周四腿
        let thisWeek: [(Int, CycleEvent.Kind, Int?)] = [(0, .completed, 0), (1, .completed, 1), (2, .rest, nil), (3, .completed, 2)]
        for (offset, kind, idx) in thisWeek where monday.adding(days: offset) < today {
            events.append(CycleEvent(kind: kind, date: noon(monday.adding(days: offset)), dayID: idx.map { cycle[$0].id }))
        }
        plan.cycleEvents = events
        ctx.insert(plan)
        for e in events where e.kind == .completed {
            ctx.insert(WorkoutRecord(date: e.date, exerciseName: cycle.first { $0.id == e.dayID }?.title ?? "", category: .strength,
                                     durationMinutes: 60, met: 5, calories: 320))
        }
        // 有氧：上周一、三、五，本周周四
        for d in [monday.adding(days: -7), monday.adding(days: -5), monday.adding(days: -3), monday.adding(days: 3)] where d < today {
            ctx.insert(WorkoutRecord(date: noon(d).addingTimeInterval(3600), exerciseName: "椭圆机", category: .cardio,
                                     durationMinutes: 25, met: 5, calories: 200))
        }
        try? ctx.save()
    }
}

struct RollingDemoScreen: View {
    let screen: String
    let profile: UserProfile

    var body: some View {
        let c = screen == "rollingtravel" ? RollingPlanDemo.travelContainer
            : screen == "rollingjoin" ? RollingPlanDemo.joinContainer : RollingPlanDemo.container
        if let plan = RollingPlanDemo.plan(in: c) {
            Group {
                switch screen {
                case "rollingplan":
                    NavigationStack { PlanOverview(plan: plan, profile: profile).navigationTitle("训练计划").navigationBarTitleDisplayMode(.inline) }
                case "rollingsettings":
                    NavigationStack { RollingSettingsView(plan: plan) }
                case "rollingpast":
                    PastDaysEditorView(plan: plan)
                case "rollingjoin":
                    JoinProgressView(plan: plan)
                case "customplan":
                    CustomPlanEditorView(profile: profile) { _, _ in }
                default:
                    RollingTodayDemo(plan: plan, profile: profile)
                }
            }
            .modelContainer(c)
        }
    }
}

private struct RollingTodayDemo: View {
    let plan: WorkoutPlan
    let profile: UserProfile
    @Query(sort: \WorkoutRecord.date) private var records: [WorkoutRecord]

    var body: some View {
        NavigationStack {
            ScrollView {
                RollingTodayCard(plan: plan, profile: profile, records: records).padding(.horizontal)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("紫律")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
#endif
