import Foundation
import SwiftData

extension TourChapter {
    /// 经期（资料是女性且开着经期功能才有）：首页经期卡片 → 记录（保存被拦下）→ 预测与易孕期 → 提醒设置
    static func cycle(_ c: Context) -> TourChapter? {
        guard TourDemo.cycleAvailable else { return nil }
        let home = "cycleHome", day = "cycleDay"
        let back: [TourEvent: String] = [.close(home): "card"]
        return TourChapter(id: cycleID, title: "经期", symbol: "drop", steps: [
            TourStep("card", tab: 0, anchor: "today.cycle", "点「经期」卡片", "记录和预测都在这里",
                     .go(.open(home)), onEnter: "today.scroll.cycle"),
            TourStep("record", anchor: "cycle.record", "来了点「月经来了」", "结束时点「月经结束」",
                     onEnter: "cycle.demo", retreat: back),
            TourStep("day", anchor: "cycle.calendar", "点日历里的一天", "补记经量和症状",
                     .tap("cycle.openDay"), retreat: back),
            TourStep("flow", anchor: "cycleDay.flow", "选经量，再勾症状", "「点滴」不算经期",
                     retreat: [.close(day): "day", .close(home): "card"]),
            TourStep("save", anchor: "cycleDay.save", "这里保存", "引导中先不保存", .blocked,
                     retreat: [.close(day): "day", .close(home): "card"]),
            TourStep("cancel", anchor: "cycleDay.cancel", "点这里退出", "填的不会留下", .go(.close(day))),
            TourStep("predict", anchor: "cycle.today", "这里是预测", "下次月经和排卵日", retreat: back),
            TourStep("fertile", anchor: "cycle.calendar", "青色是易孕期", "虚线红圈是预测经期", retreat: back),
            TourStep("remind", anchor: "cycle.more", "提醒在「⋯」→设置", "也在设置→通知提醒", retreat: back),
            TourStep("back", anchor: .navBack, "点这里返回", "示例记录不会留下", .go(.close(home))),
        ])
            // 第一次打开这个功能时提示，从当前页面开始
            .triggered(by: .open(home), startingAt: "record")
    }

    static let cycleID = "cycle"
}

extension TourDemo {
    /// 单元测试用：强制显示 / 隐藏经期一章
    nonisolated(unsafe) static var cycleOverride: Bool?

    /// 经期一章只给资料是女性、开着经期功能的人
    static var cycleAvailable: Bool {
        if let o = cycleOverride { return o }
        guard CycleSettings.isEnabled, Thread.isMainThread else { return false }
        return MainActor.assumeIsolated {
            guard let container = PhoneSessionBridge.shared.container else { return false }
            return (try? container.mainContext.fetch(FetchDescriptor<UserProfile>()))?.first?.sex == .female
        }
    }

    /// 示例经期：最近 3 次，周期约 28 天。从不插入数据库
    static func periodDays(today: Date = .now) -> [PeriodDay] {
        let start = Calendar.current.startOfDay(for: today)
        return [-66, -38, -10].flatMap { s in
            (0..<5).map { i in
                let flow: FlowLevel = i == 1 ? .heavy : i == 4 ? .light : .medium
                return PeriodDay(date: Calendar.current.date(byAdding: .day, value: s + i, to: start) ?? start,
                                 flow: flow, note: "示例")
            }
        }
    }
}
