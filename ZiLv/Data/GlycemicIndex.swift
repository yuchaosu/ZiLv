import Foundation

/// 食物血糖生成指数（GI）。
///
/// 数据来源：《中国食物成分表标准版（第 6 版）》「食物血糖生成指数」表（经 GitHub Sanotsu/china-food-composition-data 整理）。
/// 只收录表中有、且和内置食物对得上的项；每一项记下对应的原表名称，界面上一并显示。
/// 血糖负荷 GL = GI × 可利用碳水（克）÷ 100；单次 GL ≤ 10 低、11–19 中、≥ 20 高。
enum GlycemicIndex {
    struct Value: Equatable {
        let gi: Double
        /// 原表中的食物名称
        let reference: String
    }

    /// 键：「食物名」（所有状态通用）或「食物名|状态」（按状态区分）
    static let table: [String: Value] = [
        "米饭": .init(gi: 82, reference: "大米饭（籼米，精米）"),
        "糙米": .init(gi: 71, reference: "大米饭（籼米，糙米）"),
        "小米|煮粥": .init(gi: 60, reference: "小米粥"),
        "小米|生米": .init(gi: 71, reference: "小米（煮）"),
        "大米粥": .init(gi: 69, reference: "大米粥"),
        "面条": .init(gi: 55, reference: "挂面（精制小麦粉）"),
        "燕麦片": .init(gi: 55, reference: "燕麦片粥"),
        "馒头": .init(gi: 85, reference: "馒头（精制小麦粉）"),
        "肉包子": .init(gi: 39, reference: "包子（芹菜猪肉）"),
        "牛肉拉面": .init(gi: 89, reference: "牛肉面"),
        "饺子": .init(gi: 28, reference: "饺子（三鲜）"),
        "馄饨": .init(gi: 39, reference: "硬质小麦粉肉馅馄饨"),
        "油条": .init(gi: 75, reference: "油条"),
        "全麦面包": .init(gi: 74, reference: "全麦面包"),
        "吐司": .init(gi: 75, reference: "白面包"),
        "玉米": .init(gi: 55, reference: "玉米（甜，煮）"),
        "红薯": .init(gi: 77, reference: "甘薯（红，煮）"),
        "土豆|生": .init(gi: 62, reference: "马铃薯"),
        "土豆|蒸/煮": .init(gi: 66, reference: "马铃薯（蒸）"),
        "土豆|炒（含油）": .init(gi: 62, reference: "马铃薯"),
        "山药": .init(gi: 51, reference: "山药"),
        "米粉": .init(gi: 54, reference: "米粉"),
        "粽子": .init(gi: 87, reference: "糯米饭"),
        "豆腐": .init(gi: 32, reference: "豆腐（炖）"),
        "嫩豆腐": .init(gi: 32, reference: "豆腐（炖）"),
        "毛豆": .init(gi: 15, reference: "鲜青豆"),
        "牛奶": .init(gi: 28, reference: "牛奶"),
        "脱脂牛奶": .init(gi: 32, reference: "脱脂牛奶"),
        "酸奶": .init(gi: 48, reference: "酸奶（加糖）"),
        "希腊酸奶": .init(gi: 36, reference: "酸乳酪（普通）"),
        "西兰花": .init(gi: 15, reference: "绿菜花"),
        "菠菜": .init(gi: 15, reference: "菠菜"),
        "生菜": .init(gi: 15, reference: "生菜"),
        "黄瓜": .init(gi: 15, reference: "黄瓜"),
        "番茄": .init(gi: 15, reference: "西红柿"),
        "胡萝卜|生": .init(gi: 71, reference: "胡萝卜（金笋）"),
        "胡萝卜|水煮": .init(gi: 39, reference: "胡萝卜（煮）"),
        "胡萝卜|清炒（含油）": .init(gi: 39, reference: "胡萝卜（煮）"),
        "青椒": .init(gi: 15, reference: "青椒"),
        "茄子": .init(gi: 15, reference: "茄子"),
        "芹菜": .init(gi: 15, reference: "芹菜"),
        "南瓜": .init(gi: 75, reference: "南瓜"),
        "四季豆": .init(gi: 27, reference: "四季豆"),
        "苹果": .init(gi: 36, reference: "苹果"),
        "香蕉": .init(gi: 52, reference: "香蕉"),
        "橙子": .init(gi: 43, reference: "柑（橘子）"),
        "葡萄": .init(gi: 43, reference: "葡萄"),
        "西瓜": .init(gi: 72, reference: "西瓜"),
        "猕猴桃": .init(gi: 52, reference: "猕猴桃"),
        "梨": .init(gi: 36, reference: "梨"),
        "芒果": .init(gi: 55, reference: "芒果"),
        "柚子": .init(gi: 25, reference: "柚"),
        "桃子": .init(gi: 28, reference: "桃"),
        "可乐": .init(gi: 40, reference: "可乐饮料"),
        "橙汁": .init(gi: 50, reference: "橙汁（纯果汁）"),
        "啤酒": .init(gi: 66, reference: "啤酒"),
        "饼干": .init(gi: 70, reference: "小麦饼干"),
        "黑巧克力": .init(gi: 49, reference: "巧克力"),
        "冰淇淋": .init(gi: 51, reference: "冰淇淋"),
        "花生": .init(gi: 14, reference: "花生"),
        "白糖": .init(gi: 84, reference: "绵白糖"),
        "蜂蜜": .init(gi: 73, reference: "蜂蜜"),
        "汉堡": .init(gi: 61, reference: "汉堡包"),
        "披萨": .init(gi: 60, reference: "比萨饼（含乳酪）"),
        "薯条": .init(gi: 60, reference: "炸薯条"),
        "薯片": .init(gi: 60, reference: "马铃薯片（油炸）"),
        "爆米花": .init(gi: 55, reference: "爆玉米花"),
        "美式松饼": .init(gi: 52, reference: "薄煎饼（美式）"),
        "即食谷物麦片": .init(gi: 79, reference: "玉米片（市售）"),
    ]

