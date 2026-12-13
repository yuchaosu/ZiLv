import Foundation

// 本地食品添加剂 / 配料词典（纯规则，不联网、不使用 AI）。
//
// 依据（写在这里便于核对，界面上只给简短、中性的说明）：
// - GB 2760-2024《食品安全国家标准 食品添加剂使用标准》：中国许可使用的添加剂、功能类别与 INS 编号；
//   许可的添加剂按规定范围和限量使用即被认为是安全的。
// - GB 7718-2025《预包装食品标签通则》（2025-03-16 发布，2027-03-16 实施，替代 2011 版）：配料表按加入量递减排列；
//   8 类致敏物质强制标示（含麸质谷物、甲壳类、鱼、蛋、花生、大豆、乳、坚果；2011 版为推荐标示）。
// - JECFA / Codex 国际编号系统（INS，CAC/GL 36）；欧盟 E 编号与 INS 数字一致。
// - WHO 2023《Use of non-sugar sweeteners》指南：不建议用非糖甜味剂控制体重（有条件推荐；不适用于糖醇和低能量糖）。
// - IARC Monographs Vol. 134（2023）：阿斯巴甜 2B 类；同年 JECFA 维持 ADI 0–40 mg/kg bw。
// - EFSA 2021 二氧化钛（E171）评估：不能再视为安全的食品添加剂，欧盟 2022 年起禁止用于食品。
// - IARC Vol. 114（2015）：加工肉制品 1 类；Vol. 94（2010）：特定条件下摄入的硝酸盐/亚硝酸盐 2A 类。
// - IARC Vol. 101（2013）：4-甲基咪唑（氨法 / 亚硫酸铵法焦糖色的副产物）2B 类；IARC Vol. 40：BHA 2B 类。
// - McCann et al., Lancet 2007（南安普顿研究）与欧盟 Reg. (EC) 1333/2008：六种合成色素需加注“可能影响儿童活动和注意力”。
// - WHO 2015 游离糖指南：游离糖 < 10% 总能量，最好 < 5%。
// - WHO 2018 / 中国 GB 28050：反式脂肪（部分氢化油）建议尽量少吃。
// - 英国 FSA 2016 正面营养标签指南（交通灯阈值，见 ProductHealth）。

/// 添加剂 / 配料的功能类别（GB 2760 功能类别归并）
enum AdditiveCategory: String, CaseIterable, Identifiable, Codable {
    case sweetener, sugarAlcohol, preservative, colorant, flavorEnhancer, flavoring, thickener, emulsifier,
         antioxidant, acidity, phosphate, leavening, bleaching, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sweetener: return "甜味剂"
        case .sugarAlcohol: return "糖醇"
        case .preservative: return "防腐剂"
        case .colorant: return "色素"
        case .flavorEnhancer: return "增味剂"
        case .flavoring: return "香精香料"
        case .thickener: return "增稠稳定剂"
        case .emulsifier: return "乳化剂"
        case .antioxidant: return "抗氧化剂"
        case .acidity: return "酸度调节剂"
        case .phosphate: return "磷酸盐"
        case .leavening: return "膨松剂"
        case .bleaching: return "漂白 / 护色剂"
        case .other: return "其他添加剂"
        }
    }

    /// 汇总卡片上的分组：代糖（甜味剂 + 糖醇）合在一起
    var summaryGroup: String {
        switch self {
        case .sweetener, .sugarAlcohol: return "代糖"
        case .thickener, .emulsifier: return "乳化 / 增稠"
        default: return title
        }
    }

    /// NOVA 分类里的“修饰性”添加剂（甜味剂、色素、增味剂、香精、乳化增稠等）：出现即提示超加工
    var isCosmetic: Bool {
        switch self {
        case .sweetener, .sugarAlcohol, .colorant, .flavorEnhancer, .flavoring, .thickener, .emulsifier: return true
        default: return false
        }
    }
}

/// 评估级别：按国际权威机构的结论，措辞保持中性
enum AdditiveTier: Int, Comparable, Codable {
    /// GB 2760 许可，按限量使用
    case permitted
    /// 许可使用，但有值得了解的提示（特定人群、权威机构的建议）
    case note
    /// 许可使用（或部分地区许可），但有国际机构的不利评估或已被部分地区禁用
    case caution

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    var title: String {
        switch self {
        case .permitted: return "许可使用"
        case .note: return "留意"
        case .caution: return "有争议"
        }
    }
}

/// 某个标准下的监管状态（与默认说明不同时）
struct RegionalNote: Hashable {
    let tier: AdditiveTier
    let note: String
}

/// 词典里的一种添加剂（或同一组：山梨酸及其钾盐）
struct AdditiveEntry: Identifiable, Hashable {
    let id: String
    /// 显示名（中文，GB 2760 名称）
    let name: String
    let category: AdditiveCategory
    let tier: AdditiveTier
    /// 中文别名 / 英文名（小写比对）
    let synonyms: [String]
    /// INS / E 编号（不带前缀，小写）：211、150d
    let codes: [String]
    /// 一两句中性说明
    let note: String
    /// 低能量 / 不升血糖的甜味剂（WHO 2023 非糖甜味剂指南适用；糖醇、稀少糖不适用）
    var isNonSugarSweetener: Bool = false
}

enum AdditiveCatalog {
    /// 只用于“XX（防腐剂）”这类括注、或“食品添加剂（…）”这类总称：本身不是一种配料
    static let classWords: [String: AdditiveCategory?] = [
        "食品添加剂": nil, "添加剂": nil, "food additive": nil, "additives": nil,
        "防腐剂": .preservative, "preservative": .preservative, "preservatives": .preservative,
        "甜味剂": .sweetener, "sweetener": .sweetener, "sweeteners": .sweetener,
        "着色剂": .colorant, "色素": .colorant, "食用色素": .colorant, "color": .colorant, "colour": .colorant, "colors": .colorant, "colours": .colorant,
        "增味剂": .flavorEnhancer, "flavor enhancer": .flavorEnhancer, "flavour enhancer": .flavorEnhancer,
        "增稠剂": .thickener, "稳定剂": .thickener, "稳定剂和凝固剂": .thickener, "增稠剂和稳定剂": .thickener, "凝固剂": .thickener,
        "胶凝剂": .thickener, "thickener": .thickener, "stabilizer": .thickener, "stabiliser": .thickener, "stabilizers": .thickener,
        "乳化剂": .emulsifier, "emulsifier": .emulsifier, "emulsifiers": .emulsifier,
        "抗氧化剂": .antioxidant, "antioxidant": .antioxidant, "antioxidants": .antioxidant,
        "酸度调节剂": .acidity, "酸味剂": .acidity, "acidity regulator": .acidity, "acid": .acidity, "acidulant": .acidity,
        "水分保持剂": .phosphate, "膨松剂": .leavening, "raising agent": .leavening, "leavening": .leavening,
        "漂白剂": .bleaching, "护色剂": .bleaching, "发色剂": .bleaching,
        "被膜剂": .other, "抗结剂": .other, "消泡剂": .other, "面粉处理剂": .other, "酶制剂": .other, "营养强化剂": nil,
        "anticaking agent": .other, "glazing agent": .other,
    ]

