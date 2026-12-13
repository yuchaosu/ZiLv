import Foundation

// App 统一的三种营养标准（中国 / 美国 FDA / 欧盟）。纯规则、本机计算；依据写在这里便于核对。
//
// 中国（每 100 g，液体每 100 mL）
//   版本：直接采用 GB 28050-2025《预包装食品营养标签通则》（2025-03-16 发布、2027-03-16 实施，替代 2011 版）。
//     与 2011 版相比：营养声称阈值不变；NRV 维生素 D 5 → 10 µg、锌 15 → 11 mg、碘 150 → 120 µg、硒 50 → 60 µg、
//     铜 1.5 → 0.8 mg、生物素 30 → 40 µg、胆碱 450 → 500 mg，取消胆固醇 NRV；饱和脂肪、糖改为强制标示；
//     新增“儿童青少年应避免过量摄入盐油糖”提示语（所有须标营养标签的预包装食品都印，见 ChinaLabelRules）。
//     声称：删去“低蛋白质”；新增 n-3 多不饱和脂肪酸含量声称（本应用无 n-3 数据，不判断）；比较声称新增“减少饱和脂肪”、
//     删去“减少蛋白质”“减少胆固醇”（比较声称要有参考食品，本应用不判断）；豁免范围改为最大表面积 ≤40 cm² 等。
//     2011 版附录 C 注“无 / 低饱和脂肪中的饱和脂肪指饱和脂肪与反式脂肪之和”在 2025 版删去：本应用只按饱和脂肪判断。
//   “低 / 无”：附录 C 营养声称条件——
//     无脂 ≤0.5 g；低脂 ≤3 g（液体 ≤1.5 g）；无饱和脂肪 ≤0.1 g；低饱和脂肪 ≤1.5 g（液体 ≤0.75 g）且供能 ≤10%；
//     无糖 ≤0.5 g；低糖 ≤5 g；无钠 ≤5 mg；极低钠 ≤40 mg；低钠 ≤120 mg；
//     蛋白质来源 ≥10% NRV（6 g，液体 3 g）或每 420 kJ ≥3 g、高蛋白 ≥20% NRV（12 g，液体 6 g）或每 420 kJ ≥6 g；
//     膳食纤维来源 ≥3 g（液体 1.5 g）或每 420 kJ ≥1.5 g、高膳食纤维 ≥6 g（液体 3 g）或每 420 kJ ≥3 g；
//     无反式脂肪酸 ≤0.3 g；
//     无能量 ≤17 kJ（固体每 100 g、液体每 100 mL 都适用）；低能量 ≤170 kJ/100 g（液体 ≤80 kJ/100 mL）；
//     无能量、低能量都还要求脂肪供能 ≤ 总能量的 50%（脂肪 g × 37 / kJ ≤ 0.5；不知道脂肪时不判断这一条）。
//   “高”：GB 28050 只规定“低 / 无”，没有“高”。本应用的方法：每 100 g（mL）达到每日参考量的 20% 记为“高”。
//     每日参考量：脂肪 60 g、饱和脂肪 20 g、钠 2000 mg（GB 28050-2025 附录 A 营养素参考值 NRV）；
//     糖 50 g（《中国居民膳食指南（2022）》：添加糖每天不超过 50 g，最好 25 g 以下；NRV 没有糖）。
//     即：脂肪 ≥12 g、饱和脂肪 ≥4 g、糖 ≥10 g、钠 ≥400 mg 为“高”；介于低和高之间为“中”。
//
// 美国 FDA（每份；没有份量时按每 100 g / mL 估算）
//   %DV：21 CFR 101.9（2016 新版营养标签）每日参考值——总脂肪 78 g、饱和脂肪 20 g、钠 2300 mg、添加糖 50 g、
//     膳食纤维 28 g、蛋白质 50 g；总糖没有 DV。FDA 消费者指南：“5% DV or less is low, 20% DV or more is high”。
//   声称（按参考份量 RACC，这里用标签份量近似）：21 CFR 101.62 无脂 <0.5 g、低脂 ≤3 g、无饱和脂肪 <0.5 g（且反式 <0.5 g）、
//     低饱和脂肪 ≤1 g 且供能 ≤15%；21 CFR 101.61 无钠 <5 mg、极低钠 ≤35 mg、低钠 ≤140 mg；21 CFR 101.60(c) 无糖 <0.5 g；
//     21 CFR 101.54 膳食纤维“良好来源”10–19% DV、“高 / 丰富”≥20% DV。
//     小份量（RACC ≤30 g 或 ≤2 汤匙，这里按标签份量 ≤30 g / mL 近似）：低脂、低钠、极低钠还须每 50 g 也满足同一限量
//     （101.62(b)(2)(i)(B)、101.61(b)(4)(i)(B)、(b)(5)(i)(B)）。
//
// 欧洲（每 100 g，饮料每 100 mL）
//   交通灯：英国 FSA / DHSC 2016 正面营养标签指南（参考摄入量 RI 取自欧盟 Reg. (EU) 1169/2011 附录 XIII）。
//     另有每份规则：食品每份 >100 g 时，每份超过 RI 的 30%（脂肪 21 g、饱和脂肪 6 g、糖 27 g、盐 1.8 g）即为红；
//     饮料每份 >150 mL 时，每份超过 RI 的 15%（10.5 / 3 / 13.5 / 0.9 g）即为红。见 ProductHealth.fsaLights。
//   Nutri-Score：2023 年更新算法（一般食品 2022 年、饮料 2023 年科学委员会报告；点数表见瑞士 BLV《Nutri-Score FAQ》
//     与法国公共卫生署 Santé publique France《Nutri-Score 2023 update》）。分一般食品、饮料、油脂坚果种子、奶酪、红肉五类，
//     汤和食用油即使按毫升标注也不用饮料算法。见 NutriScore。
//
// 添加剂的地区差异（只收录确定的监管事实，见 AdditiveCatalog.regional）。

