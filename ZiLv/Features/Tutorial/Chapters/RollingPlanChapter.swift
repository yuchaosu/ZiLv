import Foundation

extension TourChapter {
    static let rollingPlanID = "rollingPlan"

    /// 滚动计划：计划列表（新建 / 使用中 / 滑动操作）→ 示例计划（本周预览、循环、从这天继续）→ 调整过去的日子 →
    /// 接入现在的进度 → 附加项目 / 出行 → 安排 → 首页今日训练卡片。全程用内存里的示例计划，不保存、不改使用中的计划
    static func rollingPlan(_ c: Context) -> TourChapter? {
        let custom = "customPlan", past = "pastDays", join = "joinProgress", settings = "planSettings"
        let mark = Weekday.names[TourDemo.rollingMarkWeekday()]
        let rest = Weekday.names[TourDemo.rollingRestWeekday()]
        return TourChapter(id: rollingPlanID, title: "滚动计划", symbol: "arrow.triangle.2.circlepath", steps: [
            // 计划列表
            TourStep("segment", tab: 3, anchor: "training.segment", "点「计划」", "这里是所有训练计划",
                     .tap("training.showPlans")),
            TourStep("new", tab: 3, anchor: "plans.new", "点＋新建计划", "引导里打开「自定义」",
                     .tap("plans.openCustom")),
            TourStep("template", anchor: "custom.template", "先选一个模板", "点「上下肢」试试",
                     .explore, retreat: [.close(custom): "new"]),
            TourStep("create", anchor: "custom.create", "这里创建计划", "引导中先不创建", .blocked,
                     retreat: [.close(custom): "new"]),
            TourStep("cancel", anchor: "custom.cancel", "点「取消」退出", "不会留下空计划",
                     .go(.close(custom))),
            TourStep("active", tab: 3, anchor: "plans.active", "「使用中」的计划", "首页和手表跟着它"),
            TourStep("swipe", tab: 3, anchor: "plans.other", "左滑删除，右滑设为使用中", "引导中点了不生效", .explore),
            TourStep("open", tab: 3, anchor: "plans.demo", "点开示例计划", nil, .tap("plans.openDemo")),
            // 示例计划页
            TourStep("preview", tab: 3, anchor: "plan.preview", "本周预览：每天练什么", "休息按每周预算浮动"),
            TourStep("next", tab: 3, anchor: "plan.next", "循环按顺序往下练", "「下一次」就练这天",
                     onEnter: "plan.scroll.cycle"),
            TourStep("done", tab: 3, anchor: "plan.done", "✓ = 本轮已练", "练完一天才往下走"),
            TourStep("continue", tab: 3, anchor: "plan.continue", "右滑「从这天继续」", "只改位置；引导中不生效"),
            TourStep("editPast", tab: 3, anchor: "plan.editPast", "点「调整过去的日子」", "补记休息或练了哪天",
                     .go(.open(past)), onEnter: "plan.scroll.preview"),
            // 调整过去的日子
            TourStep("mark", anchor: "past.mark", "点这里标成「休息」", "\(mark)改休息，占本周预算",
                     .tap("past.demoRest"), retreat: [.close(past): "editPast"]),
            TourStep("effect", anchor: "past.preview", "看「调整后」的安排",
                     TourDemo.rollingStoryVisible() ? "\(rest)从休息变成训练日" : "保存前先看清楚",
                     retreat: [.close(past): "editPast"]),
            TourStep("pastSave", anchor: "past.save", "这里保存", "引导中先不保存", .blocked,
                     retreat: [.close(past): "editPast"]),
            TourStep("pastCancel", anchor: "past.cancel", "点「取消」退出", "标记不会留下", .go(.close(past))),
            // 接入现在的进度
            // 刚关掉弹出页时不滚动列表（弹出页收起动画中滚动会让页面卡住）
            TourStep("join", tab: 3, anchor: "plan.join", "点「调整进度」", "告诉紫律练到哪了",
                     .go(.open(join))),
            TourStep("joinNext", anchor: "join.next", "下一次练哪天", "选一天，从这里接上", .explore,
                     retreat: [.close(join): "join"]),
            TourStep("joinRest", anchor: "join.rest", "本周哪天休息过", "点一下标成休息", .explore,
                     onEnter: "join.scroll.rest", retreat: [.close(join): "join"]),
            TourStep("joinPreview", anchor: "join.preview", "看「接上之后」", "按你选的重新排",
                     onEnter: "join.scroll.preview", retreat: [.close(join): "join"]),
            TourStep("joinSave", anchor: "join.save", "点「完成」保存", "引导中先不保存", .blocked,
                     retreat: [.close(join): "join"]),
            TourStep("joinSkip", anchor: "join.skip", "点「跳过」退出", "进度不会改", .go(.close(join))),
            // 附加项目、出行、安排
            TourStep("addOns", tab: 3, anchor: "plan.addOns", "附加项目：有氧等", "时长填这，项目开始时再选",
                     onEnter: "plan.scroll.addOns"),
            TourStep("travel", tab: 3, anchor: "plan.travel", "出行点这里添加", "引导中先不添加", .blocked,
                     onEnter: "plan.scroll.travel"),
            TourStep("settings", tab: 3, anchor: "plan.settings", "点「安排」", "怎么排都在这里",
                     .go(.open(settings)), onEnter: "plan.scroll.settings"),
            TourStep("mode", anchor: "settings.mode", "安排方式", "滚动：错过不跳内容",
                     retreat: [.close(settings): "settings"]),
            TourStep("rest", anchor: "settings.rest", "每周休息几天", "默认休息日可以改", .explore,
                     retreat: [.close(settings): "settings"]),
            TourStep("deload", anchor: "settings.deload", "减量周：练量约 60%", "引导中改了不保存",
                     onEnter: "settings.scroll.deload", retreat: [.close(settings): "settings"]),
            TourStep("back", tab: 3, anchor: .navBack, "点这里返回", "也可从左边缘向右滑", .go(.close(settings))),
            // 首页今日训练
            TourStep("home", anchor: .tab(0), "点「首页」", "看今日训练卡片", .go(.tab(0))),
            TourStep("today", tab: 0,anchor: "todayPlan.card", "首页显示今日训练", "跟着使用中的计划",
                     onEnter: "today.scroll.plan"),
            TourStep("todayRest", tab: 0, anchor: "todayPlan.rest", "今天休息：占本周预算", "引导中点了不生效"),
            TourStep("todaySkip", tab: 0, anchor: "todayPlan.skip", "跳过：这天划掉不练", "循环直接往下走"),
            TourStep("todaySwap", tab: 0, anchor: "todayPlan.swap", "换成…：先练别的日子", "循环里任选一天"),
            TourStep("todayCardio", tab: 0, anchor: "todayPlan.cardio", "只做有氧：循环顺延", "引导中先不记录",
                     .blocked),
            TourStep("todayPast", tab: 0, anchor: "todayPlan.editPast", "这里也能调整过去", "点开看看",
                     .go(.open(past)), onEnter: "today.scroll.plan"),
            TourStep("exit", anchor: "past.cancel", "点「取消」退出", "示例计划不会留下", .go(.close(past))),
        ])
        // 第一次打开滚动计划的计划页：从「本周预览」讲起（就在这个计划上讲，保存都被拦下）
        .triggered(by: .open("rollingPlanPage"), startingAt: "preview")
    }
}