    static func value(name: String, variant: String) -> Value? {
        table["\(name)|\(variant)"] ?? table[name]
    }

    enum Level: String { case low = "低", medium = "中", high = "高" }

    static func giLevel(_ gi: Double) -> Level { gi <= 55 ? .low : (gi < 70 ? .medium : .high) }
    static func glLevel(_ gl: Double) -> Level { gl <= 10 ? .low : (gl < 20 ? .medium : .high) }
}

extension Ingredient {
    /// GI：记录里带了（自建食物 / 复制的内置食物）用记录的；内置食物查表；快餐等没有
    var glycemic: GlycemicIndex.Value? {
        if let gi { return GlycemicIndex.Value(gi: gi, reference: giReference ?? "自定义") }
        return source == .database ? GlycemicIndex.value(name: name, variant: variant) : nil
    }

    /// 这份的可利用碳水（克）= 碳水 − 膳食纤维（有纤维数据时）
    var availableCarbs: Double {
        max(0, nutrition.carbs - (micros[.fiber] ?? 0))
    }
}

/// 一组食材的血糖负荷
struct GlycemicLoad: Equatable {
    /// 有 GI 数据的食材的 GL 之和
    var gl: Double = 0
    /// 这些食材的碳水加权平均 GI
    var gi: Double?
    /// 没有 GI 数据、但含碳水较多（≥ 5 g）的食材碳水（克）
    var uncoveredCarbs: Double = 0

    init(_ list: [Ingredient]) {
        var weighted = 0.0, carbs = 0.0
        for i in list {
            let c = i.availableCarbs
            if let v = i.glycemic {
                gl += v.gi * c / 100
                weighted += v.gi * c
                carbs += c
            } else if c >= 5 {
                uncoveredCarbs += c
            }
        }
        gi = carbs > 0 ? weighted / carbs : nil
    }
}
