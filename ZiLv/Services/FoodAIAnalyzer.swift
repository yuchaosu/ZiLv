import Foundation
import UIKit

/// 模型返回的单个食材（含状态与用量）
struct AIIngredient: Codable {
    var name: String
    var state: String
    var amount: Double
    var unit: String
    var grams: Double
    var kcalPer100: Double
    var proteinPer100: Double
    var carbsPer100: Double
    var fatPer100: Double

    enum CodingKeys: String, CodingKey {
        case name, state, amount, unit, grams
        case kcalPer100 = "kcal_per_100g", proteinPer100 = "protein_per_100g"
        case carbsPer100 = "carbs_per_100g", fatPer100 = "fat_per_100g"
    }
}

struct AIPhotoResult: Codable {
    var dishName: String
    var ingredients: [AIIngredient]
    var confidence: String
    var notes: String

    enum CodingKeys: String, CodingKey {
        case dishName = "dish_name", ingredients, confidence, notes
    }
}

/// Kimi（Moonshot AI）开放平台：国际版与中国版是两个独立平台，API Key 不通用
enum KimiRegion: String, CaseIterable, Identifiable {
    case global, china
    var id: String { rawValue }
    var title: String { self == .global ? "国际版（platform.kimi.ai）" : "中国版（platform.kimi.com）" }
    var endpoint: URL {
        URL(string: self == .global ? "https://api.moonshot.ai/v1/chat/completions"
                                    : "https://api.moonshot.cn/v1/chat/completions")!
    }
    /// 列出模型的接口，用来验证 Key 属于哪个平台
    var modelsURL: URL {
        URL(string: self == .global ? "https://api.moonshot.ai/v1/models" : "https://api.moonshot.cn/v1/models")!
    }
    var consoleURL: URL {
        URL(string: self == .global ? "https://platform.kimi.ai/console/api-keys"
                                    : "https://platform.kimi.com/console/api-keys")!
    }
}

/// 思考强度（Kimi K3 系列的 reasoning_effort）
enum ReasoningEffort: String, CaseIterable, Identifiable {
    case low, high, max
    var id: String { rawValue }
    var title: String {
        switch self {
        case .low: return "低（快、省）"
        case .high: return "高"
        case .max: return "最高（慢、贵）"
        }
    }
}

enum FoodAIError: LocalizedError {
    case missingKey, missingBaseURL, http(Int, String), refused, emptyResponse, decoding(String), consentRequired(String)
    var errorDescription: String? {
        switch self {
        case .missingKey: return "还没有设置大模型 API Key。请到「我的 → AI 设置」中填写。"
        case .missingBaseURL: return "自定义接口地址无效，请到「我的 → AI 设置」中填写。"
        case .http(401, _): return "API Key 无效（HTTP 401）。请确认 Key 正确，并且选择了对应的服务商（Kimi 还需选对国际版 / 中国版）。"
        case .http(let code, let msg): return "请求失败（HTTP \(code)）：\(msg)"
        case .refused: return "模型拒绝了这次请求，请换一张照片。"
        case .emptyResponse: return "模型没有返回结果，请重试。"
        case .decoding(let s): return "无法解析返回结果：\(s)"
        case .consentRequired(let p): return "还没有同意把这类数据发送给\(p)，没有发送任何内容。"
        }
    }
}

/// 大模型设置 + 菜品拍照识别。可选（未设置 Key 时入口隐藏）。
/// 只有照片和补充说明会发送到所选的服务商；结果会落到本地食物库的"食材 + 状态 + 用量"，可逐项修改。
struct FoodAIAnalyzer {
    /// 当前服务商的 Key 在钥匙串中的名称
    static var apiKeyAccount: String { AIProvider.current.keyAccount }
    static let kimiKeyAccount = AIProvider.kimi.keyAccount
    static let defaultModel = AIProvider.kimi.defaultModel
    static let regionDefaultsKey = "ai_kimi_region"
    static let effortKey = "ai_reasoning_effort"
    /// 上次从平台获取的模型 ID 列表
    static let modelListKey = AIProvider.kimi.modelListKey

