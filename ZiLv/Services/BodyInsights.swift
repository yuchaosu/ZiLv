import Foundation
import SwiftData
import UserNotifications

// MARK: - 蛋白质分餐

/// 每餐蛋白质：约 0.4 g/kg、一天 3–4 餐分配（Schoenfeld & Aragon 2018），加餐不单独要求
enum ProteinPlan {
    static let perMealPerKg = 0.4
    static let reminderKey = "protein_reminder"
    static let reminderID = "protein-evening"

    static func perMeal(weightKg: Double) -> Double { (weightKg * perMealPerKg).rounded() }
    static func countsPerMeal(_ m: MealType) -> Bool { m != .snack }

    /// 晚上 7:30 提醒今天还差多少（达标后取消）
    @MainActor
    static func reschedule(_ context: ModelContext, now: Date = .now) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [reminderID])
        guard UserDefaults.standard.bool(forKey: reminderKey),
              let profile = (try? context.fetch(FetchDescriptor<UserProfile>()))?.first else { return }
        let start = Calendar.current.startOfDay(for: now)
        let foods = (try? context.fetch(FetchDescriptor<FoodEntry>(predicate: #Predicate { $0.date >= start }))) ?? []
        let eaten = foods.reduce(0) { $0 + $1.protein }
        let target = CalorieCalculator.targets(for: profile).protein
        let gap = target - eaten
        guard gap > 15, let fire = Calendar.current.date(bySettingHour: 19, minute: 30, second: 0, of: now), fire > now else { return }
        let c = UNMutableNotificationContent()
        c.title = "蛋白质还差 \(Int(gap)) 克"
        c.body = "今天目标 \(Int(target)) 克，已吃 \(Int(eaten)) 克。晚餐可以多一份鸡蛋、鱼、瘦肉、豆腐或奶。"
        c.sound = .default
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        try? await center.add(UNNotificationRequest(identifier: reminderID, content: c,
                                                    trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
    }
}

// MARK: - 体重趋势与实测消耗

enum WeightTrend {
    struct Point: Equatable { var date: Date; var raw: Double; var trend: Double }

    /// 指数平滑（每天权重 0.1，约等于 10 天平均），按天处理，同一天取最后一次
    static func smoothed(_ records: [(date: Date, kg: Double)], alpha: Double = 0.1) -> [Point] {
        let cal = Calendar.current
        var byDay: [Date: Double] = [:]
        for r in records.sorted(by: { $0.date < $1.date }) { byDay[cal.startOfDay(for: r.date)] = r.kg }
        var out: [Point] = []
        var trend: Double?
        var lastDay: Date?
        for day in byDay.keys.sorted() {
            let raw = byDay[day]!
            if let t = trend, let ld = lastDay {
                // 中间没称的日子按天数衰减
                let gap = max(1, cal.dateComponents([.day], from: ld, to: day).day ?? 1)
                let a = 1 - pow(1 - alpha, Double(gap))
                trend = t + a * (raw - t)
            } else {
                trend = raw
            }
            lastDay = day
            out.append(Point(date: day, raw: raw, trend: trend!))
        }
        return out
    }

    struct Expenditure: Equatable {
        /// 不含运动的日常消耗估计（与公式的「日常消耗」对应）
        var baseline: Double
        var days: Int
        var loggedDays: Int
        var trendChangeKg: Double
    }

    static let adaptiveKey = "adaptive_tdee"
    static let adaptiveValueKey = "adaptive_tdee_value"

    /// 实测消耗：最近 28 天平均摄入 − 体重趋势变化折算的热量 − 平均运动消耗。
    /// 至少 14 天有饮食记录、窗口首尾都有体重时才给出。
    static func expenditure(foods: [(date: Date, kcal: Double)], workouts: [(date: Date, kcal: Double)],
                            weights: [(date: Date, kg: Double)], now: Date = .now, window: Int = 28) -> Expenditure? {
        let cal = Calendar.current
        let end = cal.startOfDay(for: now)   // 今天还没吃完，不计
        guard let start = cal.date(byAdding: .day, value: -window, to: end) else { return nil }
        let inWindow = foods.filter { $0.date >= start && $0.date < end }
        var perDay: [Date: Double] = [:]
        for f in inWindow { perDay[cal.startOfDay(for: f.date), default: 0] += f.kcal }
        // 只算记录得比较完整的日子（≥ 800 千卡）
        let logged = perDay.filter { $0.value >= 800 }
        guard logged.count >= 14 else { return nil }
        let trend = smoothed(weights.filter { $0.date >= cal.date(byAdding: .day, value: -window - 14, to: end)! && $0.date < end })
        guard let first = trend.first(where: { $0.date >= start }) ?? trend.first, let last = trend.last,
              cal.dateComponents([.day], from: first.date, to: last.date).day ?? 0 >= 14 else { return nil }
        let span = Double(max(1, cal.dateComponents([.day], from: first.date, to: last.date).day ?? 1))
        let avgIntake = logged.values.reduce(0, +) / Double(logged.count)
        let change = last.trend - first.trend
        let exercise = workouts.filter { $0.date >= start && $0.date < end }.reduce(0) { $0 + $1.kcal } / Double(window)
        let baseline = avgIntake - change * 7700 / span - exercise
        return Expenditure(baseline: baseline, days: Int(span), loggedDays: logged.count, trendChangeKg: change)
    }

    /// 按实测校准：开启且有估计值时，用它代替公式的日常消耗（限制在基础代谢的 1.0–2.5 倍之间）
    static func calibratedBaseline(formula: Double, bmr: Double) -> Double {
        guard UserDefaults.standard.bool(forKey: adaptiveKey) else { return formula }
        let v = UserDefaults.standard.double(forKey: adaptiveValueKey)
        guard v > 0 else { return formula }
        return min(max(v, bmr), bmr * 2.5)
    }
}
