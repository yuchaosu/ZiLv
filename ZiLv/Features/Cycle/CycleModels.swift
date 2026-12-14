import Foundation
import SwiftData

/// 经量。`spotting`（点滴出血）不计入月经期，单独出现时不会开始新周期。
enum FlowLevel: String, Codable, CaseIterable, Identifiable {
    case none, spotting, light, medium, heavy
    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "无"
        case .spotting: return "点滴"
        case .light: return "少"
        case .medium: return "中"
        case .heavy: return "多"
        }
    }

    /// 是否算作月经出血（用于推导经期）
    var isPeriod: Bool {
        switch self {
        case .light, .medium, .heavy: return true
        case .none, .spotting: return false
        }
    }

    /// 用于日历中的经量圆点数量
    var dots: Int {
        switch self {
        case .none: return 0
        case .spotting, .light: return 1
        case .medium: return 2
        case .heavy: return 3
        }
    }
}

/// 常见经期相关症状
enum CycleSymptom {
    static let all = ["痛经", "腰酸", "头痛", "乳房胀痛", "情绪波动", "疲劳", "腹胀", "食欲增加", "痘痘",
                      "失眠", "腹泻", "恶心"]
}

/// 某一天的经期记录。每天最多一条（按 `date` 去重）。
@Model
final class PeriodDay {
    /// 当天零点
    var date: Date
    var flowRaw: String
    var symptoms: [String]
    var note: String
    /// 写入「健康」后的样本 UUID，用于修改/删除时同步移除
    var healthSampleID: String?
    /// 写入「健康」时是否标记为周期开始（推导结果变化时需要重写样本）
    var syncedAsCycleStart: Bool

    init(date: Date, flow: FlowLevel = .none, symptoms: [String] = [], note: String = "") {
        self.date = Calendar.current.startOfDay(for: date)
        self.flowRaw = flow.rawValue
        self.symptoms = symptoms
        self.note = note
        self.healthSampleID = nil
        self.syncedAsCycleStart = false
    }

    var flow: FlowLevel {
        get { FlowLevel(rawValue: flowRaw) ?? .none }
        set { flowRaw = newValue.rawValue }
    }

    /// 没有任何内容的记录可以删除
    var isEmpty: Bool { flow == .none && symptoms.isEmpty && note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

/// 无历史记录时使用的默认值，以及「月经结束」的手动标记，保存在 UserDefaults
enum CycleSettings {
    /// 经期功能开关（只对女性生效，默认开启）
    static let enabledKey = "cycle_enabled"
    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    static func isEnabled(for profile: UserProfile?) -> Bool { profile?.sex == .female && isEnabled }

    static let defaultCycleKey = "cycle_default_cycle_length"
    /// 固定周期长度：打开后一直按「周期长度」预测，不按记录自动计算（默认关）
    static let fixedCycleKey = "cycle_fixed_cycle_length"
    static var fixedCycleLength: Int? {
        UserDefaults.standard.bool(forKey: fixedCycleKey) ? defaultCycleLength : nil
    }
    static let defaultPeriodKey = "cycle_default_period_length"
    static let endedPeriodKey = "cycle_ended_period_start"

    static var defaultCycleLength: Int {
        let v = UserDefaults.standard.integer(forKey: defaultCycleKey)
        return (21...45).contains(v) ? v : 28
    }

    static var defaultPeriodLength: Int {
        let v = UserDefaults.standard.integer(forKey: defaultPeriodKey)
        return (2...10).contains(v) ? v : 5
    }

    /// 用户点击「月经结束」时所在经期的开始日
    static var endedPeriodStart: Date? {
        get {
            let t = UserDefaults.standard.double(forKey: endedPeriodKey)
            return t > 0 ? Date(timeIntervalSince1970: t) : nil
        }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue.timeIntervalSince1970, forKey: endedPeriodKey)
            } else {
                UserDefaults.standard.removeObject(forKey: endedPeriodKey)
            }
        }
    }
}

extension CyclePredictor {
    /// 由 SwiftData 记录构建预测器（读取用户设置的默认值）
    init(records: [PeriodDay], today: Date = .now, calendar: Calendar = .current) {
        self.init(flowDays: records.map { ($0.date, $0.flow) },
                  today: today,
                  defaultCycleLength: CycleSettings.defaultCycleLength,
                  defaultPeriodLength: CycleSettings.defaultPeriodLength,
                  endedPeriodStart: CycleSettings.endedPeriodStart,
                  fixedCycleLength: CycleSettings.fixedCycleLength,
                  calendar: calendar)
    }
}