    /// 已填写当前服务商的 Key（自定义接口还需要地址）
    static var isConfigured: Bool {
        let p = AIProvider.current
        guard !(KeychainStore.get(p.keyAccount) ?? "").isEmpty else { return false }
        return p != .custom || !p.baseURL().isEmpty
    }

    /// 可以拍照识别：已配置且模型能看图
    static var canRecognizePhotos: Bool { isConfigured && AIProvider.current.supportsVision }

    /// 用 Key 分别请求国际版、中国版的模型列表：哪边返回 200，Key 就属于哪个平台。
    /// 只发送 Key 本身（请求头），不发送任何照片或个人数据。
    static func detectRegion(apiKey: String) async -> KimiRegion? {
        for region in [KimiRegion.global, .china] {
            if let models = try? await AIClient.listModels(provider: .kimi, apiKey: apiKey, region: region) {
                UserDefaults.standard.set(models, forKey: modelListKey)
                return region
            }
        }
        return nil
    }

    var apiKey: String? = KeychainStore.get(AIProvider.current.keyAccount)
    /// 所选服务商下选择的模型
    var model: String = AIProvider.current.savedModel
    var effort: ReasoningEffort = ReasoningEffort(rawValue: UserDefaults.standard.string(forKey: FoodAIAnalyzer.effortKey) ?? "") ?? .low

    /// 思考强度参数只对 K3 系列有效；其他模型不发送，避免接口报错
    var effortParameter: String? { provider == .kimi && model.hasPrefix("kimi-k3") ? effort.rawValue : nil }
    var region: KimiRegion = KimiRegion(rawValue: UserDefaults.standard.string(forKey: FoodAIAnalyzer.regionDefaultsKey) ?? "") ?? .global
    var provider: AIProvider = .current
    var customBaseURL: String? = nil

    private static var systemPrompt: String {
        """
        你是一名注册营养师，擅长中国家常菜的食材拆解与热量估算。
        根据照片把这餐拆成"食材"粒度：每种食材给出名称、状态（生/熟、去皮/带皮、水煮/煎/炒/炸等）、\
        数量与单位（如 鸡蛋 3 颗、鸡胸肉 200 g）、可食部克数，以及该状态下每 100 g 的营养。
        规则：
        - 名称和状态尽量从下列本地食材目录中选择（方括号内为可选状态），目录中没有的再自拟：
          \(FoodDatabase.catalog)
        - 炒菜要把烹调用油单独列为"食用油"（一般每份 8-15 g），糖、淀粉等调料同理。
        - 照片里是熟食时，肉类、米饭等按"熟"的状态与熟重估计。
        - 参考餐具估计份量（标准饭碗约 11-12 cm，盛米饭约 150 g；餐盘约 22-26 cm）。
        - 能按个数计的（鸡蛋、鸡腿、包子）用个数单位，其余用 g（amount 即克数）。
        - 若照片中不是食物，ingredients 返回空数组并在 notes 中说明。
        dish_name 用简短中文概括这餐；notes 用一两句中文说明估算依据或不确定之处。

        只输出一个 JSON 对象，不要输出其他文字，格式如下（数值都用数字，不要带单位）：
        {"dish_name": "字符串", "confidence": "low|medium|high", "notes": "字符串",
         "ingredients": [{"name": "字符串", "state": "字符串", "amount": 数字, "unit": "字符串",
                          "grams": 数字, "kcal_per_100g": 数字, "protein_per_100g": 数字,
                          "carbs_per_100g": 数字, "fat_per_100g": 数字}]}
        """
    }

    /// 构造请求（按服务商使用 OpenAI 兼容或 Claude 格式）
    func makeRequest(image: UIImage, hint: String, apiKey: String) throws -> URLRequest {
        try AIClient.makeRequest(self, system: Self.systemPrompt, parts: parts(image: image, hint: hint), apiKey: apiKey, timeout: 300)
    }

    private func parts(image: UIImage, hint: String) -> [AIPart] {
        var text = "请把这张照片中的食物拆成食材并估算，按要求输出 JSON。"
        if !hint.isEmpty { text += "\n补充说明：\(hint)" }
        return [.jpeg(Self.prepare(image)), .text(text)]
    }