// MARK: - 示例计划（只在内存里，从不 insert、不保存、不改使用中的计划）

extension TourDemo {
    /// 示例计划默认休息的星期几：一般是周六（周六当天改周日，今天总是训练日）
    static func rollingRestWeekday(_ today: Date = .now) -> Int { Weekday.index(of: today) == 5 ? 6 : 5 }
    /// 「调整过去的日子」里标成休息的那天：本周今天之前的周三（周二、周三时用周一）
    static func rollingMarkWeekday(_ today: Date = .now) -> Int { (1...2).contains(Weekday.index(of: today)) ? 0 : 2 }
    /// 标休息的那天在今天之前、默认休息日在今天之后：预览里能看到休息日变成训练日
    static func rollingStoryVisible(_ today: Date = .now) -> Bool { (1...5).contains(Weekday.index(of: today)) }

    /// 引导正在讲滚动计划：计划列表 / 首页换成示例计划
    @MainActor static var touringRollingPlans: Bool {
        TutorialCenter.shared.progress?.chapter == TourChapter.rollingPlanID
    }

    @MainActor private static var cachedPlans: (day: Date, plans: [WorkoutPlan])?

    /// 示例计划：「示例滚动计划」（使用中，上下肢 4 天循环，本周今天之前每天都练了）和「示例全身计划」（未使用）
    @MainActor static var rollingPlans: [WorkoutPlan] {
        let today = Calendar.mondayFirst.startOfDay(for: .now)
        if let c = cachedPlans, c.day == today { return c.plans }
        let plans = [makeRollingPlan(today: today), makeFullBodyPlan(today: today)]
        cachedPlans = (today, plans)
        return plans
    }

