import Foundation

extension TourChapter {
    /// 拍营养成分表：＋ → 拍营养成分表 → 点「拍照」直接出示例识别结果（不开相机）→ 核对、改正 → 保存（拦下）→ 退出 → 存好的在哪
    static func labelScan(_ c: Context) -> TourChapter? {
        let screen = "labelScan"
        let back: [TourEvent: String] = [.close(screen): "add"]
        return TourChapter(id: "labelScan", title: "拍营养成分表", symbol: "doc.text.viewfinder", steps: [
            TourStep("add", tab: 2, anchor: "diet.add", "点＋，拍营养成分表", nil, .tap("diet.openLabel")),
            TourStep("capture", anchor: "label.capture", "点这里拍照", "引导里直接用示例结果",
                     .tap("label.demoResult"), retreat: back),
            TourStep("warnings", anchor: "label.warnings", "这几项识别有疑问", "照片下面先核对",
                     retreat: back),
            TourStep("fat", anchor: "label.fat", "脂肪读成了 89 g", "点这里改成 8.9 试试",
                     .explore, onEnter: "label.scroll.fat", retreat: back),
            TourStep("energy", anchor: "label.energy", "能量没读到", "千焦、千卡填一个就行",
                     .explore, onEnter: "label.scroll.energy", retreat: back),
            TourStep("usable", anchor: "label.save", "保存时会问能否当食材", "选「能」，做菜谱可用",
                     onEnter: "label.scroll.save", retreat: back),
            TourStep("save", anchor: "label.save", "点这里存进食物库", "引导中先不保存", .blocked,
                     retreat: back),
            TourStep("cancel", anchor: "label.cancel", "点这里退出", "改过的数不会留下",
                     .go(.close(screen))),
            TourStep("where", tab: 2, anchor: "diet.add", "存好的在＋→管理食材/成品", "在那里还能再编辑"),
        ])
        // 第一次打开这个功能时提示，从当前页面开始
        .triggered(by: .open(screen), startingAt: "capture")
    }
}

/// 引导用的示例数据：只在引导里显示，从不保存
enum TourDemo {
    /// 示例营养成分表的识别结果：能量没读到、脂肪 8.9 读成了 89、钠单位存疑
    static var labelReading: LabelReading {
        var r = LabelReading(name: "示例燕麦饼干", brand: "示例",
                             per100: Per100(kcal: 0, protein: 8, carbs: 66, fat: 89),
                             sugar: 18, sodiumMg: 320, basis: "每100克")
        r.fiber = 6
        r.found = ["protein", "fat", "carbs"]
        // 同一张照片里的配料表（成分健康度）
        r.ingredientsText = "配料：燕麦片（35%）、小麦粉、白砂糖、植物油、全脂乳粉、食用盐、食品添加剂（碳酸氢钠、山梨酸钾）\n致敏物质提示：含有麸质、乳制品"
        r.warnings = ["没识别到能量：对照包装填千焦或千卡。",
                      "脂肪 89 g 超出常见范围，可能把 8.9 读成了 89。",
                      "钠的单位不确定（毫克 / 克），请对照包装。"]
        return r
    }

    static let labelRawLines = ["营养成分表（示例）", "项目 每100克 NRV%", "蛋白质 8.0克 13%", "脂肪 8.9克 15%",
                                "碳水化合物 66.0克 22%", "钠 320毫克 16%"]
}
