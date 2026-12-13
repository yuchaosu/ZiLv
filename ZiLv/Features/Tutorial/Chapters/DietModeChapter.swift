import Foundation

extension TourChapter {
    static let dietModeChapterID = "dietMode"

    /// 饮食模式：模式列表 → 推荐问卷 → 推荐前三 → 液断警示 → 自定义每周减重速度和过快提示。
    /// 只看不改：选模式、开启液断、保存资料都被拦下，问卷答案不保存
    static func dietModes(_ c: Context) -> TourChapter? {
        let rec = "dietRecommend", vlcd = "vlcd", edit = "profileEdit"
        return TourChapter(id: dietModeChapterID, title: "饮食模式", symbol: "fork.knife.circle", steps: [
            TourStep("open", tab: 4, anchor: "profile.dietMode", "点「饮食模式」", "减脂时按模式算目标",
                     .go(.open("dietMode")), onEnter: "profile.scroll.dietMode"),
            TourStep("list", tab: 4, anchor: "dietMode.list", "16:8、5:2、低碳……", "右边箭头看说明和证据"),
            TourStep("recommend", tab: 4, anchor: "dietMode.recommend", "不知道选哪个？", "点这里回答几个问题",
                     .go(.open(rec)), onEnter: "dietMode.scroll.top"),
            TourStep("goal", tab: 4, anchor: "recommend.goal", "想减多少、用几周", "示例故意定得偏快",
                     retreat: [.close(rec): "recommend"]),
            TourStep("show", tab: 4, anchor: "recommend.show", "点「查看推荐」", "答案不会保存",
                     .tap("recommend.showResults"), onEnter: "recommend.scroll.show",
                     retreat: [.close(rec): "recommend"]),
            TourStep("top", tab: 4, anchor: "recommend.top", "最适合你的前三种", "点一下就开启，这里先不开",
                     .blocked, retreat: [.close(rec): "recommend"]),
            TourStep("closeRec", tab: 4, anchor: "recommend.close", "点「关闭」", nil, .go(.close(rec))),
            TourStep("vlcd", tab: 4, anchor: "dietMode.vlcd", "液断要先看完整警示", "点这里看看",
                     .tap("dietMode.openVLCD"), onEnter: "dietMode.scroll.vlcd"),
            TourStep("vlcdRead", tab: 4, anchor: "vlcd.title", "风险、禁忌要读完", "滚到底、勾选后才能开启",
                     retreat: [.close(vlcd): "vlcd"]),
            TourStep("vlcdConfirm", tab: 4, anchor: "vlcd.confirm", "确认后才会开启", "引导中不能开启", .blocked,
                     onEnter: "vlcd.scroll.confirm", retreat: [.close(vlcd): "vlcd"]),
            TourStep("vlcdCancel", tab: 4, anchor: "vlcd.cancel", "点「取消」退出", nil, .go(.close(vlcd))),
            TourStep("back", tab: 4, anchor: .navBack, "点这里返回", nil, .go(.close("dietMode"))),
            TourStep("edit", tab: 4, anchor: "profile.edit", "每周减多少在「编辑」里", "点这里看看",
                     .tap("profile.openEdit"), onEnter: "profile.scroll.edit"),
            TourStep("rate", tab: 4, anchor: "profile.rate", "每周速度可以自己填", "示例填得偏快，出现提示",
                     retreat: [.close(edit): "edit"]),
            TourStep("save", tab: 4, anchor: "profileEdit.save", "太快时保存要再确认", "引导中先不保存", .blocked,
                     retreat: [.close(edit): "edit"]),
            TourStep("cancel", tab: 4, anchor: "profileEdit.cancel", "点「取消」退出", "改的都不会保存",
                     .go(.close(edit))),
        ])
            // 第一次打开这个功能时提示，从当前页面开始
            .triggered(by: .open("dietMode"), startingAt: "list")
    }
}

extension TourDemo {
    /// 正在走「饮食模式」这一章（页面据此换成示例：显示入口、问卷用示例目标、资料填偏快的速度）
    @MainActor static var dietModeActive: Bool {
        TutorialCenter.shared.progress?.chapter == TourChapter.dietModeChapterID
    }

    /// 示例问卷目标：8 周减 10 kg（每周 1.25 kg，偏快）
    static let quizKgToLose = 10.0
    static let quizWeeks = 8
    /// 示例每周减重速度（偏快，出现风险提示）
    static let fastRateKg = 1.5
}