    // swiftlint:disable line_length
    static let entries: [AdditiveEntry] = [
        // MARK: 甜味剂（非糖甜味剂）
        AdditiveEntry(id: "aspartame", name: "阿斯巴甜", category: .sweetener, tier: .note,
                      synonyms: ["阿斯巴甜", "天门冬酰苯丙氨酸甲酯", "aspartame"], codes: ["951"],
                      note: "IARC 2023 年列为 2B 类（“可能致癌”，证据有限）；JECFA 同年维持每日允许摄入量 40 mg/kg 体重。含苯丙氨酸，苯丙酮尿症患者需避免。",
                      isNonSugarSweetener: true),
        AdditiveEntry(id: "acesulfame", name: "安赛蜜", category: .sweetener, tier: .permitted,
                      synonyms: ["安赛蜜", "乙酰磺胺酸钾", "acesulfame potassium", "acesulfame k", "acesulfame-k", "acesulfame"], codes: ["950"],
                      note: "非糖甜味剂，几乎不提供热量。WHO 2023 不建议用非糖甜味剂来控制体重。", isNonSugarSweetener: true),
        AdditiveEntry(id: "sucralose", name: "三氯蔗糖", category: .sweetener, tier: .permitted,
                      synonyms: ["三氯蔗糖", "蔗糖素", "sucralose"], codes: ["955"],
                      note: "非糖甜味剂，甜度约为蔗糖的 600 倍。WHO 2023 不建议用非糖甜味剂来控制体重。", isNonSugarSweetener: true),
        AdditiveEntry(id: "saccharin", name: "糖精钠", category: .sweetener, tier: .permitted,
                      synonyms: ["糖精钠", "糖精", "saccharin", "sodium saccharin"], codes: ["954"],
                      note: "历史最久的人工甜味剂；IARC 已将其从可能致癌物名单移出（第 3 类）。WHO 2023 不建议用非糖甜味剂来控制体重。", isNonSugarSweetener: true),
        AdditiveEntry(id: "cyclamate", name: "甜蜜素", category: .sweetener, tier: .note,
                      synonyms: ["甜蜜素", "环己基氨基磺酸钠", "环己基氨基磺酸钙", "环己基氨基磺酸", "cyclamate", "sodium cyclamate"], codes: ["952"],
                      note: "中国、欧盟许可限量使用；美国未批准用于食品。WHO 2023 不建议用非糖甜味剂来控制体重。", isNonSugarSweetener: true),
        AdditiveEntry(id: "neotame", name: "纽甜", category: .sweetener, tier: .permitted,
                      synonyms: ["纽甜", "neotame"], codes: ["961"],
                      note: "高倍甜味剂，用量极小。WHO 2023 不建议用非糖甜味剂来控制体重。", isNonSugarSweetener: true),
        AdditiveEntry(id: "advantame", name: "爱德万甜", category: .sweetener, tier: .permitted,
                      synonyms: ["爱德万甜", "advantame"], codes: ["969"],
                      note: "高倍甜味剂，用量极小。WHO 2023 不建议用非糖甜味剂来控制体重。", isNonSugarSweetener: true),
        AdditiveEntry(id: "alitame", name: "阿力甜", category: .sweetener, tier: .permitted,
                      synonyms: ["阿力甜", "alitame"], codes: ["956"],
                      note: "高倍甜味剂。WHO 2023 不建议用非糖甜味剂来控制体重。", isNonSugarSweetener: true),
        AdditiveEntry(id: "steviol", name: "甜菊糖苷", category: .sweetener, tier: .permitted,
                      synonyms: ["甜菊糖苷", "甜菊糖", "甜菊苷", "甜叶菊提取物", "甜叶菊", "莱鲍迪苷a", "瑞鲍迪苷a", "莱鲍迪苷", "瑞鲍迪苷",
                                 "steviol glycosides", "steviol glycoside", "stevia extract", "stevia", "rebaudioside a", "reb a"], codes: ["960", "960a"],
                      note: "从甜叶菊提取的非糖甜味剂。WHO 2023 指南同样适用于天然来源的非糖甜味剂。", isNonSugarSweetener: true),
        AdditiveEntry(id: "mogroside", name: "罗汉果甜苷", category: .sweetener, tier: .permitted,
                      synonyms: ["罗汉果甜苷", "罗汉果提取物", "罗汉果苷", "罗汉果浓缩汁", "monk fruit extract", "monk fruit", "luo han guo", "mogroside", "mogrosides"], codes: [],
                      note: "从罗汉果提取的非糖甜味剂，几乎不提供热量。", isNonSugarSweetener: true),
        AdditiveEntry(id: "thaumatin", name: "索马甜", category: .sweetener, tier: .permitted,
                      synonyms: ["索马甜", "thaumatin"], codes: ["957"],
                      note: "植物来源的甜味蛋白。", isNonSugarSweetener: true),
        AdditiveEntry(id: "glycyrrhizin", name: "甘草酸铵", category: .sweetener, tier: .permitted,
                      synonyms: ["甘草酸铵", "甘草酸一钾", "甘草酸三钾", "甘草甜素", "甘草提取物", "glycyrrhizin", "ammonium glycyrrhizinate"], codes: ["958"],
                      note: "甘草来源的甜味剂；长期大量摄入甘草酸可能升高血压。", isNonSugarSweetener: true),

        // MARK: 糖醇与稀少糖（WHO 非糖甜味剂指南不适用）
        AdditiveEntry(id: "erythritol", name: "赤藓糖醇", category: .sugarAlcohol, tier: .note,
                      synonyms: ["赤藓糖醇", "赤鲜糖醇", "erythritol"], codes: ["968"],
                      note: "几乎不提供热量、不升血糖；一次吃很多可能腹胀。有观察性研究提示与心血管事件相关，尚需更多证据。"),
        AdditiveEntry(id: "xylitol", name: "木糖醇", category: .sugarAlcohol, tier: .permitted,
                      synonyms: ["木糖醇", "xylitol"], codes: ["967"],
                      note: "热量约为蔗糖的 60%，不致龋齿；大量食用可能腹泻。对狗有毒。"),
        AdditiveEntry(id: "maltitol", name: "麦芽糖醇", category: .sugarAlcohol, tier: .permitted,
                      synonyms: ["麦芽糖醇", "麦芽糖醇液", "氢化麦芽糖浆", "maltitol", "maltitol syrup"], codes: ["965"],
                      note: "糖醇里升血糖相对较明显的一种（GI 约 35）；大量食用可能腹泻。"),
        AdditiveEntry(id: "sorbitol", name: "山梨糖醇", category: .sugarAlcohol, tier: .permitted,
                      synonyms: ["山梨糖醇", "山梨糖醇液", "山梨醇", "sorbitol"], codes: ["420"],
                      note: "糖醇，也用作保湿剂；大量食用可能腹泻。"),
        AdditiveEntry(id: "lactitol", name: "乳糖醇", category: .sugarAlcohol, tier: .permitted,
                      synonyms: ["乳糖醇", "lactitol"], codes: ["966"], note: "糖醇，大量食用可能腹泻。"),
        AdditiveEntry(id: "isomalt", name: "异麦芽酮糖醇", category: .sugarAlcohol, tier: .permitted,
                      synonyms: ["异麦芽酮糖醇", "异麦芽糖醇", "isomalt"], codes: ["953"], note: "糖醇，大量食用可能腹泻。"),
        // 注：GB 2760-2014 / -2024 正文均未收录异麦芽酮糖醇（INS 953），中国按新资源食品批准（2006）；
        // 收录的是异麦芽酮糖（isomaltulose，CNS 19.003），两者不同。说明里不写中国许可状态。
        AdditiveEntry(id: "mannitol", name: "甘露糖醇", category: .sugarAlcohol, tier: .permitted,
                      synonyms: ["甘露糖醇", "甘露醇", "mannitol"], codes: ["421"], note: "糖醇，大量食用可能腹泻。"),
        AdditiveEntry(id: "allulose", name: "阿洛酮糖", category: .sugarAlcohol, tier: .permitted,
                      synonyms: ["阿洛酮糖", "d-阿洛酮糖", "d阿洛酮糖", "allulose", "d-psicose", "psicose"], codes: [],
                      note: "稀少糖，甜度约为蔗糖的 70%，热量很低、基本不升血糖。"),

        // MARK: 防腐剂
        AdditiveEntry(id: "sorbate", name: "山梨酸及其钾盐", category: .preservative, tier: .permitted,
                      synonyms: ["山梨酸钾", "山梨酸钙", "山梨酸", "sorbic acid", "potassium sorbate", "calcium sorbate"], codes: ["200", "202", "203"],
                      note: "最常用的防腐剂之一，在体内可像脂肪酸一样代谢；中国许可限量使用。"),
        AdditiveEntry(id: "benzoate", name: "苯甲酸及其钠盐", category: .preservative, tier: .permitted,
                      synonyms: ["苯甲酸钠", "苯甲酸钾", "苯甲酸", "安息香酸钠", "benzoic acid", "sodium benzoate", "potassium benzoate"], codes: ["210", "211", "212"],
                      note: "常用于饮料、酱菜；中国许可限量使用。与维生素 C 同在酸性饮料中可能生成微量苯，正规产品检测通常远低于饮用水标准。"),
        AdditiveEntry(id: "dehydroacetate", name: "脱氢乙酸及其钠盐", category: .preservative, tier: .note,
                      synonyms: ["脱氢乙酸钠", "脱氢醋酸钠", "脱氢乙酸", "dehydroacetic acid", "sodium dehydroacetate"], codes: ["265", "266"],
                      note: "中国 2024 年新版添加剂标准收窄了它的使用范围（如面包、糕点等不再许可）。"),
        AdditiveEntry(id: "propionate", name: "丙酸及其钠盐、钙盐", category: .preservative, tier: .permitted,
                      synonyms: ["丙酸钙", "丙酸钠", "丙酸", "propionic acid", "calcium propionate", "sodium propionate"], codes: ["280", "281", "282"],
                      note: "常用于面包、糕点防霉，在体内正常代谢；中国许可限量使用。"),
        AdditiveEntry(id: "paraben", name: "对羟基苯甲酸酯类", category: .preservative, tier: .note,
                      synonyms: ["对羟基苯甲酸酯类", "对羟基苯甲酸甲酯", "对羟基苯甲酸乙酯", "对羟基苯甲酸丙酯", "对羟基苯甲酸甲酯钠",
                                 "对羟基苯甲酸乙酯钠", "尼泊金甲酯", "尼泊金乙酯", "尼泊金丙酯", "尼泊金酯", "尼泊金",
                                 "methylparaben", "ethylparaben", "propylparaben", "paraben", "parabens"], codes: ["214", "215", "218", "219"],
                      note: "俗称尼泊金酯；欧盟 2006 年起不再许可丙酯用于食品，甲酯、乙酯仍许可。"),
        AdditiveEntry(id: "nitrite", name: "亚硝酸盐", category: .preservative, tier: .caution,
                      synonyms: ["亚硝酸钠", "亚硝酸钾", "亚硝酸盐", "sodium nitrite", "potassium nitrite", "nitrite"], codes: ["249", "250"],
                      note: "用于肉制品护色、防肉毒杆菌，中国许可限量使用。IARC 将加工肉制品列为 1 类致癌物，亚硝酸盐是相关因素之一，建议少吃加工肉。"),
        AdditiveEntry(id: "nitrate", name: "硝酸盐", category: .preservative, tier: .caution,
                      synonyms: ["硝酸钠", "硝酸钾", "sodium nitrate", "potassium nitrate", "nitrate"], codes: ["251", "252"],
                      note: "用于腌腊肉制品，可转化为亚硝酸盐；中国许可限量使用。建议少吃加工肉。"),
        AdditiveEntry(id: "sulfite", name: "二氧化硫及亚硫酸盐", category: .bleaching, tier: .note,
                      synonyms: ["二氧化硫", "焦亚硫酸钠", "焦亚硫酸钾", "亚硫酸氢钠", "亚硫酸钠", "低亚硫酸钠", "亚硫酸盐", "硫磺",
                                 "sulfur dioxide", "sulphur dioxide", "sodium metabisulfite", "sodium metabisulphite", "potassium metabisulfite",
                                 "sodium sulfite", "sodium bisulfite", "sulfites", "sulphites"], codes: ["220", "221", "222", "223", "224", "225", "228"],
                      note: "漂白、防腐、抗氧化；哮喘等敏感人群可能出现过敏反应（欧盟列为需标示的过敏原）。"),
        AdditiveEntry(id: "nisin", name: "乳酸链球菌素", category: .preservative, tier: .permitted,
                      synonyms: ["乳酸链球菌素", "乳链菌肽", "nisin"], codes: ["234"],
                      note: "乳酸菌产生的天然抗菌肽，在消化道中被分解。"),
        AdditiveEntry(id: "natamycin", name: "纳他霉素", category: .preservative, tier: .permitted,
                      synonyms: ["纳他霉素", "natamycin", "pimaricin"], codes: ["235"],
                      note: "天然来源的抗霉菌剂，多用于奶酪、肉制品表面。"),
        AdditiveEntry(id: "polylysine", name: "ε-聚赖氨酸", category: .preservative, tier: .permitted,
                      synonyms: ["ε-聚赖氨酸盐酸盐", "ε-聚赖氨酸", "聚赖氨酸", "polylysine"], codes: [],
                      note: "微生物发酵来源的防腐剂。"),
        AdditiveEntry(id: "diacetate", name: "双乙酸钠", category: .preservative, tier: .permitted,
                      synonyms: ["双乙酸钠", "二醋酸钠", "sodium diacetate"], codes: ["262ii", "262"],
                      note: "醋酸来源的防腐剂。"),
        AdditiveEntry(id: "edta", name: "乙二胺四乙酸二钠", category: .antioxidant, tier: .permitted,
                      synonyms: ["乙二胺四乙酸二钠", "乙二胺四乙酸二钠钙", "edta", "calcium disodium edta", "disodium edta"], codes: ["385", "386"],
                      note: "螯合金属离子，防止变色变质；中国许可限量使用。"),

        // MARK: 色素
        AdditiveEntry(id: "tartrazine", name: "柠檬黄", category: .colorant, tier: .note,
                      synonyms: ["柠檬黄", "酒石黄", "tartrazine", "yellow 5", "fd&c yellow no. 5", "fd&c yellow 5"], codes: ["102"],
                      note: "合成色素。2007 年南安普顿研究提示与部分儿童多动相关，欧盟要求加注提示语；中国许可限量使用。"),
        AdditiveEntry(id: "sunsetyellow", name: "日落黄", category: .colorant, tier: .note,
                      synonyms: ["日落黄", "晚霞黄", "sunset yellow", "yellow 6", "fd&c yellow no. 6", "fd&c yellow 6"], codes: ["110"],
                      note: "合成色素。2007 年南安普顿研究提示与部分儿童多动相关，欧盟要求加注提示语；中国许可限量使用。"),
        AdditiveEntry(id: "ponceau4r", name: "胭脂红", category: .colorant, tier: .note,
                      synonyms: ["胭脂红", "丽春红4r", "ponceau 4r", "cochineal red a"], codes: ["124"],
                      note: "合成色素（与天然的胭脂虫红不同）。南安普顿研究六种色素之一，欧盟要求加注提示语；美国未批准。"),
        AdditiveEntry(id: "allurared", name: "诱惑红", category: .colorant, tier: .note,
                      synonyms: ["诱惑红", "阿洛拉红", "allura red", "allura red ac", "red 40", "fd&c red no. 40", "fd&c red 40"], codes: ["129"],
                      note: "合成色素。南安普顿研究六种色素之一，欧盟要求加注提示语；中国许可限量使用。"),
        AdditiveEntry(id: "amaranth", name: "苋菜红", category: .colorant, tier: .note,
                      synonyms: ["苋菜红", "amaranth"], codes: ["123"],
                      note: "合成色素；中国、欧盟许可限量使用，美国 1976 年起禁用。"),
        AdditiveEntry(id: "erythrosine", name: "赤藓红", category: .colorant, tier: .caution,
                      synonyms: ["赤藓红", "赤鲜红", "樱桃红", "erythrosine", "erythrosin", "red 3", "fd&c red no. 3", "fd&c red 3"], codes: ["127"],
                      note: "合成色素；美国 FDA 2025 年宣布撤销其食品用途许可（动物研究中的甲状腺肿瘤）；中国仍许可限量使用。"),
        AdditiveEntry(id: "brilliantblue", name: "亮蓝", category: .colorant, tier: .permitted,
                      synonyms: ["亮蓝", "brilliant blue", "brilliant blue fcf", "blue 1", "fd&c blue no. 1", "fd&c blue 1"], codes: ["133"],
                      note: "合成色素，中国许可限量使用。"),
        AdditiveEntry(id: "indigotine", name: "靛蓝", category: .colorant, tier: .permitted,
                      synonyms: ["靛蓝", "indigotine", "indigo carmine", "blue 2", "fd&c blue no. 2"], codes: ["132"],
                      note: "合成色素，中国许可限量使用。"),
        AdditiveEntry(id: "caramel34", name: "焦糖色（氨法 / 亚硫酸铵法）", category: .colorant, tier: .note,
                      synonyms: ["焦糖色亚硫酸铵法", "亚硫酸铵法焦糖色", "焦糖色氨法", "氨法焦糖色", "焦糖色加氨生产", "焦糖色(加氨生产)",
                                 "ammonia caramel", "sulfite ammonia caramel", "sulphite ammonia caramel", "caramel color iv", "caramel colour iv",
                                 "caramel color iii", "caramel colour iii", "class iv caramel", "class iii caramel"], codes: ["150c", "150d"],
                      note: "可能含微量 4-甲基咪唑（IARC 2B 类）；中国标准对其用量和杂质都有限定。常见于可乐、酱油、卤味。"),
        AdditiveEntry(id: "caramel", name: "焦糖色", category: .colorant, tier: .permitted,
                      synonyms: ["焦糖色", "焦糖色素", "酱色", "caramel color", "caramel colour", "caramel"], codes: ["150", "150a", "150b"],
                      note: "最常用的色素。普通法焦糖色就是加热的糖；氨法、亚硫酸铵法的标签上一般会注明。"),
        AdditiveEntry(id: "tio2", name: "二氧化钛", category: .colorant, tier: .caution,
                      synonyms: ["二氧化钛", "钛白粉", "titanium dioxide"], codes: ["171"],
                      note: "白色色素。欧洲食品安全局 2021 年认为不能再视为安全（无法排除遗传毒性），欧盟 2022 年起禁止用于食品；中国仍许可在部分食品中使用。"),
        AdditiveEntry(id: "carmine", name: "胭脂虫红", category: .colorant, tier: .note,
                      synonyms: ["胭脂虫红", "胭脂虫红铝色淀", "洋红", "carmine", "cochineal", "carminic acid"], codes: ["120"],
                      note: "从胭脂虫提取的天然色素（动物来源）；少数人可能过敏。"),
        AdditiveEntry(id: "naturalcolor", name: "天然色素", category: .colorant, tier: .permitted,
                      synonyms: ["β-胡萝卜素", "胡萝卜素", "红曲红", "红曲米", "红曲色素", "栀子黄", "栀子蓝", "姜黄素", "姜黄", "辣椒红", "辣椒橙",
                                 "甜菜红", "叶绿素铜钠盐", "叶绿素铜钾盐", "叶绿素", "花青素", "葡萄皮红", "紫甘薯色素", "紫甘薯红", "萝卜红", "红米红",
                                 "黑豆红", "高粱红", "可可壳色", "植物炭黑", "叶黄素", "番茄红素", "藻蓝", "蓝锭果红", "桑椹红", "玫瑰茄红", "越橘红",
                                 "beta-carotene", "beta carotene", "carotene", "curcumin", "turmeric", "paprika extract", "paprika oleoresin",
                                 "beetroot red", "beet juice", "chlorophyll", "chlorophyllin", "anthocyanins", "vegetable carbon", "lutein",
                                 "lycopene", "spirulina extract", "annatto"],
                      codes: ["100", "101", "140", "141", "153", "160a", "160b", "160c", "160d", "161b", "162", "163"],
                      note: "植物或微生物来源的色素，中国许可使用。"),

        // MARK: 增味剂 / 香精
        AdditiveEntry(id: "msg", name: "谷氨酸钠", category: .flavorEnhancer, tier: .permitted,
                      synonyms: ["谷氨酸钠", "味精", "l-谷氨酸钠", "monosodium glutamate", "msg", "glutamate"], codes: ["621"],
                      note: "即味精。JECFA 认为无需规定每日允许摄入量；含钠，限盐时一并计算。"),
        AdditiveEntry(id: "nucleotides", name: "呈味核苷酸二钠", category: .flavorEnhancer, tier: .permitted,
                      synonyms: ["5'-呈味核苷酸二钠", "5’-呈味核苷酸二钠", "呈味核苷酸二钠", "呈味核苷酸", "i+g", "5'-肌苷酸二钠", "5’-肌苷酸二钠",
                                 "肌苷酸二钠", "5'-鸟苷酸二钠", "5’-鸟苷酸二钠", "鸟苷酸二钠", "disodium ribonucleotides", "disodium inosinate",
                                 "disodium guanylate"], codes: ["627", "631", "635"],
                      note: "与味精协同提鲜，用量很小；痛风患者可留意（嘌呤类物质）。"),
        AdditiveEntry(id: "yeastextract", name: "酵母抽提物", category: .flavorEnhancer, tier: .permitted,
                      synonyms: ["酵母抽提物", "酵母提取物", "酵母浸膏", "yeast extract", "autolyzed yeast extract"], codes: [],
                      note: "属于普通配料而非添加剂，含天然谷氨酸，常用于提鲜。"),
        AdditiveEntry(id: "hvp", name: "水解植物蛋白", category: .flavorEnhancer, tier: .permitted,
                      synonyms: ["水解植物蛋白", "水解蛋白", "水解大豆蛋白", "hydrolyzed vegetable protein", "hydrolysed vegetable protein",
                                 "hydrolyzed soy protein"], codes: [],
                      note: "蛋白质水解得到的鲜味配料。"),
        AdditiveEntry(id: "chickenessence", name: "鸡精 / 复合调味料", category: .flavorEnhancer, tier: .permitted,
                      synonyms: ["鸡精", "鸡粉", "鸡精调味料", "复合调味料", "牛肉粉调味料", "bouillon"], codes: [],
                      note: "复合调味料，通常含味精、盐和核苷酸，钠含量较高。"),
        AdditiveEntry(id: "flavoring", name: "食用香精香料", category: .flavoring, tier: .permitted,
                      synonyms: ["食用香精", "食用香料", "食品用香精", "食品用香料", "香精", "香料", "天然香料", "合成香料", "香兰素", "乙基麦芽酚", "麦芽酚",
                                 "乙基香兰素", "natural flavor", "natural flavors", "natural flavour", "natural flavours", "artificial flavor",
                                 "artificial flavors", "artificial flavour", "flavoring", "flavouring", "flavorings", "flavourings", "flavor", "flavour",
                                 "vanillin", "ethyl vanillin", "ethyl maltol"], codes: ["636", "637"],
                      note: "调整风味，用量很小；中国标准有允许使用的香料名单。"),

        // MARK: 增稠 / 稳定 / 凝固
        AdditiveEntry(id: "carrageenan", name: "卡拉胶", category: .thickener, tier: .note,
                      synonyms: ["卡拉胶", "角叉菜胶", "carrageenan"], codes: ["407", "407a"],
                      note: "海藻来源的增稠剂。JECFA 2001 年评估认为无需规定每日允许摄入量（2007 年维持），2014 年评估认为婴儿配方食品中每升不超过 1000 mg 无安全担忧；部分动物研究关注其对肠道的影响。"),
        AdditiveEntry(id: "xanthan", name: "黄原胶", category: .thickener, tier: .permitted,
                      synonyms: ["黄原胶", "汉生胶", "xanthan gum", "xanthan"], codes: ["415"], note: "微生物发酵来源的增稠剂。"),
        AdditiveEntry(id: "guar", name: "瓜尔胶", category: .thickener, tier: .permitted,
                      synonyms: ["瓜尔胶", "瓜尔豆胶", "guar gum"], codes: ["412"], note: "豆类来源的增稠剂，也是一种可溶性膳食纤维。"),
        AdditiveEntry(id: "locustbean", name: "刺槐豆胶", category: .thickener, tier: .permitted,
                      synonyms: ["刺槐豆胶", "角豆胶", "槐豆胶", "locust bean gum", "carob bean gum"], codes: ["410"], note: "豆类来源的增稠剂。"),
        AdditiveEntry(id: "gellan", name: "结冷胶", category: .thickener, tier: .permitted,
                      synonyms: ["结冷胶", "gellan gum", "gellan"], codes: ["418"], note: "微生物发酵来源的增稠剂。"),
        AdditiveEntry(id: "pectin", name: "果胶", category: .thickener, tier: .permitted,
                      synonyms: ["果胶", "pectin", "pectins"], codes: ["440"], note: "水果来源的增稠剂，也是一种可溶性膳食纤维。"),
        AdditiveEntry(id: "agar", name: "琼脂", category: .thickener, tier: .permitted,
                      synonyms: ["琼脂", "琼胶", "洋菜", "agar", "agar-agar"], codes: ["406"], note: "海藻来源的凝胶剂。"),
        AdditiveEntry(id: "gumarabic", name: "阿拉伯胶", category: .thickener, tier: .permitted,
                      synonyms: ["阿拉伯胶", "gum arabic", "acacia gum"], codes: ["414"], note: "植物树胶，也是一种可溶性膳食纤维。"),
        AdditiveEntry(id: "alginate", name: "海藻酸钠", category: .thickener, tier: .permitted,
                      synonyms: ["海藻酸钠", "褐藻酸钠", "海藻酸钾", "海藻酸丙二醇酯", "sodium alginate", "alginate", "propylene glycol alginate"], codes: ["401", "402", "405"],
                      note: "海藻来源的增稠剂。"),
        AdditiveEntry(id: "konjac", name: "魔芋胶", category: .thickener, tier: .permitted,
                      synonyms: ["魔芋胶", "魔芋粉", "魔芋精粉", "konjac gum", "konjac", "glucomannan"], codes: ["425"], note: "魔芋来源，富含膳食纤维（葡甘露聚糖）。"),
        AdditiveEntry(id: "cmc", name: "羧甲基纤维素钠", category: .thickener, tier: .note,
                      synonyms: ["羧甲基纤维素钠", "羧甲基纤维素", "cmc", "cmc-na", "carboxymethyl cellulose", "carboxymethylcellulose",
                                 "cellulose gum", "sodium carboxymethyl cellulose"], codes: ["466"],
                      note: "常用增稠剂，中国许可使用。动物研究及小规模人体试验提示可能影响肠道菌群，证据仍有限。"),
        AdditiveEntry(id: "cellulose", name: "纤维素类", category: .thickener, tier: .permitted,
                      synonyms: ["微晶纤维素", "羟丙基甲基纤维素", "甲基纤维素", "羟丙基纤维素", "microcrystalline cellulose", "hydroxypropyl methylcellulose",
                                 "methylcellulose", "hpmc"], codes: ["460", "461", "463", "464"], note: "植物纤维素来源的增稠剂 / 抗结剂。"),
        AdditiveEntry(id: "modifiedstarch", name: "改性淀粉", category: .thickener, tier: .permitted,
                      synonyms: ["改性淀粉", "变性淀粉", "乙酰化二淀粉磷酸酯", "羟丙基二淀粉磷酸酯", "羟丙基淀粉", "辛烯基琥珀酸淀粉钠", "磷酸酯双淀粉",
                                 "氧化淀粉", "醋酸酯淀粉", "乙酰化双淀粉己二酸酯", "酸处理淀粉", "modified starch", "modified food starch",
                                 "modified corn starch", "acetylated distarch phosphate", "hydroxypropyl distarch phosphate",
                                 "sodium starch octenyl succinate"], codes: ["1404", "1410", "1412", "1414", "1420", "1422", "1440", "1442", "1450"],
                      note: "物理或化学处理过的淀粉，用于增稠、稳定；热量与普通淀粉相同。"),
        AdditiveEntry(id: "polydextrose", name: "聚葡萄糖", category: .thickener, tier: .permitted,
                      synonyms: ["聚葡萄糖", "polydextrose"], codes: ["1200"], note: "可溶性膳食纤维，常用作填充剂、降低糖量。"),
        AdditiveEntry(id: "gelatin", name: "明胶", category: .thickener, tier: .permitted,
                      synonyms: ["明胶", "食用明胶", "gelatin", "gelatine"], codes: [], note: "动物胶原来源的凝胶配料（素食者留意）。"),
        AdditiveEntry(id: "coagulant", name: "凝固剂（盐卤 / 石膏）", category: .thickener, tier: .permitted,
                      synonyms: ["氯化镁", "盐卤", "卤水", "硫酸钙", "石膏", "氯化钙", "magnesium chloride", "calcium sulfate", "calcium chloride"], codes: ["509", "511", "516"],
                      note: "豆腐等常用的凝固剂。"),
        AdditiveEntry(id: "gdl", name: "葡萄糖酸-δ-内酯", category: .acidity, tier: .permitted,
                      synonyms: ["葡萄糖酸-δ-内酯", "葡萄糖酸内酯", "葡萄糖酸δ内酯", "glucono delta-lactone", "glucono-delta-lactone", "gdl"], codes: ["575"],
                      note: "内酯豆腐的凝固剂，也是酸度调节剂。"),

        // MARK: 乳化剂
        AdditiveEntry(id: "monoglycerides", name: "单，双甘油脂肪酸酯", category: .emulsifier, tier: .permitted,
                      synonyms: ["单,双甘油脂肪酸酯", "单双甘油脂肪酸酯", "单、双甘油脂肪酸酯", "单甘油脂肪酸酯", "单甘酯", "分子蒸馏单甘酯", "单硬脂酸甘油酯",
                                 "甘油单硬脂酸酯", "mono- and diglycerides of fatty acids", "mono- and diglycerides", "mono and diglycerides",
                                 "monoglycerides", "diglycerides", "mono-and diglycerides"], codes: ["471"],
                      note: "最常用的乳化剂，欧洲食品安全局 2017 年再评估无安全担忧；有观察性研究关注乳化剂与健康的关联，尚无定论。"),
        AdditiveEntry(id: "polysorbate", name: "聚山梨酯类", category: .emulsifier, tier: .note,
                      synonyms: ["聚氧乙烯山梨醇酐单油酸酯", "聚山梨酯80", "聚山梨酯60", "聚山梨酯", "吐温80", "吐温60", "polysorbate 80", "polysorbate 60",
                                 "polysorbate", "tween 80"], codes: ["432", "433", "434", "435", "436"],
                      note: "中国许可限量使用。动物研究提示可能影响肠道菌群和肠道屏障，人体证据有限。"),
        AdditiveEntry(id: "sucroseesters", name: "蔗糖脂肪酸酯", category: .emulsifier, tier: .permitted,
                      synonyms: ["蔗糖脂肪酸酯", "蔗糖酯", "sucrose esters of fatty acids", "sucrose esters"], codes: ["473"], note: "常用乳化剂。"),
        AdditiveEntry(id: "ssl", name: "硬脂酰乳酸钠 / 钙", category: .emulsifier, tier: .permitted,
                      synonyms: ["硬脂酰乳酸钠", "硬脂酰乳酸钙", "硬脂酰乳酸钠钙", "sodium stearoyl lactylate", "calcium stearoyl lactylate", "ssl", "csl"],
                      codes: ["481", "482"], note: "面包常用的乳化剂 / 面团改良剂。"),
        AdditiveEntry(id: "datem", name: "双乙酰酒石酸单双甘油酯", category: .emulsifier, tier: .permitted,
                      synonyms: ["双乙酰酒石酸单双甘油酯", "datem"], codes: ["472e"], note: "面包常用的乳化剂。"),
        AdditiveEntry(id: "lecithin", name: "磷脂", category: .emulsifier, tier: .permitted,
                      synonyms: ["大豆磷脂", "大豆卵磷脂", "卵磷脂", "磷脂", "葵花籽卵磷脂", "向日葵卵磷脂", "改性大豆磷脂", "soy lecithin", "soya lecithin",
                                 "sunflower lecithin", "lecithin", "lecithins"], codes: ["322"],
                      note: "天然乳化剂，常来自大豆或葵花籽。"),
        AdditiveEntry(id: "caseinate", name: "酪蛋白酸钠", category: .emulsifier, tier: .permitted,
                      synonyms: ["酪蛋白酸钠", "酪朊酸钠", "sodium caseinate", "caseinate"], codes: [],
                      note: "乳来源的乳化剂 / 蛋白质（对乳过敏者需避免）。"),
        AdditiveEntry(id: "polyglycerol", name: "聚甘油脂肪酸酯", category: .emulsifier, tier: .permitted,
                      synonyms: ["聚甘油脂肪酸酯", "聚甘油蓖麻醇酸酯", "pgpr", "polyglycerol polyricinoleate", "polyglycerol esters"], codes: ["475", "476"],
                      note: "巧克力等常用的乳化剂。"),
        AdditiveEntry(id: "sorbitanesters", name: "山梨醇酐脂肪酸酯", category: .emulsifier, tier: .permitted,
                      synonyms: ["山梨醇酐单硬脂酸酯", "山梨醇酐脂肪酸酯", "司盘60", "司盘", "sorbitan monostearate", "sorbitan tristearate"], codes: ["491", "492"],
                      note: "常用乳化剂。"),
        AdditiveEntry(id: "pgesters", name: "丙二醇脂肪酸酯", category: .emulsifier, tier: .permitted,
                      synonyms: ["丙二醇脂肪酸酯", "propylene glycol esters of fatty acids"], codes: ["477"], note: "常用乳化剂。"),

        // MARK: 抗氧化剂
        AdditiveEntry(id: "bha", name: "丁基羟基茴香醚（BHA）", category: .antioxidant, tier: .caution,
                      synonyms: ["丁基羟基茴香醚", "叔丁基羟基茴香醚", "bha", "butylated hydroxyanisole"], codes: ["320"],
                      note: "油脂抗氧化剂，中国许可限量使用；IARC 列为 2B 类（动物研究证据）。"),
        AdditiveEntry(id: "bht", name: "二丁基羟基甲苯（BHT）", category: .antioxidant, tier: .note,
                      synonyms: ["二丁基羟基甲苯", "bht", "butylated hydroxytoluene"], codes: ["321"],
                      note: "油脂抗氧化剂，中国许可限量使用；IARC 第 3 类（无法分类）。"),
        AdditiveEntry(id: "tbhq", name: "特丁基对苯二酚（TBHQ）", category: .antioxidant, tier: .note,
                      synonyms: ["特丁基对苯二酚", "叔丁基对苯二酚", "叔丁基氢醌", "tbhq", "tert-butylhydroquinone", "tertiary butylhydroquinone"], codes: ["319"],
                      note: "油脂抗氧化剂；中国、美国、欧盟均许可限量使用。"),
        AdditiveEntry(id: "propylgallate", name: "没食子酸丙酯", category: .antioxidant, tier: .note,
                      synonyms: ["没食子酸丙酯", "propyl gallate"], codes: ["310"], note: "油脂抗氧化剂，中国许可限量使用。"),
        AdditiveEntry(id: "ascorbate", name: "抗坏血酸（维生素 C）类", category: .antioxidant, tier: .permitted,
                      synonyms: ["l-抗坏血酸钠", "l-抗坏血酸", "抗坏血酸钠", "抗坏血酸钙", "抗坏血酸棕榈酸酯", "抗坏血酸", "d-异抗坏血酸钠", "异抗坏血酸钠",
                                 "异抗坏血酸", "维生素c", "ascorbic acid", "sodium ascorbate", "ascorbyl palmitate", "sodium erythorbate", "erythorbic acid",
                                 "vitamin c"], codes: ["300", "301", "302", "304", "315", "316"],
                      note: "维生素 C 及其盐类，用作抗氧化剂。"),
        AdditiveEntry(id: "tocopherol", name: "生育酚（维生素 E）", category: .antioxidant, tier: .permitted,
                      synonyms: ["dl-α-生育酚", "生育酚", "维生素e", "混合生育酚浓缩物", "tocopherols", "tocopherol", "mixed tocopherols", "vitamin e"],
                      codes: ["306", "307", "308", "309"], note: "维生素 E，用作油脂抗氧化剂。"),
        AdditiveEntry(id: "naturalantioxidant", name: "天然抗氧化剂", category: .antioxidant, tier: .permitted,
                      synonyms: ["茶多酚", "迷迭香提取物", "甘草抗氧化物", "竹叶抗氧化物", "植酸", "rosemary extract", "green tea extract"], codes: ["392"],
                      note: "植物来源的抗氧化剂。"),

        // MARK: 酸度调节剂
        AdditiveEntry(id: "citric", name: "柠檬酸及其盐", category: .acidity, tier: .permitted,
                      synonyms: ["柠檬酸钠", "柠檬酸钾", "柠檬酸钙", "柠檬酸", "一水柠檬酸", "无水柠檬酸", "枸橼酸", "citric acid", "sodium citrate",
                                 "trisodium citrate", "potassium citrate"], codes: ["330", "331", "332", "333"],
                      note: "最常用的酸度调节剂，人体正常代谢产物。"),
        AdditiveEntry(id: "malic", name: "苹果酸", category: .acidity, tier: .permitted,
                      synonyms: ["dl-苹果酸", "l-苹果酸", "苹果酸", "malic acid"], codes: ["296"], note: "常用酸味剂。"),
        AdditiveEntry(id: "lactic", name: "乳酸及其盐", category: .acidity, tier: .permitted,
                      synonyms: ["乳酸钠", "乳酸钙", "乳酸", "lactic acid", "sodium lactate", "calcium lactate"], codes: ["270", "325", "327"],
                      note: "发酵来源的酸味剂（与乳制品无关）。"),
        AdditiveEntry(id: "tartaric", name: "酒石酸", category: .acidity, tier: .permitted,
                      synonyms: ["l(+)-酒石酸", "dl-酒石酸", "酒石酸", "tartaric acid"], codes: ["334"], note: "常用酸味剂。"),
        AdditiveEntry(id: "acetic", name: "乙酸及其盐", category: .acidity, tier: .permitted,
                      synonyms: ["冰乙酸", "乙酸钠", "乙酸", "冰醋酸", "acetic acid", "sodium acetate"], codes: ["260", "262i"], note: "即醋酸，常用酸味剂。"),
        AdditiveEntry(id: "fumaric", name: "富马酸", category: .acidity, tier: .permitted,
                      synonyms: ["富马酸", "延胡索酸", "fumaric acid"], codes: ["297"], note: "常用酸味剂。"),
        AdditiveEntry(id: "carbonate", name: "碳酸盐类", category: .acidity, tier: .permitted,
                      synonyms: ["碳酸氢钠", "小苏打", "碳酸钠", "碳酸钾", "碳酸钙", "碳酸氢钾", "sodium bicarbonate", "baking soda", "sodium carbonate",
                                 "potassium carbonate", "calcium carbonate"], codes: ["170", "500", "501"],
                      note: "碱性调节 / 膨松，碳酸氢钠含钠。"),

        // MARK: 磷酸盐（水分保持剂）
        AdditiveEntry(id: "phosphate", name: "磷酸盐类", category: .phosphate, tier: .note,
                      synonyms: ["三聚磷酸钠", "六偏磷酸钠", "焦磷酸钠", "焦磷酸二氢二钠", "酸式焦磷酸钠", "磷酸三钠", "磷酸氢二钠", "磷酸二氢钠", "磷酸氢二钾",
                                 "磷酸二氢钾", "磷酸三钾", "磷酸二氢钙", "磷酸氢钙", "磷酸三钙", "焦磷酸四钾", "磷酸盐", "复合磷酸盐", "磷酸",
                                 "phosphoric acid", "sodium phosphate", "disodium phosphate", "trisodium phosphate", "sodium tripolyphosphate",
                                 "sodium hexametaphosphate", "sodium acid pyrophosphate", "tetrasodium pyrophosphate", "calcium phosphate",
                                 "monocalcium phosphate", "dipotassium phosphate", "phosphates"],
                      codes: ["338", "339", "340", "341", "343", "450", "451", "452"],
                      note: "保水、改善口感，可乐里的磷酸也属此类。欧洲食品安全局 2019 年设定了总磷酸盐的每日允许摄入量；肾功能不全者需控制磷摄入。"),

        // MARK: 膨松剂
        AdditiveEntry(id: "alum", name: "含铝膨松剂", category: .leavening, tier: .caution,
                      synonyms: ["硫酸铝钾", "硫酸铝铵", "钾明矾", "铵明矾", "明矾", "potassium aluminium sulphate", "potassium aluminum sulfate",
                                 "ammonium aluminium sulphate", "sodium aluminum phosphate", "alum"], codes: ["521", "522", "523", "541"],
                      note: "油条、粉丝等的传统膨松剂。长期过量摄入铝不利健康，中国 2014 年版添加剂标准起已收紧其使用范围和铝残留量。"),
        AdditiveEntry(id: "leavening", name: "膨松剂", category: .leavening, tier: .permitted,
                      synonyms: ["碳酸氢铵", "复配膨松剂", "泡打粉", "臭粉", "ammonium bicarbonate", "baking powder"], codes: ["503"],
                      note: "让面点蓬松，加热后大部分分解。"),
        AdditiveEntry(id: "bromate", name: "溴酸钾", category: .leavening, tier: .caution,
                      synonyms: ["溴酸钾", "potassium bromate"], codes: ["924"],
                      note: "IARC 2B 类；中国 2005 年起禁止用于面粉，欧盟、英国不许可；美国联邦仍许可，加州已立法自 2027 年起禁用。"),

        // MARK: 其他
        AdditiveEntry(id: "silica", name: "二氧化硅", category: .other, tier: .permitted,
                      synonyms: ["二氧化硅", "silicon dioxide", "silica"], codes: ["551"], note: "抗结剂，防止粉末结块。"),
        AdditiveEntry(id: "ferrocyanide", name: "亚铁氰化钾", category: .other, tier: .permitted,
                      synonyms: ["亚铁氰化钾", "亚铁氰化钠", "黄血盐钾", "potassium ferrocyanide", "sodium ferrocyanide"], codes: ["535", "536"],
                      note: "食盐的抗结剂，用量极小，中国许可。"),
        AdditiveEntry(id: "shellac", name: "被膜剂", category: .other, tier: .permitted,
                      synonyms: ["紫胶", "虫胶", "巴西棕榈蜡", "蜂蜡", "shellac", "carnauba wax", "beeswax"], codes: ["901", "903", "904"],
                      note: "糖果、巧克力表面上光。"),
        AdditiveEntry(id: "propyleneglycol", name: "丙二醇", category: .other, tier: .permitted,
                      synonyms: ["丙二醇", "1,2-丙二醇", "propylene glycol"], codes: ["1520"], note: "保湿剂 / 溶剂，中国许可限量使用。"),
        AdditiveEntry(id: "bvo", name: "溴化植物油", category: .emulsifier, tier: .caution,
                      synonyms: ["溴化植物油", "溴化油", "brominated vegetable oil", "bvo"], codes: ["443"],
                      note: "曾用于柑橘味汽水，让香精油均匀悬浮。美国 FDA 2024 年已撤销其食品用途许可，欧盟不许可。"),
        AdditiveEntry(id: "ada", name: "偶氮甲酰胺", category: .bleaching, tier: .note,
                      synonyms: ["偶氮甲酰胺", "偶氮二甲酰胺", "azodicarbonamide", "ada"], codes: ["927a"],
                      note: "面粉处理剂（漂白、增筋）。中国自 2025 年 2 月 8 日起不得使用；美国许可限量使用，欧盟不许可。"),
        AdditiveEntry(id: "glycerol", name: "甘油", category: .other, tier: .permitted,
                      synonyms: ["丙三醇", "甘油", "glycerol", "glycerin", "glycerine"], codes: ["422"], note: "保湿剂，也提供少量热量。"),
    ]
    // swiftlint:enable line_length

