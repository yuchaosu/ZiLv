import SwiftUI
import UIKit

/// 内置食物配图（Wikimedia Commons 开放许可图片，附作者与许可证）
struct FoodImageCredit: Codable, Identifiable, Hashable {
    var id: String { key }
    let key: String
    let file: String
    let title: String?
    let author: String?
    let license: String?
    let licenseUrl: String?
    let source: String?
    let modified: String?
}

enum FoodImages {
    private struct Manifest: Codable { let images: [FoodImageCredit] }

    static let credits: [FoodImageCredit] = {
        guard let url = Bundle.main.url(forResource: "food_images", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let m = try? JSONDecoder().decode(Manifest.self, from: data) else { return [] }
        return m.images
    }()

    private static let byKey: [String: FoodImageCredit] = Dictionary(credits.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
    private static let cache = NSCache<NSString, UIImage>()

    static func image(file: String) -> UIImage? {
        if let hit = cache.object(forKey: file as NSString) { return hit }
        let name = (file as NSString).deletingPathExtension
        let ext = (file as NSString).pathExtension
        guard let url = Bundle.main.url(forResource: name, withExtension: ext.isEmpty ? "jpg" : ext),
              let img = UIImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(img, forKey: file as NSString)
        return img
    }

    /// 食物库中的食物（按中文名）
    static func image(forFood name: String) -> UIImage? {
        if let c = byKey[name] { return image(file: c.file) }
        // 记录名可能带状态或品牌（如"鸡蛋·水煮"），按食物库匹配
        if let food = FoodDatabase.bestMatch(for: name), let c = byKey[food.name] { return image(file: c.file) }
        return nil
    }

    /// 快餐菜品的通用配图：按菜名关键词匹配
    static func genericImage(forDish name: String, category: String = "") -> UIImage? {
        let text = (name + " " + category).lowercased()
        for (keywords, key) in genericRules where keywords.contains(where: { text.contains($0) }) {
            if let c = byKey["ff:\(key)"], let img = image(file: c.file) { return img }
        }
        return nil
    }

    private static let genericRules: [([String], String)] = [
        (["cajun fries", "cajun style fries"], "cajun_fries"),
        (["fries", "fry"], "fries"),
        (["cheeseburger"], "cheeseburger"),
        (["burger", "patty", "patties", "big mac", "quarter pounder"], "burger"),
        (["hot dog"], "hot_dog"),
        (["nugget"], "nuggets"),
        (["tender", "finger", "strip"], "chicken_tenders"),
        (["chicken sandwich", "mcchicken", "chicken sandwich"], "chicken_sandwich"),
        (["thigh", "leg", "breast", "wing", "chicken"], "fried_chicken"),
        (["biscuit"], "biscuit"),
        (["shake", "milkshake", "mcflurry"], "milkshake"),
        (["lemonade"], "lemonade"),
        (["tea"], "iced_tea"),
        (["coffee", "latte", "mocha", "frappe"], "coffee"),
        (["coke", "sprite", "soda", "pepsi", "dr pepper", "fanta", "drink"], "soda"),
        (["slaw"], "coleslaw"),
        (["mashed", "gravy"], "mashed_potatoes"),
        (["red beans", "rice"], "red_beans_rice"),
        (["mac"], "mac_and_cheese"),
        (["toast"], "texas_toast"),
        (["sauce", "dip", "ranch", "ketchup", "mayo", "dressing"], "dipping_sauce"),
        (["bacon"], "bacon"),
        (["grilled cheese"], "grilled_cheese"),
        (["salad"], "salad"),
        (["mcmuffin", "egg", "sausage", "breakfast"], "breakfast_sandwich"),
        (["hash brown"], "hash_brown"),
        (["pancake", "hotcake"], "pancakes"),
        (["pie"], "apple_pie"),
        (["cookie"], "cookie"),
        (["peanut"], "peanuts"),
        (["lettuce", "tomato", "onion", "pickle", "jalape", "pepper", "mushroom", "relish", "topping"], "toppings")
    ]
}

/// 食物缩略图：用户设的图片（自建食物 / 内置食物换的图）优先，其次内置开放许可配图（快餐菜品按菜名匹配通用配图），没有时显示占位图标
struct FoodThumbnail: View {
    var foodName: String = ""
    var dishName: String? = nil
    var category: String = ""
    /// 记录 / 食材的状态和来源：来自自建食物时用那条的图片，来自内置库时用内置食物换的图
    var variant: String = ""
    var source: IngredientSource? = nil
    /// 直接给出的图片（自建食物列表行）；nil 时按名称查找
    var photo: Data? = nil
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let local = localImage {
                Image(uiImage: local).resizable().scaledToFill()
            } else {
                Image(systemName: fallbackSymbol).font(.system(size: size * 0.4)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.tertiarySystemFill))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.2))
    }

    /// 没有图片时：内置食物按类别显示图标（成分表导入的条目没有专门配图），其余显示餐具
    private var fallbackSymbol: String {
        guard dishName == nil, !foodName.isEmpty, let f = FoodDatabase.named(foodName) else { return "fork.knife" }
        return f.group.symbol
    }

    private var localImage: UIImage? {
        if let photo, let img = FoodPhotoCache.image(photo) { return img }
        if let dishName { return FoodImages.genericImage(forDish: dishName, category: category) }
        if let d = FoodPhotoIndex.shared.photo(name: foodName, variant: variant, source: source),
           let img = FoodPhotoCache.image(d) { return img }
        return FoodImages.image(forFood: foodName)
    }
}

