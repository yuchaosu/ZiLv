import Foundation

/// 今天的摘要（iPhone → 手表 → 表盘复杂功能）
struct TodaySnapshot: Codable, Equatable, Sendable {
    static let contextKey = "today"
    static let appGroup = "group.com.ycsu.ZiLv"
    static let defaultsKey = "todaySnapshot"

    var date: Date
    /// 还可以吃（千卡，可为负）
    var remainingKcal: Double
    var budgetKcal: Double
    var intakeKcal: Double
    var proteinG: Double
    var proteinTargetG: Double
    /// 今天的训练（休息日为 nil）
    var workoutTitle: String?
    /// 饮食模式的一行说明（如「16:8 断食中」「5:2 轻断食日」「生酮 碳水剩 12 g」）；普通模式为 nil
    var dietLine: String? = nil
    /// 限时进食：当前进食窗口结束时间（进食中）或下一次开始时间（断食中），表盘用倒计时显示
    var windowEnd: Date? = nil
    var windowOpen: Date? = nil

    var isToday: Bool { Calendar.current.isDateInToday(date) }
    var fraction: Double { budgetKcal > 0 ? min(1, max(0, intakeKcal / budgetKcal)) : 0 }

    static func load() -> TodaySnapshot? {
        guard let d = UserDefaults(suiteName: appGroup)?.data(forKey: defaultsKey) else { return nil }
        return try? JSONDecoder().decode(TodaySnapshot.self, from: d)
    }

    func save() {
        UserDefaults(suiteName: Self.appGroup)?.set(try? JSONEncoder().encode(self), forKey: Self.defaultsKey)
    }
}
