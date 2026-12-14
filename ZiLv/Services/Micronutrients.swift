import Foundation

/// 三大营养素之外的营养素（膳食纤维、钠、维生素、矿物质…）
/// 顺序 = 存储顺序（Ingredient.extras、MicronutrientTable 的数组下标）：只能在末尾追加，不能插入或调换
enum Micro: Int, CaseIterable, Identifiable {
    case fiber, sugar, saturatedFat, cholesterol, sodium, potassium, calcium, iron, magnesium, zinc,
         vitaminA, vitaminC, vitaminD, vitaminE, vitaminB12, folate
    // 1.2 新增（旧记录的数组较短，新增项解码为 nil = 没有数据）
    case thiamin, riboflavin, niacin, vitaminB6, pantothenicAcid, biotin, choline, vitaminK,
         phosphorus, selenium, iodine, copper, manganese, chromium, molybdenum, fluoride, chloride

    var id: Int { rawValue }

    enum Group {
        case general, vitamin, mineral
        var title: String { self == .vitamin ? "维生素" : (self == .mineral ? "矿物质" : "常见营养素") }
        var members: [Micro] { self == .vitamin ? Micro.vitamins : (self == .mineral ? Micro.minerals : Micro.allCases.filter { $0.group == .general }) }
    }

    var title: String {
        switch self {
        case .fiber: return "膳食纤维"
        case .sugar: return "糖"
        case .saturatedFat: return "饱和脂肪"
        case .cholesterol: return "胆固醇"
        case .sodium: return "钠"
        case .potassium: return "钾"
        case .calcium: return "钙"
        case .iron: return "铁"
        case .magnesium: return "镁"
        case .zinc: return "锌"
        case .vitaminA: return "维生素 A"
        case .vitaminC: return "维生素 C"
        case .vitaminD: return "维生素 D"
        case .vitaminE: return "维生素 E"
        case .vitaminB12: return "维生素 B12"
        case .folate: return "叶酸"
        case .thiamin: return "维生素 B1"
        case .riboflavin: return "维生素 B2"
        case .niacin: return "烟酸"
        case .vitaminB6: return "维生素 B6"
        case .pantothenicAcid: return "泛酸"
        case .biotin: return "生物素"
        case .choline: return "胆碱"
        case .vitaminK: return "维生素 K"
        case .phosphorus: return "磷"
        case .selenium: return "硒"
        case .iodine: return "碘"
        case .copper: return "铜"
        case .manganese: return "锰"
        case .chromium: return "铬"
        case .molybdenum: return "钼"
        case .fluoride: return "氟"
        case .chloride: return "氯"
        }
    }

    /// 别名（表单里显示在名称下面）
    var alias: String? {
        switch self {
        case .thiamin: return "硫胺素"
        case .riboflavin: return "核黄素"
        case .niacin: return "尼克酸"
        case .vitaminB6: return "吡哆醇"
        case .vitaminB12: return "钴胺素"
        case .vitaminK: return "叶绿醌"
        default: return nil
        }
    }

    /// 表单里的名称：带别名，如「维生素 B1（硫胺素）」
    var formTitle: String { alias.map { "\(title)（\($0)）" } ?? title }

    var englishName: String {
        switch self {
        case .fiber: return "Dietary fiber"
        case .sugar: return "Sugars"
        case .saturatedFat: return "Saturated fat"
        case .cholesterol: return "Cholesterol"
        case .sodium: return "Sodium"
        case .potassium: return "Potassium"
        case .calcium: return "Calcium"
        case .iron: return "Iron"
        case .magnesium: return "Magnesium"
        case .zinc: return "Zinc"
        case .vitaminA: return "Vitamin A"
        case .vitaminC: return "Vitamin C"
        case .vitaminD: return "Vitamin D"
        case .vitaminE: return "Vitamin E"
        case .vitaminB12: return "Vitamin B12"
        case .folate: return "Folate"
        case .thiamin: return "Thiamin (B1)"
        case .riboflavin: return "Riboflavin (B2)"
        case .niacin: return "Niacin"
        case .vitaminB6: return "Vitamin B6"
        case .pantothenicAcid: return "Pantothenic acid"
        case .biotin: return "Biotin"
        case .choline: return "Choline"
        case .vitaminK: return "Vitamin K"
        case .phosphorus: return "Phosphorus"
        case .selenium: return "Selenium"
        case .iodine: return "Iodine"
        case .copper: return "Copper"
        case .manganese: return "Manganese"
        case .chromium: return "Chromium"
        case .molybdenum: return "Molybdenum"
        case .fluoride: return "Fluoride"
        case .chloride: return "Chloride"
        }
    }

