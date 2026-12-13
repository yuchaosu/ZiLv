import Foundation

extension TourChapter {
    /// 拍营养成分表：用一张示例标签的识别结果（故意读错几项），教怎么核对、改正
    static func labelScan(_ c: Context) -> TourChapter? {
        let screen = "labelScan"
        let back: [TourEvent: String] = [.close(screen): "add"]
        return TourChapter(id: "labelScan", title: "拍营养成分表", symbol: "doc.text.viewfinder", steps: [
            TourStep("add", tab: 2, anchor: "diet.add", "点＋，拍营养成分表", "先用一张示例标签",
                     .tap("diet.openLabelDemo")),
            TourStep("warnings", anchor: "label.warnings", "这几项识别有疑问", "对照包装逐项核对",
                     retreat: back),
            TourStep("fat", anchor: "label.fat", "脂肪读成了 89 g", "点这里改成包装上的 8.9",
                     onEnter: "label.scroll.fat", retreat: back),
            TourStep("energy", anchor: "label.kcal", "能量没读到", "千焦和千卡填一个就行",
                     onEnter: "label.scroll.energy", retreat: back),
            TourStep("save", anchor: "label.save", "这里保存", "引导中先不保存", .blocked,
                     onEnter: "label.scroll.save", retreat: back),
            TourStep("cancel", anchor: "label.cancel", "点这里退出", "改过的数不会留下",
                     .go(.close(screen))),
        ])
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
        r.warnings = ["没识别到能量：对照包装填千焦或千卡。",
                      "脂肪 89 g 超出常见范围，可能把 8.9 读成了 89。",
                      "钠的单位不确定（毫克 / 克），请对照包装。"]
        return r
    }
}
