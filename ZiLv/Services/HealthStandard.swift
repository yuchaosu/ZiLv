import Foundation

// 成分健康度的三种判断标准（中国 / 美国 FDA / 欧洲）。纯规则、本机计算；依据写在这里便于核对。
//
// 中国（每 100 g，液体每 100 mL）
//   “低 / 无”：GB 28050-2011《预包装食品营养标签通则》附录 C 营养声称条件——
//     无脂 ≤0.5 g；低脂 ≤3 g（液体 ≤1.5 g）；无饱和脂肪 ≤0.1 g；低饱和脂肪 ≤1.5 g（液体 ≤0.75 g）且供能 ≤10%；
//     无糖 ≤0.5 g；低糖 ≤5 g；无钠 ≤5 mg；极低钠 ≤40 mg；低钠 ≤120 mg；
//     蛋白质来源 ≥10% NRV（6 g，液体 3 g）、高蛋白 ≥20% NRV（12 g，液体 6 g）；
//     膳食纤维来源 ≥3 g（液体 1.5 g）、高膳食纤维 ≥6 g（液体 3 g）；低能量 ≤170 kJ（液体 ≤80 kJ）、无能量（液体）≤17 kJ。
//   “高”：GB 28050 只规定“低 / 无”，没有“高”。本应用的方法：每 100 g（mL）达到每日参考量的 20% 记为“高”。
//     每日参考量：脂肪 60 g、饱和脂肪 20 g、钠 2000 mg（GB 28050 附录 A 营养素参考值 NRV）；
//     糖 50 g（《中国居民膳食指南（2022）》：添加糖每天不超过 50 g，最好 25 g 以下；NRV 没有糖）。
//     即：脂肪 ≥12 g、饱和脂肪 ≥4 g、糖 ≥10 g、钠 ≥400 mg 为“高”；介于低和高之间为“中”。
//
// 美国 FDA（每份；没有份量时按每 100 g / mL 估算）
//   %DV：21 CFR 101.9（2016 新版营养标签）每日参考值——总脂肪 78 g、饱和脂肪 20 g、钠 2300 mg、添加糖 50 g、
//     膳食纤维 28 g、蛋白质 50 g；总糖没有 DV。FDA 消费者指南：“5% DV or less is low, 20% DV or more is high”。
//   声称（按参考份量 RACC，这里用标签份量近似）：21 CFR 101.62 无脂 <0.5 g、低脂 ≤3 g、无饱和脂肪 <0.5 g（且反式 <0.5 g）、
//     低饱和脂肪 ≤1 g 且供能 ≤15%；21 CFR 101.61 无钠 <5 mg、极低钠 ≤35 mg、低钠 ≤140 mg；21 CFR 101.60(c) 无糖 <0.5 g；
//     21 CFR 101.54 膳食纤维“良好来源”10–19% DV、“高 / 丰富”≥20% DV。
//
// 欧洲（每 100 g，饮料每 100 mL）
//   交通灯：英国 FSA / DHSC 2016 正面营养标签指南（参考摄入量 RI 取自欧盟 Reg. (EU) 1169/2011 附录 XIII）。
//   Nutri-Score：2023 年更新算法（一般食品 2023 年、饮料 2023 年科学委员会报告；点数表见瑞士 BLV《Nutri-Score FAQ》
//     与法国公共卫生署 Santé publique France《Nutri-Score 2023 update》）。见 NutriScore。
//
// 添加剂的地区差异（只收录确定的监管事实，见 AdditiveCatalog.regional）。

/// 成分健康度采用的标准
enum HealthStandard: String, CaseIterable, Identifiable {
    case china, fda, eu
    var id: String { rawValue }

    /// 用户选过的标准（UserDefaults）；空 = 跟随「饮食分析标准」
    static let storageKey = "product_health_standard"

    /// 短名（卡片上的选择器、说明文字）
    var title: String {
        switch self {
        case .china: return "中国标准"
        case .fda: return "美国 FDA"
        case .eu: return "欧盟"
        }
    }