    /// 单位（标签、成分表、参考摄入量都换算到这个单位）：
    /// 维生素 A 按 μg 视黄醇活性当量（RAE），维生素 E 按 mg α-生育酚（当量），烟酸按 mg（烟酸当量 NE），叶酸按 μg 膳食叶酸当量（DFE）
    /// 显示用：克写中文（「25 克」），mg / μg 不变
    var unitName: String { FoodMeasure.name(unit) }
    var unit: String {
        switch self {
        case .fiber, .sugar, .saturatedFat: return "g"
        case .vitaminA, .vitaminD, .vitaminB12, .folate, .biotin, .vitaminK,
             .selenium, .iodine, .chromium, .molybdenum: return "μg"
        default: return "mg"
        }
    }

    var group: Group {
        switch self {
        case .fiber, .sugar, .saturatedFat, .cholesterol, .sodium: return .general
        case .vitaminA, .vitaminC, .vitaminD, .vitaminE, .vitaminB12, .folate, .thiamin, .riboflavin, .niacin,
             .vitaminB6, .pantothenicAcid, .biotin, .choline, .vitaminK: return .vitamin
        default: return .mineral
        }
    }

    /// 上限型（越少越好），其余是推荐摄入量（达到即可）
    var isLimit: Bool { [.sugar, .saturatedFat, .cholesterol, .sodium].contains(self) }

    func format(_ v: Double) -> String {
        let a = abs(v)
        if a >= 10 { return String(format: "%.0f", v) }
        if a > 0 && a < 1 { return String(format: "%.2f", v) }
        return String(format: "%.1f", v)
    }

    /// 存储用的稳定键（自建食物的 microsData）
    var key: String { String(describing: self) }
    /// 自建食物上有单独字段的几项（其余存在 microsData）
    static let dedicatedOnCustomFood: Set<Micro> = [.fiber, .sugar, .saturatedFat, .cholesterol, .sodium]

    /// 维生素（显示顺序：脂溶性在前，B 族按编号）
    static let vitamins: [Micro] = [.vitaminA, .vitaminD, .vitaminE, .vitaminK, .vitaminC, .thiamin, .riboflavin, .niacin,
                                    .vitaminB6, .folate, .vitaminB12, .pantothenicAcid, .biotin, .choline]
    /// 矿物质（常量元素在前，微量元素在后）
    static let minerals: [Micro] = [.calcium, .phosphorus, .potassium, .magnesium, .chloride, .iron, .zinc, .selenium,
                                    .iodine, .copper, .manganese, .fluoride, .chromium, .molybdenum]
    /// 自建食物表单「微量营养素」里另外列出的项（维生素、矿物质）
    static let additional: [Micro] = vitamins + minerals
    /// 分析页的显示顺序：膳食纤维、糖、饱和脂肪、胆固醇、钠，然后维生素、矿物质
    static let displayOrder: [Micro] = allCases.filter { $0.group == .general } + additional

    /// 营养成分表的层级（中国标签顺序）：能量、蛋白质、脂肪（其中饱和脂肪）、胆固醇、碳水化合物（其中糖、膳食纤维）、钠，
    /// 然后维生素、矿物质。没有三大营养素时只列这几项（不缩进）
    static let labelOrder: [Micro] = [.saturatedFat, .cholesterol, .sugar, .fiber, .sodium]

    /// 首页 / 饮食页优先显示的几项
    static let highlights: [Micro] = [.fiber, .sodium, .calcium, .iron, .potassium, .vitaminC]
}