    // MARK: 地区差异

    // 各地监管状态不同的添加剂：只收录确定的事实（代码注释里写依据，界面上用短名）。
    // - 二氧化钛 E171：欧盟 Commission Regulation (EU) 2022/63，2022-08-07 起禁止用于食品（EFSA 2021 意见）；
    //   美国 21 CFR 73.575 许可（≤1% 食品重量）；中国 GB 2760 许可在部分食品中使用。
    // - 赤藓红（FD&C Red No. 3，E127）：FDA 2025-01-15 依据 Delaney 条款撤销食品和口服药用途许可，食品须在 2027-01-15 前停用；
    //   欧盟 Reg. (EC) 1333/2008 附录 II 只许可用于鸡尾酒樱桃、糖渍樱桃。
    // - 甜蜜素（E952）：美国 1970 年起禁止用于食品；欧盟、中国许可。
    // - 苋菜红（FD&C Red No. 2，E123）：美国 1976 年禁用。
    // - 柠檬黄、日落黄、诱惑红、胭脂红等（南安普顿六种）：欧盟 Reg. (EC) 1333/2008 附录 V 要求加注
    //   “may have an adverse effect on activity and attention in children”。柠檬黄在美国须在配料中单独标明（21 CFR 74.705）。
    //   FDA 2025-04-22 宣布推动在 2026 年底前逐步淘汰六种石油基合成色素（绿 3、红 40、黄 5、黄 6、蓝 1、蓝 2；自愿，尚非禁令）。
    //   橙色 B（Orange B）：FDA 2026-07-23 终裁撤销（2026-09-08 生效）；柑橘红 2 号（Citrus Red No. 2）2026-07-23 仅提议撤销。
    //   两者都不在本词典中，未收录。
    // - 溴化植物油：FDA 2024-07 终裁撤销许可（2024-08-02 生效，合规期至 2025-08-02）；欧盟未许可。
    // - 溴酸钾：美国 21 CFR 172.730 许可；加州 AB 418（2023）自 2027 年起禁用；欧盟、英国、中国（2005）不许可。
    // - 偶氮甲酰胺：美国 21 CFR 172.806 许可（≤45 ppm）；欧盟未许可为食品添加剂，且 Directive 2004/1/EC 禁止用作接触食品塑料的发泡剂；
    //   中国 GB 2760-2024 删除了偶氮甲酰胺（2024-02-08 发布，2025-02-08 实施），自 2025-02-08 起不得使用。
    // - 溴化植物油：GB 2760 未收录（中国不许可）。
    static let regional: [String: [HealthStandard: RegionalNote]] = [
        "tio2": [
            .china: RegionalNote(tier: .note, note: "白色色素，中国许可在部分食品中限量使用。欧盟因无法排除遗传毒性，2022 年起已禁用。"),
            .fda: RegionalNote(tier: .note, note: "白色色素，美国 FDA 许可使用（不超过食品重量的 1%）。欧盟因无法排除遗传毒性，2022 年起已禁用。"),
            .eu: RegionalNote(tier: .caution, note: "欧盟已禁用：欧洲食品安全局 2021 年认为无法排除遗传毒性，2022 年起禁止用于食品。进口或其他地区的产品仍可能含有。"),
        ],
        "erythrosine": [
            .china: RegionalNote(tier: .note, note: "合成色素，中国许可限量使用。美国 FDA 2025 年已撤销批准（高剂量下大鼠甲状腺肿瘤），食品须在 2027 年 1 月前停用。"),
            .fda: RegionalNote(tier: .caution, note: "FDA 已撤销批准：2025 年 1 月撤销其食品用途许可（高剂量下雄性大鼠甲状腺肿瘤），食品须在 2027 年 1 月 15 日前停用。"),
            .eu: RegionalNote(tier: .note, note: "欧盟只许可用于鸡尾酒樱桃、糖渍樱桃等极少数食品；美国 FDA 2025 年已撤销批准。"),
        ],
        "cyclamate": [
            .fda: RegionalNote(tier: .caution, note: "美国未批准：1970 年起禁止用于食品。中国、欧盟许可限量使用。WHO 2023 不建议用非糖甜味剂来控制体重。"),
        ],
        "amaranth": [
            .fda: RegionalNote(tier: .caution, note: "美国 1976 年起禁用；中国、欧盟许可限量使用。"),
        ],
        "ponceau4r": [
            .fda: RegionalNote(tier: .caution, note: "美国未批准用于食品；中国、欧盟许可限量使用（欧盟要求加注可能影响儿童注意力的提示语）。"),
            .eu: RegionalNote(tier: .note, note: "欧盟许可限量使用，但须在包装上加注“可能影响儿童的活动和注意力”。美国未批准。"),
        ],
        "tartrazine": [
            .fda: RegionalNote(tier: .note, note: "美国 FDA 许可的合成色素（黄色 5 号），须在配料表中单独标明（少数人可能过敏）。FDA 2025 年宣布推动逐步淘汰石油基合成色素（自愿，尚非禁令）。"),
            .eu: RegionalNote(tier: .note, note: "欧盟许可限量使用，但须在包装上加注“可能影响儿童的活动和注意力”（南安普顿研究六种色素之一）。"),
        ],
        "sunsetyellow": [
            .fda: RegionalNote(tier: .note, note: "美国 FDA 许可的合成色素（黄色 6 号）。FDA 2025 年宣布推动逐步淘汰石油基合成色素（自愿，尚非禁令）。"),
            .eu: RegionalNote(tier: .note, note: "欧盟许可限量使用，但须在包装上加注“可能影响儿童的活动和注意力”（南安普顿研究六种色素之一）。"),
        ],
        "allurared": [
            .fda: RegionalNote(tier: .note, note: "美国 FDA 许可的合成色素（红色 40 号）。FDA 2025 年宣布推动逐步淘汰石油基合成色素（自愿，尚非禁令）。"),
            .eu: RegionalNote(tier: .note, note: "欧盟许可限量使用，但须在包装上加注“可能影响儿童的活动和注意力”（南安普顿研究六种色素之一）。"),
        ],
        "brilliantblue": [
            .fda: RegionalNote(tier: .note, note: "美国 FDA 许可的合成色素（蓝色 1 号）。FDA 2025 年宣布推动逐步淘汰石油基合成色素（自愿，尚非禁令）。"),
        ],
        "indigotine": [
            .fda: RegionalNote(tier: .note, note: "美国 FDA 许可的合成色素（蓝色 2 号）。FDA 2025 年宣布推动逐步淘汰石油基合成色素（自愿，尚非禁令）。"),
        ],
        "bvo": [
            .china: RegionalNote(tier: .caution, note: "曾用于柑橘味汽水。中国未收录（不许可）；美国 FDA 2024 年已撤销批准（动物研究显示对甲状腺有不良影响），欧盟不许可。"),
            .fda: RegionalNote(tier: .caution, note: "FDA 已撤销批准：2024 年 8 月起不再许可用于食品（动物研究显示对甲状腺有不良影响），2025 年 8 月前完成合规。"),
            .eu: RegionalNote(tier: .caution, note: "欧盟不许可用于食品；美国 FDA 2024 年也已撤销批准。"),
        ],
        "bromate": [
            .china: RegionalNote(tier: .caution, note: "中国 2005 年起禁止用于面粉；IARC 2B 类。欧盟不许可，美国联邦仍许可。"),
            .fda: RegionalNote(tier: .caution, note: "美国 FDA 仍许可用于面粉；IARC 2B 类。加州已立法自 2027 年起禁用，中国、欧盟不许可。"),
            .eu: RegionalNote(tier: .caution, note: "欧盟不许可用于食品；IARC 2B 类。美国联邦仍许可。"),
        ],
        "ada": [
            .china: RegionalNote(tier: .caution, note: "中国已不许可：自 2025 年 2 月 8 日起不得使用。美国许可限量使用；欧盟不许可。"),
            .fda: RegionalNote(tier: .note, note: "美国 FDA 许可作面粉漂白 / 熟化剂（不超过 45 mg/kg）。欧盟不许可。"),
            .eu: RegionalNote(tier: .caution, note: "欧盟不许可用作食品添加剂，也禁止用于接触食品的塑料发泡。美国许可限量使用。"),
        ],
    ]

