import Foundation

/// 每 100 克可食部的营养
struct Per100: Codable, Hashable {
    var kcal: Double
    var protein: Double
    var carbs: Double
    var fat: Double

    func nutrition(grams: Double) -> Nutrition {
        let r = grams / 100
        return Nutrition(calories: kcal * r, protein: protein * r, carbs: carbs * r, fat: fat * r)
    }
}

struct Nutrition: Equatable {
    var calories: Double = 0
    var protein: Double = 0
    var carbs: Double = 0
    var fat: Double = 0

    static func + (l: Nutrition, r: Nutrition) -> Nutrition {
        Nutrition(calories: l.calories + r.calories, protein: l.protein + r.protein,
                  carbs: l.carbs + r.carbs, fat: l.fat + r.fat)
    }
    func scaled(_ k: Double) -> Nutrition {
        Nutrition(calories: calories * k, protein: protein * k, carbs: carbs * k, fat: fat * k)
    }
}

/// 同一种食材的不同状态（生/熟、带皮/去皮、水煮/煎/炒…），营养差别可能很大
struct FoodVariant: Hashable {
    var label: String
    var per100: Per100
    /// 该状态下 1 个单位的可食部克数；nil 表示沿用食材默认值
    var unitGrams: Double?
    var unit: String?
    /// 成分表导入的条目自带每 100 g 的维生素矿物质（Micro.allCases 顺序，nil = 没有数据）；原有条目查 MicronutrientTable
    var micros: [Double?]? = nil
    /// 《中国食物成分表》的食物编码（导入的条目才有）
    var code: String? = nil
}

struct FoodItem: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let aliases: [String]
    let unit: String
    let unitGrams: Double
    let variants: [FoodVariant]
    /// 类别（管理食物库分节、语义搜索、没有配图时的图标）
    var group: FoodGroup = .other
    /// 液体的密度（成分表导入的牛奶、豆浆、植物油等）；原有条目见 FoodDatabase.liquidDensity
    var liquidDensity: Double? = nil

    var defaultVariant: FoodVariant { variants[0] }
    var hasVariants: Bool { variants.count > 1 }

    func variant(_ label: String) -> FoodVariant? { variants.first { $0.label == label } }

    func unit(for v: FoodVariant) -> String { v.unit ?? unit }
    func unitGrams(for v: FoodVariant) -> Double { v.unitGrams ?? unitGrams }
    /// 液体（饮料、奶、油、酱油…）的密度 g/mL；固体为 nil
    var density: Double? { liquidDensity ?? FoodDatabase.liquidDensity[name] }
    /// 来自《中国食物成分表》导入（不是原有手工整理的条目）：只用于标注数据来源，不影响排序
    var isFromCFCT: Bool { defaultVariant.code != nil }
    /// 列表里的份量说明：1盒 ≈ 250 mL / 1个 ≈ 50 g
    var servingText: String {
        if let d = density { return "1\(servingUnit) ≈ \(VolumeUnit.current.text(servingGrams / d))" }
        return "1\(servingUnit) ≈ \(Int(servingGrams)) 克"
    }

    func ingredient(variant: FoodVariant? = nil, amount: Double = 1, inGrams: Bool = false) -> Ingredient {
        let v = variant ?? defaultVariant
        return Ingredient(name: name, variant: v.label, amount: amount, unit: inGrams ? "g" : unit(for: v),
                          unitGrams: unitGrams(for: v), per100: v.per100, source: .database, density: density)
    }

    /// 选中时的食材：默认单位，数量留空（由用户填，不预填 1 份）
    func pickedIngredient(variant: FoodVariant? = nil) -> Ingredient { ingredient(variant: variant, amount: 0) }

    // 兼容：以默认状态计
    var kcal: Double { defaultVariant.per100.kcal }
    var protein: Double { defaultVariant.per100.protein }
    var fat: Double { defaultVariant.per100.fat }
    var carbs: Double { defaultVariant.per100.carbs }
    var servingGrams: Double { unitGrams(for: defaultVariant) }
    var servingUnit: String { unit(for: defaultVariant) }
    func nutrition(grams: Double) -> Nutrition { defaultVariant.per100.nutrition(grams: grams) }
}

// MARK: - 构造辅助（参数顺序：千卡, 蛋白, 脂肪, 碳水）

private func P(_ kcal: Double, _ p: Double, _ f: Double, _ c: Double) -> Per100 {
    Per100(kcal: kcal, protein: p, carbs: c, fat: f)
}

/// 单一状态的食物（成品、菜肴、饮料等）
private func F(_ name: String, _ aliases: [String] = [], _ kcal: Double, _ p: Double, _ f: Double, _ c: Double,
               _ serving: Double = 100, _ unit: String = "份") -> FoodItem {
    FoodItem(name: name, aliases: aliases, unit: unit, unitGrams: serving,
             variants: [FoodVariant(label: "", per100: P(kcal, p, f, c))])
}

