import Foundation

extension TourChapter {
    /// 扫条码：＋ → 扫条码 → 示例条码的查询结果（不开相机、不联网）→ 核对表单（食材 / 成品、也可作为食材）→ 保存（被拦下）→ 退出
    static func barcode(_ c: Context) -> TourChapter? {
        let screen = "barcode", form = "foodForm"
        let back: [TourEvent: String] = [.close(screen): "add"]
        return TourChapter(id: "barcode", title: "扫条码", symbol: "barcode.viewfinder", steps: [
            TourStep("add", tab: 2, anchor: "diet.add", "点＋，选扫条码", "先用一个示例条码",
                     .tap("diet.openBarcodeDemo")),
            TourStep("scan", anchor: "barcode.scan", "条码对准这个取景框", "点这里看示例结果",
                     .tap("barcode.showDemo"), retreat: back),
            TourStep("result", anchor: "barcode.result", "这是查到的营养数据", "数据库的数可能有误",
                     retreat: back),
            TourStep("review", anchor: "barcode.review", "点这里核对", "对照包装改正",
                     .go(.open(form)), retreat: back),
            TourStep("kind", anchor: "foodForm.kind", "包装食品选「成品」", "自家常吃的选「食材」",
                     retreat: [.close(form): "review", .close(screen): "add"]),
            TourStep("usable", anchor: "foodForm.usable", "也能作为食材吗？", "打开后做菜谱也能选",
                     onEnter: "foodForm.scroll.usable", retreat: [.close(form): "review", .close(screen): "add"]),
            TourStep("save", anchor: "foodForm.save", "这里保存", "引导中先不保存", .blocked,
                     retreat: [.close(form): "review", .close(screen): "add"]),
            TourStep("cancel", anchor: "foodForm.cancel", "点这里退出", "填的不会留下",
                     .go(.close(form))),
            TourStep("close", anchor: "barcode.cancel", "再点这里关闭", "也可以向下滑关闭",
                     .go(.close(screen))),
            TourStep("where", tab: 2, anchor: "diet.add", "存好的在＋菜单里", "「管理我的食材 / 成品」"),
        ])
            // 第一次打开这个功能时提示，从当前页面开始
            .triggered(by: .open(screen), startingAt: "scan")
    }
}

extension TourDemo {
    /// 示例条码的查询结果（本地写死，不联网）
    static var barcodeReading: LabelReading {
        var r = LabelReading(name: "示例番茄罐头", brand: "示例",
                             per100: Per100(kcal: 22, protein: 1.1, carbs: 4, fat: 0.2),
                             sugar: 3, sodiumMg: 180, basis: "每100克（示例数据）")
        r.barcode = "6900000000017"
        r.source = .barcode
        r.servingGrams = 400
        r.warnings = ["公共数据库的数据可能有误，保存前对照包装核对。"]
        return r
    }
}
