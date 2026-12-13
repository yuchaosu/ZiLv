#if DEBUG
import SwiftUI
import SwiftData

/// 调试截图：随时练（内存数据库，不动真实数据）。
/// `-debugScreen quickpick`：选动作；`quicksetup`：组数；`quicksession`：两组平板支撑进行中；`quickdone`：完成后训练页里的记录
enum QuickWorkoutDemo {
    @MainActor static let container: ModelContainer = {
        let schema = Schema([UserProfile.self, FoodEntry.self, WorkoutRecord.self, WeightRecord.self, WorkoutPlan.self,
                             CustomFood.self, Recipe.self, RecipeBatch.self, CustomExercise.self, WorkoutSession.self,
                             BarPathSession.self, PeriodDay.self, OutdoorRoute.self, BodyMeasurement.self, ExerciseGroup.self])
        let c = try! ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        seed(c.mainContext)
        return c
    }()

    static let quickTitle = QuickTraining.title(["平板支撑"])

    /// 历史：三天前两组平板支撑（60 秒、45 秒）和俯卧撑；五天前一场普通训练
    @MainActor private static func seed(_ ctx: ModelContext) {
        func done(_ start: Date, _ title: String, quick: Bool, _ ex: [SessionExercise]) {
            let s = WorkoutSession(title: title, exercises: ex, startedAt: start)
            s.endedAt = start.addingTimeInterval(15 * 60)
            s.isQuick = quick
            ctx.insert(s)
        }
        let plank = ExerciseLibrary.named("平板支撑")!
        let push = ExerciseLibrary.named("俯卧撑")!
        let squat = ExerciseLibrary.named("深蹲")!
        let d3 = Date.now.addingTimeInterval(-3 * 86400)
        done(d3, QuickTraining.title(["平板支撑", "俯卧撑"]), quick: true, [
            SessionExercise(exercise: plank, sets: [WorkoutSet(seconds: 60, done: true), WorkoutSet(seconds: 45, done: true)]),
            SessionExercise(exercise: push, sets: [WorkoutSet(reps: 15, done: true), WorkoutSet(reps: 12, done: true)]),
        ])
        done(Date.now.addingTimeInterval(-5 * 86400), "腿", quick: false, [
            SessionExercise(exercise: squat, sets: [WorkoutSet(weight: 80, reps: 8, done: true), WorkoutSet(weight: 80, reps: 8, done: true)]),
        ])
        try? ctx.save()
    }

    /// 进行中：两组平板支撑，第一组已完成，第二组带入上次的 45 秒
    @MainActor static func activeSession(_ ctx: ModelContext) -> WorkoutSession {
        if let s = try? ctx.fetch(FetchDescriptor<WorkoutSession>()).first(where: { $0.isActive }) { return s }
        let s = QuickWorkout.makeSession(exercise: ExerciseLibrary.named("平板支撑")!, sets: 2, startedAt: .now.addingTimeInterval(-3 * 60))
        var ex = s.exercises
        ex[0].sets[0].seconds = 62
        ex[0].sets[0].done = true
        s.exercises = ex
        ctx.insert(s)
        return s
    }

    /// 完成后：今天一场随时练 + 它的运动记录
    @MainActor static func finish(_ ctx: ModelContext) {
        guard (try? ctx.fetch(FetchDescriptor<WorkoutRecord>()))?.isEmpty ?? true else { return }
        let start = Date.now.addingTimeInterval(-6 * 60)
        let s = QuickWorkout.makeSession(exercise: ExerciseLibrary.named("平板支撑")!, sets: 2, startedAt: start)
        s.exercises = s.exercises.map { var e = $0; e.sets = [WorkoutSet(seconds: 62, done: true), WorkoutSet(seconds: 50, done: true)]; return e }
        s.endedAt = start.addingTimeInterval(5 * 60)
        ctx.insert(s)
        let r = WorkoutRecord(date: start, exerciseName: s.displayTitle, category: .strength, durationMinutes: 5, met: 3.8, calories: 24,
                              sets: 2, reps: 0, weightKg: 0, note: "平板支撑：62秒，50秒")
        r.sessionUID = s.uid
        ctx.insert(r)
        try? ctx.save()
    }
}

struct QuickDemoScreen: View {
    let screen: String
    let profile: UserProfile

    var body: some View {
        let c = QuickWorkoutDemo.container
        Group {
            switch screen {
            case "quicksetup":
                NavigationStack {
                    QuickSetupView(exercise: ExerciseLibrary.named("平板支撑")!,
                                   sessions: (try? c.mainContext.fetch(FetchDescriptor<WorkoutSession>())) ?? []) { _, _ in }
                }
            case "quicksession":
                SessionView(session: QuickWorkoutDemo.activeSession(c.mainContext), profile: profile)
            case "quickdone":
                let _ = QuickWorkoutDemo.finish(c.mainContext)
                WorkoutListView(profile: profile)
            default:
                QuickStartSheet(profile: profile) { _ in }
            }
        }
        .modelContainer(c)
    }
}
#endif
