import Foundation
import SwiftData
import UserNotifications
import Observation

/// 限时进食：进食窗口开始 / 结束的本地提醒（每天重复）
enum FastingReminders {
    static let openID = "fasting-window-open"
    static let closeID = "fasting-window-close"

    @MainActor
    static func reschedule(_ context: ModelContext) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [openID, closeID])
        guard let p = (try? context.fetch(FetchDescriptor<UserProfile>()))?.first,
              p.fastingNotify, p.effectiveDietMode == .timeRestricted else { return }
        let w = p.dietSettings.window
        let endMin = (w.startMinutes + Int(w.hours * 60)) % (24 * 60)
        for (id, minutes, title, body) in [
            (openID, w.startMinutes, "进食窗口开始了", "\(p.fastingSchedule.title)：现在到 \(w.endText) 可以吃。先吃蛋白质和蔬菜。"),
            (closeID, endMin, "进食窗口结束", "接下来到明天 \(w.startText) 断食。可以喝水、无糖茶或黑咖啡。"),
        ] {
            let c = UNMutableNotificationContent()
            c.title = title
            c.body = body
            c.sound = .default
            var comps = DateComponents()
            comps.hour = minutes / 60 % 24
            comps.minute = minutes % 60
            try? await center.add(UNNotificationRequest(identifier: id, content: c,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)))
        }
    }
}

/// 饮食模式的日常维护：液断到期自动退出、重排提醒
enum DietMaintenance {
    @MainActor
    static func run(_ context: ModelContext, now: Date = .now) async {
        guard let p = (try? context.fetch(FetchDescriptor<UserProfile>()))?.first else { return }
        VLCDPlan.autoExitIfNeeded(p, now: now)
        await FastingReminders.reschedule(context)
    }
}

/// 记录饮食时的温和提醒（例如在进食窗口外），由主界面以浮层显示
@Observable
@MainActor
final class DietNotice {
    static let shared = DietNotice()
    var message: String?

    /// 新增饮食记录后检查：限时进食时在窗口外给出提醒（仍然照常记录）
    func check(entryDate: Date, profile: UserProfile?) {
        guard let p = profile else { return }
        let s = DietPlanner.settings(for: p)
        guard DietPlanner.isOutsideWindow(s, date: entryDate) else { return }
        message = "这条记录在进食窗口（\(s.window.startText)–\(s.window.endText)）之外，已照常记下。偶尔一次没关系，按自己的节奏来。"
    }
}
