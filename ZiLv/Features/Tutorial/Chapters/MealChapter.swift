import Foundation

extension TourChapter {
    /// 记一餐：＋ → 搜索食物库 → 选食物 → 单位和数量 → 保存（被拦下）→ 退出
    static func meal(_ c: Context) -> TourChapter? {
        let search = "foodSearch", amount = "foodAmount"
        return TourChapter(id: "meal", title: "记一餐", symbol: "fork.knife", steps: [
            TourStep("add", tab: 2, anchor: "diet.add", "点＋，记一餐", "先从「搜索食物库」开始",
                     .tap("diet.openSearch")),
            TourStep("pick", anchor: "food.first", "点一个食物", "上面的搜索框也能搜，比如米饭",
                     .go(.open(amount)), retreat: [.close(search): "add"]),
            TourStep("amount", anchor: "foodAmount.amount", "选单位，数量自己填", "克、份、个都可以",
                     retreat: [.close(amount): "pick", .close(search): "add"]),
            TourStep("save", anchor: "foodAmount.save", "这里保存", "引导中先不保存", .blocked,
                     retreat: [.close(amount): "pick", .close(search): "add"]),
            TourStep("cancel", anchor: "foodAmount.cancel", "点这里退出", "填的数不会留下",
                     .go(.close(amount))),
            TourStep("closeSearch", anchor: "foodSearch.cancel", "再点这里关闭", "也可以向下滑关闭",
                     .go(.close(search))),
            TourStep("more", tab: 2, anchor: "diet.add", "＋里还能扫码、拍成分表", "各有一章引导"),
        ])
        // 第一次打开这个功能时提示，从当前页面开始
        .triggered(by: .open("foodSearch"), startingAt: "pick")
    }
}