/// 一组营养素数值；nil 表示没有数据（不是 0）
struct Micros: Equatable {
    var values: [Double?] = Array(repeating: nil, count: Micro.allCases.count)
    /// 有多少克的食物缺少营养素数据（用于提示「部分食材缺少数据」）
    var unknownGrams: Double = 0

    init() {}
    init(per100 list: [Double]) {
        values = Micro.allCases.map { $0.rawValue < list.count ? list[$0.rawValue] : nil }
    }
    init(per100 list: [Double?]) {
        values = Micro.allCases.map { $0.rawValue < list.count ? list[$0.rawValue] : nil }
    }

    /// 自建食物 / 快餐数据：只有部分营养素
    static func partial(_ pairs: [(Micro, Double?)]) -> [Double?] {
        var v = [Double?](repeating: nil, count: Micro.allCases.count)
        for (m, x) in pairs { if let x, x >= 0 { v[m.rawValue] = x } }
        return v
    }

    subscript(_ m: Micro) -> Double? {
        get { values[m.rawValue] }
        set { values[m.rawValue] = newValue }
    }

    var isEmpty: Bool { values.allSatisfy { $0 == nil } }

    func scaled(_ k: Double) -> Micros {
        var c = self
        c.values = values.map { $0.map { $0 * k } }
        c.unknownGrams = unknownGrams * k
        return c
    }

    static func + (l: Micros, r: Micros) -> Micros {
        var out = Micros()
        for i in out.values.indices {
            switch (l.values[i], r.values[i]) {
            case let (a?, b?): out.values[i] = a + b
            case let (a?, nil): out.values[i] = a
            case let (nil, b?): out.values[i] = b
            default: out.values[i] = nil
            }
        }
        out.unknownGrams = l.unknownGrams + r.unknownGrams
        return out
    }
}

extension Ingredient {
    /// 每 100 g 的营养素：原有内置食物查 USDA / 成分表生成的表，成分表导入的条目用自带数值；自建食物 / 成分表 / 快餐用记录下来的数值
    var micros100: Micros? {
        if let extras, extras.contains(where: { $0 != nil }) { return Micros(per100: extras) }
        guard source == .database else { return nil }
        if let row = MicronutrientTable.per100["\(name)|\(variant)"] { return Micros(per100: row) }
        // 《中国食物成分表》导入的条目：自带的数值（没有的项是 nil）
        if let row = FoodDatabase.named(name)?.variant(variant)?.micros { return Micros(per100: row) }
        return nil
    }

    var micros: Micros {
        guard let m = micros100 else {
            var u = Micros(); u.unknownGrams = grams; return u
        }
        // 自建食物的数值不全（只有成分表上的几项）：其余仍是 nil
        return m.scaled(grams / 100)
    }
}

extension Array where Element == Ingredient {
    var totalMicros: Micros { reduce(Micros()) { $0 + $1.micros } }
}

extension FoodEntry {
    /// 用于营养素 / GI 的食材：有明细用明细；旧记录名称是内置食物（如「鸡蛋·水煮」）时按克数补一条
    var analysisIngredients: [Ingredient] {
        let list = ingredients
        if !list.isEmpty { return list }
        let parts = name.split(separator: "·", maxSplits: 1).map(String.init)
        guard source == .database, grams > 0, let food = FoodDatabase.named(parts[0]) else { return [] }
        let v = parts.count > 1 ? (food.variant(parts[1]) ?? food.defaultVariant) : food.defaultVariant
        return [food.ingredient(variant: v, amount: grams, inGrams: true)]
    }

    /// 这条记录的营养素（手动输入等没有数据时为空，并计入缺少数据的克数）
    var micros: Micros {
        let list = analysisIngredients
        guard !list.isEmpty else { var u = Micros(); u.unknownGrams = grams; return u }
        return list.totalMicros
    }
}

