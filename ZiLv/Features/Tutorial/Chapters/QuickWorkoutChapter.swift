import Foundation

extension TourChapter {
    /// 随时练：选动作 → 变体、组数 → 开始（被拦下）→ 退出
    static func quickWorkout(_ c: Context) -> TourChapter? {
        let sheet = "quickStart", setup = "quickSetup"
        let back: [TourEvent: String] = [.close(setup): "pick", .close(sheet): "open"]
        return TourChapter(id: "quickWorkout", title: "随时练", symbol: "bolt.fill", steps: [
            TourStep("open", tab: 3, anchor: "training.quick", "点「随时练」", "单个动作，练几组就走",
                     .go(.open(sheet)), onEnter: "training.showRecords"),
            TourStep("pick", anchor: "exercise.first", "选一个动作", "最近练过的在最上面",
                     .go(.open(setup)), retreat: [.close(sheet): "open"]),
            TourStep("variant", anchor: "quickSetup.variant", "这里可以选变体", "宽握、单臂……", retreat: back),
            TourStep("sets", anchor: "quickSetup.sets", "点＋／−改组数", "试一试", .explore, retreat: back),
            TourStep("start", anchor: "quickSetup.start", "点这里开始", "引导中先不开始", .blocked, retreat: back),
            TourStep("back", anchor: .navBack, "点这里返回", "也可从左边缘向右滑", .go(.close(setup))),
            TourStep("close", anchor: "picker.cancel", "点「取消」关闭", "也可以向下滑关闭", .go(.close(sheet))),
        ])
            // 第一次打开这个功能时提示，从当前页面开始
            .triggered(by: .open(sheet), startingAt: "pick")
    }
}