/// 多状态的食材
private func V(_ name: String, _ aliases: [String] = [], unit: String, grams: Double,
               _ variants: [(String, Per100, Double?)]) -> FoodItem {
    FoodItem(name: name, aliases: aliases, unit: unit, unitGrams: grams,
             variants: variants.map { FoodVariant(label: $0.0, per100: $0.1, unitGrams: $0.2) })
}

/// 蔬菜：生 / 水煮(焯) / 清炒（按 5% 用油估算）
private func Veg(_ name: String, _ aliases: [String] = [], _ kcal: Double, _ p: Double, _ f: Double, _ c: Double,
                 _ serving: Double = 150, _ unit: String = "份") -> FoodItem {
    V(name, aliases, unit: unit, grams: serving, [
        ("生", P(kcal, p, f, c), nil),
        ("水煮", P(kcal * 0.95, p, f, c * 0.95), nil),
        ("清炒（含油）", P(kcal + 45, p, f + 5, c), nil)
    ])
}

enum FoodDatabase {
    /// 内置食物里的液体及其密度（g/mL）。饮料按水近似 1.0（与包装标注的毫升数差 <3%），
    /// 油、蜂蜜、酱油、白酒差别较大，按实际密度换算
    static let liquidDensity: [String: Double] = [
        "豆浆": 1.0, "牛奶": 1.0, "脱脂牛奶": 1.0, "燕麦奶": 1.0, "杏仁奶（无糖）": 1.0, "蛋白奶昔（即饮）": 1.0,
        "可乐": 1.0, "无糖可乐": 1.0, "橙汁": 1.0, "奶茶": 1.0, "美式咖啡": 1.0, "拿铁": 1.0, "水果冰沙": 1.0,
        "啤酒": 1.0, "红酒": 1.0, "白酒": 0.93, "料酒": 1.0,
        "食用油": 0.92, "蜂蜜": 1.4, "酱油": 1.15
    ]

    // 参考《中国食物成分表》第 6 版及 USDA FoodData Central；
    // 熟肉按烹调失水约 30% 推算，菜肴为常见家庭做法估算值。
    /// 全部内置食物：原有条目 + 《中国食物成分表》第 6 版导入的条目（同一种食物只有一条，见 tools/nutrition/CFCT_IMPORT_REPORT.md）。
    /// 第一次用到时才读成分表数据
    static let all: [FoodItem] = original + CFCTFoods.items

    /// 原有的手工整理条目（带常用单位、配图、GI）。名称和状态是饮食记录、隐藏设置、自定义副本引用的键，不能改
    static let original: [FoodItem] = originalList.map { f in
        var f = f
        f.group = FoodGroup.curated[f.name] ?? .other
        return f
    }

    private static let originalByName: [String: FoodItem] = Dictionary(original.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
    private static let importedByName: [String: FoodItem] = Dictionary(CFCTFoods.items.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })

    private static let originalList: [FoodItem] = [
        // 主食（生重与熟重差别极大，务必选对状态）
        V("米饭", ["白米饭", "大米饭", "白饭", "大米", "生米"], unit: "碗", grams: 150, [
            ("熟", P(116, 2.6, 0.3, 25.9), nil),
            ("生米", P(346, 7.4, 0.8, 77.9), 100)
        ]),
        V("糙米", ["糙米饭"], unit: "碗", grams: 150, [
            ("熟", P(111, 2.6, 0.9, 23.0), nil),
            ("生米", P(348, 7.7, 2.7, 76.0), 100)
        ]),
        V("小米", ["小米粥"], unit: "碗", grams: 250, [
            ("煮粥", P(46, 1.4, 0.7, 8.4), nil),
            ("生米", P(361, 9.0, 3.1, 75.1), 100)
        ]),
        V("大米粥", ["白粥", "稀饭"], unit: "碗", grams: 250, [("熟", P(46, 1.1, 0.3, 9.9), nil)]),
        V("面条", ["挂面", "汤面"], unit: "碗", grams: 250, [
            ("煮熟", P(110, 3.9, 0.4, 24.0), nil),
            ("干面", P(348, 10.3, 0.6, 75.6), 100)
        ]),
        V("燕麦片", ["燕麦", "麦片"], unit: "份", grams: 40, [
            ("干", P(377, 13.5, 6.7, 61.6), nil),
            ("煮熟", P(71, 2.5, 1.5, 12.0), 250)
        ]),
        V("馒头", [], unit: "个", grams: 100, [("蒸", P(223, 7.0, 1.1, 47.0), nil)]),
        F("花卷", [], 214, 6.4, 1.0, 45.6, 80, "个"),
        F("肉包子", ["包子", "猪肉包"], 227, 8.2, 9.0, 28.0, 80, "个"),
        F("菜包子", ["素包子"], 190, 6.0, 4.5, 31.0, 80, "个"),
        F("牛肉拉面", ["牛肉面", "兰州拉面"], 95, 4.5, 2.8, 13.0, 600, "碗"),
        V("饺子", ["水饺", "猪肉饺子"], unit: "个", grams: 20, [
            ("水煮", P(250, 10.0, 11.0, 27.0), nil),
            ("煎", P(290, 9.5, 15.0, 28.0), 25)
        ]),
        F("馄饨", ["云吞", "抄手"], 180, 7.0, 6.0, 24.0, 300, "碗"),
        F("油条", [], 386, 6.9, 17.6, 51.0, 50, "根"),
        F("煎饼果子", ["煎饼"], 260, 8.0, 11.0, 33.0, 200, "个"),
        F("全麦面包", [], 246, 8.5, 3.4, 46.0, 40, "片"),
        F("吐司", ["白面包", "面包"], 278, 8.8, 5.1, 49.0, 35, "片"),
        V("玉米", ["甜玉米", "鲜玉米"], unit: "根", grams: 200, [
            ("生", P(112, 4.0, 1.2, 22.8), nil),
            ("煮熟", P(96, 3.4, 1.5, 21.0), nil)
        ]),
        V("红薯", ["地瓜", "番薯"], unit: "个", grams: 200, [
            ("生", P(86, 1.6, 0.1, 20.1), nil),
            ("蒸/烤", P(90, 2.0, 0.2, 20.7), nil)
        ]),
        V("紫薯", [], unit: "个", grams: 200, [("生", P(82, 1.6, 0.2, 18.0), nil), ("蒸", P(88, 1.7, 0.2, 19.5), nil)]),
        V("土豆", ["马铃薯"], unit: "个", grams: 150, [
            ("生", P(77, 2.0, 0.2, 17.0), nil),
            ("蒸/煮", P(87, 1.9, 0.1, 20.0), nil),
            ("炒（含油）", P(130, 2.0, 5.5, 18.0), nil)
        ]),
        V("山药", [], unit: "份", grams: 100, [("生", P(57, 1.9, 0.2, 12.4), nil), ("蒸", P(62, 2.0, 0.2, 13.5), nil)]),
        F("蛋炒饭", ["炒饭"], 185, 5.0, 6.5, 27.0, 300),
        F("炒面", [], 180, 5.5, 7.0, 24.0, 300),
        V("米粉", ["米线", "螺蛳粉"], unit: "碗", grams: 300, [
            ("煮熟", P(110, 1.7, 0.3, 25.0), nil),
            ("干", P(346, 8.0, 0.8, 78.0), 100)
        ]),
        F("方便面", ["泡面"], 473, 9.5, 21.0, 61.0, 100, "包"),
        F("粽子", [], 200, 4.0, 2.0, 41.0, 150, "个"),
        F("肠粉", [], 120, 3.5, 3.0, 20.0, 250),
        F("面粉", ["小麦粉"], 362, 11.0, 1.5, 74.0, 100),
        F("淀粉", ["生粉"], 346, 0.2, 0.1, 85.0, 10, "勺"),

        // 蛋
        V("鸡蛋", ["蛋", "鸡蛋（整）"], unit: "颗", grams: 50, [
            ("水煮", P(155, 12.6, 10.6, 1.1), nil),
            ("生", P(144, 13.3, 8.8, 2.8), nil),
            ("煎（含油）", P(196, 13.6, 14.8, 0.8), 46),
            ("炒（含油）", P(200, 11.0, 16.5, 2.0), nil),
            ("蒸蛋羹", P(62, 5.5, 3.8, 1.2), 120),
            ("茶叶蛋/卤蛋", P(158, 12.8, 10.8, 1.5), nil)
        ]),
        V("鸡蛋白", ["蛋白", "蛋清"], unit: "颗", grams: 30, [("生", P(52, 11.0, 0.2, 0.7), nil), ("熟", P(52, 11.0, 0.2, 0.7), nil)]),
        V("鹌鹑蛋", [], unit: "颗", grams: 10, [("水煮", P(160, 12.8, 11.1, 2.1), nil)]),

        // 禽肉
        V("鸡胸肉", ["鸡胸", "即食鸡胸肉"], unit: "块", grams: 150, [
            ("生", P(120, 22.5, 2.6, 0), nil),
            ("水煮/蒸", P(165, 31.0, 3.6, 0), 100),
            ("煎（含油）", P(190, 30.0, 7.0, 0.5), 100)
        ]),
        V("鸡腿", ["鸡腿肉", "琵琶腿", "大鸡腿"], unit: "个", grams: 100, [
            ("去皮·生", P(120, 19.5, 4.2, 0), nil),
            ("带皮·生", P(214, 16.0, 16.5, 0), nil),
            ("去皮·熟", P(172, 27.0, 5.7, 0), 75),
            ("带皮·熟", P(232, 25.7, 13.5, 0), 80),
            ("炸", P(290, 20.0, 18.0, 12.0), 90)
        ]),
        V("鸡翅", ["鸡翅中", "翅中"], unit: "个", grams: 30, [
            ("带皮·生", P(203, 17.5, 14.2, 0), nil),
            ("烤/卤", P(266, 27.0, 17.0, 0), 25),
            ("炸", P(300, 22.0, 20.0, 8.0), 28)
        ]),
        V("鸭肉", ["鸭腿"], unit: "份", grams: 100, [
            ("带皮·生", P(240, 15.5, 19.7, 0.2), nil),
            ("去皮·熟", P(201, 23.5, 11.2, 0), nil)
        ]),

        // 畜肉
        V("牛肉（瘦）", ["牛里脊"], unit: "份", grams: 100, [
            ("生", P(106, 20.2, 2.3, 1.2), nil),
            ("熟（炖/卤）", P(165, 31.0, 3.5, 1.8), nil)
        ]),
        V("牛排", ["西冷", "眼肉"], unit: "块", grams: 200, [
            ("生", P(160, 21.0, 8.0, 0), nil),
            ("煎熟", P(220, 27.0, 12.0, 0), 150)
        ]),
        F("肥牛", ["肥牛卷"], 250, 15.0, 21.0, 0.0, 100),
        V("猪里脊", ["瘦肉", "里脊肉", "猪肉（瘦）"], unit: "份", grams: 100, [
            ("生", P(143, 20.3, 6.2, 1.5), nil),
            ("熟", P(200, 28.0, 8.6, 2.0), nil)
        ]),
        V("猪肉（肥瘦）", ["猪肉", "肉末", "猪肉馅"], unit: "份", grams: 100, [
            ("生", P(395, 13.2, 37.0, 2.4), nil),
            ("熟", P(450, 18.0, 41.0, 2.7), nil)
        ]),
        V("五花肉", [], unit: "份", grams: 100, [("生", P(518, 9.3, 53.0, 0), nil), ("熟", P(520, 13.0, 50.0, 0), nil)]),
        V("排骨", ["猪排骨", "肋排"], unit: "份", grams: 150, [
            ("生（去骨计）", P(278, 18.0, 23.0, 0.7), nil),
            ("熟（去骨计）", P(300, 24.0, 22.0, 1.0), nil)
        ]),
        V("羊肉", ["羊肉（瘦）"], unit: "份", grams: 100, [("生", P(118, 20.5, 3.9, 0.2), nil), ("熟", P(180, 28.0, 6.0, 0.3), nil)]),
        F("火腿肠", [], 212, 14.0, 10.4, 15.6, 60, "根"),
        F("培根", [], 400, 13.0, 38.0, 1.4, 15, "片"),

        // 水产
        V("三文鱼", ["鲑鱼"], unit: "份", grams: 100, [("生", P(208, 20.4, 13.4, 0), nil), ("熟", P(206, 22.1, 12.4, 0), nil)]),
        V("鱼肉", ["鱼", "龙利鱼", "巴沙鱼"], unit: "份", grams: 150, [
            ("生", P(105, 18.6, 3.4, 0), nil),
            ("清蒸", P(120, 21.0, 3.8, 0), nil),
            ("煎/炸", P(200, 20.0, 12.0, 3.0), nil)
        ]),
        V("虾", ["虾仁", "大虾"], unit: "份", grams: 100, [("生", P(93, 18.6, 0.8, 2.8), nil), ("熟", P(99, 20.9, 1.1, 0.2), nil)]),
        F("金枪鱼罐头", ["金枪鱼"], 116, 26.0, 1.0, 0.0, 80, "罐"),

        // 豆制品、奶
        V("豆腐", ["老豆腐"], unit: "块", grams: 100, [
            ("生", P(98, 12.2, 4.8, 1.5), nil),
            ("煎（含油）", P(180, 13.0, 13.0, 2.0), nil)
        ]),
        F("嫩豆腐", ["南豆腐", "内酯豆腐"], 51, 5.0, 2.7, 2.8, 100),
        F("豆浆", ["无糖豆浆"], 31, 3.0, 1.6, 1.2, 250, "杯"),
        F("腐竹", [], 461, 44.6, 21.7, 22.3, 30),
        V("毛豆", [], unit: "份", grams: 100, [("生", P(131, 13.1, 5.0, 10.5), nil), ("煮熟", P(122, 11.9, 5.2, 8.9), nil)]),
        F("牛奶", ["全脂牛奶", "纯牛奶"], 61, 3.2, 3.3, 4.8, 250, "盒"),
        F("脱脂牛奶", [], 35, 3.4, 0.1, 5.0, 250, "盒"),
        F("酸奶", ["原味酸奶"], 86, 2.5, 2.7, 9.3, 150, "杯"),
        F("希腊酸奶", ["无糖酸奶"], 97, 9.0, 5.0, 4.0, 150, "杯"),
        F("奶酪", ["芝士", "奶酪片"], 328, 25.0, 23.5, 3.5, 20, "片"),
        F("蛋白粉", ["乳清蛋白"], 380, 75.0, 5.0, 8.0, 30, "勺"),

        // 蔬菜
        Veg("西兰花", ["西蓝花"], 36, 4.1, 0.6, 4.3),
        Veg("菠菜", [], 28, 2.6, 0.3, 4.5),
        Veg("生菜", [], 15, 1.3, 0.3, 2.0, 100),
        Veg("白菜", ["大白菜"], 20, 1.5, 0.1, 3.2),
        Veg("青菜", ["小白菜", "上海青"], 18, 1.6, 0.3, 2.7),
        Veg("黄瓜", [], 16, 0.8, 0.2, 2.9, 200, "根"),
        Veg("番茄", ["西红柿"], 20, 0.9, 0.2, 4.0, 150, "个"),
        Veg("胡萝卜", [], 39, 1.0, 0.2, 8.8, 100, "根"),
        Veg("青椒", [], 22, 1.0, 0.2, 5.4, 100, "个"),
        Veg("茄子", [], 23, 1.1, 0.2, 4.9, 200, "根"),
        Veg("蘑菇", [], 24, 2.7, 0.1, 4.1, 100),
        Veg("芹菜", [], 17, 0.8, 0.1, 3.9, 100),
        Veg("洋葱", [], 40, 1.1, 0.2, 9.0, 150, "个"),
        Veg("南瓜", [], 23, 0.7, 0.1, 5.3, 200),
        Veg("豆芽", [], 18, 2.1, 0.1, 2.9, 100),
        Veg("四季豆", [], 31, 2.0, 0.4, 5.7),
        Veg("莲藕", ["藕"], 47, 1.2, 0.2, 11.5),
        Veg("海带", ["昆布"], 13, 1.2, 0.1, 2.1, 100),
        F("大蒜", ["蒜"], 128, 4.5, 0.2, 27.6, 5, "瓣"),
        F("生姜", ["姜"], 46, 1.3, 0.6, 10.3, 10, "片"),
        F("葱", [], 30, 1.6, 0.3, 6.5, 10, "根"),

        // 水果
        F("苹果", [], 53, 0.4, 0.2, 13.7, 200, "个"),
        F("香蕉", [], 93, 1.4, 0.2, 22.0, 120, "根"),
        F("橙子", ["橙", "橘子", "柑橘"], 48, 0.8, 0.2, 11.1, 200, "个"),
        F("葡萄", [], 44, 0.5, 0.2, 10.3, 150),
        F("西瓜", [], 31, 0.6, 0.1, 7.9, 300, "块"),
        F("草莓", [], 32, 1.0, 0.2, 7.1, 150),
        F("猕猴桃", ["奇异果"], 61, 0.8, 0.6, 14.5, 80, "个"),
        F("梨", [], 51, 0.4, 0.1, 13.3, 200, "个"),
        F("芒果", [], 60, 0.8, 0.4, 15.0, 200, "个"),
        F("蓝莓", [], 57, 0.7, 0.3, 14.5, 100, "盒"),
        F("柚子", [], 42, 0.8, 0.2, 9.5, 200),
        F("牛油果", ["鳄梨"], 160, 2.0, 14.7, 8.5, 100, "个"),
        F("桃子", ["桃"], 42, 0.6, 0.1, 10.1, 200, "个"),
        F("火龙果", [], 55, 1.1, 0.2, 13.3, 250, "个"),

        // 家常菜（按常见做法、含油估算）
        F("西红柿炒鸡蛋", ["番茄炒蛋", "西红柿炒蛋"], 86, 5.0, 6.0, 4.5, 200),
        F("宫保鸡丁", [], 197, 13.0, 12.0, 9.0, 200),
        F("鱼香肉丝", [], 170, 9.0, 12.0, 7.0, 200),
        F("麻婆豆腐", [], 125, 8.0, 8.5, 4.0, 200),
        F("红烧肉", [], 467, 7.6, 44.0, 10.0, 150),
        F("糖醋里脊", ["锅包肉"], 254, 13.0, 12.0, 24.0, 200),
        F("青椒肉丝", ["小炒肉", "辣椒炒肉"], 135, 9.0, 9.0, 5.0, 200),
        F("回锅肉", [], 330, 10.0, 30.0, 5.0, 150),
        F("酸辣土豆丝", ["土豆丝"], 95, 1.7, 5.0, 11.0, 200),
        F("清炒时蔬", ["炒青菜", "蒜蓉青菜", "炒时蔬"], 60, 2.0, 4.0, 4.0, 200),
        F("地三鲜", [], 140, 2.0, 10.0, 11.0, 200),
        F("水煮鱼", ["酸菜鱼"], 120, 11.0, 8.0, 2.0, 300),
        F("红烧排骨", ["糖醋排骨"], 260, 16.0, 18.0, 8.0, 200),
        F("可乐鸡翅", [], 210, 17.0, 12.0, 9.0, 200),
        F("麻辣烫", [], 70, 4.0, 3.5, 6.0, 500, "碗"),
        F("黄焖鸡米饭", ["黄焖鸡"], 145, 7.0, 6.0, 16.0, 600),
        F("蔬菜沙拉", ["沙拉", "轻食沙拉"], 20, 1.2, 0.2, 3.5, 200),
        F("凯撒沙拉", [], 160, 5.0, 13.0, 6.0, 200),
        F("汉堡", ["牛肉汉堡", "鸡腿堡"], 250, 13.0, 12.0, 24.0, 200, "个"),
        F("炸鸡块", ["炸鸡", "鸡块"], 290, 20.0, 18.0, 12.0, 100),
        F("薯条", [], 312, 3.4, 15.0, 41.0, 110),
        F("披萨", ["比萨"], 266, 11.0, 10.0, 33.0, 110, "块"),
        F("寿司", [], 150, 5.0, 1.0, 29.0, 30, "个"),
        F("烤串", ["烧烤"], 230, 18.0, 16.0, 3.0, 30, "串"),

        // 零食饮品
        F("可乐", ["汽水", "雪碧"], 43, 0.0, 0.0, 10.8, 330, "罐"),
        F("无糖可乐", ["零度可乐", "无糖汽水", "气泡水"], 0, 0.0, 0.0, 0.0, 330, "罐"),
        F("橙汁", ["果汁"], 45, 0.7, 0.2, 10.4, 250, "杯"),
        F("奶茶", ["珍珠奶茶"], 75, 0.8, 2.5, 12.5, 500, "杯"),
        F("美式咖啡", ["黑咖啡", "咖啡"], 2, 0.3, 0.0, 0.3, 350, "杯"),
        F("拿铁", ["拿铁咖啡"], 54, 2.9, 2.6, 4.3, 350, "杯"),
        F("啤酒", [], 32, 0.4, 0.0, 3.0, 330, "罐"),
        F("红酒", ["葡萄酒"], 85, 0.1, 0.0, 2.6, 150, "杯"),
        F("白酒", [], 290, 0.0, 0.0, 0.0, 50, "杯"),
        F("薯片", [], 548, 6.6, 35.0, 52.0, 50, "包"),
        F("饼干", ["苏打饼干"], 433, 9.0, 12.7, 71.7, 30),
        F("黑巧克力", ["巧克力"], 586, 7.8, 43.0, 46.0, 20, "块"),
        F("蛋糕", ["奶油蛋糕"], 347, 4.3, 13.0, 55.0, 100, "块"),
        F("冰淇淋", ["雪糕"], 207, 3.5, 11.0, 24.0, 80, "个"),
        F("花生", ["花生米"], 589, 21.7, 48.0, 23.8, 20, "把"),
        F("核桃", ["核桃仁"], 654, 15.0, 65.0, 14.0, 15),
        F("杏仁", ["巴旦木"], 578, 22.5, 49.9, 21.7, 20),
        F("混合坚果", ["坚果", "每日坚果"], 600, 18.0, 52.0, 20.0, 25, "包"),
        F("蛋白棒", [], 360, 30.0, 12.0, 35.0, 60, "根"),

        // 调味
        F("食用油", ["油", "植物油"], 899, 0.0, 99.9, 0.0, 10, "勺"),
        F("黄油", [], 717, 0.9, 81.0, 0.1, 10, "勺"),
        F("白糖", ["糖", "砂糖", "冰糖"], 400, 0.0, 0.0, 99.9, 10, "勺"),
        F("蜂蜜", [], 321, 0.4, 1.9, 75.6, 20, "勺"),
        F("酱油", ["生抽", "老抽"], 63, 5.6, 0.1, 10.0, 10, "勺"),
        F("蚝油", [], 114, 2.0, 0.3, 26.0, 10, "勺"),
        F("料酒", ["黄酒"], 66, 1.6, 0, 3.4, 10, "勺"),
        F("沙拉酱", ["蛋黄酱"], 724, 1.0, 79.0, 4.0, 15, "勺"),
        F("芝麻酱", [], 618, 19.0, 52.0, 22.0, 15, "勺"),
        F("花生酱", [], 600, 25.0, 50.0, 20.0, 16, "勺"),
        F("番茄酱", [], 100, 1.2, 0.1, 25.0, 15, "勺"),
        F("豆瓣酱", ["郫县豆瓣"], 181, 13.6, 6.8, 17.1, 15, "勺"),
        F("盐", ["食盐"], 0, 0.0, 0.0, 0.0, 5, "勺"),

        // 美式常见食物（USDA FoodData Central）
        F("贝果", ["bagel"], 257, 10.0, 1.6, 50.5, 105, "个"),
        F("英式松饼", ["english muffin"], 227, 8.9, 1.7, 44.0, 57, "个"),
        F("美式松饼", ["pancake", "pancakes", "热香饼"], 227, 6.4, 9.7, 28.3, 38, "片"),
        F("华夫饼", ["waffle"], 291, 7.9, 14.1, 32.9, 75, "个"),
        F("甜甜圈", ["donut", "doughnut"], 421, 5.7, 22.9, 48.9, 60, "个"),
        F("蓝莓玛芬", ["muffin", "玛芬"], 377, 4.4, 17.3, 51.0, 113, "个"),
        F("即食谷物麦片", ["cereal", "cheerios", "早餐麦片"], 376, 12.0, 6.6, 73.0, 39, "碗"),
        F("格兰诺拉", ["granola"], 471, 10.0, 20.0, 64.0, 55, "份"),
        F("花生酱果酱三明治", ["pb&j", "pbj", "peanut butter sandwich"], 350, 11.0, 16.0, 41.0, 93, "个"),
        F("火鸡胸肉片", ["turkey breast", "deli turkey", "火鸡"], 104, 17.0, 2.0, 4.0, 56, "份"),
        V("牛肉饼", ["ground beef", "beef patty", "牛肉馅"], unit: "个", grams: 113, [
            ("80/20·生", P(254, 17.2, 20.0, 0), nil),
            ("80/20·熟", P(271, 25.9, 17.8, 0), 85),
            ("90/10·生", P(176, 20.0, 10.0, 0), nil),
            ("90/10·熟", P(217, 26.4, 11.6, 0), 85)
        ]),
        F("墨西哥卷饼", ["burrito"], 220, 9.0, 8.0, 28.0, 250, "个"),
        F("塔可", ["taco"], 226, 9.0, 12.0, 20.0, 100, "个"),
        F("面粉玉米饼", ["tortilla", "flour tortilla"], 306, 8.2, 8.0, 50.0, 45, "张"),
        F("芝士通心粉", ["mac and cheese", "mac & cheese"], 164, 6.5, 6.5, 19.7, 200, "份"),
        F("热狗", ["hot dog"], 247, 10.6, 14.8, 18.0, 98, "个"),
        F("火鸡三明治", ["turkey sandwich"], 200, 12.0, 6.0, 24.0, 220, "个"),
        V("藜麦", ["quinoa"], unit: "杯", grams: 185, [
            ("熟", P(120, 4.4, 1.9, 21.3), nil),
            ("生", P(368, 14.1, 6.1, 64.2), 170)
        ]),
        F("燕麦奶", ["oat milk"], 46, 1.0, 1.5, 6.6, 240, "杯"),
        F("杏仁奶（无糖）", ["almond milk"], 15, 0.6, 1.2, 0.6, 240, "杯"),
        F("切达奶酪", ["cheddar"], 403, 25.0, 33.0, 1.3, 28, "片"),
        F("奶酪棒", ["string cheese", "mozzarella"], 254, 24.0, 16.0, 2.8, 28, "根"),
        F("牛肉干", ["beef jerky", "jerky"], 410, 33.0, 25.6, 11.0, 28, "份"),
        F("蛋白奶昔（即饮）", ["protein shake", "premier protein"], 49, 9.2, 0.9, 1.2, 325, "瓶"),
        F("芝士蛋糕", ["cheesecake"], 321, 5.5, 22.5, 25.5, 125, "块"),
        V("爆米花", ["popcorn"], unit: "杯", grams: 8, [
            ("无油", P(387, 13.0, 4.5, 78.0), nil),
            ("黄油微波", P(535, 7.3, 30.0, 56.0), 11)
        ]),
        F("水果冰沙", ["smoothie"], 60, 0.6, 0.3, 14.0, 450, "杯"),
        F("鸡肉凯撒卷", ["chicken wrap", "wrap"], 230, 13.0, 10.0, 22.0, 250, "个")
    ]