/// 每日参考摄入量（成年人）。
/// 中国：《中国居民膳食营养素参考摄入量（2023 版）》（中国营养学会，人民卫生出版社 2023），RNI 或 AI；
///       年龄段 18–29 / 30–49 / 50–64 / 65–74 / 75+。
/// 美国：Dietary Reference Intakes（National Academies / IOM 1997–2011，钠钾 2019 更新），RDA 或 AI；
///       年龄段 19–30 / 31–50 / 51–70 / >70。
/// 欧盟：EFSA Dietary Reference Values（2010–2019 各营养素意见，UL 含 2022–2023 更新），PRI 或 AI；成人基本不分年龄段。
/// upper：可耐受最高摄入量（UL）。只列出针对全部膳食的 UL；只针对补充剂 / 强化剂的（维生素 A 预成型、维生素 E、
///        烟酸、叶酸（合成叶酸）、镁（美国））不放进来，以免拿食物总量和它比较误报。
enum MicroReference {
    struct Target {
        let value: Double
        let isLimit: Bool
        var upper: Double? = nil
    }

    static func targets(sex: Sex, age: Int, kcal: Double, standard: HealthStandard = .current) -> [Micro: Target] {
        let male = sex == .male
        let china = standard == .china
        var t: [Micro: Target] = [:]
        func rec(_ m: Micro, _ v: Double, ul: Double? = nil) { t[m] = Target(value: v, isLimit: false, upper: ul) }
        func lim(_ m: Micro, _ v: Double) { t[m] = Target(value: v, isLimit: true) }
        /// 按性别取值
        func mf(_ m: Double, _ f: Double) -> Double { male ? m : f }
        // 膳食纤维：中国 25–30 g；美国 14 g / 1000 千卡；欧盟 EFSA AI 25 g
        rec(.fiber, standard == .fda ? max(21, (kcal * 14 / 1000).rounded()) : 25)
        // 糖：添加糖 < 10% 能量（中美膳食指南；EFSA 2022 只说“越少越好”，沿用 10%）；此处是总糖的粗略上限
        lim(.sugar, (kcal * 0.10 / 4).rounded())
        lim(.saturatedFat, (kcal * 0.10 / 9).rounded())
        lim(.cholesterol, 300)
        lim(.sodium, standard.sodiumLimitMg)
        if standard == .eu {
            // 欧盟：EFSA 膳食参考值（Dietary Reference Values，DRV Finder 汇总的成人值）。PRI（人群参考摄入量）或 AI（适宜摄入量）；
            // UL 取 EFSA / SCF 针对全部膳食的值（EFSA《Overview on Tolerable Upper Intake Levels》第 11 版，2025）。
            // 核对：EFSA DRV 汇总报告（2017）+ EFSA DRV Finder 数据；钠、氯另见 EFSA Journal 2019;17:5778/5779，
            // 维生素 E、B6、氟的 UL 另有非 EFSA 来源。EFSA 对 65 岁以上没有单独的微量营养素数值。
            // 女性 50 岁以上按已绝经取铁 11 mg（仍有月经为 16 mg）；锌按中等植酸摄入（600 mg/天）的 PRI；
            // 硫胺素、烟酸按能量计（0.1 mg/MJ、1.6 mg NE/MJ）。EFSA 没有铬的 DRV（2014 认为铬不是必需营养素），不设目标
            let mj = kcal * 4.184 / 1000
            rec(.potassium, 3500)                                             // AI
            rec(.calcium, age < 25 ? 1000 : 950, ul: 2500)                    // PRI
            rec(.phosphorus, 550)                                             // AI
            rec(.magnesium, mf(350, 300))                                     // AI；UL 250 只针对补充剂
            rec(.chloride, 3100)                                              // 安全充足摄入量
            rec(.iron, male || age >= 50 ? 11 : 16)                           // PRI；没有 UL（2024 安全水平 40 mg）
            rec(.zinc, mf(11.7, 9.3), ul: 25)                                 // PRI（植酸 600 mg/天）
            rec(.selenium, 70, ul: 255)                                       // AI
            rec(.iodine, 150, ul: 600)                                        // AI
            rec(.copper, mf(1.6, 1.3), ul: 5)                                 // AI；UL 5 mg 来自 SCF 2003
            rec(.manganese, 3)                                                // AI；没有 UL（2023 安全水平 8 mg）
            rec(.fluoride, mf(3.4, 2.9))                                      // AI；EFSA 2025 取消成人 UL，只给安全摄入水平 3.3 mg
            rec(.molybdenum, 65, ul: 600)                                     // AI
            rec(.vitaminA, mf(750, 650))                                      // PRI，μg RE；UL 3000 只针对预成型维生素 A
            rec(.vitaminD, 15, ul: 100)                                       // AI
            rec(.vitaminE, mf(13, 11), ul: 300)                               // AI，mg α-生育酚；UL 300（SCF 2003，EFSA 2024 保留）针对全部膳食
            rec(.vitaminK, 70)                                                // AI
            rec(.vitaminC, mf(110, 95))                                       // PRI
            rec(.thiamin, (mj * 0.1 * 10).rounded() / 10)                     // PRI 0.1 mg/MJ
            rec(.riboflavin, 1.6)                                             // PRI
            rec(.niacin, (mj * 1.6).rounded())                                // PRI 1.6 mg NE/MJ；UL 只针对烟酸、烟酰胺补充剂
            rec(.vitaminB6, mf(1.7, 1.6), ul: 12)                             // PRI
            rec(.folate, 330)                                                 // PRI，μg DFE；UL 1000 只针对合成叶酸
            rec(.vitaminB12, 4)                                               // AI
            rec(.pantothenicAcid, 5)                                          // AI
            rec(.biotin, 40)                                                  // AI
            rec(.choline, 400)                                                // AI
        } else if china {
            // 中国 DRIs 2023（RNI / AI；UL）。逐项与 WS/T 578.2–578.5 修订稿（2025，引用 DRIs 2023）及
            // China CDC Weekly 2024/2025 补充表、2013 版现行标准（WS/T 578-2017/2018）核对；
            // 磷、氯、铬、锰（分性别）、氟、铜（75+）、B6 的 UL（50+）只在修订稿中查到
            let a50 = age >= 50, a65 = age >= 65, a75 = age >= 75
            rec(.potassium, 2000)                                             // AI
            rec(.calcium, 800, ul: 2000)
            rec(.phosphorus, age < 30 ? 720 : (a65 ? 680 : 710), ul: a65 ? 3000 : 3500)
            rec(.magnesium, age < 30 ? 330 : (a75 ? 300 : (a65 ? 310 : 320)))
            rec(.chloride, a65 ? 2200 : 2300)                                 // AI
            rec(.iron, male ? 12 : (a50 ? 10 : 18), ul: 42)                   // 女性 50+ 按已绝经（仍有月经为 18）
            rec(.zinc, mf(12, 8.5), ul: 40)
            rec(.selenium, 60, ul: 400)
            rec(.iodine, 120, ul: 600)
            rec(.copper, a75 ? 0.7 : 0.8, ul: 8)
            rec(.manganese, mf(4.5, 4.0), ul: 11)                             // AI
            rec(.fluoride, 1.5, ul: 3.5)                                      // AI
            rec(.chromium, a50 ? mf(30, 25) : mf(35, 30))                     // AI
            rec(.molybdenum, 25, ul: 900)
            rec(.vitaminA, male ? (a75 ? 710 : (a65 ? 730 : (a50 ? 750 : 770))) : (a75 ? 600 : (a65 ? 640 : 660)))  // μg RAE；UL 3000 只针对预成型维生素 A
            rec(.vitaminD, a65 ? 15 : 10, ul: 50)
            rec(.vitaminE, 14)                                                // AI，mg α-TE；UL 700
            rec(.vitaminK, 80)                                                // AI
            rec(.vitaminC, 100, ul: 2000)
            rec(.thiamin, mf(1.4, 1.2))
            rec(.riboflavin, mf(1.4, 1.2))
            rec(.niacin, mf(15, 12))                                          // mg NE；UL 35（烟酸）/ 310（烟酰胺）针对补充剂
            rec(.vitaminB6, a50 ? 1.6 : 1.4, ul: a50 ? 55 : 60)
            rec(.folate, 400)                                                 // μg DFE；UL 1000 只针对合成叶酸
            rec(.vitaminB12, 2.4)
            rec(.pantothenicAcid, 5)                                          // AI
            rec(.biotin, 40)                                                  // AI
            rec(.choline, mf(450, 380), ul: 3000)                             // AI
        } else {
            // 美国 DRI（RDA / AI；UL 见 National Academies DRI Summary Tables、Health Canada DRI 表，两处一致）
            let over50 = age > 50, over70 = age > 70
            rec(.potassium, mf(3400, 2600))                                   // AI，2019 更新
            rec(.calcium, (!male && over50) || over70 ? 1200 : 1000, ul: over50 ? 2000 : 2500)
            rec(.phosphorus, 700, ul: over70 ? 3000 : 4000)
            rec(.magnesium, male ? (age > 30 ? 420 : 400) : (age > 30 ? 320 : 310))   // UL 350 只针对补充剂
            rec(.chloride, over70 ? 1800 : (over50 ? 2000 : 2300), ul: 3600)  // AI
            rec(.iron, male || over50 ? 8 : 18, ul: 45)
            rec(.zinc, mf(11, 8), ul: 40)
            rec(.selenium, 55, ul: 400)
            rec(.iodine, 150, ul: 1100)
            rec(.copper, 0.9, ul: 10)
            rec(.manganese, mf(2.3, 1.8), ul: 11)                             // AI
            rec(.fluoride, mf(4, 3), ul: 10)                                  // AI
            rec(.chromium, male ? (over50 ? 30 : 35) : (over50 ? 20 : 25))     // AI，无 UL
            rec(.molybdenum, 45, ul: 2000)
            rec(.vitaminA, mf(900, 700))                                      // μg RAE；UL 3000 只针对预成型维生素 A
            rec(.vitaminD, over70 ? 20 : 15, ul: 100)
            rec(.vitaminE, 15)                                                // UL 1000 只针对补充剂
            rec(.vitaminK, mf(120, 90))                                       // AI
            rec(.vitaminC, mf(90, 75), ul: 2000)
            rec(.thiamin, mf(1.2, 1.1))
            rec(.riboflavin, mf(1.3, 1.1))
            rec(.niacin, mf(16, 14))                                          // mg NE；UL 35 只针对补充剂 / 强化剂
            rec(.vitaminB6, over50 ? mf(1.7, 1.5) : 1.3, ul: 100)
            rec(.folate, 400)                                                 // μg DFE；UL 1000 只针对合成叶酸
            rec(.vitaminB12, 2.4)
            rec(.pantothenicAcid, 5)                                          // AI
            rec(.biotin, 30)                                                  // AI
            rec(.choline, mf(550, 425), ul: 3500)                             // AI
        }
        return t
    }

