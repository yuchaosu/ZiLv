import Foundation
import SwiftData

extension TourChapter {
    /// 体重与身体数据：记录体重（保存被拦下）→ 体重 / 体脂合图 → 数据页 → 围度与体态照片（添加被拦下）
    static func bodyData(_ c: Context) -> TourChapter? {
        let entry = "weightEntry", data = "weightData", measure = "measurements"
        return TourChapter(id: bodyDataID, title: "体重与身体数据", symbol: "scalemass", steps: leaveTourList(toProfile: true) + [
            TourStep("add", tab: 4, anchor: "profile.weightAdd", "点「记录体重」", "先看看记录页",
                     .go(.open(entry)), onEnter: "profile.scroll.weight"),
            TourStep("field", anchor: "weightEntry.field", "填体重，可以改时间", "单位在设置里改",
                     retreat: [.close(entry): "add"]),
            TourStep("save", anchor: "weightEntry.save", "这里保存", "引导中先不保存", .blocked,
                     retreat: [.close(entry): "add"]),
            TourStep("cancel", anchor: "weightEntry.cancel", "点这里退出", "填的数不会留下",
                     .go(.close(entry))),
            TourStep("chart", tab: 4, anchor: "profile.weightChart", "紫线体重，橙线体脂", "灰色虚线：没有体脂数据",
                     onEnter: "profile.weightDemo"),
            TourStep("data", tab: 4, anchor: "profile.weightData", "点「体重 / 体脂数据」", "看全部记录",
                     .go(.open(data)), onEnter: "profile.scroll.weight"),
            TourStep("range", anchor: "weightData.range", "选看 30 天到全部", "图也跟着变",
                     onEnter: "weightData.demo", retreat: [.close(data): "data"]),
            TourStep("list", anchor: "weightData.list", "每次称重一行", "左滑可以删除",
                     onEnter: "weightData.scroll.list", retreat: [.close(data): "data"]),
            TourStep("dataBack", anchor: .navBack, "点这里返回", "也可从左边缘向右滑", .go(.close(data))),
            TourStep("measure", tab: 4, anchor: "profile.measurements", "点「围度与体态照片」", "腰围和照片看进展",
                     .go(.open(measure)), onEnter: "profile.scroll.weight"),
            TourStep("measureAdd", anchor: "measure.add", "点＋记围度、选照片", "引导中先不添加", .blocked,
                     retreat: [.close(measure): "measure"]),
            TourStep("measureBack", anchor: .navBack, "点这里返回", "照片只存在这台手机", .go(.close(measure))),
        ])
            // 第一次打开这个功能时提示，从当前页面开始
            .triggered(by: .open(data), startingAt: "range")
    }

    static let bodyDataID = "bodyData"

    /// 从「设置 → 使用指南」开始时，先退出章节列表（列表压在设置上面，设置里的控件看不到）。
    /// `toProfile`：这一章从「我的」开始，还要再退出设置
    static func leaveTourList(toProfile: Bool) -> [TourStep] {
        guard tourListOpen else { return [] }
        var steps = [TourStep("leaveList", tab: 4, anchor: .navBack, "先点这里返回", "回到设置", .go(.open("settings")))]
        if toProfile {
            steps.append(TourStep("leaveSettings", tab: 4, anchor: .navBack, "再点这里返回", "回到「我的」",
                                  .go(.close("settings"))))
        }
        return steps
    }

    /// 使用指南的章节列表正开着（章节在主线程上生成）
    static var tourListOpen: Bool {
        guard Thread.isMainThread else { return false }
        return MainActor.assumeIsolated { TutorialCenter.shared.isOpen("tourList") }
    }

    /// 正在走这一章（页面据此显示示例数据；引导结束或换了别的章就不再显示）
    @MainActor static func isRunning(_ id: String) -> Bool { TutorialCenter.shared.progress?.chapter == id }
}

extension TourDemo {
    /// 示例体重：约 6 周 8 次称重，只有部分带体脂（中间缺的画成灰色虚线）。从不插入数据库
    static func weights(now: Date = .now) -> [WeightRecord] {
        let kg = [71.2, 70.9, 70.6, 70.8, 70.1, 69.8, 69.6, 69.2]
        let fat = [24.1, -1, 23.7, 23.6, -1, -1, 22.9, 22.6]
        return kg.indices.map { i in
            let d = Calendar.current.date(byAdding: .day, value: (i - kg.count + 1) * 6, to: now) ?? now
            let r = WeightRecord(date: d, weightKg: kg[i])
            r.bodyFatPercent = fat[i]
            r.sourceName = fat[i] > 0 ? "示例体脂秤" : ""
            return r
        }
    }
}
