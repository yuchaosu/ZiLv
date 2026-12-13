import Foundation

/// 发给模型的一段内容
enum AIPart {
    case text(String)
    case jpeg(Data)
}

/// 大模型通用调用：按「AI 设置」里的服务商、Key、模型发请求，返回模型输出里的 JSON 文本。
/// OpenAI 兼容接口（Kimi、通义、DeepSeek、智谱、豆包、OpenAI、自定义）与 Claude Messages 接口两种格式。
enum AIClient {
    static let anthropicVersion = "2026-10-21"

    /// 纯文本请求，要求返回 JSON 对象
    static func completeJSON(system: String, user: String, feature: String, category: AIConsent.Category) async throws -> String {
        try await send(FoodAIAnalyzer(), system: system, parts: [.text(user)], feature: feature, category: category, timeout: 180)
    }

    /// 发送前检查用户是否已同意把这一类数据发给该服务商（见 AIConsent）；没有同意直接报错，不发请求
    static func checkConsent(_ s: FoodAIAnalyzer, category: AIConsent.Category, defaults: UserDefaults = .standard) throws {
        guard AIConsent.isGranted(category, provider: s.provider, customBase: s.customBaseURL, defaults: defaults) else {
            throw FoodAIError.consentRequired(AIConsent.providerName(s.provider, customBase: s.customBaseURL))
        }
    }

    static func send(_ s: FoodAIAnalyzer, system: String, parts: [AIPart], feature: String,
                     category: AIConsent.Category, timeout: Double) async throws -> String {
        try checkConsent(s, category: category)
        guard let apiKey = s.apiKey, !apiKey.isEmpty else { throw FoodAIError.missingKey }
        let request = try makeRequest(s, system: system, parts: parts, apiKey: apiKey, timeout: timeout)
        let start = Date.now
        let (data, response) = try await URLSession.shared.data(for: request)
        if let u = KimiUsageRecord.parse(data, feature: feature, model: s.model, effort: s.effortParameter,
                                         seconds: Date.now.timeIntervalSince(start), provider: s.provider) {
            KimiUsage.add(u)
        }
        return try jsonContent(data: data, status: (response as? HTTPURLResponse)?.statusCode ?? 0, format: s.provider.format)
    }

    static func makeRequest(_ s: FoodAIAnalyzer, system: String, parts: [AIPart], apiKey: String, timeout: Double) throws -> URLRequest {
        let base = s.provider.baseURL(region: s.region, custom: s.customBaseURL)
        guard !base.isEmpty else { throw FoodAIError.missingBaseURL }
        var body: [String: Any]
        var request: URLRequest
        switch s.provider.format {
        case .openAI:
            guard let url = URL(string: base + "/chat/completions") else { throw FoodAIError.missingBaseURL }
            request = URLRequest(url: url)
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            let content: Any
            if parts.count == 1, case .text(let t) = parts[0] {
                content = t
            } else {
                content = parts.map { p -> [String: Any] in
                    switch p {
                    case .text(let t): return ["type": "text", "text": t]
                    case .jpeg(let d): return ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + d.base64EncodedString()]]
                    }
                }
            }
            body = ["model": s.model,
                    "messages": [["role": "system", "content": system], ["role": "user", "content": content]]]
            // 新版 OpenAI 模型只接受 max_completion_tokens
            body[s.provider == .openai ? "max_completion_tokens" : "max_tokens"] = s.provider.maxOutputTokens
            if s.provider.supportsJSONMode { body["response_format"] = ["type": "json_object"] }
            if let e = s.effortParameter { body["reasoning_effort"] = e }
        case .anthropic:
            guard let url = URL(string: base + "/messages") else { throw FoodAIError.missingBaseURL }
            request = URLRequest(url: url)
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            request.setValue(anthropicVersion, forHTTPHeaderField: "anthropic-version")
            let content = parts.map { p -> [String: Any] in
                switch p {
                case .text(let t): return ["type": "text", "text": t]
                case .jpeg(let d): return ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg",
                                                                        "data": d.base64EncodedString()]]
                }
            }
            body = ["model": s.model, "max_tokens": s.provider.maxOutputTokens, "system": system,
                    "messages": [["role": "user", "content": content]]]
        }
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// 平台上可用的模型 ID（GET /models，OpenAI 与 Claude 都是 {"data": [{"id": …}]}）
    static func listModels(provider: AIProvider, apiKey: String, region: KimiRegion = .global, customBase: String? = nil) async throws -> [String] {
        let base = provider.baseURL(region: region, custom: customBase)
        guard !base.isEmpty, let url = URL(string: base + "/models") else { throw FoodAIError.missingBaseURL }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        if provider.format == .anthropic {
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            request.setValue(anthropicVersion, forHTTPHeaderField: "anthropic-version")
        } else {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        return try parseModels(data: data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// 兼容旧调用：Kimi 平台
    static func listModels(apiKey: String, region: KimiRegion) async throws -> [String] {
        try await listModels(provider: .kimi, apiKey: apiKey, region: region)
    }

    /// 去掉语音、向量、绘图等用不上的模型
    private static let unusable = ["embedding", "tts", "whisper", "dall-e", "audio", "realtime", "moderation",
                                   "transcribe", "image", "rerank", "speech", "search"]

    static func parseModels(data: Data, status: Int) throws -> [String] {
        guard status == 200 else { throw FoodAIError.http(status, errorMessage(data)) }
        let list = ((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["data"] as? [[String: Any]]) ?? []
        return list.compactMap { $0["id"] as? String }
            .filter { id in !unusable.contains { id.lowercased().contains($0) } }
            .sorted()
    }

    static func errorMessage(_ data: Data) -> String {
        (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
            .flatMap { ($0["error"] as? [String: Any])?["message"] as? String }
            ?? String(data: data.prefix(300), encoding: .utf8) ?? ""
    }

    /// 取出模型输出中的 JSON 文本（思考过程不使用）
    static func jsonContent(data: Data, status: Int, format: AIProvider.Format = .openAI) throws -> String {
        guard status == 200 else { throw FoodAIError.http(status, errorMessage(data)) }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw FoodAIError.emptyResponse }
        let content: String
        switch format {
        case .openAI:
            guard let choice = (json["choices"] as? [[String: Any]])?.first else { throw FoodAIError.emptyResponse }
            if choice["finish_reason"] as? String == "content_filter" { throw FoodAIError.refused }
            content = ((choice["message"] as? [String: Any])?["content"] as? String) ?? ""
        case .anthropic:
            if json["stop_reason"] as? String == "refusal" { throw FoodAIError.refused }
            let blocks = (json["content"] as? [[String: Any]]) ?? []
            content = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
        }
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw FoodAIError.emptyResponse }
        // 万一模型把 JSON 包在 ``` 代码块里，取第一个 { 到最后一个 }
        var text = content
        if let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"), a < b { text = String(text[a...b]) }
        return text
    }
}
