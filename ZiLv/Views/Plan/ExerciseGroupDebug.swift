#if DEBUG
import SwiftUI
import SwiftData

/// 调试截图：动作组（内存数据库，不动真实数据）。
/// `-debugScreen groups`：列表；`groupedit`：编辑页；`groupday`：力量日详情里的动作组块；`groupdayedit`：训练日编辑页；
/// `groupsync`：保存时问同步（`groupsaveas` 另存为、`groupmode` 覆盖 / 另存为）
enum ExerciseGroupDemo {
    @MainActor static let container: ModelContainer = {
        let schema = Schema([UserProfile.self, FoodEntry.self, WorkoutRecord.self, WeightRecord.self, WorkoutPlan.self,
                             CustomFood.self, Recipe.self, RecipeBatch.self, CustomExercise.self, WorkoutSession.self,
                             BarPathSession.self, PeriodDay.self, OutdoorRoute.self, BodyMeasurement.self, ExerciseGroup.self])
        let c = try! ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        seed(c.mainContext)
        return c
    }()

    @MainActor private static func item(_ name: String, _ sets: Int, _ reps: String, _ rest: Int) -> PlanExercise {
        let e = ExerciseLibrary.named(name)!
        var pe = PlanExercise(name: e.name, categoryRaw: e.category.rawValue, met: e.met, sets: sets,
                              reps: reps, durationMinutes: 0, restSeconds: rest, tip: "")
        pe.recomputeStrengthMinutes()
        return pe
    }

    @MainActor private static func seed(_ ctx: ModelContext) {
        ctx.insert(UserProfile())
        let push = ExerciseGroup(name: "胸 · 推", note: "热身两组后开始", items: [
            item("卧推", 4, "6-8", 120), item("上斜哑铃卧推", 3, "8-10", 90), item("绳索夹胸", 3, "12-15", 60)])
        let core = ExerciseGroup(name: "核心收尾", items: [item("平板支撑", 3, "45 秒", 45), item("卷腹", 3, "15", 45)])
        let legs = ExerciseGroup(name: "腿 · 深蹲日", items: [item("深蹲", 5, "5", 180), item("罗马尼亚硬拉", 3, "8", 120)])
        [push, core, legs].forEach(ctx.insert)
        var mon = PlanDay(weekdayIndex: 0, title: "上肢推", focus: "胸、肩、三头", isRest: false,
                          exercises: [item("推举", 3, "8", 90)], kindRaw: DayKind.strength.rawValue)
        mon.appendGroup(push)
        mon.appendGroup(core)
        var thu = PlanDay(weekdayIndex: 3, title: "上肢推 B", focus: "", isRest: false, exercises: [], kindRaw: DayKind.strength.rawValue)
        thu.appendGroup(push)
        var days = (0..<7).map { PlanDay(weekdayIndex: $0, title: "休息日", focus: "", isRest: true, exercises: []) }
        days[0] = mon
        days[3] = thu
        days[2] = PlanDay(weekdayIndex: 2, title: "腿", focus: "", isRest: false, exercises: [], kindRaw: DayKind.strength.rawValue)
        days[2].appendGroup(legs)
        ctx.insert(WorkoutPlan(goal: .gainMuscle, title: "推拉腿", summary: "", days: days))
        try? ctx.save()
    }
}

struct ExerciseGroupDemoScreen: View {
    let screen: String
    var body: some View {
        Inner(screen: screen).modelContainer(ExerciseGroupDemo.container)
    }

    private struct Inner: View {
        let screen: String
        @Query private var profiles: [UserProfile]
        @Query(sort: \ExerciseGroup.createdAt) private var groups: [ExerciseGroup]
        @Query private var plans: [WorkoutPlan]

        var body: some View {
            if let profile = profiles.first, let plan = plans.first, let push = groups.first {
                let monday = plan.days.first { $0.weekdayIndex == 0 }!
                switch screen {
                case "groupedit", "groupsync", "groupmode", "groupsaveas":
                    ExerciseGroupEditorView(profile: profile, group: push)
                case "groupday":
                    NavigationStack { PlanDayDetailView(plan: plan, day: monday, date: .now, profile: profile) }
                case "groupdayedit":
                    PlanDayEditView(plan: plan, profile: profile, draft: monday)
                default:
                    NavigationStack { ExerciseGroupListView(profile: profile) }
                }
            }
        }
    }
}

/// 界面测试用（`-tourDataProbe YES`）：动作组条数和计划内容的校验和，检查引导没有改数据
struct GroupDataProbe: View {
    @Query private var groups: [ExerciseGroup]
    @Query private var plans: [WorkoutPlan]

    var body: some View {
        let sum = plans.reduce(0) { acc, p in p.daysData.reduce(acc) { $0 &* 31 &+ Int($1) } }
        Color.clear
            .frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityLabel("groups:\(groups.count) plans:\(plans.count) days:\(sum)")
            .accessibilityIdentifier("group-data-probe")
            .allowsHitTesting(false)
    }
}
#endif
