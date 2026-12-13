import Foundation

extension TourChapter {
    /// 快速上手：只讲主要入口（首页、饮食 ＋、训练、日历、我的 → 设置），再教返回和关闭。
    /// 具体功能第一次打开时再提示各自的章节（见 `TourChapter.trigger`）
    static func quickStart(_ c: Context) -> TourChapter? {
        TourChapter(id: quickStartID, title: "快速上手", symbol: "sparkles", steps: [
            TourStep("ring", tab: 0, anchor: "today.ring", "这里是今天还能吃多少", "吃了、练了都会更新"),
            TourStep("dietAdd", tab: 2, anchor: "diet.add", "记饮食点这里的＋", "第一次用时再带你走"),
            TourStep("training", tab: 3, anchor: "training.segment", "训练分「记录」和「计划」"),
            TourStep("calendar", anchor: .tab(1), "点「日历」", "每天一个圆环看坚持", .go(.tab(1))),
            TourStep("settings", tab: 4, anchor: "profile.settings", "点「设置」", "使用指南也在这里",
                     .go(.open("settings")), onEnter: "profile.scroll.settings"),
            TourStep("back", tab: 4, anchor: .navBack, "点这里返回上一页", "也可从左边缘向右滑",
                     .go(.close("settings"))),
            TourStep("close", anchor: "demo.close", "点这里关闭", "也可以向下滑关闭",
                     .go(.close(demoSheetScreen)), onEnter: openDemoSheet),
        ])
    }
}
