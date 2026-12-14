import Foundation

extension TourChapter {
    /// 动作库：筛选、搜索、看详情和变体、编辑内置动作、新建动作（保存都被拦下）
    static func exerciseLibrary(_ c: Context) -> TourChapter? {
        let lib = "exerciseLibrary", detail = "exerciseDetail", form = "exerciseForm"
        let inLib: [TourEvent: String] = [.close(lib): "open"]
        let inDetail: [TourEvent: String] = [.close(detail): "detail"]
        return TourChapter(id: "exerciseLibrary", title: "动作库", symbol: "books.vertical", steps: [
            TourStep(TourChapter.toolsStep, tab: 3, anchor: "training.tools", "点「训练工具」", "动作库在这里面",
                     .go(.open(TourChapter.toolsScreen)), onEnter: "training.showRecords"),
            TourStep("open", anchor: "training.library", "打开「动作库」", "要领、注意事项都在这",
                     .go(.open(lib))),
            TourStep("part", anchor: "library.parts", "按部位筛选", "已选「背」，点别的试试", .explore,
                     onEnter: "library.demo.part", retreat: inLib),
            TourStep("equipment", anchor: "library.equipment", "也能按器械筛选", "杠铃、哑铃、绳索……", retreat: inLib),
            TourStep("search", anchor: "exercise.first", "也可以直接搜", "这里搜了「划船」",
                     onEnter: "library.demo.search", retreat: inLib),
            TourStep("detail", anchor: "exercise.first", "点它看详情", "要领、注意事项、历史", .go(.open(detail))),
            TourStep("variants", anchor: "detail.variants", "点胶囊切换变体", "要领和历史跟着变", .explore,
                     retreat: inDetail),
            TourStep("edit", anchor: "detail.edit", "点「编辑」改这个动作", "改动另存为你的版本",
                     .go(.open(form)), retreat: inDetail),
            TourStep("editSave", anchor: "exerciseForm.save", "改完点这里保存", "引导中先不保存", .blocked,
                     retreat: [.close(form): "edit"]),
            TourStep("editCancel", anchor: "exerciseForm.cancel", "点「取消」退出", "改过的不会留下", .go(.close(form))),
            TourStep("back", anchor: .navBack, "点这里返回动作库", "也可从左边缘向右滑", .go(.close(detail))),
            TourStep("new", anchor: "library.new", "点＋新建动作", "库里没有的自己加", .go(.open(form))),
            TourStep("newForm", anchor: "exerciseForm.name", "填名称、部位、器械", "变体、别名也能加",
                     retreat: [.close(form): "new"]),
            TourStep("newSave", anchor: "exerciseForm.save", "这里保存", "引导中先不保存", .blocked,
                     retreat: [.close(form): "new"]),
            TourStep("newCancel", anchor: "exerciseForm.cancel", "点「取消」退出", "填的不会留下", .go(.close(form))),
            TourStep("close", anchor: .navBack, "点这里返回", "也可从左边缘向右滑", .go(.close(lib))),
        ])
            // 第一次打开这个功能时提示，从当前页面开始
            .triggered(by: .open(lib), startingAt: "part")
    }
}
