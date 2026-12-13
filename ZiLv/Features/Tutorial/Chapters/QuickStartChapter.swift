import Foundation

extension TourChapter {
    /// 快速上手：首页、＋、训练、设置，再教返回和关闭
    static func quickStart(_ c: Context) -> TourChapter? {
        TourChapter(id: quickStartID, title: "快速上手", symbol: "sparkles", steps: [
            TourStep("ring", tab: 0, anchor: "today.ring", "这里是今天还能吃多少", "吃了、练了都会更新"),
            TourStep("dietAdd", tab: 2, anchor: "diet.add", "记饮食点这里的＋", "「记一餐」一章细讲"),
            TourStep("training", tab: 3, anchor: "training.segment", "训练分「记录」和「计划」"),
            TourStep("settings", tab: 4, anchor: "profile.settings", "点「设置」", "单位、通知、备份都在这",
                     .go(.open("settings")), onEnter: "profile.scroll.settings"),
            TourStep("guide", tab: 4, anchor: "settings.guide", "使用指南在这里", "每个功能都有一章"),
            TourStep("back", tab: 4, anchor: .navBack, "点这里返回上一页", "也可从左边缘向右滑",
                     .go(.close("settings"))),
            TourStep("close", anchor: "demo.close", "点这里关闭", "也可以向下滑关闭",
                     .go(.close(demoSheetScreen)), onEnter: openDemoSheet),
        ])
    }
}