    /// 英文名（便于在美国按包装/菜单上的英文搜索）
    static let englishNames: [String: [String]] = [
        "米饭": ["rice", "white rice"], "糙米": ["brown rice"], "面条": ["noodles", "pasta"], "燕麦片": ["oatmeal", "oats"],
        "吐司": ["bread", "toast", "white bread"], "全麦面包": ["whole wheat bread"], "土豆": ["potato"], "红薯": ["sweet potato"],
        "玉米": ["corn"], "鸡蛋": ["egg", "eggs"], "鸡蛋白": ["egg white"], "鸡胸肉": ["chicken breast"],
        "鸡腿": ["chicken thigh", "chicken leg", "drumstick"], "鸡翅": ["chicken wings", "wings"],
        "牛肉（瘦）": ["beef", "lean beef"], "牛排": ["steak", "sirloin", "ribeye"], "猪里脊": ["pork loin", "pork tenderloin"],
        "五花肉": ["pork belly"], "培根": ["bacon"], "三文鱼": ["salmon"], "鱼肉": ["fish", "cod", "tilapia"], "虾": ["shrimp"],
        "金枪鱼罐头": ["tuna"], "豆腐": ["tofu"], "牛奶": ["milk", "whole milk"], "脱脂牛奶": ["skim milk"],
        "酸奶": ["yogurt"], "希腊酸奶": ["greek yogurt"], "奶酪": ["cheese"], "蛋白粉": ["protein powder", "whey"],
        "西兰花": ["broccoli"], "菠菜": ["spinach"], "生菜": ["lettuce"], "黄瓜": ["cucumber"], "番茄": ["tomato"],
        "胡萝卜": ["carrot"], "青椒": ["bell pepper"], "蘑菇": ["mushroom"], "洋葱": ["onion"], "南瓜": ["pumpkin", "squash"],
        "苹果": ["apple"], "香蕉": ["banana"], "橙子": ["orange"], "葡萄": ["grapes"], "草莓": ["strawberry"],
        "蓝莓": ["blueberry", "blueberries"], "牛油果": ["avocado"], "芒果": ["mango"], "西瓜": ["watermelon"],
        "汉堡": ["burger", "hamburger", "cheeseburger"], "炸鸡块": ["fried chicken", "nuggets", "chicken nuggets", "tenders"],
        "薯条": ["fries", "french fries"], "披萨": ["pizza"], "寿司": ["sushi"], "凯撒沙拉": ["caesar salad"],
        "蔬菜沙拉": ["salad"], "可乐": ["coke", "soda", "cola"], "无糖可乐": ["diet coke", "coke zero", "sparkling water"],
        "橙汁": ["orange juice", "juice"], "美式咖啡": ["coffee", "americano"], "拿铁": ["latte"], "啤酒": ["beer"],
        "红酒": ["wine"], "薯片": ["chips"], "饼干": ["cookie", "cracker"], "黑巧克力": ["chocolate"],
        "冰淇淋": ["ice cream"], "花生": ["peanuts"], "杏仁": ["almonds"], "混合坚果": ["mixed nuts", "trail mix"],
        "蛋白棒": ["protein bar"], "花生酱": ["peanut butter"], "黄油": ["butter"], "食用油": ["oil", "olive oil"],
        "白糖": ["sugar"], "蜂蜜": ["honey"], "番茄酱": ["ketchup"], "沙拉酱": ["mayo", "mayonnaise", "ranch"]
    ]

