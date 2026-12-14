import Foundation

extension TourChapter {
    /// 快餐店菜单：＋ → 快餐店 → 选一家 → 选菜品 → 份数 → 记录（被拦下）→ 退出
    static func restaurant(_ c: Context) -> TourChapter? {
        let list = "restaurantList", menu = "restaurantMenu", item = "restaurantItem"
        let inItem: [TourEvent: String] = [.close(item): "item", .close(menu): "pick", .close(list): "add"]
        return TourChapter(id: "restaurant", title: "快餐店菜单", symbol: "takeoutbag.and.cup.and.straw", steps: [
            TourStep("add", tab: 2, anchor: "diet.add", "点＋，选快餐店", "按官方营养数据记",
                     .tap("diet.openRestaurant")),
            TourStep("pick", anchor: "restaurant.first", "点一家快餐店", nil,
                     .go(.open(menu)), retreat: [.close(list): "add"]),
            TourStep("item", anchor: "restaurantMenu.first", "点一个菜品", "上面能按分类、搜索",
                     .go(.open(item)), retreat: [.close(menu): "pick", .close(list): "add"]),
            TourStep("servings", anchor: "restaurantItem.servings", "按＋－选份数", "一次一份，半份可直接输入",
                     retreat: inItem),
            TourStep("record", anchor: "restaurantItem.record", "这里记录", "引导中先不记录", .blocked,
                     retreat: inItem),
            TourStep("cancel", anchor: "restaurantItem.cancel", "点这里退出", "选的份数不会留下",
                     .go(.close(item))),
            TourStep("back", anchor: .navBack, "点这里返回", "也可从左边缘向右滑",
                     .go(.close(menu))),
            TourStep("close", anchor: "restaurantList.cancel", "再点这里关闭", "也可以向下滑关闭",
                     .go(.close(list))),
        ])
            // 第一次打开这个功能时提示，从当前页面开始
            .triggered(by: .open(list), startingAt: "pick")
    }
}
