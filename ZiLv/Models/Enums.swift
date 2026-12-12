import Foundation

enum Sex: String, Codable, CaseIterable, Identifiable {
    case male, female
    var id: String { rawValue }
    var title: String { self == .male ? "男" : "女" }
}

enum FitnessGoal: String, Codable, CaseIterable, Identifiable {
    case loseFat, recomp, gainMuscle, keepFit, endurance
    var id: String { rawValue }
    var title: String {
        switch self {
        case .loseFat: return "减脂"
        case .recomp: return "减脂增肌"
        case .gainMuscle: return "增肌"
        case .keepFit: return "塑形 / 保持健康"
        case .endurance: return "提升耐力"
        }
    }
    var symbol: String {
        switch self {
        case .loseFat: return "flame"
        case .recomp: return "arrow.triangle.2.circlepath"
        case .gainMuscle: return "dumbbell"
        case .keepFit: return "figure.cooldown"
        case .endurance: return "figure.run"
        }
    }

    /// 每周体重变化速度的可选值（kg/周）；空数组表示这个目的不按速度计算
    var rateOptions: [Double] {
        switch self {
        case .loseFat: return [0.25, 0.5, 0.75, 1.0]
        case .recomp: return [0, 0.25, 0.5]
        case .gainMuscle: return [0.1, 0.25, 0.5]
        case .keepFit, .endurance: return []
        }
    }
    var defaultRate: Double {
        switch self {
        case .loseFat: return 0.5
        case .recomp: return 0.25
        case .gainMuscle: return 0.25
        case .keepFit, .endurance: return 0
        }
    }
    /// 自定义速度允许的范围（kg/周）；减脂最多 2 kg/周（超过 1%/周会有警告），增肌 / 减脂增肌保持各自的范围
    var rateRange: ClosedRange<Double>? {
        switch self {
        case .loseFat: return 0...2
        case .recomp: return 0...0.5
        case .gainMuscle: return 0...1
        case .keepFit, .endurance: return nil
        }
    }
    /// 把任意速度限制到合理范围（不再静默回退到默认值）
    func clampedRate(_ r: Double) -> Double {
        guard let range = rateRange, r.isFinite else { return defaultRate }
        return min(max(r, range.lowerBound), range.upperBound)
    }
    /// 速度选项的标题
    var rateTitle: String { self == .gainMuscle ? "每周增重" : "每周减重" }
    static func rateLabel(_ r: Double) -> String { r == 0 ? "保持体重" : WeightUnit.current.text(r) }
}

enum ActivityLevel: String, Codable, CaseIterable, Identifiable {
    case sedentary, light, moderate, active, veryActive
    var id: String { rawValue }
    var title: String {
        switch self {
        case .sedentary: return "久坐（办公室，几乎不运动）"
        case .light: return "轻度（每周运动 1-3 次）"
        case .moderate: return "中度（每周运动 3-5 次）"
        case .active: return "高度（每周运动 6-7 次）"
        case .veryActive: return "极高（体力劳动 / 一天两练）"
        }
    }
    /// 不含刻意运动的日常活动系数。运动消耗另外按记录累加，避免重复计算，因此比经典 TDEE 系数略低。
    var factor: Double {
        switch self {
        case .sedentary: return 1.2
        case .light: return 1.3
        case .moderate: return 1.4
        case .active: return 1.5
        case .veryActive: return 1.6
        }
    }
}

enum ExperienceLevel: String, Codable, CaseIterable, Identifiable {
    case beginner, intermediate, advanced
    var id: String { rawValue }
    var title: String {
        switch self {
        case .beginner: return "新手（< 6 个月）"
        case .intermediate: return "进阶（6 个月 - 2 年）"
        case .advanced: return "资深（> 2 年）"
        }
    }
}

enum MealType: String, Codable, CaseIterable, Identifiable {
    case breakfast, lunch, dinner, snack
    var id: String { rawValue }
    var title: String {
        switch self {
        case .breakfast: return "早餐"
        case .lunch: return "午餐"
        case .dinner: return "晚餐"
        case .snack: return "加餐"
        }
    }
    var symbol: String {
        switch self {
        case .breakfast: return "sunrise"
        case .lunch: return "sun.max"
        case .dinner: return "moon.stars"
        case .snack: return "cup.and.saucer"
        }
    }
    static func suggested(for date: Date = .now) -> MealType {
        let h = Calendar.current.component(.hour, from: date)
        switch h {
        case 5..<10: return .breakfast
        case 10..<15: return .lunch
        case 17..<21: return .dinner
        default: return .snack
        }
    }
}

enum FoodSource: String, Codable {
    case database, photo, recipe, manual
    var title: String {
        switch self {
        case .database: return "食物库"
        case .photo: return "拍照识别"
        case .recipe: return "菜谱估算"
        case .manual: return "手动"
        }
    }
}

enum ExerciseCategory: String, Codable, CaseIterable, Identifiable {
    case cardio, strength, ball, flexibility, daily
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cardio: return "有氧"
        case .strength: return "力量"
        case .ball: return "球类"
        case .flexibility: return "柔韧 / 身心"
        case .daily: return "日常活动"
        }
    }
}

/// 饮食分析采用的标准
enum NutritionStandard: String, CaseIterable, Identifiable {
    case both, china, us
    var id: String { rawValue }
    static let storageKey = "nutrition_standard"
    var title: String {
        switch self {
        case .both: return "中国 + 美国"
        case .china: return "中国"
        case .us: return "美国"
        }
    }
    var includesChina: Bool { self != .us }
    var includesUS: Bool { self != .china }
    static var current: NutritionStandard {
        NutritionStandard(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .both
    }
}