    // MARK: 查找

    /// 名称（规范化）→ 条目，长的在前（“山梨酸钾”先于“山梨酸”，“焦糖色亚硫酸铵法”先于“焦糖色”）
    private static let synonymIndex: [(key: String, entry: AdditiveEntry)] = {
        var out: [(String, AdditiveEntry)] = []
        for e in entries { for s in e.synonyms { out.append((IngredientText.key(s), e)) } }
        return out.sorted { $0.0.count > $1.0.count }
    }()

    private static let codeIndex: [String: AdditiveEntry] = {
        var d: [String: AdditiveEntry] = [:]
        for e in entries { for c in e.codes where d[c] == nil { d[c] = e } }
        return d
    }()

    /// 按 INS / E 编号查（“211”“150d”“e330”“ins 330”都可以；带罗马数字后缀的取主编号）
    static func entry(code raw: String) -> AdditiveEntry? {
        let c = IngredientText.normalizeCode(raw)
        if let e = codeIndex[c] { return e }
        // 160a(i) / 472e / 262ii：去掉小写罗马数字后缀，再去掉字母后缀
        let noRoman = c.replacingOccurrences(of: "(i{1,3}|iv|v)$", with: "", options: .regularExpression)
        if let e = codeIndex[noRoman] { return e }
        let digits = String(c.prefix { $0.isNumber })
        return digits.isEmpty ? nil : codeIndex[digits]
    }