/// 全 App 统一的营养标准（中国 / 美国 FDA / 欧盟）：每日营养素参考摄入量、成品营养分析（声称、高低判断）、
/// 成分健康度、日历里的饮食建议、发给 AI 的统计摘要都按它。设置 → 单位与营养标准里选（「主标准」）；分析卡片可同时显示三种标准（AnalysisDisplay），但只在设置或展开行的「设为主标准」改主标准。
///
/// 迁移（旧版本有两个设置）：旧「成分健康度标准」（product_health_standard）选过的优先；
/// 否则按旧「饮食分析标准」（nutrition_standard）：美国 → FDA，中国、中国 + 美国（默认）→ 中国。
/// 旧版「中国 + 美国」会把两国的结论并排显示；统一后只按一个标准显示，不再保留第二列。
enum HealthStandard: String, CaseIterable, Identifiable {
    case china, fda, eu
    var id: String { rawValue }

    /// 统一后的设置（UserDefaults）
    static let storageKey = "app_nutrition_standard"
    /// 旧版的两个设置（只用于迁移）
    static let legacyHealthKey = "product_health_standard"
    static let legacyNutritionKey = "nutrition_standard"

    /// 短名（选择器、说明文字）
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
            return "欧盟：交通灯按英国食品标准局每 100 g（饮料每 100 mL）阈值；“低 / 无 / 来源 / 高”按欧盟营养声称条件（每 100 g / mL）；营养评分（Nutri-Score）按 2023 年更新算法估算（不知道果蔬豆类含量时按 0 计）。添加剂按欧盟许可状态。"
        }
    }

    /// 设置、关于里的完整名称（标准编号 + 名称、机构全称、法规双语名称）
    var fullTitle: String {
        switch self {
        case .china:
            return "中国标准：\(ChinaNRV.fullName)、GB 2760-2024《食品添加剂使用标准》、GB 7718-2025《预包装食品标签通则》、《中国居民膳食指南（2022）》、《中国居民膳食营养素参考摄入量（2023 版）》"
        case .fda:
            return "美国 FDA：美国食品药品监督管理局（FDA, U.S. Food and Drug Administration）营养成分表每日参考值（Daily Value，%DV）与营养声称规定（21 CFR 101）；美国膳食指南（Dietary Guidelines for Americans）；膳食营养素参考摄入量（Dietary Reference Intakes, DRI）"
        case .eu:
            return "欧盟：欧盟食品信息法规（Regulation (EU) No 1169/2011 on the provision of food information to consumers）、欧盟食品营养与健康声称法规（Regulation (EC) No 1924/2006 on nutrition and health claims made on foods）、欧洲食品安全局膳食参考值（EFSA Dietary Reference Values）、欧盟食品添加剂法规（Regulation (EC) No 1333/2008 on food additives）、英国食品标准局包装正面营养标识指南（FSA Front-of-Pack Nutrition Labelling Guidance）、营养评分（Nutri-Score，2023 更新算法）"
        }
    }

    /// 每日参考摄入量的来源（微量营养素页脚，短名）
    var intakeSource: String {
        switch self {
        case .china: return "中国居民膳食营养素参考摄入量"
        case .fda: return "美国膳食营养素参考摄入量（DRI）"
        case .eu: return "欧洲食品安全局膳食参考值（EFSA）"
        }
    }

    /// 钠的每日上限（mg）：中国 2000（DRIs / NRV）、美国 2300（DV / DGA）、欧盟 2000（EFSA 2019 钠的安全充足摄入量）
    var sodiumLimitMg: Double { self == .fda ? 2300 : 2000 }

    /// 旧版设置推出来的标准（没有新设置时）
    static func legacy(in defaults: UserDefaults = .standard) -> HealthStandard {
        if let h = HealthStandard(rawValue: defaults.string(forKey: legacyHealthKey) ?? "") { return h }
        return defaults.string(forKey: legacyNutritionKey) == "us" ? .fda : .china
    }

    static func current(in defaults: UserDefaults = .standard) -> HealthStandard {
        HealthStandard(rawValue: defaults.string(forKey: storageKey) ?? "") ?? legacy(in: defaults)
    }

    static var current: HealthStandard { current() }

    /// 启动时：把旧版的两个设置合并成一个，并删掉旧键。已有新设置时不动
    static func migrateIfNeeded(_ defaults: UserDefaults = .standard) {
        if HealthStandard(rawValue: defaults.string(forKey: storageKey) ?? "") == nil {
            defaults.set(legacy(in: defaults).rawValue, forKey: storageKey)
        }
        defaults.removeObject(forKey: legacyHealthKey)
        defaults.removeObject(forKey: legacyNutritionKey)
    }

    static func set(_ s: HealthStandard, in defaults: UserDefaults = .standard) {
        defaults.set(s.rawValue, forKey: storageKey)
    }
}