    @MainActor static var rollingPlan: WorkoutPlan { rollingPlans[0] }

    /// 列表里用示例计划时这一行的控件 id
    @MainActor static func listAnchor(_ p: WorkoutPlan) -> TourAnchor? {
        guard touringRollingPlans else { return nil }
        return p === rollingPlans[0] ? "plans.demo" : p === rollingPlans[1] ? "plans.other" : nil
    }

    @MainActor static func isDemo(_ p: WorkoutPlan) -> Bool {
        cachedPlans?.plans.contains { $0 === p } ?? false
    }

    private static func day(_ title: String, _ i: Int, _ names: [String]) -> PlanDay {
        var d = PlanDay(weekdayIndex: i, title: title, focus: "", isRest: false,
                        exercises: names.compactMap { ExerciseLibrary.named($0).map { PlanExercise(from: $0) } })
        d.kind = .strength
        return d
    }

    static func makeRollingPlan(today: Date) -> WorkoutPlan {
        let cal = Calendar.mondayFirst
        let days = [day("上肢 A", 0, ["卧推", "高位下拉", "推举"]),
                    day("下肢 A", 1, ["深蹲", "罗马尼亚硬拉", "提踵"]),
                    day("上肢 B", 2, ["哑铃卧推", "坐姿划船", "侧平举"]),
                    day("下肢 B", 3, ["腿举", "保加利亚分腿蹲", "臀桥"])]
        let plan = WorkoutPlan(goal: .gainMuscle, title: "示例滚动计划", summary: "上下肢 4 天循环（示例）", days: days)
        var s = RollingSettings.rollingDefault(restBudget: 1)
        s.restWeekdays = [rollingRestWeekday(today)]
        s.cardio = AddOnRule(kind: .cardio, frequency: .everyNDays, n: 1, placement: .afterStrength)
        let weekStart = RollingEdits.weekStart(today)
        s.cycleStart = weekStart
        plan.rollingSettings = s
        plan.createdAt = weekStart
        // 本周今天之前每天都练了循环里的下一天
        plan.cycleEvents = RollingEdits.pastDays(today: today, includeLastWeek: false).enumerated().map { i, d in
            CycleEvent(kind: .completed, date: cal.date(byAdding: .hour, value: 12, to: d) ?? d, dayID: days[i % days.count].id)
        }
        plan.isActive = true
        return plan
    }

    private static func makeFullBodyPlan(today: Date) -> WorkoutPlan {
        let days = [day("全身 A", 0, ["深蹲", "卧推", "坐姿划船"]),
                    day("全身 B", 1, ["罗马尼亚硬拉", "推举", "高位下拉"]),
                    day("全身 C", 2, ["腿举", "哑铃卧推", "侧平举"])]
        let plan = WorkoutPlan(goal: .keepFit, title: "示例全身计划", summary: "全身 3 天循环（示例）", days: days)
        plan.rollingSettings = .rollingDefault(restBudget: 3)
        plan.createdAt = Calendar.mondayFirst.date(byAdding: .day, value: -30, to: today) ?? today
        plan.isActive = false
        return plan
    }
}
