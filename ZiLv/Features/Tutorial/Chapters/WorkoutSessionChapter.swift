import Foundation

extension TourChapter {
    /// 开始训练与记组：用一场示例训练（只在内存里，从不保存）走一遍真实的训练界面
    static func workoutSession(_ c: Context) -> TourChapter? {
        let s = "session"
        let back: [TourEvent: String] = [.close(s): "start"]
        return TourChapter(id: "workoutSession", title: "开始训练与记组", symbol: "dumbbell", steps: [
            TourStep("start", tab: 3, anchor: "training.start", "点「开始训练」", "先用一场示例训练",
                     .tap("training.openDemoSession"), onEnter: "training.showRecords"),
            TourStep("variant", anchor: "session.variant", "点这里换变体", "握法、角度都算同一动作",
                     .tap("session.demo.variant"), retreat: back),
            TourStep("unilateral", anchor: "session.more", "左右记录方式在⋯里选", "点一下试试「逐边」：左右分开记",
                     .tap("session.demo.unilateral"), retreat: back),
            TourStep("unit", anchor: "session.unit", "这里换 kg / lb", "每个动作分别记住", retreat: back),
            TourStep("addSet", anchor: "session.addSet", "点「加一组」", "多了可以「减一组」",
                     .tap("session.demo.addSet"), retreat: back),
            TourStep("fill", anchor: "session.firstSet", "每组填重量和次数", "上次的成绩会先填好", retreat: back),
            TourStep("done", anchor: "session.setDone", "做完一组点这里打勾", "试一下",
                     .tap("session.demo.setDone"), retreat: back),
            TourStep("rest", anchor: "session.rest", "自动开始组间休息", "可以 ±15 秒或跳过", .explore, retreat: back),
            TourStep("finish", anchor: "session.finish", "练完点「完成」", "引导中先不结束", .blocked, retreat: back),
            TourStep("close", anchor: "session.close", "点「收起」退出", "示例训练不会保存", .go(.close(s))),
        ])
            // 第一次打开这个功能时提示，从当前页面开始
            .triggered(by: .tab(3), startingAt: "start")
    }
}

/// 训练相关的示例数据：只在内存里，从不 `context.insert`
extension TourDemo {
    /// 示例训练的 uid 前缀：训练界面据此不连手表、不发通知、不开始实时记录、不保存
    static let sessionPrefix = "tour-demo-"

    static func isDemo(_ s: WorkoutSession) -> Bool { s.uid.hasPrefix(sessionPrefix) }

    private static func exercise(_ name: String, kg: Double, reps: Int, sets n: Int, done: Bool = false) -> SessionExercise {
        let e = ExerciseLibrary.named(name)!
        var ex = SessionExercise(exercise: e, sets: (0..<n).map { _ in WorkoutSet(weight: kg, reps: reps, done: done) })
        // 动作库默认的左右记录方式（不看用户按动作记住的，示例每次一样）
        ex.sideMode = e.defaultSideMode(variant: nil)
        return ex
    }

    private static func session(_ title: String, _ exercises: [SessionExercise], startedAt: Date = .now,
                                minutes: Double? = nil) -> WorkoutSession {
        let s = WorkoutSession(title: title, exercises: exercises, startedAt: startedAt)
        s.uid = sessionPrefix + UUID().uuidString
        if let minutes { s.endedAt = startedAt.addingTimeInterval(minutes * 60) }
        return s
    }

    /// 进行中的示例训练（每次新建，改了也不影响下次）
    static func liftSession() -> WorkoutSession {
        session("示例训练", [exercise("哑铃卧推", kg: 20, reps: 10, sets: 3),
                         exercise("坐姿划船", kg: 40, reps: 12, sets: 3)])
    }

    /// 已结束的示例训练（「训练记录与统计」里点开的那条）
    static func liftRecordSession() -> WorkoutSession {
        session("示例训练记录", [exercise("哑铃卧推", kg: 22, reps: 10, sets: 3, done: true),
                           exercise("坐姿划船", kg: 45, reps: 12, sets: 3, done: true)],
                startedAt: .now.addingTimeInterval(-3600), minutes: 50)
    }

    /// 训练列表里那条示例记录
    @MainActor static let liftRecord = WorkoutRecord(date: .now.addingTimeInterval(-3600), exerciseName: "示例训练记录",
                                          category: .strength, durationMinutes: 50, met: 5, calories: 260)

    /// 统计页、个人纪录用的示例历史（近 4 周，每周一次）
    @MainActor static let liftHistory: [WorkoutSession] = (0..<4).map { w in
        let day = Date.now.adding(days: -7 * w).startOfDay.addingTimeInterval(18 * 3600)
        let start = min(day, .now.addingTimeInterval(-7200))
        return session("示例训练", [exercise("哑铃卧推", kg: 24 - Double(w) * 2, reps: 10, sets: 4, done: true),
                                 exercise("坐姿划船", kg: 50 - Double(w) * 2.5, reps: 12, sets: 4, done: true),
                                 exercise("深蹲", kg: 70 - Double(w) * 5, reps: 8, sets: 4, done: true)],
                       startedAt: start, minutes: 60)
    }
}