    func analyze(image: UIImage, hint: String) async throws -> AIPhotoResult {
        let text = try await AIClient.send(self, system: Self.systemPrompt, parts: parts(image: image, hint: hint),
                                           feature: "拍照识别", category: .photo, timeout: 300)
        return try Self.decodeResult(text)
    }

    /// 解析 Chat Completions 响应：取 choices[0].message.content（思考过程在 reasoning_content，不使用）
    static func parse(data: Data, status: Int, format: AIProvider.Format = .openAI) throws -> AIPhotoResult {
        try decodeResult(AIClient.jsonContent(data: data, status: status, format: format))
    }

    static func decodeResult(_ text: String) throws -> AIPhotoResult {
        do { return try JSONDecoder().decode(AIPhotoResult.self, from: Data(text.utf8)) }
        catch { throw FoodAIError.decoding(error.localizedDescription) }
    }

    /// AI 结果 → 规则化食材。能匹配本地库的，用本地库该状态的营养数据（保证同一食材前后一致）
    static func toIngredients(_ items: [AIIngredient]) -> [Ingredient] {
        // 模型按要求把烹调油单独列出时，其他食材不能再选"（含油）"的状态，否则油会算两次
        let oilListed = items.contains { $0.name.contains("油") && !$0.name.contains("油条") && !$0.name.contains("油麦") }
        return items.map { a in
            if let food = FoodDatabase.bestMatch(for: a.name) {
                var v = FoodDatabase.bestVariant(of: food, state: a.state)
                if oilListed, v.label.contains("含油"), let plain = FoodDatabase.oilFreeVariant(of: food, state: a.state) {
                    v = plain
                }
                let unit = food.unit(for: v)
                let useUnit = a.unit == unit && a.amount > 0
                var i = Ingredient(name: food.name, variant: v.label,
                                   amount: useUnit ? a.amount : a.grams.rounded(), unit: useUnit ? unit : "g",
                                   unitGrams: food.unitGrams(for: v), per100: v.per100, source: .database,
                                   density: food.density)
                // 库里的液体：模型给的是克数时改按毫升显示
                if !useUnit, food.density != nil { i.switchUnit(to: VolumeUnit.current.symbol) }
                return i
            }
            // 模型按毫升给的（饮料、汤）：记成液体，密度 = 克数 ÷ 毫升数
            if Self.isML(a.unit), a.amount > 0 {
                let d = a.grams > 0 ? min(max(a.grams / a.amount, 0.5), 2) : 1
                var i = Ingredient(name: a.name, variant: a.state, amount: a.amount.rounded(), unit: Ingredient.ml,
                                   unitGrams: 100,
                                   per100: Per100(kcal: a.kcalPer100, protein: a.proteinPer100, carbs: a.carbsPer100, fat: a.fatPer100),
                                   source: .photoAI, density: d)
                i.switchUnit(to: VolumeUnit.current.symbol)
                return i
            }
            let isCount = a.unit != "g" && a.unit != "克" && a.amount > 0
            return Ingredient(name: a.name, variant: a.state,
                              amount: isCount ? a.amount : a.grams.rounded(), unit: isCount ? a.unit : "g",
                              unitGrams: isCount ? a.grams / a.amount : 100,
                              per100: Per100(kcal: a.kcalPer100, protein: a.proteinPer100, carbs: a.carbsPer100, fat: a.fatPer100),
                              source: .photoAI)
        }
    }

    static func isML(_ unit: String) -> Bool { ["ml", "毫升"].contains(unit.lowercased()) }

    /// 缩放到长边 1568 px 以内（足够识别菜品，减少上传流量和图片 token）
    static func prepare(_ image: UIImage) -> Data {
        let maxSide: CGFloat = 1568
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let target = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: 0.8) ?? Data()
    }
}

extension Double {
    var cleanString: String {
        truncatingRemainder(dividingBy: 1) == 0 ? String(Int(self)) : String(format: "%.1f", self)
    }
}