// MARK: - 每日参考量

enum HealthReference {
    // 中国：GB 28050-2025 附录 A NRV（与 2011 版相同）；糖取《中国居民膳食指南（2022）》添加糖上限
    static let chinaFat = 60.0, chinaSatFat = 20.0, chinaSodiumMg = 2000.0, chinaSugar = 50.0
    /// 中国“高”：每 100 g（mL）达到每日参考量的比例
    static let chinaHighShare = 0.2
    // 美国：21 CFR 101.9(c) 2016 每日参考值（成人及 4 岁以上）
    static let dvFat = 78.0, dvSatFat = 20.0, dvSodiumMg = 2300.0, dvAddedSugar = 50.0, dvFiber = 28.0, dvProtein = 50.0
    /// FDA：%DV ≤5% 低，≥20% 高
    static let fdaLow = 0.05, fdaHigh = 0.2
    // 欧盟：Reg. (EU) 1169/2011 附录 XIII B 部分 能量与营养素参考摄入量（RI，成人）
    static let riKcal = 2000.0, riKJ = 8400.0, riFat = 70.0, riSatFat = 20.0, riCarbs = 260.0, riSugar = 90.0,
               riProtein = 50.0, riSalt = 6.0
}

// MARK: - 中国营养素参考值（GB 28050-2025）

/// GB 28050-2025 附录 A 表 A.1 营养素参考值（NRV）。直接采用最新版（2025-03-16 发布、2027-03-16 强制实施，允许提前使用）
enum ChinaNRV {
    /// 标准编号（只在设置、关于里出现）
    static let code = "GB 28050-2025"
    /// 设置 / 关于里的完整名称
    static let fullName = "GB 28050-2025《预包装食品营养标签通则》"

