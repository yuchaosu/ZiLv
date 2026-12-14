import Foundation

/// 食物库的类别（「管理食物库」按它分节；原有条目和成分表导入的条目一视同仁）
enum FoodGroup: String, CaseIterable, Codable, Identifiable {
    case grain, tuber, legume, vegetable, fungi, fruit, nut, meat, poultry, egg, dairy, seafood, oil,
         condiment, dish, fastFood, snack, drink, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .grain: return "谷物"
        case .tuber: return "薯类淀粉"
        case .legume: return "豆类豆制品"
        case .vegetable: return "蔬菜"
        case .fungi: return "菌藻"
        case .fruit: return "水果"
        case .nut: return "坚果种子"
        case .meat: return "畜肉"
        case .poultry: return "禽肉"
        case .egg: return "蛋类"
        case .dairy: return "乳类"
        case .seafood: return "鱼虾蟹贝"
        case .oil: return "油脂"
        case .condiment: return "调味品"
        case .dish: return "菜肴"
        case .fastFood: return "快餐西式"
        case .snack: return "零食甜点"
        case .drink: return "饮品"
        case .other: return "其他"
        }
    }

    /// 没有配图时的类别图标（SF Symbols）
    var symbol: String {
        switch self {
        case .grain: return "takeoutbag.and.cup.and.straw"
        case .tuber: return "carrot"
        case .legume: return "circle.grid.3x3"
        case .vegetable: return "leaf"
        case .fungi: return "umbrella"
        case .fruit: return "basket"
        case .nut: return "tree"
        case .meat: return "flame"
        case .poultry: return "bird"
        case .egg: return "oval.portrait"
        case .dairy: return "mug"
        case .seafood: return "fish"
        case .oil: return "drop"
        case .condiment: return "takeoutbag.and.cup.and.straw"
        case .dish: return "frying.pan"
        case .fastFood: return "takeoutbag.and.cup.and.straw"
        case .snack: return "birthday.cake"
        case .drink: return "cup.and.saucer"
        case .other: return "fork.knife"
        }
    }

    /// 语义搜索用的类别
    var categories: Set<FoodCategory> {
        switch self {
        case .grain, .tuber: return [.staple]
        case .legume: return [.soy]
        case .vegetable, .fungi: return [.vegetable]
        case .fruit: return [.fruit]
        case .nut: return [.nut]
        case .meat: return [.redMeat]
        case .poultry: return [.poultry]
        case .egg: return [.egg]
        case .dairy: return [.dairy]
        case .seafood: return [.seafood]
        case .oil, .condiment: return [.condiment]
        case .dish: return [.dish]
        case .fastFood: return [.fastFood]
        case .snack: return [.snack]
        case .drink: return [.drink]
        case .other: return []
        }
    }

    /// 原有内置食物的类别（按 FoodFacts.builtInCategories 整理；导入的条目按成分表的分类）
    static let curated: [String: FoodGroup] = {
        var m: [String: FoodGroup] = [:]
        func put(_ g: FoodGroup, _ names: String) { for n in names.split(separator: " ") { m[String(n)] = g } }
        put(.grain, "米饭 糙米 小米 大米粥 面条 燕麦片 馒头 花卷 肉包子 菜包子 牛肉拉面 饺子 馄饨 油条 煎饼果子 全麦面包 吐司 玉米 米粉 方便面 粽子 肠粉 面粉 贝果 英式松饼 美式松饼 华夫饼 即食谷物麦片 格兰诺拉 面粉玉米饼 藜麦")
        put(.tuber, "红薯 紫薯 土豆 山药 淀粉")
        put(.dish, "蛋炒饭 炒面 西红柿炒鸡蛋 宫保鸡丁 鱼香肉丝 麻婆豆腐 红烧肉 糖醋里脊 青椒肉丝 回锅肉 酸辣土豆丝 清炒时蔬 地三鲜 水煮鱼 红烧排骨 可乐鸡翅 麻辣烫 黄焖鸡米饭 蔬菜沙拉")
        put(.egg, "鸡蛋 鸡蛋白 鹌鹑蛋")
        put(.poultry, "鸡胸肉 鸡腿 鸡翅 鸭肉 火鸡胸肉片")
        put(.meat, "牛肉（瘦） 牛排 肥牛 猪里脊 猪肉（肥瘦） 五花肉 排骨 羊肉 火腿肠 培根 牛肉饼 牛肉干")
        put(.seafood, "三文鱼 鱼肉 虾 金枪鱼罐头")
        put(.legume, "豆腐 嫩豆腐 豆浆 腐竹")
        put(.vegetable, "毛豆 西兰花 菠菜 生菜 白菜 青菜 黄瓜 番茄 胡萝卜 青椒 茄子 蘑菇 芹菜 洋葱 南瓜 豆芽 四季豆 莲藕 海带 大蒜 生姜 葱")
        put(.dairy, "牛奶 脱脂牛奶 酸奶 希腊酸奶 奶酪 黄油 切达奶酪 奶酪棒")
        put(.other, "蛋白粉")
        put(.fruit, "苹果 香蕉 橙子 葡萄 西瓜 草莓 猕猴桃 梨 芒果 蓝莓 柚子 牛油果 桃子 火龙果")
        put(.fastFood, "凯撒沙拉 汉堡 炸鸡块 薯条 披萨 寿司 烤串 花生酱果酱三明治 墨西哥卷饼 塔可 芝士通心粉 热狗 火鸡三明治 鸡肉凯撒卷")
        put(.drink, "可乐 无糖可乐 橙汁 奶茶 美式咖啡 拿铁 啤酒 红酒 白酒 燕麦奶 杏仁奶（无糖） 蛋白奶昔（即饮） 水果冰沙")
        put(.snack, "薯片 饼干 黑巧克力 蛋糕 冰淇淋 蛋白棒 甜甜圈 蓝莓玛芬 芝士蛋糕 爆米花")
        put(.nut, "花生 核桃 杏仁 混合坚果")
        put(.oil, "食用油")
        put(.condiment, "白糖 蜂蜜 酱油 蚝油 料酒 沙拉酱 芝麻酱 花生酱 番茄酱 豆瓣酱 盐")
        return m
    }()
}

/// 《中国食物成分表》第 6 版导入的内置食物（Data/CFCTFoods.json，由 tools/nutrition/cfct_import.py 生成，勿手改）。
/// 第一次用到时才读（约 1,400 种、1,500 多个状态）；数值每 100 g 可食部，没有的营养素是 nil（不是 0）
enum CFCTFoods {
    private struct File: Decodable {
        let foods: [Food]
    }

    private struct Food: Decodable {
        let n: String
        let a: [String]?
        let g: FoodGroup
        let u: String
        let ug: Double
        let d: Double?
        let v: [Variant]
    }

    private struct Variant: Decodable {
        let l: String
        let c: String
        let e: [Double]
        let m: [Double?]
    }

    static let items: [FoodItem] = load()

    static func load(bundle: Bundle = .main) -> [FoodItem] {
        guard let url = bundle.url(forResource: "CFCTFoods", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        return file.foods.map { f in
            FoodItem(name: f.n, aliases: f.a ?? [], unit: f.u, unitGrams: f.ug,
                     variants: f.v.map { v in
                         FoodVariant(label: v.l, per100: Per100(kcal: v.e[0], protein: v.e[1], carbs: v.e[3], fat: v.e[2]),
                                     micros: v.m, code: v.c)
                     },
                     group: f.g, liquidDensity: f.d)
        }
    }
}
