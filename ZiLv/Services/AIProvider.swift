import Foundation

/// 可选的大模型服务商。除 Claude 外都使用 OpenAI 兼容的 Chat Completions 接口。
enum AIProvider: String, CaseIterable, Identifiable {
    case kimi, qwen, deepseek, zhipu, doubao, openai, claude, custom
    var id: String { rawValue }

    enum Format { case openAI, anthropic }

    static let defaultsKey = "ai_provider"
    static let customBaseKey = "ai_custom_base_url"
    static let customVisionKey = "ai_custom_vision"

    static var current: AIProvider {
        AIProvider(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .kimi
    }

    var title: String {
        switch self {
        case .kimi: return "Kimi（月之暗面）"
        case .qwen: return "通义千问（阿里云百炼）"
        case .deepseek: return "DeepSeek"
        case .zhipu: return "智谱 GLM"
        case .doubao: return "豆包（火山方舟）"
        case .openai: return "OpenAI"
        case .claude: return "Claude（Anthropic）"
        case .custom: return "自定义接口"
        }
    }

    /// 简短名称，用在按钮和提示里
    var shortName: String {
        switch self {
        case .kimi: return "Kimi"
        case .qwen: return "通义千问"
        case .deepseek: return "DeepSeek"
        case .zhipu: return "智谱"
        case .doubao: return "豆包"
        case .openai: return "OpenAI"
        case .claude: return "Claude"
        case .custom: return "大模型"
        }
    }

    var format: Format { self == .claude ? .anthropic : .openAI }

    /// 接口根地址（不含 /chat/completions）；Kimi 按平台区分，自定义接口读取设置
    func baseURL(region: KimiRegion = .global, custom: String? = nil) -> String {
        switch self {
        case .kimi: return region == .global ? "https://api.moonshot.ai/v1" : "https://api.moonshot.cn/v1"
        case .qwen: return "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .deepseek: return "https://api.deepseek.com/v1"
        case .zhipu: return "https://open.bigmodel.cn/api/paas/v4"
        case .doubao: return "https://ark.cn-beijing.volces.com/api/v3"
        case .openai: return "https://api.openai.com/v1"
        case .claude: return "https://api.anthropic.com/v1"
        case .custom:
            return Self.normalize(custom ?? UserDefaults.standard.string(forKey: Self.customBaseKey) ?? "")
        }
    }

    /// 去掉结尾的 / 和误填的 /chat/completions
    static func normalize(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in ["/chat/completions", "/messages"] where t.hasSuffix(suffix) { t.removeLast(suffix.count) }
        while t.hasSuffix("/") { t.removeLast() }
        return t
    }

    var defaultModel: String {
        switch self {
        case .kimi: return "kimi-k3.1-pro"
        case .qwen: return "qwen-vl-max"
        case .deepseek: return "deepseek-chat"
        case .zhipu: return "glm-4v-plus"
        case .doubao: return "doubao-1.5-vision-pro-32k-250115"
        case .openai: return "gpt-4o"
        case .claude: return "claude-opus-5-5"
        case .custom: return ""
        }
    }

    /// 获取不到模型列表时备选的常用模型
    var presetModels: [String] {
        switch self {
        case .kimi: return ["kimi-k3.1-pro", "kimi-k3"]
        case .qwen: return ["qwen-vl-max", "qwen-vl-plus", "qwen-max", "qwen-plus"]
        case .deepseek: return ["deepseek-chat", "deepseek-reasoner"]
        case .zhipu: return ["glm-4v-plus", "glm-4v-flash", "glm-4-plus", "glm-4-flash"]
        case .doubao: return ["doubao-1.5-vision-pro-32k-250115", "doubao-1.5-pro-32k-250115"]
        case .openai: return ["gpt-4o", "gpt-4o-mini"]
        case .claude: return ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"]
        case .custom: return []
        }
    }

    /// 模型名需要手动填写（自定义接口；豆包常用接入点 ID）
    var allowsManualModel: Bool { self == .custom || self == .doubao }

    /// 能否看图（拍照识别菜品需要）
    var supportsVision: Bool {
        switch self {
        case .deepseek: return false
        case .custom: return UserDefaults.standard.object(forKey: Self.customVisionKey) as? Bool ?? true
        default: return true
        }
    }

    /// 是否发送 response_format: json_object（只对确认支持的服务发送，其余靠提示词约束）
    var supportsJSONMode: Bool { [.kimi, .deepseek, .openai].contains(self) }

    /// 单次输出上限
    var maxOutputTokens: Int {
        switch self {
        case .kimi, .claude, .openai: return 16000
        case .deepseek, .qwen: return 8000
        case .zhipu, .doubao, .custom: return 4000
        }
    }

    /// 国外服务，国内网络通常需要代理
    var isOverseas: Bool { self == .openai || self == .claude }

    var consoleURL: URL? {
        switch self {
        case .kimi: return nil   // 按平台区分，见 KimiRegion.consoleURL
        case .qwen: return URL(string: "https://bailian.console.aliyun.com/?apiKey=1")
        case .deepseek: return URL(string: "https://platform.deepseek.com/api_keys")
        case .zhipu: return URL(string: "https://open.bigmodel.cn/usercenter/apikeys")
        case .doubao: return URL(string: "https://console.volcengine.com/ark/region:ark+cn-beijing/apiKey")
        case .openai: return URL(string: "https://platform.openai.com/api-keys")
        case .claude: return URL(string: "https://platform.claude.com/settings/keys")
        case .custom: return nil
        }
    }

    /// 每个服务商的 Key、模型分开保存，切换时不会丢失（Kimi 沿用原来的键名）
    var keyAccount: String { self == .kimi ? "kimi_api_key" : "ai_key_\(rawValue)" }
    var modelKey: String { self == .kimi ? "ai_model_kimi" : "ai_model_\(rawValue)" }
    var modelListKey: String { self == .kimi ? "ai_model_list" : "ai_model_list_\(rawValue)" }

    var savedModel: String { UserDefaults.standard.string(forKey: modelKey) ?? defaultModel }

    /// 钥匙串里有这个服务商的 Key（自定义接口还需要地址）。各服务商的 Key 分开保存，可以同时存在
    var hasKey: Bool {
        guard !(KeychainStore.get(keyAccount) ?? "").isEmpty else { return false }
        return self != .custom || !baseURL().isEmpty
    }

    /// 已保存 Key 的服务商
    static var configured: [AIProvider] { allCases.filter(\.hasKey) }
    var savedModelList: [String] { UserDefaults.standard.stringArray(forKey: modelListKey) ?? [] }

    var note: String {
        switch self {
        case .deepseek: return "DeepSeek 不能看图：拍照识别菜品不可用，动作分析和建议优化可用。"
        case .openai, .claude: return "国外服务，国内网络通常需要代理。"
        case .doubao: return "模型可以填方舟里的模型名或接入点 ID（ep-…）。"
        case .custom: return "任何兼容 OpenAI 格式（/v1/chat/completions）的服务，如自建中转或本地模型。"
        default: return ""
        }
    }
}
