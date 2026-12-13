import Foundation
import UserNotifications

/// 个人配速档案：用自己的户外记录拟合「平路速度」和「爬升速度」，比通用公式更准
enum PaceProfile {
    struct Fit: Equatable {
        /// 平路速度（公里/时）
        var flatKmh: Double
        /// 每小时爬升（米）
        var climbMph: Double
        var samples: Int
    }

    /// t = 距离 / 平路速度 + 爬升 / 爬升速度（最小二乘拟合两个系数；不足 3 次记录时返回 nil）
    static func fit(_ records: [(km: Double, ascent: Double, hours: Double)]) -> Fit? {
        let rs = records.filter { $0.km > 0.5 && $0.hours > 0.1 && $0.km / $0.hours < 25 }
        guard rs.count >= 3 else { return nil }
        var sxx = 0.0, sxy = 0.0, syy = 0.0, sxt = 0.0, syt = 0.0
        for r in rs { sxx += r.km * r.km; sxy += r.km * r.ascent; syy += r.ascent * r.ascent; sxt += r.km * r.hours; syt += r.ascent * r.hours }
        let det = sxx * syy - sxy * sxy
        var a: Double, b: Double
        if abs(det) > 1e-6 {
            a = (sxt * syy - syt * sxy) / det
            b = (sxx * syt - sxy * sxt) / det
        } else {
            a = sxt / max(sxx, 1e-6); b = 0
        }
        // 结果不合理（比如爬升很少的记录）时退回：只拟合平路速度，爬升按每小时 600 米
        if a <= 0.02 || b < 0 || b > 0.01 {
            b = 1.0 / 600
            let num = rs.reduce(0) { $0 + $1.km * ($1.hours - $1.ascent * b) }
            a = max(0.03, num / max(sxx, 1e-6))
        }
        return Fit(flatKmh: min(30, 1 / a), climbMph: b > 0 ? min(2000, 1 / b) : 600, samples: rs.count)
    }

    static func hours(_ f: Fit, distanceM: Double, ascentM: Double) -> Double {
        distanceM / 1000 / f.flatKmh + ascentM / f.climbMph
    }
}

/// 出发报备：把路线、出发时间、预计返回时间写成一段话，由你自己选择发给谁（不自动发送）
enum SafetyCheckIn {
    static let overdueID = "outdoor-overdue"

    static func message(routeName: String?, activity: String, start: Date, eta: Date, startPoint: GeoPoint?) -> String {
        let t = { (d: Date) in d.formatted(date: .omitted, time: .shortened) }
        var s = "我 \(t(start)) 出发去\(activity)" + (routeName.map { "「\($0)」" } ?? "") + "，预计 \(t(eta)) 结束。"
        s += "如果 \(t(eta.addingTimeInterval(3600))) 还联系不上我，请帮忙确认一下。"
        if let p = startPoint {
            s += "\n出发点：https://maps.apple.com/?ll=\(String(format: "%.5f,%.5f", p.lat, p.lon))&q=出发点"
        }
        return s
    }

    /// 预计结束 30 分钟后还没结束记录时提醒自己
    static func scheduleOverdue(eta: Date, routeName: String?) {
        let fire = eta.addingTimeInterval(1800)
        guard fire > .now, NotifyPrefs.isOn(NotifyPrefs.outdoorOverdueKey) else { return }
        let c = UNMutableNotificationContent()
        c.title = "比预计晚了 30 分钟"
        c.body = (routeName.map { "「\($0)」" } ?? "这次户外") + "还没结束记录。注意安全，需要的话告诉家人你的情况。"
        c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: overdueID, content: c,
                                                                     trigger: UNTimeIntervalNotificationTrigger(timeInterval: fire.timeIntervalSinceNow, repeats: false)))
    }

    static func cancelOverdue() { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [overdueID]) }
}