/// 图片来源与许可
struct ImageCreditsView: View {
    var body: some View {
        List {
            Section("营养数据") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("《中国食物成分表标准版（第 6 版）》").font(.subheadline)
                    Text("杨月欣主编，北京大学医学出版社。食物库里成分表的全部食物（第一、二册的植物性、动物性食物，1,600 多条；能量与三大营养素自相矛盾的 29 条未收录）的能量、蛋白质、脂肪、碳水化合物、膳食纤维、胆固醇、维生素 A / C / E / B1 / B2、烟酸、钙、磷、钾、钠、镁、铁、锌、硒、铜、锰，以及食物血糖生成指数（GI）。表中「微量」按 0 计，「—」按没有数据处理。电子化数据由 GitHub 项目 Sanotsu/china-food-composition-data 整理（增强版 fixed_en）。")
                        .font(.caption).foregroundStyle(.secondary)
                    Link("github.com/Sanotsu/china-food-composition-data", destination: URL(string: "https://github.com/Sanotsu/china-food-composition-data")!)
                        .font(.caption2)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("USDA FoodData Central（SR Legacy）").font(.subheadline)
                    Text("美国农业部，公有领域。糖、饱和脂肪、维生素 D、维生素 B12、叶酸，以及中国成分表中没有的食材和营养素。中式菜肴按常见做法的食材比例推算。")
                        .font(.caption).foregroundStyle(.secondary)
                    Link("fdc.nal.usda.gov", destination: URL(string: "https://fdc.nal.usda.gov")!).font(.caption2)
                }
            }
            Section {
                Text("内置食物配图来自 Wikimedia Commons，均为公有领域或 CC 许可（CC0 / CC BY / CC BY-SA），已裁剪缩放。快餐菜品显示按菜名匹配的通用配图，并非餐厅实物照片；快餐营养数据来自各餐厅公开的营养资料（每家餐厅菜单页底部注明来源与获取日期）。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(FoodImages.credits) { c in
                HStack(alignment: .top, spacing: 10) {
                    if let img = FoodImages.image(file: c.file) {
                        Image(uiImage: img).resizable().scaledToFill().frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.key.hasPrefix("ff:") ? String(c.key.dropFirst(3)) : c.key).font(.subheadline)
                        Text([c.author, c.license].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                        if let s = c.source, let url = URL(string: s) {
                            Link(c.title ?? "来源", destination: url).font(.caption2).lineLimit(1)
                        }
                    }
                }
            }
        }
        .navigationTitle("数据与图片来源")
    }
}