    /// 按名称查：完全相同 → 包含（同义词 ≥ 3 字，或英文完整单词）→ 编辑距离 1 的 OCR 错字（≥ 4 字）。
    /// 结果与按 synonymIndex 顺序（长的在前）逐个比对相同，只是用预先建好的字典代替逐个比对
    static func entry(name raw: String) -> AdditiveEntry? {
        let k = IngredientText.key(raw)
        guard !k.isEmpty else { return nil }
        if let p = lookup.exact[k] { return synonymIndex[p].entry }
        var best = Int.max
        // 中文同义词（≥ 3 字）：k 的子串里找，最长的先
        let chars = Array(k)
        if chars.count >= 3 {
            for len in stride(from: min(lookup.maxCJK, chars.count), through: 3, by: -1) {
                for s in 0...(chars.count - len) {
                    if let p = lookup.cjk[String(chars[s..<(s + len)])], p < best { best = p }
                }
                if best != .max { break }
            }
        }
        // 英文同义词按完整单词（只在配料名里有英文字母时）
        if k.unicodeScalars.contains(where: { $0.isASCII && CharacterSet.letters.contains($0) }) {
            for (p, s) in lookup.ascii where p < best {
                if IngredientText.containsWord(k, s) { best = p; break }
            }
        }
        if best != .max { return synonymIndex[best].entry }
        // OCR 错一个字：山梨酸钟 → 山梨酸钾。能对上不止一种（二氧化钦 → 钛？硫？）时不猜
        if k.count >= 4 {
            var candidates = Set<Int>()
            for d in deletions(of: chars) {
                candidates.formUnion(lookup.ocr[d] ?? [])
                if let p = lookup.ocrFull[d] { candidates.insert(p) }
            }
            candidates.formUnion(lookup.ocr[k] ?? [])
            var hit: AdditiveEntry?
            for p in candidates.sorted() {
                let (s, e) = synonymIndex[p]
                guard abs(s.count - k.count) <= 1, IngredientText.editDistance(s, k, limit: 1) <= 1 else { continue }
                if let h = hit, h.id != e.id { return nil }
                hit = e
            }
            return hit
        }
        return nil
    }