    /// 卡片底部的方法说明（短名，不写标准编号）
    var method: String {
        switch self {
        case .china:
            return "中国标准：“低 / 无”按中国营养标签的营养声称条件（每 100 g / mL）；“高”为本应用的方法——每 100 g（mL）达到每日参考量的 20%（脂肪 60 g、饱和脂肪 20 g、钠 2000 mg 取营养素参考值，糖 50 g 取中国居民膳食指南的上限）。添加剂按中国许可状态。"
        case .fda:
            return "美国 FDA：按每份占每日参考值的百分比，5% 以下为低、20% 以上为高；没有份量时按每 100 g / mL 估算。“低钠”等声称按 FDA 的声称条件（以标签份量近似参考份量）。添加剂按美国许可状态。"
        case .eu:
            return "欧盟：交通灯按英国食品标准局每 100 g（饮料每 100 mL）阈值；营养评分（Nutri-Score）按 2023 年更新算法估算（不知道果蔬豆类含量时按 0 计）。添加剂按欧盟许可状态。"
        }
    }

    /// 设置里的完整名称（标准编号 + 名称、机构全称、法规双语名称）
    var fullTitle: String {
        switch self {
        case .china: return "中国标准：GB 28050《预包装食品营养标签通则》、GB 2760《食品添加剂使用标准》、《中国居民膳食指南（2022）》"
        case .fda: return "美国食品药品监督管理局（FDA, U.S. Food and Drug Administration）：营养成分表每日参考值（Daily Value）与营养声称规定"
        case .eu: return "欧盟：英国食品标准局包装正面营养标识指南（FSA Front-of-Pack Nutrition Labelling Guidance）、营养评分（Nutri-Score，2023 更新算法）、欧盟食品信息法规（Regulation (EU) No 1169/2011 on the provision of food information to consumers）、欧盟食品添加剂法规（Regulation (EC) No 1333/2008 on food additives）"
        }
    }

    /// 没选过时跟随「饮食分析标准」：美国 → FDA，其余（中国、中国 + 美国）→ 中国
    static func following(_ n: NutritionStandard) -> HealthStandard { n == .us ? .fda : .china }

    static func resolve(stored: String?, nutrition: NutritionStandard) -> HealthStandard {
        HealthStandard(rawValue: stored ?? "") ?? following(nutrition)
    }

    static func current(in defaults: UserDefaults = .standard) -> HealthStandard {
        let n = NutritionStandard(rawValue: defaults.string(forKey: NutritionStandard.storageKey) ?? "") ?? .both
        return resolve(stored: defaults.string(forKey: storageKey), nutrition: n)
    }

    static var current: HealthStandard { current() }

    /// 记住选择；nil = 恢复跟随饮食分析标准
    static func remember(_ s: HealthStandard?, in defaults: UserDefaults = .standard) {
        if let s { defaults.set(s.rawValue, forKey: storageKey) } else { defaults.removeObject(forKey: storageKey) }
    }
}

// MARK: - 每日参考量

enum HealthReference {
    // 中国：GB 28050 附录 A NRV；糖取《中国居民膳食指南（2022）》添加糖上限
    static let chinaFat = 60.0, chinaSatFat = 20.0, chinaSodiumMg = 2000.0, chinaSugar = 50.0
    /// 中国“高”：每 100 g（mL）达到每日参考量的比例
    static let chinaHighShare = 0.2
    // 美国：21 CFR 101.9(c) 2016 每日参考值（成人及 4 岁以上）
    static let dvFat = 78.0, dvSatFat = 20.0, dvSodiumMg = 2300.0, dvAddedSugar = 50.0, dvFiber = 28.0, dvProtein = 50.0
    /// FDA：%DV ≤5% 低，≥20% 高
    static let fdaLow = 0.05, fdaHigh = 0.2
}

// MARK: - Nutri-Score（2023 更新算法）

/// Nutri-Score 估算结果
struct NutriScore: Equatable {
    enum Letter: String, CaseIterable, Comparable {
        case A, B, C, D, E
        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }
    let letter: Letter
    /// 最终分（N − P）
    let score: Int
    let negative: Int
    let positive: Int
    let beverage: Bool
    /// 计入了蛋白质分（一般食品 N ≥ 11 时不计）
    let proteinCounted: Bool