    static func targets(for profile: UserProfile) -> [Micro: Target] {
        targets(sex: profile.sex, age: profile.age, kcal: CalorieCalculator.targets(for: profile).calories)
    }
}

/// 营养成分的层级排版（各处营养列表共用）：按中国营养成分表的顺序，饱和脂肪缩进在脂肪下、糖和膳食纤维缩进在碳水化合物下
enum NutritionFactsLayout {
    enum Item: Equatable { case energy, protein, fat, carbs, micro(Micro) }
    struct Row: Equatable {
        let item: Item
        /// 「其中」项：缩进在上一级下面
        let indent: Bool
    }

    static func rows(withMacros: Bool) -> [Row] {
        guard withMacros else { return Micro.labelOrder.map { Row(item: .micro($0), indent: false) } }
        return [Row(item: .energy, indent: false), Row(item: .protein, indent: false),
                Row(item: .fat, indent: false), Row(item: .micro(.saturatedFat), indent: true),
                Row(item: .micro(.cholesterol), indent: false),
                Row(item: .carbs, indent: false), Row(item: .micro(.sugar), indent: true), Row(item: .micro(.fiber), indent: true),
                Row(item: .micro(.sodium), indent: false)]
    }

    /// 缩进用全角空格（和成品表单、扫描页一致）
    static func title(_ text: String, indent: Bool) -> String { indent ? "　" + text : text }
}