    /// entry(name:) 用的字典：值都是 synonymIndex 里的位置（越小越优先）
    private struct NameLookup {
        var exact: [String: Int] = [:]
        var cjk: [String: Int] = [:]
        var maxCJK = 0
        var ascii: [(Int, String)] = []
        /// 中文同义词（≥ 4 字）删去一个字 → 位置
        var ocr: [String: [Int]] = [:]
        /// 中文同义词（≥ 4 字）全名 → 位置（配料名多一个字时用）
        var ocrFull: [String: Int] = [:]
    }

    private static let lookup: NameLookup = {
        var l = NameLookup()
        for (p, (s, _)) in synonymIndex.enumerated() {
            if l.exact[s] == nil { l.exact[s] = p }
            if IngredientText.isASCII(s) {
                l.ascii.append((p, s))
            } else {
                if s.count >= 3, l.cjk[s] == nil { l.cjk[s] = p; l.maxCJK = max(l.maxCJK, s.count) }
                if s.count >= 4 {
                    if l.ocrFull[s] == nil { l.ocrFull[s] = p }
                    for d in deletions(of: Array(s)) { l.ocr[d, default: []].append(p) }
                }
            }
        }
        return l
    }()

    private static func deletions(of chars: [Character]) -> [String] {
        chars.indices.map { i in var c = chars; c.remove(at: i); return String(c) }
    }