    /// 单位同 Micro.unit。维生素 A 按 μg RE、维生素 E 按 mg α-TE、烟酸按 mg、叶酸按 μg DFE。铬、钼、氯没有 NRV；糖没有 NRV。
    /// 核对：GB 28050-2025 正文表 A.1（FAOLEX chn233855）。与 2011 版相比改了 7 项：维生素 D 5 → 10 μg、生物素 30 → 40 μg、胆碱 450 → 500 mg、锌 15 → 11 mg、
    /// 碘 150 → 120 μg、硒 50 → 60 μg、铜 1.5 → 0.8 mg；取消胆固醇 NRV（2011 版 300 mg）。
    static let micro: [Micro: Double] = [
        .vitaminA: 800, .vitaminD: 10, .vitaminE: 14, .vitaminK: 80, .thiamin: 1.4, .riboflavin: 1.4, .vitaminB6: 1.4,
        .vitaminB12: 2.4, .vitaminC: 100, .niacin: 14, .folate: 400, .pantothenicAcid: 5, .biotin: 40, .choline: 500,
        .calcium: 800, .phosphorus: 700, .potassium: 2000, .magnesium: 300, .iron: 15, .zinc: 11,
        .iodine: 120, .selenium: 60, .copper: 0.8, .fluoride: 1, .manganese: 3,
    ]
}

// MARK: - 中国营养标签的标示要求（GB 28050-2025）

/// GB 28050-2025 第 4 章强制标示内容。核对：标准正文 4.1、4.5（FAOLEX chn233855）与澎湃 / 网易解读文章。
enum ChinaLabelRules {
    /// 4.1：能量 + 蛋白质、脂肪、饱和脂肪、碳水化合物、糖、钠（“1+6”，2011 版是“1+4”，新增饱和脂肪和糖）
    static let mandatory = ["能量", "蛋白质", "脂肪", "饱和脂肪", "碳水化合物", "糖", "钠"]

    /// 4.5：营养成分表下方的提示语。对所有须标营养标签的预包装食品都要求，与产品本身盐油糖高低无关，所以只在标准说明里提到
    static let saltOilSugarStatement = "儿童青少年应避免过量摄入盐油糖"

    /// 扫描页还空着的强制标示项（按 mandatory 的顺序）。数值 0 算已填
    static func missingMandatory(_ e: LabelEdit) -> [String] {
        let values: [Double?] = [e.kcal, e.protein, e.fat, e.saturatedFat, e.carbs, e.sugar, e.sodiumMg]
        return zip(mandatory, values).filter { $0.1 == nil }.map(\.0)
    }

    /// 只对中国大陆格式的营养成分表提示（美国 Nutrition Facts、欧盟营养声明、台湾「營養標示」的强制项不同）
    static func appliesTo(format: String, rawLines: [String]) -> Bool {
        guard !format.contains("美国"), !format.contains("欧盟") else { return false }
        let traditional = ["營養標示", "營養成分", "熱量", "蛋白質"]
        return !rawLines.contains { line in traditional.contains { line.contains($0) } }
    }

    /// 扫描页的中性提示（没印的项可以留空）；都填了返回 nil
    static func missingHint(_ e: LabelEdit) -> String? {
        let m = missingMandatory(e)
        guard !m.isEmpty else { return nil }
        return "中国标准要求营养成分表标示能量和蛋白质、脂肪、饱和脂肪、碳水化合物、糖、钠。还空着：\(m.joined(separator: "、"))。包装上有就补上，没印的可以留空。"
    }

    /// 设置 → 标准说明里的标示要求（可以写标准编号）。
    /// 与 2011 版的区别（“1+4”→“1+6”、删去“低蛋白质”、新增 n-3 声称与“减少饱和脂肪”比较声称）只写在代码注释里，界面不特别说明
    static var settingsNote: String {
        "\(ChinaNRV.code) 要求营养成分表强制标示能量和蛋白质、脂肪、饱和脂肪、碳水化合物、糖、钠，"
            + "并在营养成分表下方标示“\(saltOilSugarStatement)”——这句提示语所有须标营养标签的预包装食品都要印，不代表这个产品盐油糖偏高。"
            + "n-3 多不饱和脂肪酸声称和比较声称（需要同类参考食品）本应用不判断。"
    }
}

