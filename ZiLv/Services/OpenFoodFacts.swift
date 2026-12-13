import Foundation

/// Open Food Facts 公共食品数据库（免费、无需 Key）。只发送条码号，不涉及任何个人数据。
enum OpenFoodFacts {
    enum LookupError: LocalizedError {
        case notFound, network(String), noNutrition
        var errorDescription: String? {
            switch self {
            case .notFound: return "Open Food Facts 中没有这个条码，可以改用「拍营养成分表」。"
            case .network(let m): return "查询失败：\(m)"
            case .noNutrition: return "找到了商品，但没有营养数据，请拍营养成分表补充。"
            }
        }
    }

    static func lookup(_ barcode: String) async throws -> LabelReading {
        let code = barcode.filter(\.isNumber)
        var comps = URLComponents(string: "https://world.openfoodfacts.org/api/v2/product/\(code).json")!
        comps.queryItems = [URLQueryItem(name: "fields",
                                         value: "product_name,product_name_zh,brands,nutriments,serving_quantity,ingredients_text,ingredients_text_zh,ingredients_text_en,additives_tags")]
        var req = URLRequest(url: comps.url!)
        req.timeoutInterval = 20
        // Open Food Facts 要求自定义 User-Agent；这里只用通用的应用名，不含个人信息
        req.setValue("QingjiHealth-iOS/1.0 (personal use)", forHTTPHeaderField: "User-Agent")

        let data: Data
        do {
            let (d, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode == 404 { throw LookupError.notFound }
            data = d
        } catch let e as LookupError {
            throw e
        } catch {
            throw LookupError.network(error.localizedDescription)
        }
        return try parse(data, barcode: code)
    }

    static func parse(_ data: Data, barcode: String) throws -> LabelReading {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw LookupError.notFound }
        guard (json["status"] as? Int) == 1, let p = json["product"] as? [String: Any] else { throw LookupError.notFound }
        let n = p["nutriments"] as? [String: Any] ?? [:]
        func num(_ k: String) -> Double? {
            if let d = n[k] as? Double { return d }
            if let i = n[k] as? Int { return Double(i) }
            if let s = n[k] as? String { return Double(s) }
            return nil
        }
        var r = LabelReading()
        r.source = .barcode
        r.barcode = barcode
        r.basis = "每100克（Open Food Facts）"
        r.name = (p["product_name_zh"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (p["product_name"] as? String ?? "")
        r.brand = (p["brands"] as? String)?.components(separatedBy: ",").first?.trimmingCharacters(in: .whitespaces) ?? ""
        guard let kcal = num("energy-kcal_100g") ?? num("energy_100g").map({ $0 / 4.184 }) else { throw LookupError.noNutrition }
        r.per100 = Per100(kcal: kcal, protein: num("proteins_100g") ?? 0,
                          carbs: num("carbohydrates_100g") ?? 0, fat: num("fat_100g") ?? 0)
        // 记下数据库真正提供的项：缺的按"没有数据"（nil），不当成 0
        r.found = Set([("energy", true), ("protein", num("proteins_100g") != nil),
                       ("carbs", num("carbohydrates_100g") != nil), ("fat", num("fat_100g") != nil)]
            .filter(\.1).map(\.0))
        r.sugar = num("sugars_100g")
        r.sodiumMg = num("sodium_100g").map { $0 * 1000 }
        r.saturatedFat = num("saturated-fat_100g")
        r.transFat = num("trans-fat_100g")
        r.cholesterolMg = num("cholesterol_100g").map { $0 * 1000 }
        r.fiber = num("fiber_100g")
        r.addedSugar = num("added-sugars_100g")
        if let s = p["serving_quantity"] as? Double, s > 0 { r.servingGrams = s }
        else if let s = p["serving_quantity"] as? String, let d = Double(s), d > 0 { r.servingGrams = d }
        r.ingredientsText = ingredientsText(p)
        for (k, label) in [("proteins_100g", "蛋白质"), ("carbohydrates_100g", "碳水"), ("fat_100g", "脂肪")] where num(k) == nil {
            r.warnings.append("数据库缺少\(label)，请对照包装核对。")
        }
        return r
    }

    /// 配料表：中文优先，其次通用、英文；都没有但有添加剂编号（additives_tags: "en:e330"）时列出编号。
    /// 只作为补充来源：表单里已有（包装上拍的）不覆盖，见 SourceCompare.merge
    static func ingredientsText(_ p: [String: Any]) -> String {
        for k in ["ingredients_text_zh", "ingredients_text", "ingredients_text_en"] {
            if let s = (p[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { return s }
        }
        let tags = (p["additives_tags"] as? [String] ?? []).compactMap { t -> String? in
            let code = t.split(separator: ":").last.map(String.init) ?? t
            return code.lowercased().hasPrefix("e") ? code.uppercased() : nil
        }
        return tags.isEmpty ? "" : "食品添加剂(" + tags.joined(separator: "、") + ")"
    }
}