    /// 总称 / 括注里的功能类别（“防腐剂”“Preservative”）；不是总称返回 nil
    static func classWord(_ raw: String) -> AdditiveCategory?? {
        let k = IngredientText.key(raw)
        if let c = classWords[k] { return .some(c) }
        // 复数或附带说明：“食品添加剂”“防腐剂及抗氧化剂”
        return nil
    }
}

// MARK: - 非添加剂配料：添加糖、氢化油、精制碳水、盐、过敏原

/// 配料本身的提示（不是添加剂）
enum IngredientFlag: String, CaseIterable, Identifiable, Codable {
    case addedSugar, hydrogenatedOil, transFatRisk, refinedCarb, salt
    var id: String { rawValue }
    var title: String {
        switch self {
        case .addedSugar: return "添加糖"
        case .hydrogenatedOil: return "氢化油"
        case .transFatRisk: return "可能含反式脂肪"
        case .refinedCarb: return "精制碳水"
        case .salt: return "盐 / 高钠调料"
        }
    }
}

/// 常见过敏原（GB 7718-2025 强制标示的 8 类，贝类与甲壳类分开列）
enum Allergen: String, CaseIterable, Identifiable, Codable {
    case gluten, milk, egg, peanut, treeNut, soy, sesame, fish, crustacean, mollusc
    var id: String { rawValue }
    var title: String {
        switch self {
        case .gluten: return "麸质（小麦等）"
        case .milk: return "乳"
        case .egg: return "蛋"
        case .peanut: return "花生"
        case .treeNut: return "坚果"
        case .soy: return "大豆"
        case .sesame: return "芝麻"
        case .fish: return "鱼"
        case .crustacean: return "甲壳类（虾蟹）"
        case .mollusc: return "贝类 / 软体动物"
        }
    }
}

enum IngredientFlags {
    /// 不是添加糖、但名字里带“糖”的：低聚糖类膳食纤维、糖醇（已在添加剂里）
    static let notSugar = ["低聚果糖", "低聚异麦芽糖", "低聚半乳糖", "低聚木糖", "异麦芽低聚糖", "抗性糊精", "聚葡萄糖", "葡萄糖酸", "糖醇", "乳糖",
                           "fructooligosaccharide", "oligofructose", "inulin", "polydextrose", "gluconate"]

    /// 添加糖（WHO“游离糖”：加入食品的单糖双糖、蜂蜜、糖浆、浓缩果汁）
    static let addedSugar = ["白砂糖", "砂糖", "绵白糖", "白糖", "蔗糖", "冰糖", "红糖", "黑糖", "赤砂糖", "黄糖", "原蔗糖", "糖粉", "果葡糖浆",
                             "高果糖玉米糖浆", "玉米糖浆", "葡萄糖浆", "麦芽糖浆", "麦芽糖", "葡萄糖", "果糖", "结晶果糖", "饴糖", "转化糖浆", "转化糖", "糖浆",
                             "蜂蜜", "枫糖浆", "龙舌兰糖浆", "浓缩果汁", "浓缩苹果汁", "浓缩葡萄汁", "浓缩梨汁", "海藻糖", "糖稀", "炼乳", "糖",
                             "sugar", "cane sugar", "brown sugar", "glucose syrup", "glucose-fructose syrup", "high fructose corn syrup",
                             "corn syrup", "dextrose", "fructose", "glucose", "honey", "maltose", "malt syrup", "invert sugar", "molasses",
                             "fruit juice concentrate", "juice concentrate", "agave syrup", "maple syrup", "rice syrup", "syrup", "sucrose"]