// MARK: - Nutri-Score（2023 更新算法）

/// Nutri-Score 的食品类别（2023 更新算法分开计算）
enum NutriCategory: String, CaseIterable, Identifiable {
    /// 一般食品（含按毫升标注的汤）
    case general
    /// 饮料（含奶、含乳饮料、植物饮品；不含汤、食用油）
    case beverage
    /// 油脂、坚果和种子（含食用油、黄油、坚果酱）
    case fats
    /// 奶酪（蛋白质总是计分）
    case cheese
    /// 红肉及其制品（蛋白质最多 2 分）
    case redMeat

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "一般食品"
        case .beverage: return "饮料"
        case .fats: return "油脂坚果"
        case .cheese: return "奶酪"
        case .redMeat: return "红肉"
        }
    }
}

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
    let category: NutriCategory
    /// 计入了蛋白质分（一般食品 N ≥ 11、油脂坚果 N ≥ 7 时不计；奶酪总是计）
    let proteinCounted: Bool

    var beverage: Bool { category == .beverage }

    static let sugarFood: [Double] = [3.4, 6.8, 10, 14, 17, 20, 24, 27, 31, 34, 37, 41, 44, 48, 51]
    static let saltTable: [Double] = stride(from: 0.2, through: 4.0001, by: 0.2).map { ($0 * 10).rounded() / 10 }
    static let proteinFood: [Double] = [2.4, 4.8, 7.2, 9.6, 12, 14, 17]
    static let fiberTable: [Double] = [3.0, 4.1, 5.2, 6.3, 7.4]

    /// 一般食品、奶酪、红肉；数据每 100 g。缺能量、糖、饱和脂肪、钠任何一项返回 nil
    /// 点数表：BLV《Nutri-Score FAQ》表 5、6（2023 更新算法）。奶酪：蛋白质总是计分；红肉：蛋白质最多 2 分
    static func food(kJ: Double?, sugar: Double?, saturatedFat: Double?, sodiumMg: Double?,
                     protein: Double?, fiber: Double?, fruitVegLegumePercent: Double = 0,
                     category: NutriCategory = .general) -> NutriScore? {
        guard let kJ, let sugar, let saturatedFat, let sodiumMg else { return nil }
        let salt = sodiumMg * 2.5 / 1000
        let energyP = points(kJ, over: [335, 670, 1005, 1340, 1675, 2010, 2345, 2680, 3015, 3350])
        let sugarP = points(sugar, over: sugarFood)
        let satP = points(saturatedFat, over: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10])
        let saltP = points(salt, over: saltTable)
        let n = energyP + sugarP + satP + saltP
        var proteinP = points(protein ?? 0, over: proteinFood)
        if category == .redMeat { proteinP = min(proteinP, 2) }
        let fiberP = points(fiber ?? 0, over: fiberTable)
        let fvlP = fruitVegLegumePercent > 80 ? 5 : fruitVegLegumePercent > 60 ? 2 : fruitVegLegumePercent > 40 ? 1 : 0
        let countProtein = n < 11 || category == .cheese
        let p = fiberP + fvlP + (countProtein ? proteinP : 0)
        let s = n - p
        // 一般食品分级：A ≤0、B 1–2、C 3–10、D 11–18、E ≥19
        let letter: Letter = s <= 0 ? .A : s <= 2 ? .B : s <= 10 ? .C : s <= 18 ? .D : .E
        let cat: NutriCategory = category == .cheese || category == .redMeat ? category : .general
        return NutriScore(letter: letter, score: s, negative: n, positive: p, category: cat, proteinCounted: countProtein)
    }

    /// 油脂、坚果和种子；数据每 100 g。能量改用“饱和脂肪供能”（饱和脂肪 g × 37 kJ），饱和脂肪改用“饱和脂肪占总脂肪的比例”；
    /// 糖、盐、蛋白质、纤维同一般食品；N ≥ 7 时不计蛋白质。分级：A ≤ −6、B −5–2、C 3–10、D 11–18、E ≥19
    static func fats(sugar: Double?, saturatedFat: Double?, fat: Double?, sodiumMg: Double?,
                     protein: Double?, fiber: Double?, fruitVegLegumePercent: Double = 0) -> NutriScore? {
        guard let sugar, let saturatedFat, let sodiumMg else { return nil }
        let salt = sodiumMg * 2.5 / 1000
        let energyP = points(saturatedFat * 37, over: [120, 240, 360, 480, 600, 720, 840, 960, 1080, 1200])
        let ratio = (fat ?? 0) > 0 ? saturatedFat / fat! * 100 : 0
        let ratioP = ratioPoints(ratio)
        let n = energyP + points(sugar, over: sugarFood) + ratioP + points(salt, over: saltTable)
        let proteinP = points(protein ?? 0, over: proteinFood)
        let fiberP = points(fiber ?? 0, over: fiberTable)
        let fvlP = fruitVegLegumePercent > 80 ? 5 : fruitVegLegumePercent > 60 ? 2 : fruitVegLegumePercent > 40 ? 1 : 0
        let countProtein = n < 7
        let p = fiberP + fvlP + (countProtein ? proteinP : 0)
        let s = n - p
        let letter: Letter = s <= -6 ? .A : s <= 2 ? .B : s <= 10 ? .C : s <= 18 ? .D : .E
        return NutriScore(letter: letter, score: s, negative: n, positive: p, category: .fats, proteinCounted: countProtein)
    }

    /// 饱和脂肪 / 总脂肪（%）的点数：<10 为 0 分，每 6 个百分点加 1 分，≥64 为 10 分
    static func ratioPoints(_ ratio: Double) -> Int {
        [10.0, 16, 22, 28, 34, 40, 46, 52, 58, 64].lastIndex { ratio >= $0 - 1e-9 }.map { $0 + 1 } ?? 0
    }

    /// 饮料（含奶、含乳饮料、植物饮品）；数据每 100 mL。只有水能得 A
    /// 点数表：BLV《Nutri-Score FAQ》表 9、10（饮料 2023 更新算法）；含非营养性甜味剂 +4 分
    static func beverage(kJ: Double?, sugar: Double?, saturatedFat: Double?, sodiumMg: Double?,
                         protein: Double?, fiber: Double?, sweetened: Bool, isWater: Bool = false,
                         fruitVegLegumePercent: Double = 0) -> NutriScore? {
        if isWater { return NutriScore(letter: .A, score: 0, negative: 0, positive: 0, category: .beverage, proteinCounted: false) }
        guard let kJ, let sugar, let saturatedFat, let sodiumMg else { return nil }
        let salt = sodiumMg * 2.5 / 1000
        let energyP = points(kJ, over: [30, 90, 150, 210, 240, 270, 300, 330, 360, 390])
        let sugarP = points(sugar, over: [0.5, 2, 3.5, 5, 6, 7, 8, 9, 10, 11])
        let satP = points(saturatedFat, over: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10])
        let saltP = points(salt, over: saltTable)
        let n = energyP + sugarP + satP + saltP + (sweetened ? 4 : 0)
        let proteinP = points(protein ?? 0, over: [1.2, 1.5, 1.8, 2.1, 2.4, 2.7, 3.0])
        let fiberP = points(fiber ?? 0, over: fiberTable)
        let fvlP = fruitVegLegumePercent > 80 ? 6 : fruitVegLegumePercent > 60 ? 4 : fruitVegLegumePercent > 40 ? 2 : 0
        let p = proteinP + fiberP + fvlP
        let s = n - p
        // 饮料分级（水以外）：B ≤2、C 3–6、D 7–9、E ≥10
        let letter: Letter = s <= 2 ? .B : s <= 6 ? .C : s <= 9 ? .D : .E
        return NutriScore(letter: letter, score: s, negative: n, positive: p, category: .beverage, proteinCounted: true)
    }

    /// 超过第 i 个阈值得 i + 1 分（“> 阈值”）
    static func points(_ v: Double, over thresholds: [Double]) -> Int {
        thresholds.lastIndex { v > $0 + 1e-9 }.map { $0 + 1 } ?? 0
    }
}
