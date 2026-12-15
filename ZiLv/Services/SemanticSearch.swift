import Foundation
import NaturalLanguage
import Accelerate

// 语义搜索：在模糊搜索之上，按领域（食物 / 动作）各自理解查询，全部本机、不联网、不用大模型。
// 1. 意图解析（规则）：食物——营养属性（高蛋白、低脂…，阈值按 GB 28050-2011 附录 C，见 HealthStandard）、类别、做法、否定；
//    动作——部位 / 肌群、器械、动作模式、目标、难度（来自动作库的元数据）。
// 2. 本机词向量（Apple NaturalLanguage）做「意思相近」的补充：只在同一领域的条目之间比较。
// 3. 排序：名称匹配 > 符合意图 > 意思相近。食物库只搜食物，动作库只搜动作，互不混杂。

// MARK: - 意图标签（界面上显示成可点掉的小标签）

struct IntentChip: Hashable, Identifiable {
    let id: String
    let title: String
    /// 查询里对应的原文（点掉标签 = 从搜索词里删掉这些字）
    let sources: [String]

    /// 从查询里删掉这个标签对应的字
    func removed(from query: String) -> String {
        var q = query
        for s in sources.sorted(by: { $0.count > $1.count }) {
            if let r = q.range(of: s) { q.removeSubrange(r) }
        }
        return q.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// 解析查询用的小工具：按词（空格分开）和短语逐个认出关键词，剩下的是「名字」部分
struct IntentScanner {
    private(set) var tokens: [String]
    private(set) var matched: [String] = []

    init(_ query: String) {
        tokens = query.replacingOccurrences(of: "，", with: " ").replacingOccurrences(of: ",", with: " ")
            .replacingOccurrences(of: "、", with: " ").replacingOccurrences(of: "+", with: " ")
            .split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// 剩下的文字
    var residual: String { tokens.filter { !$0.isEmpty }.joined(separator: " ") }

    /// 找到任一短语就从查询里拿掉并返回原文；单字短语只在整个词就是它时才算
    mutating func take(_ phrases: [String]) -> String? {
        for p in phrases.sorted(by: { $0.count > $1.count }) {
            for i in tokens.indices where !tokens[i].isEmpty {
                if tokens[i] == p || (p.count >= 2 && tokens[i].contains(p)) {
                    if let r = tokens[i].range(of: p) { tokens[i].removeSubrange(r) }
                    matched.append(p)
                    return p
                }
            }
        }
        return nil
    }

    /// 否定：「不含X / 不要X / 没有X / 不吃X / 无X / 忌X」，X 在给定词表里。返回（原文，X）
    mutating func takeNegation(_ objects: [String]) -> (source: String, object: String)? {
        let prefixes = ["不含", "不要", "没有", "不吃", "不加", "无", "忌", "免"]
        for i in tokens.indices where !tokens[i].isEmpty {
            for p in prefixes {
                guard let pr = tokens[i].range(of: p) else { continue }
                let rest = tokens[i][pr.upperBound...]
                for o in objects.sorted(by: { $0.count > $1.count }) where rest.hasPrefix(o) {
                    let source = p + o
                    tokens[i].removeSubrange(pr.lowerBound..<tokens[i].index(pr.upperBound, offsetBy: o.count))
                    matched.append(source)
                    return (source, o)
                }
            }
        }
        return nil
    }
}

// MARK: - 食物：可判断的事实

enum FoodCategory: String, CaseIterable {
    case staple, egg, poultry, redMeat, seafood, soy, dairy, vegetable, fruit, dish, fastFood, snack, drink, nut, condiment, supplement

    var title: String {
        switch self {
        case .staple: return "主食"
        case .egg: return "蛋"
        case .poultry: return "禽肉"
        case .redMeat: return "红肉"
        case .seafood: return "水产"
        case .soy: return "豆制品"
        case .dairy: return "奶制品"
        case .vegetable: return "蔬菜"
        case .fruit: return "水果"
        case .dish: return "菜肴"
        case .fastFood: return "快餐"
        case .snack: return "零食"
        case .drink: return "饮品"
        case .nut: return "坚果"
        case .condiment: return "调味"
        case .supplement: return "补剂"
        }
    }

    var isMeat: Bool { self == .poultry || self == .redMeat }
}

/// 一个食物用于语义判断的事实（每 100 g / mL；不知道的是 nil）
struct FoodFacts {
    var name: String
    var per100: Per100?
    var isLiquid = false
    var sugar: Double?
    var sodium: Double?
    var fiber: Double?
    var calcium: Double?
    var categories: Set<FoodCategory> = []
    var isBreakfast = false
    var variantLabels: [String] = []
    /// 是否成品（包装食品、快餐）：新建时用来选「成品 / 食材」
    var isProduct = false

    var hasLactose: Bool {
        let free = ["豆奶", "燕麦奶", "杏仁奶", "椰奶", "无乳糖", "豆浆", "椰子"]
        if free.contains(where: name.contains) { return false }
        if categories.contains(.dairy) { return true }
        let words = ["奶", "乳", "芝士", "奶酪", "拿铁", "黄油", "冰淇淋", "蛋糕", "披萨", "通心粉", "华夫", "松饼", "玛芬",
                     "cheese", "milk", "latte", "cream", "butter", "pizza", "mac"]
        let low = name.lowercased()
        return words.contains(where: low.contains)
    }

    var hasGluten: Bool {
        let low = name.lowercased()
        let words = ["面", "麦", "馒头", "包子", "饺子", "馄饨", "饼", "蛋糕", "披萨", "汉堡", "通心粉", "啤酒", "酱油", "卷", "贝果",
                     "华夫", "甜甜圈", "玛芬", "格兰诺拉", "谷物", "油条", "花卷", "炸鸡", "三明治", "吐司", "粽"]
        return words.contains(where: low.contains) || ["bread", "bun", "wheat", "pasta", "burger", "sandwich", "wrap", "biscuit", "muffin", "pie"].contains(where: low.contains)
    }

    /// 内置食物的类别（按食物库的分组整理）
    static let builtInCategories: [String: [FoodCategory]] = {
        var m: [String: [FoodCategory]] = [:]
        func put(_ c: FoodCategory, _ names: String) { for n in names.split(separator: " ") { m[String(n), default: []].append(c) } }
        put(.staple, "米饭 糙米 小米 大米粥 面条 燕麦片 馒头 花卷 肉包子 菜包子 牛肉拉面 饺子 馄饨 油条 煎饼果子 全麦面包 吐司 玉米 红薯 紫薯 土豆 山药 蛋炒饭 炒面 米粉 方便面 粽子 肠粉 面粉 淀粉 贝果 英式松饼 美式松饼 华夫饼 即食谷物麦片 格兰诺拉 面粉玉米饼 藜麦 黄焖鸡米饭")
        put(.egg, "鸡蛋 鸡蛋白 鹌鹑蛋")
        put(.poultry, "鸡胸肉 鸡腿 鸡翅 鸭肉 火鸡胸肉片 宫保鸡丁 可乐鸡翅 炸鸡块 黄焖鸡米饭 鸡肉凯撒卷")
        put(.redMeat, "牛肉（瘦） 牛排 肥牛 猪里脊 猪肉（肥瘦） 五花肉 排骨 羊肉 火腿肠 培根 牛肉饼 牛肉干 热狗 红烧肉 糖醋里脊 回锅肉 鱼香肉丝 青椒肉丝 红烧排骨 烤串")
        put(.seafood, "三文鱼 鱼肉 虾 金枪鱼罐头 水煮鱼 寿司")
        put(.soy, "豆腐 嫩豆腐 豆浆 腐竹 毛豆 麻婆豆腐")
        put(.dairy, "牛奶 脱脂牛奶 酸奶 希腊酸奶 奶酪 切达奶酪 奶酪棒 拿铁 奶茶 冰淇淋 芝士蛋糕 芝士通心粉")
        put(.vegetable, "西兰花 菠菜 生菜 白菜 青菜 黄瓜 番茄 胡萝卜 青椒 茄子 蘑菇 芹菜 洋葱 南瓜 豆芽 四季豆 莲藕 海带 大蒜 生姜 葱 清炒时蔬 地三鲜 酸辣土豆丝 蔬菜沙拉 西红柿炒鸡蛋 毛豆")
        put(.fruit, "苹果 香蕉 橙子 葡萄 西瓜 草莓 猕猴桃 梨 芒果 蓝莓 柚子 牛油果 桃子 火龙果 水果冰沙 橙汁")
        put(.dish, "西红柿炒鸡蛋 宫保鸡丁 鱼香肉丝 麻婆豆腐 红烧肉 糖醋里脊 青椒肉丝 回锅肉 酸辣土豆丝 清炒时蔬 地三鲜 水煮鱼 红烧排骨 可乐鸡翅 麻辣烫 黄焖鸡米饭 蛋炒饭 炒面")
        put(.fastFood, "凯撒沙拉 汉堡 炸鸡块 薯条 披萨 寿司 烤串 牛肉饼 墨西哥卷饼 塔可 热狗 火鸡三明治 花生酱果酱三明治 芝士通心粉 鸡肉凯撒卷")
        put(.snack, "薯片 饼干 黑巧克力 蛋糕 冰淇淋 蛋白棒 甜甜圈 蓝莓玛芬 芝士蛋糕 爆米花 牛肉干 奶酪棒")
        put(.drink, "豆浆 牛奶 脱脂牛奶 燕麦奶 杏仁奶（无糖） 蛋白奶昔（即饮） 可乐 无糖可乐 橙汁 奶茶 美式咖啡 拿铁 水果冰沙 啤酒 红酒 白酒")
        put(.nut, "花生 核桃 杏仁 混合坚果")
        put(.condiment, "食用油 黄油 白糖 蜂蜜 酱油 蚝油 料酒 沙拉酱 芝麻酱 花生酱 番茄酱 豆瓣酱 盐")
        put(.supplement, "蛋白粉 蛋白棒 蛋白奶昔（即饮）")
        return m
    }()

    static let breakfastNames: Set<String> = Set(("鸡蛋 鸡蛋白 鹌鹑蛋 牛奶 脱脂牛奶 豆浆 燕麦片 馒头 花卷 肉包子 菜包子 油条 煎饼果子 全麦面包 吐司 "
        + "贝果 英式松饼 美式松饼 华夫饼 甜甜圈 蓝莓玛芬 即食谷物麦片 格兰诺拉 酸奶 希腊酸奶 小米 大米粥 肠粉 培根 美式咖啡 拿铁 "
        + "燕麦奶 杏仁奶（无糖） 玉米 红薯 紫薯 香蕉 花生酱果酱三明治 蛋白奶昔（即饮） 火腿肠").split(separator: " ").map(String.init))

    /// 内置食物没有逐项的纤维 / 钙 / 钠数据时，用这几张表（按《中国食物成分表》/ USDA 的常见值整理）
    static let highFiberNames: Set<String> = ["燕麦片", "全麦面包", "杏仁", "花生", "核桃", "混合坚果", "黑巧克力", "牛油果",
                                              "爆米花", "芝麻酱", "花生酱", "格兰诺拉", "藜麦", "即食谷物麦片"]
    static let calciumRichNames: Set<String> = ["牛奶", "脱脂牛奶", "酸奶", "希腊酸奶", "奶酪", "切达奶酪", "奶酪棒", "豆腐",
                                                "芝麻酱", "杏仁", "蛋白粉", "芝士通心粉", "芝士蛋糕", "拿铁"]
    static let lowSodiumBasics: Set<String> = ["米饭", "糙米", "小米", "大米粥", "燕麦片", "红薯", "紫薯", "土豆", "玉米", "山药",
                                               "牛奶", "脱脂牛奶", "酸奶", "希腊酸奶", "豆腐", "嫩豆腐", "豆浆", "毛豆", "藜麦", "燕麦奶"]
    static let processedSalty: Set<String> = ["火腿肠", "培根", "金枪鱼罐头", "牛肉干", "火鸡胸肉片", "热狗", "薯片", "腐竹",
                                              "混合坚果", "海带", "奶酪", "切达奶酪", "奶酪棒", "方便面"]

    /// 名字里看出类别（自建食物、快餐、菜谱用）
    static func inferCategories(_ name: String) -> Set<FoodCategory> {
        if let c = builtInCategories[name] { return Set(c) }
        let n = name.lowercased()
        var out: Set<FoodCategory> = []
        func has(_ ws: [String]) -> Bool { ws.contains(where: n.contains) }
        if has(["鸡", "鸭", "鹅", "火鸡", "chicken", "turkey", "nugget", "wing"]) { out.insert(.poultry) }
        if has(["牛肉", "猪", "羊", "排骨", "培根", "火腿", "香肠", "腊肉", "肉丝", "肉末", "beef", "pork", "bacon", "ham", "sausage", "burger", "steak"]) { out.insert(.redMeat) }
        if has(["鱼", "虾", "蟹", "贝", "鱿", "海鲜", "fish", "shrimp", "salmon", "tuna", "crab"]) { out.insert(.seafood) }
        if has(["蛋", "egg"]) && !has(["蛋白粉", "蛋白棒", "蛋糕"]) { out.insert(.egg) }
        if has(["豆腐", "豆浆", "豆干", "腐竹", "豆皮", "tofu", "soy"]) { out.insert(.soy) }
        if has(["奶", "酸奶", "芝士", "奶酪", "乳", "milk", "yogurt", "cheese", "latte"]) && !has(["燕麦奶", "杏仁奶", "豆奶"]) { out.insert(.dairy) }
        if has(["菜", "瓜", "笋", "菇", "椒", "茄", "沙拉", "salad", "veg"]) { out.insert(.vegetable) }
        if has(["果", "莓", "桃", "梨", "橙", "蕉", "葡萄", "fruit", "apple", "berry", "banana"]) && !has(["坚果", "果酱", "果冻"]) { out.insert(.fruit) }
        if has(["饭", "面", "粉", "粥", "馒头", "包", "饼", "麦", "米", "薯", "rice", "noodle", "bread", "bagel", "oat", "pasta", "toast"]) { out.insert(.staple) }
        if has(["饮", "汁", "茶", "咖啡", "可乐", "汽水", "水", "酒", "奶昔", "drink", "coffee", "tea", "soda", "juice", "shake", "coke", "frappe"]) { out.insert(.drink) }
        if has(["坚果", "花生", "核桃", "杏仁", "腰果", "开心果", "nut", "almond", "peanut"]) { out.insert(.nut) }
        if has(["饼干", "薯片", "巧克力", "糖果", "蛋糕", "冰淇淋", "零食", "cookie", "chips", "chocolate", "cake", "ice cream", "dessert", "pie", "donut", "candy"]) { out.insert(.snack) }
        if has(["酱", "油", "醋", "盐", "糖", "sauce", "dressing"]) && out.isEmpty { out.insert(.condiment) }
        if has(["蛋白粉", "蛋白棒", "增肌粉", "whey", "protein"]) { out.insert(.supplement) }
        return out
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var builtInCache: [String: FoodFacts] = [:]

    static func builtIn(_ f: FoodItem) -> FoodFacts {
        lock.lock(); defer { lock.unlock() }
        if let c = builtInCache[f.name] { return c }
        var facts = FoodFacts(name: f.name, per100: f.defaultVariant.per100, isLiquid: f.density != nil)
        if f.isFromCFCT {
            // 成分表导入的条目：类别按成分表的分类，纤维 / 钠 / 钙用自带的数值（没有就是不知道）
            let m = Micros(per100: f.defaultVariant.micros ?? [])
            facts.categories = f.group.categories.union(f.density != nil && f.group != .oil ? [.drink] : [])
            facts.fiber = m[.fiber]
            facts.sodium = m[.sodium]
            facts.calcium = m[.calcium]
            facts.variantLabels = f.variants.map(\.label).filter { !$0.isEmpty }
            builtInCache[f.name] = facts
            return facts
        }
        facts.categories = inferCategories(f.name)
        facts.isBreakfast = breakfastNames.contains(f.name)
        facts.variantLabels = f.variants.map(\.label).filter { !$0.isEmpty }
        facts.fiber = highFiberNames.contains(f.name) ? 6 : nil
        facts.calcium = calciumRichNames.contains(f.name) ? 120 : nil
        if processedSalty.contains(f.name) || facts.categories.contains(.condiment) && f.name != "食用油" && f.name != "白糖" && f.name != "蜂蜜" {
            facts.sodium = 500
        } else if lowSodiumBasics.contains(f.name)
                    || !facts.categories.isDisjoint(with: [.fruit, .egg, .nut])
                    || (facts.categories.contains(.vegetable) && !facts.categories.contains(.dish))
                    || (!facts.categories.isDisjoint(with: [.poultry, .redMeat, .seafood]) && facts.categories.isDisjoint(with: [.dish, .fastFood])) {
            facts.sodium = 60
        }
        builtInCache[f.name] = facts
        return facts
    }

    static func custom(_ c: CustomFood) -> FoodFacts {
        var facts = FoodFacts(name: c.displayName, per100: c.per100, isLiquid: c.isLiquid)
        facts.sugar = c.sugar >= 0 ? c.sugar : nil
        facts.sodium = c.sodiumMg >= 0 ? c.sodiumMg : nil
        facts.fiber = c.fiber >= 0 ? c.fiber : nil
        facts.calcium = c.moreMicros[.calcium]
        var cats = inferCategories(c.basedOnBuiltInName ?? c.name)
        if cats.isEmpty { cats = inferCategories(c.name) }
        facts.categories = cats
        facts.isBreakfast = breakfastNames.contains(c.basedOnBuiltInName ?? c.name)
        facts.isProduct = c.kind == .product
        return facts
    }

    static func restaurant(_ i: RestaurantItem) -> FoodFacts {
        let name = i.nameZh.map { "\(i.name) \($0)" } ?? i.name
        var facts = FoodFacts(name: name)
        if let g = i.servingGrams, g > 0 {
            let k = 100 / g
            facts.per100 = Per100(kcal: i.calories * k, protein: (i.protein ?? 0) * k, carbs: (i.carbs ?? 0) * k, fat: (i.fat ?? 0) * k)
            facts.sugar = i.sugars.map { $0 * k }
            facts.sodium = i.sodium.map { $0 * k }
            facts.fiber = i.fiber.map { $0 * k }
        }
        facts.categories = inferCategories(name + " " + i.category).union([.fastFood])
        let cat = i.category.lowercased()
        if ["drink", "beverage", "coffee", "shake", "tea", "smoothie"].contains(where: cat.contains) { facts.categories.insert(.drink); facts.isLiquid = true }
        if ["dessert", "sweet", "treat", "bakery"].contains(where: cat.contains) { facts.categories.insert(.snack) }
        facts.isBreakfast = cat.contains("breakfast")
        facts.isProduct = true
        return facts
    }

    static func recipe(_ r: Recipe) -> FoodFacts {
        let ings = r.ingredients
        let grams = ings.reduce(0) { $0 + $1.grams }
        var facts = FoodFacts(name: r.name)
        if grams > 0 {
            let total = ings.reduce(Nutrition()) { $0 + $1.per100.nutrition(grams: $1.grams) }
            facts.per100 = Per100(kcal: total.calories * 100 / grams, protein: total.protein * 100 / grams,
                                  carbs: total.carbs * 100 / grams, fat: total.fat * 100 / grams)
        }
        facts.categories = inferCategories(r.name).union(ings.reduce(into: Set<FoodCategory>()) { $0.formUnion(inferCategories($1.name)) })
        return facts
    }
}

// MARK: - 食物意图

struct FoodIntent {
    enum Attribute: String, CaseIterable {
        case highProtein, lowFat, lowCarb, lowSugar, sugarFree, lowSodium, highFiber, lowCalorie, calciumRich, lactoseFree, glutenFree

        var title: String {
            switch self {
            case .highProtein: return "高蛋白"
            case .lowFat: return "低脂"
            case .lowCarb: return "低碳水"
            case .lowSugar: return "低糖"
            case .sugarFree: return "无糖"
            case .lowSodium: return "低钠"
            case .highFiber: return "高纤维"
            case .lowCalorie: return "低卡"
            case .calciumRich: return "高钙"
            case .lactoseFree: return "无乳糖"
            case .glutenFree: return "无麸质"
            }
        }

        var phrases: [String] {
            switch self {
            case .highProtein: return ["高蛋白", "蛋白质高", "富含蛋白", "蛋白高", "多蛋白", "high protein"]
            case .lowFat: return ["低脂", "低脂肪", "脱脂", "少油", "无脂", "low fat"]
            case .lowCarb: return ["低碳水", "低碳", "少碳水", "生酮", "low carb", "keto"]
            case .lowSugar: return ["低糖", "少糖", "控糖", "low sugar"]
            case .sugarFree: return ["无糖", "零糖", "0糖", "不含糖", "sugar free"]
            case .lowSodium: return ["低钠", "低盐", "少盐", "清淡"]
            case .highFiber: return ["高纤维", "高纤", "富含纤维", "膳食纤维", "粗粮"]
            case .lowCalorie: return ["低卡", "低热量", "低能量", "低热", "减脂餐", "低卡路里"]
            case .calciumRich: return ["高钙", "补钙", "富含钙", "含钙"]
            case .lactoseFree: return ["无乳糖", "不含乳糖", "乳糖不耐", "乳糖不耐受"]
            case .glutenFree: return ["无麸质", "不含麸质", "麸质不耐"]
            }
        }

        /// 每 100 g（液体每 100 mL）。阈值见 HealthStandard 开头的 GB 28050 说明；nil = 数据不够判断（不算符合）
        func check(_ f: FoodFacts) -> Bool? {
            switch self {
            case .lactoseFree: return !f.hasLactose
            case .glutenFree: return !f.hasGluten
            default: break
            }
            guard let p = f.per100 else {
                if self == .highFiber, let fiber = f.fiber { return fiber >= (f.isLiquid ? 3 : 6) }
                if self == .calciumRich, let ca = f.calcium { return ca >= (f.isLiquid ? 60 : 120) }
                return nil
            }
            let liquid = f.isLiquid
            switch self {
            case .highProtein: return p.protein >= (liquid ? 6 : 12)
            case .lowFat: return p.fat <= (liquid ? 1.5 : 3)
            case .lowCarb: return p.carbs <= 5
            case .lowCalorie: return p.kcal <= (liquid ? 19 : 40.6)   // 低能量 ≤170 kJ（液体 ≤80 kJ）
            case .lowSugar:
                if let s = f.sugar { return s <= 5 }
                if p.carbs <= 5 { return true }
                // 不甜的主食、肉蛋鱼几乎不含糖
                let sweet = ["甜", "糖", "蛋糕", "松饼", "甜甜圈", "玛芬", "华夫", "果酱", "冰淇淋", "巧克力", "可乐", "汁", "奶茶"]
                if !f.categories.isDisjoint(with: [.staple, .poultry, .redMeat, .seafood, .egg]) && !sweet.contains(where: f.name.contains) { return true }
                return f.categories.isDisjoint(with: [.fruit, .snack, .drink]) ? nil : false
            case .sugarFree:
                if let s = f.sugar { return s <= 0.5 }
                return p.carbs <= 0.5
            case .lowSodium:
                guard let na = f.sodium else { return nil }
                return na <= 120
            case .highFiber:
                guard let fiber = f.fiber else { return nil }
                return fiber >= (liquid ? 3 : 6)
            case .calciumRich:
                guard let ca = f.calcium else { return nil }
                return ca >= (liquid ? 60 : 120)
            case .lactoseFree, .glutenFree: return nil
            }
        }

        /// 同样符合时，哪个更「典型」（排序用，越大越靠前）
        func strength(_ f: FoodFacts) -> Double {
            guard let p = f.per100 else { return 0 }
            switch self {
            case .highProtein: return p.protein / max(p.kcal, 20) * 10 + p.protein / 10
            case .lowFat: return -p.fat
            case .lowCarb: return -p.carbs
            case .lowCalorie: return -p.kcal / 10
            case .lowSugar, .sugarFree: return -(f.sugar ?? p.carbs) / 5
            case .highFiber: return f.fiber ?? 0
            case .calciumRich: return (f.calcium ?? 0) / 100
            default: return 0
            }
        }
    }

    var attributes: [Attribute] = []
    var categories: [FoodCategory] = []
    var excludedCategories: [FoodCategory] = []
    var excludedWords: [String] = []
    var breakfast = false
    var state: String?
    var residual = ""
    var chips: [IntentChip] = []

    var isEmpty: Bool { attributes.isEmpty && categories.isEmpty && excludedCategories.isEmpty && excludedWords.isEmpty && !breakfast && state == nil }

    static let categoryPhrases: [(FoodCategory, [String])] = [
        (.fruit, ["水果", "鲜果", "fruit"]), (.vegetable, ["蔬菜", "素菜", "绿叶菜", "菜类", "veggie"]),
        (.poultry, ["禽肉", "禽类", "白肉"]), (.redMeat, ["红肉", "畜肉"]),
        (.seafood, ["海鲜", "水产", "鱼类", "河鲜", "鱼虾", "seafood"]),
        (.staple, ["主食", "碳水", "谷物", "粮食", "淀粉类"]), (.dairy, ["奶制品", "乳制品", "奶类", "dairy"]),
        (.egg, ["蛋类"]), (.soy, ["豆制品", "豆类"]), (.nut, ["坚果", "干果"]),
        (.drink, ["饮料", "饮品", "喝的", "drink"]), (.snack, ["零食", "小吃", "甜点", "甜品", "点心", "snack", "dessert"]),
        (.condiment, ["调味", "调料", "调味品", "酱料"]), (.dish, ["家常菜", "炒菜", "菜肴"]),
        (.fastFood, ["快餐", "西式", "美式"]), (.supplement, ["补剂", "蛋白补充", "健身食品"])
    ]
    /// 单字类别词：只在整个词就是它时算（「肉」「鱼」「蛋」「奶」「菜」「果」）
    static let singleCategory: [(String, [FoodCategory])] = [
        ("肉", [.poultry, .redMeat]), ("肉类", [.poultry, .redMeat]), ("荤菜", [.poultry, .redMeat, .seafood]),
        ("鱼", [.seafood]), ("蛋", [.egg]), ("奶", [.dairy]), ("菜", [.vegetable]), ("果", [.fruit])
    ]
    static let breakfastPhrases = ["早餐", "早饭", "早点", "breakfast"]
    static let statePhrases = ["水煮", "白灼", "清蒸", "清炒", "红烧", "油炸", "煎", "烤", "炸", "蒸", "炒", "煮", "卤", "生", "熟"]
    /// 否定能跟的词（类别词 + 常见忌口）
    static let negationObjects = ["肉", "海鲜", "鱼", "虾", "蛋", "奶", "乳制品", "花生", "坚果", "糖", "辣", "葱", "蒜", "香菜", "酒", "麸质", "乳糖", "猪肉", "牛肉", "豆"]

    static func parse(_ query: String) -> FoodIntent {
        var s = IntentScanner(query)
        var out = FoodIntent()
        // 属性短语（含「无糖」「不含乳糖」这类本身带否定的）先认
        for a in Attribute.allCases {
            if let src = s.take(a.phrases) {
                if !out.attributes.contains(a) { out.attributes.append(a) }
                out.chips.append(IntentChip(id: "attr.\(a.rawValue)", title: a.title, sources: [src]))
            }
        }
        while let neg = s.takeNegation(negationObjects) {
            let o = neg.object
            if let cats = singleCategory.first(where: { $0.0 == o })?.1 ?? categoryPhrases.first(where: { $0.1.contains(o) }).map({ [$0.0] }) {
                out.excludedCategories += cats
            }
            if o == "乳制品" { out.excludedCategories.append(.dairy) }
            out.excludedWords.append(o)
            out.chips.append(IntentChip(id: "not.\(o)", title: "不含\(o)", sources: [neg.source]))
        }
        for (c, phrases) in categoryPhrases {
            if let src = s.take(phrases) {
                out.categories.append(c)
                out.chips.append(IntentChip(id: "cat.\(c.rawValue)", title: c.title, sources: [src]))
            }
        }
        for (w, cats) in singleCategory {
            if let src = s.take([w]), src == w {
                out.categories += cats
                out.chips.append(IntentChip(id: "cat.\(w)", title: w.count == 1 ? "\(w)类" : w, sources: [src]))
            }
        }
        if let src = s.take(breakfastPhrases) {
            out.breakfast = true
            out.chips.append(IntentChip(id: "meal.breakfast", title: "早餐", sources: [src]))
        }
        if let src = s.take(statePhrases) {
            out.state = src
            out.chips.append(IntentChip(id: "state", title: src, sources: [src]))
        }
        out.residual = s.residual
        return out
    }

    /// 是否符合（全部条件都要满足；不知道的算不符合）
    func accepts(_ f: FoodFacts) -> Bool {
        for a in attributes where a.check(f) != true { return false }
        if !categories.isEmpty && f.categories.isDisjoint(with: categories) { return false }
        if !excludedCategories.isEmpty && !f.categories.isDisjoint(with: excludedCategories) { return false }
        for w in excludedWords {
            if f.name.contains(w) { return false }
            if w == "奶" || w == "乳糖", f.hasLactose { return false }
        }
        if breakfast && !f.isBreakfast { return false }
        if let state, !matchesState(f, state) { return false }
        return true
    }

    func matchesState(_ f: FoodFacts, _ state: String) -> Bool {
        if f.name.contains(state) { return true }
        return f.variantLabels.contains { $0.contains(state) || (state == "煮" && $0.contains("水煮")) }
    }

    /// 选中时预选的状态（「鸡胸肉 水煮」→ 水煮）
    func preferredVariant(_ labels: [String]) -> String? {
        guard let state else { return nil }
        return labels.first { $0 == state } ?? labels.first { $0.contains(state) }
    }

    func rank(_ f: FoodFacts) -> Double { attributes.reduce(0) { $0 + $1.strength(f) } }
}

// MARK: - 动作意图

enum MovementPattern: String, CaseIterable {
    case push, pull, squat, hinge, lunge, unilateral
    var title: String {
        switch self {
        case .push: return "推"
        case .pull: return "拉"
        case .squat: return "蹲"
        case .hinge: return "髋铰链"
        case .lunge: return "弓步"
        case .unilateral: return "单侧"
        }
    }
    var phrases: [String] {
        switch self {
        case .push: return ["推类", "推的", "推系", "推动作", "上肢推", "水平推", "垂直推", "推举类"]
        case .pull: return ["拉类", "拉的", "拉系", "拉动作", "上肢拉", "水平拉", "垂直拉"]
        case .squat: return ["蹲类", "深蹲类", "蹲的", "下蹲类", "膝主导"]
        case .hinge: return ["髋铰链", "铰链", "髋主导"]
        case .lunge: return ["弓步类", "箭步类"]
        case .unilateral: return ["单侧", "单边"]
        }
    }
    func matches(_ e: Exercise) -> Bool {
        let n = e.name
        switch self {
        case .push: return (n.contains("推") && !n.contains("臀推") && !n.contains("推车")) || n.contains("俯卧撑") || n.contains("臂屈伸")
        case .pull: return ((n.contains("拉") && !n.contains("硬拉") && !n.contains("拉伸")) || n.contains("划船") || n.contains("引体") || n.contains("面拉"))
        case .squat: return n.contains("蹲")
        case .hinge: return ["硬拉", "罗马尼亚", "早安", "臀桥", "臀推", "壶铃摆", "山羊挺身", "背伸", "直腿"].contains(where: n.contains)
        case .lunge: return n.contains("弓步") || n.contains("箭步") || n.contains("分腿")
        case .unilateral: return e.isUnilateral
        }
    }
}

enum TrainingGoal: String, CaseIterable {
    case hypertrophy, fatLoss, cardio, stretch, rehab, home, warmup, sports
    var title: String {
        switch self {
        case .hypertrophy: return "增肌"
        case .fatLoss: return "减脂"
        case .cardio: return "有氧"
        case .stretch: return "拉伸"
        case .rehab: return "康复"
        case .home: return "居家"
        case .warmup: return "热身"
        case .sports: return "球类"
        }
    }
    var phrases: [String] {
        switch self {
        case .hypertrophy: return ["增肌", "长肌肉", "肌肥大", "力量训练", "练力量", "无氧"]
        case .fatLoss: return ["减脂", "燃脂", "减肥", "瘦身", "刷脂", "掉秤"]
        case .cardio: return ["有氧", "心肺", "耐力"]
        case .stretch: return ["拉伸", "伸展", "柔韧", "放松", "瑜伽类"]
        case .rehab: return ["康复", "理疗", "复健", "护腰", "护膝", "体态"]
        case .home: return ["居家", "在家", "家里", "宿舍", "酒店", "不去健身房"]
        case .warmup: return ["热身", "激活"]
        case .sports: return ["球类", "打球", "球"]
        }
    }
    func matches(_ e: Exercise) -> Bool {
        switch self {
        case .hypertrophy: return e.isStrength
        case .fatLoss: return e.category == .cardio || e.met >= 7 || e.bodyPart == .fullBody
        case .cardio: return e.category == .cardio
        case .stretch: return e.bodyPart == .flexibility || e.bodyPart == .warmup || e.name.contains("拉伸")
        case .rehab:
            return e.met <= 4 && ([.flexibility, .warmup, .neck, .core].contains(e.bodyPart) || [.band, .bodyweight].contains(e.equipment))
        case .home:
            // 球类、水上、冰雪、户外项目要场地，不算居家
            return ![CardioGroup.ball, .water, .winter, .outdoor].contains(where: { $0 == e.cardioGroup })
                && [.bodyweight, .none, .band, .dumbbell, .kettlebell, .trx].contains(e.equipment)
                && !["游泳", "划船机", "椭圆", "动感单车", "登山", "摔跤", "击剑"].contains(where: e.name.contains)
        case .warmup: return e.bodyPart == .warmup
        case .sports: return e.cardioGroup == .ball
        }
    }
    func rank(_ e: Exercise) -> Double {
        switch self {
        case .hypertrophy: return Double(e.muscles.count) + ([.barbell, .dumbbell].contains(e.equipment) ? 1 : 0)
        case .fatLoss, .cardio: return e.met
        default: return 0
        }
    }
}

enum ExerciseDifficulty: Int, Comparable {
    case beginner, intermediate, advanced
    static func < (l: Self, r: Self) -> Bool { l.rawValue < r.rawValue }
    var title: String { ["新手", "中级", "进阶"][rawValue] }

    /// 按器械和名字估计（动作库没有逐个标注难度）
    static func of(_ e: Exercise) -> ExerciseDifficulty {
        let n = e.name
        let hard = ["单臂引体", "手枪", "抓举", "挺举", "高翻", "倒立", "前水平", "后水平", "人体旗帜", "龙旗", "双力臂", "爆发",
                    "俄挺", "单腿深蹲", "北欧", "负重引体", "悬垂举腿", "健腹轮站姿"]
        if hard.contains(where: n.contains) { return .advanced }
        let easy = ["跪姿", "辅助", "坐姿", "靠墙", "平板支撑", "器械", "卷腹", "臀桥", "弹力带", "绳索"]
        if easy.contains(where: n.contains) || [.machine, .cable, .band, .plateLoaded].contains(e.equipment)
            || [.flexibility, .warmup, .daily].contains(e.bodyPart) || (e.category == .cardio && e.met <= 6) { return .beginner }
        if e.equipment == .barbell && ["硬拉", "深蹲", "卧推", "推举"].contains(where: n.contains) { return .intermediate }
        return .intermediate
    }
}

struct ExerciseIntent {
    var parts: [BodyPart] = []
    var muscles: [Muscle] = []
    var equipment: [Equipment] = []
    var patterns: [MovementPattern] = []
    var goals: [TrainingGoal] = []
    var difficulty: ExerciseDifficulty?
    var residual = ""
    var chips: [IntentChip] = []

    var isEmpty: Bool { parts.isEmpty && muscles.isEmpty && equipment.isEmpty && patterns.isEmpty && goals.isEmpty && difficulty == nil }

    static let partPhrases: [(BodyPart, [String])] = [
        (.chest, ["练胸", "胸部", "胸肌", "胸"]), (.back, ["练背", "背部", "背肌", "后背", "背"]),
        (.shoulders, ["练肩", "肩部", "肩膀", "三角肌", "肩"]), (.legs, ["练腿", "腿部", "下肢", "腿"]),
        (.glutes, ["练臀", "臀部", "臀肌", "翘臀", "臀"]), (.arms, ["练手臂", "手臂", "胳膊", "练臂", "臂"]),
        (.core, ["核心", "腹部", "练腹", "马甲线", "腹"]), (.neck, ["颈部", "脖子", "颈"]), (.fullBody, ["全身"])
    ]
    static let musclePhrases: [(Muscle, [String])] = [
        (.biceps, ["肱二头", "二头"]), (.triceps, ["肱三头", "三头"]), (.forearms, ["前臂", "小臂"]),
        (.obliques, ["腹斜肌", "侧腹"]), (.traps, ["斜方肌", "斜方"]), (.lats, ["背阔肌", "背阔"]),
        (.lowerBack, ["下背", "腰背"]), (.quads, ["股四头", "大腿前侧", "大腿前"]),
        (.hamstrings, ["腘绳", "大腿后侧", "大腿后"]), (.calves, ["小腿"]), (.abs, ["腹肌"])
    ]
    static let equipmentPhrases: [([Equipment], String, [String])] = [
        ([.dumbbell], "哑铃", ["哑铃"]), ([.barbell], "杠铃", ["杠铃"]), ([.kettlebell], "壶铃", ["壶铃"]),
        ([.machine, .plateLoaded], "器械", ["固定器械", "器械", "机器"]), ([.plateLoaded], "悍马机", ["悍马"]),
        ([.cable], "绳索", ["绳索", "龙门架", "拉索"]), ([.smith], "史密斯", ["史密斯"]),
        ([.bodyweight, .none], "徒手", ["徒手", "自重", "无器械", "不用器械", "空手"]),
        ([.band], "弹力带", ["弹力带", "阻力带"]), ([.trx], "TRX/吊环", ["trx", "TRX", "吊环", "悬挂"])
    ]

    static func part(of m: Muscle) -> BodyPart {
        switch m {
        case .chest: return .chest
        case .shoulders: return .shoulders
        case .biceps, .triceps, .forearms: return .arms
        case .abs, .obliques: return .core
        case .traps, .lats, .lowerBack: return .back
        case .glutes: return .glutes
        case .quads, .hamstrings, .calves: return .legs
        }
    }

    static func parse(_ query: String) -> ExerciseIntent {
        var s = IntentScanner(query)
        var out = ExerciseIntent()
        // 先认长的（肌群、器械、模式、目标），再认部位单字
        for (m, phrases) in musclePhrases {
            if let src = s.take(phrases) { out.muscles.append(m); out.chips.append(IntentChip(id: "muscle.\(m.rawValue)", title: m.title, sources: [src])) }
        }
        for (eqs, title, phrases) in equipmentPhrases {
            if let src = s.take(phrases) {
                out.equipment += eqs
                out.chips.append(IntentChip(id: "eq.\(title)", title: title, sources: [src]))
            }
        }
        for p in MovementPattern.allCases {
            if let src = s.take(p.phrases) { out.patterns.append(p); out.chips.append(IntentChip(id: "pattern.\(p.rawValue)", title: p.title, sources: [src])) }
        }
        for g in TrainingGoal.allCases {
            if let src = s.take(g.phrases) { out.goals.append(g); out.chips.append(IntentChip(id: "goal.\(g.rawValue)", title: g.title, sources: [src])) }
        }
        if let src = s.take(["新手", "入门", "初学", "初级", "小白", "简单"]) {
            out.difficulty = .beginner; out.chips.append(IntentChip(id: "level", title: "新手", sources: [src]))
        } else if let src = s.take(["进阶", "高阶", "高级", "高难度", "难度高"]) {
            out.difficulty = .advanced; out.chips.append(IntentChip(id: "level", title: "进阶", sources: [src]))
        }
        for (p, phrases) in partPhrases {
            if let src = s.take(phrases) { out.parts.append(p); out.chips.append(IntentChip(id: "part.\(p.rawValue)", title: p.title, sources: [src])) }
        }
        out.residual = s.residual
        return out
    }

    func accepts(_ e: Exercise) -> Bool {
        if !parts.isEmpty {
            let primary = e.muscles.first.map(Self.part(of:))
            guard parts.contains(e.bodyPart) || primary.map(parts.contains) == true else { return false }
        }
        if !muscles.isEmpty && !muscles.contains(where: e.muscles.contains) { return false }
        if !equipment.isEmpty && !equipment.contains(e.equipment) { return false }
        // 徒手：只要力量 / 自重类，跑步这类「无器械」有氧也算
        for p in patterns where !p.matches(e) { return false }
        for g in goals where !g.matches(e) { return false }
        if let difficulty {
            let d = ExerciseDifficulty.of(e)
            if difficulty == .beginner ? d != .beginner : d < .intermediate || (difficulty == .advanced && d == .intermediate && !e.isStrength) { return false }
        }
        return true
    }

    func rank(_ e: Exercise) -> Double {
        var r = goals.reduce(0) { $0 + $1.rank(e) }
        if !parts.isEmpty, parts.contains(e.bodyPart) { r += 2 }
        if let m = e.muscles.first, muscles.contains(m) { r += 2 }
        if difficulty == .advanced, ExerciseDifficulty.of(e) == .advanced { r += 2 }
        return r
    }
}

// MARK: - 本机词向量

/// Apple NaturalLanguage 的中文向量。优先词向量（短名称效果最好，每条约 0.1 ms），再试句向量、上下文向量；都没有就不用。
final class SemanticEmbedder: @unchecked Sendable {
    static let shared = SemanticEmbedder()

    enum Backend: String { case word = "NLEmbedding.wordEmbedding(zh-Hans)", sentence = "NLEmbedding.sentenceEmbedding(zh-Hans)",
                           contextual = "NLContextualEmbedding(zh-Hans)", none = "不可用" }

    private let lock = NSLock()
    private var cache: [String: [Float]] = [:]
    private var loaded = false
    private var word: NLEmbedding?
    private var sentence: NLEmbedding?
    private var contextual: NLContextualEmbedding?
    private(set) var backend: Backend = .none
    /// 测试用：模拟设备上没有向量
    var forceUnavailable = false { didSet { lock.lock(); cache.removeAll(); lock.unlock() } }
    /// 加载耗时（毫秒）
    private(set) var loadMillis: Double = 0

    /// 相似度门槛（余弦）。句向量 / 上下文向量对两三个字的名称区分度很低（无关的也有 0.85–0.93），门槛要高得多
    var threshold: Float {
        switch backend {
        case .word: return 0.55
        case .sentence: return 0.95
        case .contextual: return 0.9
        case .none: return 2
        }
    }
    /// 还要明显高于同一列表的平均水平（标准分）
    let minZScore: Float = 2.0

    var isAvailable: Bool { load(); return !forceUnavailable && backend != .none }

    private var attempts = 0

    @discardableResult
    func load() -> Backend {
        lock.lock(); defer { lock.unlock() }
        // 系统的向量资源第一次取时偶尔还没就绪：没取到的话再试两次
        guard !loaded else { return backend }
        attempts += 1
        let t0 = Date()
        if let w = NLEmbedding.wordEmbedding(for: .simplifiedChinese) { word = w; backend = .word }
        else if let s = NLEmbedding.sentenceEmbedding(for: .simplifiedChinese) { sentence = s; backend = .sentence }
        else if let c = NLContextualEmbedding(language: .simplifiedChinese) {
            if c.hasAvailableAssets, (try? c.load()) != nil { contextual = c; backend = .contextual }
            else if attempts == 1 { c.requestAssets { _, _ in } }   // 下次启动再用
        }
        loadMillis += Date().timeIntervalSince(t0) * 1000
        loaded = backend != .none || attempts >= 3
        return backend
    }

    private let tokenizer: NLTokenizer = { let t = NLTokenizer(unit: .word); t.setLanguage(.simplifiedChinese); return t }()

    /// 文字的向量（单位化）；没有可用的模型返回 nil
    func vector(_ text: String) -> [Float]? {
        guard isAvailable else { return nil }
        let key = text.trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { return nil }
        lock.lock()
        if let v = cache[key] { lock.unlock(); return v.isEmpty ? nil : v }
        let v = compute(key) ?? []
        cache[key] = v
        lock.unlock()
        return v.isEmpty ? nil : v
    }

    /// 只取已经算好的（界面里用，不在主线程上算大量向量）
    func cachedVector(_ text: String) -> [Float]? {
        lock.lock(); defer { lock.unlock() }
        guard let v = cache[text.trimmingCharacters(in: .whitespaces)], !v.isEmpty else { return nil }
        return v
    }

    /// 预先算好一批（后台）
    func prewarm(_ texts: [String]) {
        for t in texts { _ = vector(t) }
    }

    private func compute(_ text: String) -> [Float]? {
        var sum: [Double] = []
        var n = 0.0
        func add(_ v: [Double]) { if sum.isEmpty { sum = v } else { for i in 0..<min(sum.count, v.count) { sum[i] += v[i] } }; n += 1 }
        switch backend {
        case .word:
            guard let w = word else { return nil }
            let clean = text.lowercased()
            if let v = w.vector(for: clean) { add(v) } else {
                tokenizer.string = clean
                tokenizer.enumerateTokens(in: clean.startIndex..<clean.endIndex) { r, _ in
                    let tok = String(clean[r])
                    if let v = w.vector(for: tok) { add(v) } else {
                        for ch in tok { if let v = w.vector(for: String(ch)) { add(v) } }
                    }
                    return true
                }
            }
        case .sentence:
            if let v = sentence?.vector(for: text) { add(v) }
        case .contextual:
            guard let c = contextual, let r = try? c.embeddingResult(for: text, language: .simplifiedChinese) else { return nil }
            r.enumerateTokenVectors(in: text.startIndex..<text.endIndex) { v, _ in add(v); return true }
        case .none:
            return nil
        }
        guard n > 0 else { return nil }
        let norm = sqrt(sum.reduce(0) { $0 + $1 * $1 })
        guard norm > 0 else { return nil }
        return sum.map { Float($0 / norm) }
    }

    /// 已单位化的向量：点积即余弦。用 vDSP：内置食物上千条，逐元素循环在调试构建里要近百毫秒
    static func cosine(_ a: [Float], _ b: [Float]) -> Float {
        let n = min(a.count, b.count)
        guard n > 0 else { return 0 }
        var d: Float = 0
        a.withUnsafeBufferPointer { pa in
            b.withUnsafeBufferPointer { pb in vDSP_dotpr(pa.baseAddress!, 1, pb.baseAddress!, 1, &d, vDSP_Length(n)) }
        }
        return d
    }
}

// MARK: - 组合：名称 + 意图 + 相近

enum SmartHitKind: Int, Comparable {
    case similar, intent, name
    static func < (l: Self, r: Self) -> Bool { l.rawValue < r.rawValue }
}

struct SmartHit<Element> {
    let element: Element
    let kind: SmartHitKind
    let tier: FuzzyTier?
    var tag: String?
    var reason: String?
}

struct SmartResult<Element> {
    var hits: [SmartHit<Element>] = []
    var chips: [IntentChip] = []
    /// 有名称 / 别名完全一致的
    var hasExact = false
    /// 名称里直接出现了查询的字（不是拼音、错字、意图、相近）：这时按原来的分组显示
    var hasLiteral = false
    /// 一个都没有时的「试试」
    var suggestions: [Element] = []
    var query = ""

    var isEmptyQuery: Bool { query.trimmingCharacters(in: .whitespaces).isEmpty }
    /// 不按原来的分组、按相关程度排成一个列表（没有字面匹配时）
    var showsSimilarHeader: Bool { !isEmptyQuery && !hasLiteral && !hits.isEmpty }
    /// 这个列表的标题：有意图时是「符合 高蛋白 · 低脂 的」，否则「没有完全一致的，最相似的：」
    var headerText: String {
        chips.isEmpty ? "没有完全一致的，最相似的：" : "符合「\(chips.map(\.title).joined(separator: " · "))」的："
    }
    /// 显示「新建『…』」
    var offersCreate: Bool { !isEmptyQuery && !hasExact }
    var elements: [Element] { hits.map(\.element) }
}

enum SmartSearch {
    /// 通用流程。facts / accepts / rank 来自各自领域；embedText 是条目用于相近比较的文字
    static func run<E, F>(_ query: String, index: FuzzyIndex<E>, facts: (E) -> F,
                          chips: [IntentChip], intentEmpty: Bool, residual: String,
                          accepts: (F) -> Bool, rank: (F) -> Double,
                          embedText: (E) -> String, similarReason: (F, F) -> String?,
                          maxSimilar: Int = 8, cachedVectorsOnly: Bool = true) -> SmartResult<E> {
        var result = SmartResult<E>()
        result.query = query
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            result.hits = index.entries.map { SmartHit(element: $0.element, kind: .name, tier: nil) }
            result.hasLiteral = true
            return result
        }
        var seen = Set<Int>()
        // 1. 整个查询的名称匹配
        let full = index.search(trimmed)
        // 拼音完全对上（jxr → 鸡胸肉）也算找到了
        result.hasExact = full.contains { $0.tier.isExact || $0.tier == .pinyinExact }
        result.hasLiteral = full.contains { $0.tier.isLiteral || $0.tier == .pinyinExact || $0.tier == .pinyinPrefix }
        // 有完全一致的名字（如「水煮鱼」「无糖可乐」）就不再当作意图
        let useIntent = !intentEmpty && !result.hasExact
        result.chips = useIntent ? chips : []
        var hits: [SmartHit<E>] = []
        for h in full where !useIntent || h.tier >= .pinyinSubstring {
            hits.append(SmartHit(element: h.element, kind: .name, tier: h.tier, tag: h.tag, reason: h.tier.reason))
            seen.insert(h.order)
        }
        // 2. 意图：剩下的名字部分模糊匹配 ∩ 意图；没有名字部分时列出全部符合的
        if useIntent {
            let candidates: [(order: Int, tier: FuzzyTier?, tag: String?)]
            if residual.trimmingCharacters(in: .whitespaces).isEmpty {
                candidates = index.entries.map { ($0.order, nil, nil) }
            } else {
                candidates = index.search(residual).map { ($0.order, $0.tier, $0.tag) }
            }
            var picked: [(Int, FuzzyTier?, String?, Double)] = []
            for c in candidates where !seen.contains(c.order) {
                let f = facts(index.entries[c.order].element)
                guard accepts(f) else { continue }
                picked.append((c.order, c.tier, c.tag, rank(f)))
            }
            if residual.isEmpty { picked.sort { $0.3 != $1.3 ? $0.3 > $1.3 : index.entries[$0.0].nameLength < index.entries[$1.0].nameLength } }
            for p in picked {
                if p.1?.isExact == true || p.1 == .pinyinExact { result.hasExact = true }
                hits.append(SmartHit(element: index.entries[p.0].element, kind: .intent, tier: p.1, tag: p.2,
                                     reason: chips.map(\.title).joined(separator: " · ")))
                seen.insert(p.0)
            }
        }
        // 3. 意思相近（本机向量），只在同一个索引里找
        let probe = useIntent ? residual : trimmed
        let embedder = SemanticEmbedder.shared
        if !probe.isEmpty, hits.count < 30, let qv = embedder.vector(probe) {
            let th = embedder.threshold
            var sims: [(Int, Float)] = []
            for e in index.entries {
                let text = embedText(e.element)
                guard let v = cachedVectorsOnly ? embedder.cachedVector(text) : embedder.vector(text) else { continue }
                sims.append((e.order, SemanticEmbedder.cosine(qv, v)))
            }
            // 既要超过门槛，也要明显高出这一列表的平均（标准分 ≥ 2），避免「什么都有点像」
            let n = Float(max(sims.count, 1))
            let mean = sims.reduce(0) { $0 + $1.1 } / n
            let sd = (sims.reduce(0) { $0 + ($1.1 - mean) * ($1.1 - mean) } / n).squareRoot()
            var near = sims.filter { !seen.contains($0.0) && $0.1 >= th && sims.count >= 5 && sd > 0 && ($0.1 - mean) / sd >= embedder.minZScore }
            near.sort { $0.1 > $1.1 }
            for (o, _) in near.prefix(maxSimilar) {
                let f = facts(index.entries[o].element)
                if useIntent && !accepts(f) { continue }
                hits.append(SmartHit(element: index.entries[o].element, kind: .similar, tier: nil, reason: "意思相近"))
                seen.insert(o)
            }
        }
        // 没有字面匹配时，每条写上和最相似那条的关系
        if !result.hasLiteral, let top = hits.first {
            let ref = facts(top.element)
            for i in hits.indices.dropFirst() where hits[i].kind != .intent {
                if let r = similarReason(ref, facts(hits[i].element)) { hits[i].reason = r }
            }
        }
        result.hits = hits
        if hits.isEmpty { result.suggestions = index.suggestions(useIntent && !residual.isEmpty ? residual : trimmed) }
        return result
    }
}

// MARK: - 食物领域

enum FoodSearch {
    static func fields(_ f: FoodItem) -> [FuzzyField] {
        [.name(f.name)] + f.aliases.map { .alias($0) } + (FoodDatabase.englishNames[f.name] ?? []).map { .alias($0) }
    }

    /// 内置食物（原有条目和成分表导入的一视同仁：只按匹配程度排，同分按名字长短、拼音）
    static func builtInIndex(_ items: [FoodItem] = FoodLibrary.pinyinSorted) -> FuzzyIndex<FoodItem> {
        FuzzyIndex(items, synonyms: FoodSynonyms.expansions, fields: fields)
    }

    static func similarReason(_ a: FoodFacts, _ b: FoodFacts) -> String? {
        var parts: [String] = []
        if let c = a.categories.intersection(b.categories).sorted(by: { $0.rawValue < $1.rawValue }).first { parts.append("同类·\(c.title)") }
        if let p = a.per100, let q = b.per100, p.kcal > 0, q.kcal > 0,
           abs(p.kcal - q.kcal) / max(p.kcal, q.kcal) <= 0.3,
           abs(p.protein - q.protein) <= max(3, 0.3 * max(p.protein, q.protein)) { parts.append("营养相近") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// 通用的食物搜索（内置、自建、快餐、菜谱都用它）
    static func run<E>(_ query: String, index: FuzzyIndex<E>, facts: @escaping (E) -> FoodFacts, embedText: (E) -> String) -> SmartResult<E> {
        let intent = FoodIntent.parse(query)
        return SmartSearch.run(query, index: index, facts: facts, chips: intent.chips, intentEmpty: intent.isEmpty,
                               residual: intent.residual, accepts: intent.accepts, rank: intent.rank,
                               embedText: embedText, similarReason: similarReason)
    }

    static func builtIn(_ query: String, index: FuzzyIndex<FoodItem>? = nil) -> SmartResult<FoodItem> {
        run(query, index: index ?? sharedIndex, facts: FoodFacts.builtIn, embedText: \.name)
    }

    static let sharedIndex = builtInIndex()

    /// 内置食物上千条：拼音排序、搜索索引第一次建要几百毫秒，打开食物库 / 选择食材时先在后台建好
    static func prewarmBuiltIn() async {
        await Task.detached(priority: .utility) {
            _ = FoodSearch.sharedIndex
            _ = FoodLibrary.builtInSections
        }.value
    }

    /// 自建食物（列表已按新建时间倒序：同分时越新越靠前）
    static func customIndex(_ foods: [CustomFood]) -> FuzzyIndex<CustomFood> {
        let n = Double(foods.count)
        var rank: [ObjectIdentifier: Double] = [:]
        for (i, f) in foods.enumerated() { rank[ObjectIdentifier(f)] = n - Double(i) }
        return FuzzyIndex(foods, priority: { rank[ObjectIdentifier($0)] ?? 0 }, synonyms: FoodSynonyms.expansions) { c in
            var fs: [FuzzyField] = [.name(c.displayName)]
            if c.displayName != c.name { fs.append(.alias(c.name)) }
            if let b = c.basedOnBuiltInName, b != c.name { fs.append(.alias(b)) }
            return fs
        }
    }

    /// 新建食物的底稿：只带名字、种类、是否液体；营养数值一律留空（由用户填）
    struct Prefill: Equatable {
        var name: String
        var kind: FoodKind
        var isLiquid: Bool
    }

    static func prefill(name: String, similar: FoodFacts?, intent: FoodIntent, context: FoodKind) -> Prefill {
        let liquid = similar?.isLiquid == true || intent.categories.contains(.drink)
        var kind = context
        let raw: Set<FoodCategory> = [.vegetable, .fruit, .poultry, .redMeat, .seafood, .staple, .egg, .soy, .condiment]
        let packaged: Set<FoodCategory> = [.snack, .fastFood, .supplement]
        let similarPackaged = similar.map { !$0.categories.isDisjoint(with: packaged)
            || ($0.categories.contains(.drink) && $0.categories.isDisjoint(with: [.dairy, .soy])) } ?? false
        if similar?.isProduct == true || similarPackaged || intent.categories.contains(where: { packaged.contains($0) || $0 == .drink }) {
            kind = .product
        } else if let s = similar, !s.categories.isDisjoint(with: raw), s.categories.isDisjoint(with: [.dish, .fastFood, .snack]) {
            kind = .ingredient
        }
        return Prefill(name: name.trimmingCharacters(in: .whitespaces), kind: kind, isLiquid: liquid)
    }
}

// MARK: - 动作领域

enum ExerciseSearch {
    static func fields(_ e: Exercise) -> [FuzzyField] {
        var out: [FuzzyField] = [.name(e.name)] + e.aliases.map { .alias($0) }
        out += e.variants.map { .alias($0, tag: $0) }
        if e.custom == nil { out += ExerciseLibrary.variantFullNames(of: e.name).map { .alias($0.name, tag: $0.variant) } }
        return out
    }

    static func index(_ items: [Exercise], priority: (Exercise) -> Double = { _ in 0 }) -> FuzzyIndex<Exercise> {
        FuzzyIndex(items, priority: priority, fields: fields)
    }

    static func similarReason(_ a: Exercise, _ b: Exercise) -> String? {
        var parts: [String] = []
        if a.bodyPart == b.bodyPart { parts.append("同部位") }
        else if let m = a.muscles.first, m == b.muscles.first { parts.append("同肌群") }
        if a.equipment == b.equipment && a.equipment != .none { parts.append("同器械") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func run(_ query: String, index: FuzzyIndex<Exercise>) -> SmartResult<Exercise> {
        let intent = ExerciseIntent.parse(query)
        return SmartSearch.run(query, index: index, facts: { $0 }, chips: intent.chips, intentEmpty: intent.isEmpty,
                               residual: intent.residual, accepts: intent.accepts, rank: intent.rank,
                               embedText: \.name, similarReason: similarReason)
    }

    /// 新建动作的底稿：以最相似的动作为底（部位、器械、记录方式、肌群、单侧、MET），查询里说了的部位 / 器械优先；名字用输入的
    struct Prefill: Equatable {
        var name: String
        var part: BodyPart
        var equipment: Equipment
        var recordType: RecordType
        var muscles: [Muscle]
        var unilateral: Bool?
        var met: Double
    }

    static func prefill(name: String, similar: Exercise?, intent: ExerciseIntent) -> Prefill {
        var p = Prefill(name: name.trimmingCharacters(in: .whitespaces), part: similar?.bodyPart ?? .chest,
                        equipment: similar?.equipment ?? .dumbbell, recordType: similar?.recordType ?? .weightReps,
                        muscles: similar?.muscles ?? [], unilateral: nil, met: similar?.met ?? 5)
        // 单侧：和按名字判断的结果不同时才明确写下（同编辑内置动作的规则）
        if let s = similar, s.isUnilateral != UnilateralNames.matches(p.name) { p.unilateral = s.isUnilateral }
        if let m = intent.muscles.first {
            p.part = ExerciseIntent.part(of: m)
            if !p.muscles.contains(m) { p.muscles = [m] + p.muscles }
        }
        if let part = intent.parts.first, part != p.part {
            p.part = part
            p.muscles = p.muscles.filter { ExerciseIntent.part(of: $0) == part }
        }
        if let eq = intent.equipment.first { p.equipment = eq }
        if intent.patterns.contains(.unilateral) && !UnilateralNames.matches(p.name) { p.unilateral = true }
        if p.equipment == .bodyweight && p.recordType == .weightReps { p.recordType = .reps }
        return p
    }
}