    /// 氢化 / 部分氢化油（反式脂肪的主要来源；“完全氢化”基本不含反式脂肪，但仍提示）
    static let hydrogenated = ["部分氢化", "氢化植物油", "氢化油", "氢化棕榈油", "氢化大豆油", "氢化椰子油", "partially hydrogenated", "hydrogenated"]
    /// 可能含反式脂肪的工业油脂
    static let transFatRisk = ["植脂末", "奶精", "植脂奶油", "植物奶油", "代可可脂", "起酥油", "人造奶油", "人造黄油", "麦淇淋", "植物黄油", "精炼植物油脂",
                               "non-dairy creamer", "creamer", "shortening", "margarine", "cocoa butter substitute", "cocoa butter equivalent"]
    /// 精制碳水（升糖较快）
    static let refinedCarb = ["麦芽糊精", "小麦粉", "面粉", "精制小麦粉", "玉米淀粉", "小麦淀粉", "马铃薯淀粉", "木薯淀粉", "淀粉", "大米粉", "糯米粉", "白米",
                              "maltodextrin", "wheat flour", "enriched flour", "refined flour", "corn starch", "cornstarch", "potato starch",
                              "tapioca starch", "starch", "rice flour", "white rice"]
    /// 全谷物（不算精制）
    static let wholeGrain = ["全麦", "全谷", "糙米", "燕麦", "荞麦", "黑麦粉", "whole wheat", "whole grain", "wholemeal", "oat", "brown rice"]
    /// 盐与高钠调料
    static let salt = ["食用盐", "食盐", "加碘盐", "海盐", "盐", "酱油", "生抽", "老抽", "蚝油", "豆瓣酱", "黄豆酱", "鱼露", "味噌",
                       "salt", "sea salt", "soy sauce", "fish sauce"]

    /// 过敏原关键词与排除词（“乳化剂”“乳酸”与乳无关，“大豆油”属精炼油，欧盟可豁免）
    static let allergenWords: [Allergen: (hit: [String], except: [String])] = [
        .gluten: (["小麦", "面粉", "全麦", "大麦", "黑麦", "燕麦", "麸质", "谷朊粉", "面筋", "麦芽", "麦麸", "斯佩尔特", "wheat", "barley", "rye",
                   "gluten", "malt", "spelt", "semolina", "酱油"], ["小麦淀粉糖浆", "麦芽糖醇", "麦芽糊精", "麦芽糖浆", "麦芽糖", "麦芽酚", "乙基麦芽酚", "maltodextrin", "maltitol", "maltol"]),
        .milk: (["牛奶", "牛乳", "生牛乳", "鲜牛乳", "奶粉", "乳粉", "全脂乳粉", "脱脂乳粉", "乳清", "酪蛋白", "酪朊", "奶油", "稀奶油", "黄油", "炼乳",
                 "奶酪", "干酪", "乳酪", "芝士", "乳糖", "乳脂", "乳制品", "乳", "奶", "milk", "whey", "casein", "caseinate", "butter", "cream", "cheese",
                 "lactose", "yogurt", "yoghurt"],
                ["乳化", "乳酸", "椰奶", "椰乳", "椰浆", "豆奶", "豆乳", "燕麦奶", "杏仁奶", "奶精", "植脂奶油", "植物奶油", "可可脂", "乳糖醇", "cocoa butter",
                 "peanut butter", "coconut milk", "coconut cream", "oat milk", "almond milk", "soy milk", "cream of tartar", "lactitol", "creamer"]),
        .egg: (["蛋", "蛋类", "蛋制品", "鸡蛋", "全蛋", "蛋液", "蛋黄", "蛋清", "蛋白液", "鸭蛋", "鹌鹑蛋", "蛋粉", "全蛋粉", "蛋黄粉", "蛋清粉", "egg", "eggs", "albumen"], []),
        .peanut: (["花生", "peanut", "peanuts", "groundnut"], []),
        .treeNut: (["杏仁", "扁桃仁", "巴旦木", "腰果", "核桃", "榛子", "开心果", "碧根果", "夏威夷果", "澳洲坚果", "松子", "山核桃", "胡桃", "坚果",
                    "almond", "almonds", "cashew", "walnut", "hazelnut", "pistachio", "pecan", "macadamia", "brazil nut", "pine nut", "tree nut", "tree nuts"],
                   ["杏仁露香精", "椰子"]),
        .soy: (["大豆", "黄豆", "豆粉", "大豆分离蛋白", "大豆蛋白", "大豆磷脂", "豆浆", "豆腐", "腐竹", "豆粕", "毛豆", "酱油", "味噌", "soy", "soya",
                "soybean", "soybeans", "tofu", "edamame", "miso"], ["大豆油", "soybean oil", "soy oil", "大豆色拉油"]),
        .sesame: (["芝麻", "麻酱", "芝麻酱", "香油", "麻油", "sesame", "tahini"], []),
        .fish: (["鳕鱼", "三文鱼", "鲑鱼", "金枪鱼", "鳀鱼", "鱼露", "鱼油", "鱼粉", "鱼肉", "鱼糜", "鱼", "fish", "cod", "salmon", "tuna", "anchovy"],
                ["鱿鱼", "墨鱼", "章鱼", "鲍鱼", "鱼腥草", "fish sauce flavor"]),
        .crustacean: (["虾", "蟹", "龙虾", "虾米", "虾皮", "虾仁", "shrimp", "prawn", "crab", "lobster", "crayfish"], []),
        .mollusc: (["扇贝", "贝类", "干贝", "蛤蜊", "蛤", "牡蛎", "生蚝", "蚝油", "青口", "贻贝", "鱿鱼", "墨鱼", "章鱼", "鲍鱼", "螺", "oyster", "clam", "mussel",
                    "scallop", "squid", "octopus", "cuttlefish", "abalone"], []),
    ]

    /// 一样配料的配料提示
    static func flags(for raw: String) -> Set<IngredientFlag> {
        let k = IngredientText.key(raw)
        guard !k.isEmpty else { return [] }
        var out: Set<IngredientFlag> = []
        let latin = hasLatin(k)
        func has(_ list: [String]) -> Bool { list.contains { matches(k, $0, latin: latin) } }
        if has(hydrogenated) { out.insert(.hydrogenatedOil) }
        else if has(transFatRisk) { out.insert(.transFatRisk) }
        if !notSugar.contains(where: { k.contains(wordKey($0).key) }) && has(addedSugar) { out.insert(.addedSugar) }
        if !has(wholeGrain) && has(refinedCarb) { out.insert(.refinedCarb) }
        if has(salt) { out.insert(.salt) }
        return out
    }

    /// 一段文字里的过敏原（配料名或“致敏物质提示”）
    static func allergens(in raw: String) -> Set<Allergen> {
        // “含有小麦、蛋、乳制品”：分开逐个判断（单字“蛋”“乳”只在一项就是它或以它结尾时算）
        let parts = IngredientText.key(raw).components(separatedBy: CharacterSet(charactersIn: "、,;和及与/"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var out: Set<Allergen> = []
        for p in parts {
            let latin = hasLatin(p)
            let subs = substrings(p)
            for (a, words) in allergenWords where !out.contains(a) {
                var t = p
                for x in words.except {
                    let xk = wordKey(x).key
                    if t.contains(xk) { t = t.replacingOccurrences(of: xk, with: "｜") }
                }
                let idx = allergenIndex[a]!
                // 中文多字词：配料名的子串里有它；单字：配料名就是它或以它结尾；英文：完整单词
                let tSubs = t == p ? subs : substrings(t)
                if !idx.multi.isDisjoint(with: tSubs)
                    || idx.single.contains(where: { t == $0 || t.hasSuffix($0) && !t.hasSuffix("醇" + $0) })
                    || latin && idx.ascii.contains(where: { IngredientText.containsWord(t, $0) }) {
                    out.insert(a)
                }
            }
        }
        return out
    }

    /// 过敏原关键词按写法分好（预先规范化）
    private static let allergenIndex: [Allergen: (multi: Set<String>, single: [String], ascii: [String])] = {
        var d: [Allergen: (multi: Set<String>, single: [String], ascii: [String])] = [:]
        for (a, words) in allergenWords {
            var multi = Set<String>(), single: [String] = [], ascii: [String] = []
            for w in words.hit {
                let (k, isASCII) = wordKey(w)
                if isASCII { ascii.append(k) } else if k.count == 1 { single.append(k) } else { multi.insert(k) }
            }
            d[a] = (multi, single, ascii)
        }
        return d
    }()

    /// 最长的中文过敏原关键词
    private static let allergenMaxLen = allergenIndex.values.flatMap(\.multi).map(\.count).max() ?? 2

    /// 一段文字里长度 2…allergenMaxLen 的全部子串
    private static func substrings(_ s: String) -> Set<String> {
        let c = Array(s)
        var out = Set<String>()
        guard c.count >= 2 else { return out }
        for i in 0..<(c.count - 1) {
            for j in (i + 2)...min(c.count, i + allergenMaxLen) { out.insert(String(c[i..<j])) }
        }
        return out
    }

    /// 词表里固定词的比对键（预先算好，避免每样配料都重新规范化一遍）
    private static let wordKeys: [String: (key: String, ascii: Bool)] = {
        var d: [String: (key: String, ascii: Bool)] = [:]
        let all = notSugar + addedSugar + hydrogenated + transFatRisk + refinedCarb + wholeGrain + salt
            + allergenWords.values.flatMap { $0.hit + $0.except }
        for w in all where d[w] == nil { let k = IngredientText.key(w); d[w] = (k, IngredientText.isASCII(k)) }
        return d
    }()

    private static func wordKey(_ w: String) -> (key: String, ascii: Bool) {
        if let hit = wordKeys[w] { return hit }
        let k = IngredientText.key(w)
        return (k, IngredientText.isASCII(k))
    }

    /// 中文按包含，英文按完整单词；“糖”“盐”这类单字只在整样配料就是它、或以它结尾时算（“白砂糖”“食用盐”）
    private static func hasLatin(_ k: String) -> Bool {
        k.unicodeScalars.contains { ("a"..."z").contains($0) }
    }

    private static func matches(_ k: String, _ word: String, latin: Bool = true) -> Bool {
        let (w, ascii) = wordKey(word)
        // 英文词只可能出现在含英文字母的配料名里
        if ascii { return latin && IngredientText.containsWord(k, w) }
        if w.count == 1 { return k == w || k.hasSuffix(w) && !k.hasSuffix("醇" + w) }
        return k.contains(w)
    }
}