    private static func keys(_ item: FoodItem) -> [String] {
        ([item.name] + item.aliases + (englishNames[item.name] ?? [])).map { $0.lowercased() }
    }

    /// 每一条的搜索键（小写）预先算好：上千条时每次匹配都现算太慢
    private static let keyed: [(item: FoodItem, keys: [String])] = all.map { ($0, keys($0)) }
    /// 名称 / 别名完全一致 → 第一条
    private static let exactKey: [String: FoodItem] = {
        var m: [String: FoodItem] = [:]
        for (item, ks) in keyed { for k in ks where m[k] == nil { m[k] = item } }
        return m
    }()

    static func search(_ query: String) -> [FoodItem] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return all }
        return keyed
            .filter { e in e.keys.contains { $0.contains(q) } || q.contains(e.item.name) }
            .map(\.item)
            .sorted { score($0, q) > score($1, q) }
    }

    /// 按名称找（原有条目先查，查不到才读成分表数据）
    static func named(_ name: String) -> FoodItem? { originalByName[name] ?? importedByName[name] }

    /// 为一段名称找最匹配的食物：精确 > 别名精确 > 被包含的最长名称
    static func bestMatch(for text: String) -> FoodItem? {
        let t = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard !t.isEmpty else { return nil }
        if let exact = exactKey[t] { return exact }
        var best: (FoodItem, Int)?
        for (item, ks) in keyed {
            for key in ks where t.contains(key) {
                if key.count > (best?.1 ?? 0) { best = (item, key.count) }
            }
        }
        if let best { return best.0 }
        return keyed.first { $0.keys.contains { $0.contains(t) } }?.item
    }

    /// 按描述的状态（如"去皮 熟"、"水煮"）选出最接近的变体
    static func bestVariant(of item: FoodItem, state: String) -> FoodVariant {
        let s = state.replacingOccurrences(of: " ", with: "")
        guard !s.isEmpty, item.hasVariants else { return item.defaultVariant }
        if let exact = item.variants.first(where: { $0.label == s }) { return exact }
        func score(_ v: FoodVariant) -> Int {
            let tokens = v.label.components(separatedBy: CharacterSet(charactersIn: "·/（）()"))
                .filter { !$0.isEmpty }
            return tokens.reduce(0) { $0 + (s.contains($1) ? 2 : 0) }
                + (s.contains("熟") && !v.label.contains("生") ? 1 : 0)
                + (synonyms.contains { s.contains($0.0) && v.label.contains($0.1) } ? 2 : 0)
        }
        return item.variants.max { score($0) < score($1) } ?? item.defaultVariant
    }

    /// 不含烹调油的状态：炒、煎等熟制按"水煮/蒸/熟"计（油另算），生的按"生"
    static func oilFreeVariant(of item: FoodItem, state: String) -> FoodVariant? {
        let plain = item.variants.filter { !$0.label.contains("含油") }
        guard !plain.isEmpty else { return nil }
        let raw = state.contains("生") && !state.contains("熟")
        let preferred = raw ? ["生"] : ["水煮", "蒸", "熟"]
        for key in preferred {
            if let v = plain.first(where: { $0.label.contains(key) }) { return v }
        }
        return plain.first
    }

    private static let synonyms: [(String, String)] = [
        ("煮", "水煮"), ("白煮", "水煮"), ("蒸", "蒸"), ("烤", "烤"), ("卤", "卤"), ("炖", "熟"),
        ("煎", "煎"), ("炸", "炸"), ("炒", "炒"), ("生", "生"), ("未煮", "生"), ("干", "干")
    ]

    /// 给 AI 的食材目录（名称 + 可选状态），使识别结果能落到本地库。
    /// 只列原有条目的多状态食材（成分表上千条全列会让提示词过长；识别结果仍按名称在全部内置食物里匹配）
    static var catalog: String {
        original.filter(\.hasVariants)
            .map { "\($0.name)[\($0.variants.map(\.label).joined(separator: "|"))]" }
            .joined(separator: "；")
    }

    private static func score(_ item: FoodItem, _ q: String) -> Int {
        if keys(item).contains(q) { return 3 }
        if item.name.hasPrefix(q) { return 2 }
        return 1
    }
}