    /// 一般食品（非饮料、非油脂坚果、非奶酪、非红肉）；数据每 100 g。缺能量、糖、饱和脂肪、钠任何一项返回 nil
    /// 点数表：BLV《Nutri-Score FAQ》表 5、6（2023 更新算法）
    static func food(kJ: Double?, sugar: Double?, saturatedFat: Double?, sodiumMg: Double?,
                     protein: Double?, fiber: Double?, fruitVegLegumePercent: Double = 0) -> NutriScore? {
        guard let kJ, let sugar, let saturatedFat, let sodiumMg else { return nil }
        let salt = sodiumMg * 2.5 / 1000
        let energyP = points(kJ, over: [335, 670, 1005, 1340, 1675, 2010, 2345, 2680, 3015, 3350])
        let sugarP = points(sugar, over: [3.4, 6.8, 10, 14, 17, 20, 24, 27, 31, 34, 37, 41, 44, 48, 51])
        let satP = points(saturatedFat, over: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10])
        let saltP = points(salt, over: stride(from: 0.2, through: 4.0001, by: 0.2).map { ($0 * 10).rounded() / 10 })
        let n = energyP + sugarP + satP + saltP
        let proteinP = points(protein ?? 0, over: [2.4, 4.8, 7.2, 9.6, 12, 14, 17])
        let fiberP = points(fiber ?? 0, over: [3.0, 4.1, 5.2, 6.3, 7.4])
        let fvlP = fruitVegLegumePercent > 80 ? 5 : fruitVegLegumePercent > 60 ? 2 : fruitVegLegumePercent > 40 ? 1 : 0
        let countProtein = n < 11
        let p = fiberP + fvlP + (countProtein ? proteinP : 0)
        let s = n - p
        // 一般食品分级：A ≤0、B 1–2、C 3–10、D 11–18、E ≥19
        let letter: Letter = s <= 0 ? .A : s <= 2 ? .B : s <= 10 ? .C : s <= 18 ? .D : .E
        return NutriScore(letter: letter, score: s, negative: n, positive: p, beverage: false, proteinCounted: countProtein)
    }

    /// 饮料（含奶、含乳饮料、植物饮品）；数据每 100 mL。只有水能得 A
    /// 点数表：BLV《Nutri-Score FAQ》表 9、10（饮料 2023 更新算法）；含非营养性甜味剂 +4 分
    static func beverage(kJ: Double?, sugar: Double?, saturatedFat: Double?, sodiumMg: Double?,
                         protein: Double?, fiber: Double?, sweetened: Bool, isWater: Bool = false,
                         fruitVegLegumePercent: Double = 0) -> NutriScore? {
        if isWater { return NutriScore(letter: .A, score: 0, negative: 0, positive: 0, beverage: true, proteinCounted: false) }
        guard let kJ, let sugar, let saturatedFat, let sodiumMg else { return nil }
        let salt = sodiumMg * 2.5 / 1000
        let energyP = points(kJ, over: [30, 90, 150, 210, 240, 270, 300, 330, 360, 390])
        let sugarP = points(sugar, over: [0.5, 2, 3.5, 5, 6, 7, 8, 9, 10, 11])
        let satP = points(saturatedFat, over: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10])
        let saltP = points(salt, over: stride(from: 0.2, through: 4.0001, by: 0.2).map { ($0 * 10).rounded() / 10 })
        let n = energyP + sugarP + satP + saltP + (sweetened ? 4 : 0)
        let proteinP = points(protein ?? 0, over: [1.2, 1.5, 1.8, 2.1, 2.4, 2.7, 3.0])
        let fiberP = points(fiber ?? 0, over: [3.0, 4.1, 5.2, 6.3, 7.4])
        let fvlP = fruitVegLegumePercent > 80 ? 6 : fruitVegLegumePercent > 60 ? 4 : fruitVegLegumePercent > 40 ? 2 : 0
        let p = proteinP + fiberP + fvlP
        let s = n - p
        // 饮料分级（水以外）：B ≤2、C 3–6、D 7–9、E ≥10
        let letter: Letter = s <= 2 ? .B : s <= 6 ? .C : s <= 9 ? .D : .E
        return NutriScore(letter: letter, score: s, negative: n, positive: p, beverage: true, proteinCounted: true)
    }

    /// 超过第 i 个阈值得 i + 1 分（“> 阈值”）
    static func points(_ v: Double, over thresholds: [Double]) -> Int {
        thresholds.lastIndex { v > $0 + 1e-9 }.map { $0 + 1 } ?? 0
    }
}
