import Foundation

extension TourChapter {
    /// 训练记录与统计：示例记录、部位组数、个人纪录、补记有氧（保存都被拦下）。这一章里训练页显示示例数据
    static func trainingStats(_ c: Context) -> TourChapter? {
        let s = "session", stats = "bodyPartStats", prs = "personalRecords", picker = "cardioPicker", log = "workoutLog"
        let inRecord: [TourEvent: String] = [.close(s): "records"]
        let inLog: [TourEvent: String] = [.close(log): "pickCardio", .close(picker): "cardio"]
        return TourChapter(id: trainingStatsID, title: "训练记录与统计", symbol: "chart.bar.xaxis", steps: [
            TourStep("records", tab: 3, anchor: "training.demoRecord", "训练记录按天列在这", "点一条看详情",
                     .tap("training.openDemoRecord"), onEnter: "training.showRecords"),
            TourStep("sets", anchor: "session.card", "每个动作做了哪些组", "记错了可以直接改", retreat: inRecord),
            TourStep("save", anchor: "session.finish", "改完点「保存」", "引导中先不保存", .blocked, retreat: inRecord),
            TourStep("cancel", anchor: "session.close", "点「取消」退出", "示例记录不会留下", .go(.close(s))),
            TourStep("stats", anchor: "training.weekly", "点这里看部位统计", "每个部位练了几组", .go(.open(stats))),
            TourStep("statsWeek", anchor: "stats.week", "本周各部位的组数", "每部位每周 10–20 组",
                     retreat: [.close(stats): "stats"]),
            TourStep("statsTrend", anchor: "stats.trend", "近 8 周的趋势", "上面可以换部位",
                     retreat: [.close(stats): "stats"]),
            TourStep("statsBack", anchor: .navBack, "点这里返回", "也可从左边缘向右滑", .go(.close(stats))),
            TourStep(TourChapter.toolsStep, anchor: "training.tools", "点「训练工具」", "个人纪录在这里面",
                     .go(.open(TourChapter.toolsScreen))),
            TourStep("prs", anchor: "training.prs", "点「个人纪录」", "每个动作的最好成绩", .go(.open(prs))),
            TourStep("prRow", anchor: "prs.first", "最大重量和估算 1RM", "训练中破纪录会提示",
                     retreat: [.close(prs): "prs"]),
            TourStep("curve", "1RM 曲线在动作详情", "动作库→点动作→趋势", retreat: [.close(prs): "prs"]),
            TourStep("prBack", anchor: .navBack, "点这里返回", "也可从左边缘向右滑", .go(.close(prs))),
            TourStep("toolsBack", anchor: .navBack, "再点返回", "回到训练页", .go(.close(TourChapter.toolsScreen))),
            TourStep("cardio", anchor: "training.addCardio", "补记有氧点＋", "跑步、骑车、球类……", .go(.open(picker))),
            TourStep("pickCardio", anchor: "cardio.first", "选一个运动", "上面也能搜索", .go(.open(log)),
                     retreat: [.close(picker): "cardio"]),
            TourStep("duration", anchor: "workoutLog.duration", "点＋／−改时长", "消耗跟着算", .explore, retreat: inLog),
            TourStep("logSave", anchor: "workoutLog.save", "这里保存", "引导中先不保存", .blocked, retreat: inLog),
            TourStep("logBack", anchor: .navBack, "点这里返回", "也可从左边缘向右滑", .go(.close(log))),
            TourStep("pickerClose", anchor: "cardioPicker.cancel", "点「取消」关闭", "也可以向下滑关闭",
                     .go(.close(picker))),
        ])
            // 第一次打开这个功能时提示，从当前页面开始
            .triggered(by: .open(stats), startingAt: "statsWeek")
    }

    /// 这一章进行中训练页显示示例记录和示例统计
    static let trainingStatsID = "trainingStats"
}
