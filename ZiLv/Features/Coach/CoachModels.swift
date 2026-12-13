import Foundation

// 智能建议（大模型教练）的数据结构：时段、建议条目、各页面建议、教练记忆与记忆操作。
// 全部只保存在本机（见 CoachStore）；只有统计摘要和精简后的记忆会发送给所选服务商。

/// 分析时段
enum CoachPeriod: String, CaseIterable, Identifiable, Codable {
    case week, month, halfYear, year, all
    var id: String { rawValue }
    var title: String {
        switch self {
        case .week: return "近一周"
        case .month: return "近一月"
        case .halfYear: return "近半年"
        case .year: return "近一年"
        case .all: return "全部"
        }
    }
    /// 天数（全部 = nil，从最早的记录开始）
    var days: Int? {
        switch self {
        case .week: return 7
        case .month: return 30
        case .halfYear: return 182
        case .year: return 365
        case .all: return nil
        }
    }
}

/// 建议可以用在 App 的哪些地方
enum CoachSurface: String, CaseIterable, Identifiable, Codable {
    case today, plan, cardio, workoutExercise, barPath, diet, dietMode, calendar, weight, general
    var id: String { rawValue }
    var title: String {
        switch self {
        case .today: return "今日"
        case .plan: return "训练计划"
        case .cardio: return "有氧"
        case .workoutExercise: return "训练中的动作"
        case .barPath: return "轨迹分析"
        case .diet: return "饮食"
        case .dietMode: return "饮食模式"
        case .calendar: return "日历"
        case .weight: return "体重"
        case .general: return "综合"
        }
    }
    /// 发给模型的说明（这个位置显示什么）
    var promptDescription: String {
        switch self {
        case .today: return "首页今日卡片的一句提醒"
        case .plan: return "训练计划 / 下次训练的安排建议"
        case .cardio: return "有氧训练提示"
        case .workoutExercise: return "训练中各动作的提示（加重、换变体、控制节奏等）"
        case .barPath: return "杠铃 / 哑铃轨迹分析的总结"
        case .diet: return "饮食页的建议"
        case .dietMode: return "饮食模式（限时进食、低碳等）的执行建议"
        case .calendar: return "日历里日 / 周 / 月总结下方的建议"
        case .weight: return "体重页的趋势解读"
        case .general: return "综合建议"
        }
    }
}

enum CoachPriority: String, Codable, CaseIterable {
    case high, medium, low
    var rank: Int { self == .high ? 0 : self == .medium ? 1 : 2 }
    var title: String { self == .high ? "优先" : self == .medium ? "建议" : "可选" }
}

enum CoachHorizon: String, Codable {
    case short, long
    var title: String { self == .short ? "近期" : "长期" }
}

/// 用户对一条建议的反馈
enum CoachFeedback: String, Codable {
    case useful, notApplicable
}

/// 一条建议（只有文字；不包含任何要填进输入框的数值）
struct CoachItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var area: String
    var title: String
    var advice: String
    var evidence: String
    var priority: CoachPriority
    var horizon: CoachHorizon
    var targets: [CoachSurface]
    var feedback: CoachFeedback? = nil
    var feedbackReason: String? = nil
    /// 反馈对应的记忆条目（改反馈时替换）
    var feedbackMemoryID: String? = nil
}

/// 某个时段的一次分析结果
struct CoachResult: Codable, Equatable {
    var period: CoachPeriod
    var createdAt: Date
    var provider: String
    var model: String
    /// 发送的统计摘要的 SHA-256（数据没变时提示无需重新分析）
    var snapshotHash: String
    var summary: String
    var training: [CoachItem]
    var diet: [CoachItem]

    var allItems: [CoachItem] { training + diet }
}

/// 某个页面的最新建议。text == nil 表示模型认为不需要更新（no_change），该页面继续显示 App 自带的规则建议
struct SurfaceAdvice: Codable, Equatable {
    var text: String?
    var updatedAt: Date
    var period: CoachPeriod
    /// 用户在建议框里长按给的反馈（不适用时这句不再显示）
    var feedback: CoachFeedback? = nil
    var feedbackReason: String? = nil
    var feedbackMemoryID: String? = nil
}

/// 显示在页面原有建议框里的一句智能建议（长按可反馈）
struct CoachLine: Identifiable, Hashable {
    enum Source: Hashable {
        /// 页面建议（surfaces）
        case surface(CoachSurface)
        /// 建议条目
        case item(UUID)
        /// 教练记忆
        case memory(String)
    }
    var source: Source
    var text: String
    var feedback: CoachFeedback? = nil

    var id: String {
        switch source {
        case .surface(let s): return "s:" + s.rawValue
        case .item(let u): return "i:" + u.uuidString
        case .memory(let m): return "m:" + m
        }
    }
}

/// 建议框里的一行：智能建议（coach 非 nil，排在前面）或 App 自带的规则建议
struct AdviceLine: Identifiable, Hashable {
    var text: String
    var coach: CoachLine? = nil
    var id: String { coach?.id ?? "r:" + text }
}

// MARK: - 教练记忆

enum CoachMemoryKind: String, Codable, CaseIterable {
    case training, diet, body, preference, constraint
    var title: String {
        switch self {
        case .training: return "训练"
        case .diet: return "饮食"
        case .body: return "身体"
        case .preference: return "偏好"
        case .constraint: return "限制"
        }
    }
}

enum CoachMemoryStatus: String, Codable {
    case active, resolved, dismissed
}

/// 一条长期有效的认识（例如「深蹲 6 周没有进步」「不吃早餐」「不想被提醒称体重」）
struct CoachMemoryItem: Codable, Identifiable, Equatable {
    /// 短 ID（m1、m2…），模型用它更新 / 解决条目
    var id: String
    var text: String
    var kind: CoachMemoryKind
    var surfaces: [CoachSurface]
    var evidence: String
    var confidence: CoachPriority   // high / medium / low 当作置信度
    var createdAt: Date
    var updatedAt: Date
    var expiresAt: Date?
    var status: CoachMemoryStatus
    /// 来源时段；nil = 用户反馈
    var sourcePeriod: CoachPeriod?
    var resolvedReason: String? = nil
    /// 用户反馈产生的条目
    var fromUser: Bool = false

    func isActive(now: Date = .now) -> Bool {
        status == .active && (expiresAt.map { $0 > now } ?? true)
    }
}

/// 模型返回的记忆操作
enum CoachMemoryOp: Equatable {
    case add(text: String, kind: CoachMemoryKind, surfaces: [CoachSurface], evidence: String,
             confidence: CoachPriority, expiresInDays: Int?)
    case update(id: String, text: String?, evidence: String?, surfaces: [CoachSurface]?, confidence: CoachPriority?,
                expiresInDays: Int?)
    case resolve(id: String, reason: String)
    case keep(id: String)
}

/// 解析后的模型回答
struct CoachResponse: Equatable {
    var summary: String
    var training: [CoachItem]
    var diet: [CoachItem]
    /// 每个页面：非 nil = 新建议；nil = no_change（含模型没有提到的页面）
    var surfaces: [CoachSurface: String?]
    var memoryOps: [CoachMemoryOp]
}

enum CoachError: LocalizedError {
    case notConfigured, badResponse(String), noData
    var errorDescription: String? {
        switch self {
        case .notConfigured: return "还没有配置大模型服务商，请先到「AI 设置」填写 Key。"
        case .badResponse(let s): return "模型返回的内容无法解析（\(s)），请重试。"
        case .noData: return "这个时段还没有任何训练、饮食或体重记录。"
        }
    }
}

// MARK: - 解析（宽松：缺字段给默认值、未知取值忽略；完全没有建议时报错）

enum CoachParser {
    static func parse(_ text: String) throws -> CoachResponse {
        var t = text
        if let a = t.firstIndex(of: "{"), let b = t.lastIndex(of: "}"), a < b { t = String(t[a...b]) }
        guard let obj = (try? JSONSerialization.jsonObject(with: Data(t.utf8))) as? [String: Any] else {
            throw CoachError.badResponse("不是 JSON")
        }
        let training = items(obj["training"], defaultArea: "训练")
        let diet = items(obj["diet"], defaultArea: "饮食")
        guard !training.isEmpty || !diet.isEmpty else { throw CoachError.badResponse("没有建议条目") }

        var surfaces: [CoachSurface: String?] = [:]
        for s in CoachSurface.allCases { surfaces[s] = .some(nil) }
        if let dict = obj["surfaces"] as? [String: Any] {
            for (k, v) in dict {
                guard let s = CoachSurface(rawValue: k) else { continue }
                surfaces[s] = .some(surfaceText(v))
            }
        }
        return CoachResponse(summary: str(obj["summary"]) ?? "", training: training, diet: diet,
                             surfaces: surfaces, memoryOps: memoryOps(obj["memory_ops"]))
    }

    /// "no_change" / {"no_change": true} / {"advice": "…"} / "…"
    static func surfaceText(_ v: Any) -> String? {
        if let s = v as? String {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty || t.lowercased() == "no_change" ? nil : t
        }
        if let d = v as? [String: Any] {
            if d["no_change"] as? Bool == true { return nil }
            if let a = str(d["advice"]) ?? str(d["text"]), a.lowercased() != "no_change" { return a }
        }
        return nil
    }

    static func items(_ v: Any?, defaultArea: String) -> [CoachItem] {
        ((v as? [[String: Any]]) ?? []).compactMap { d in
            guard let advice = str(d["advice"]) ?? str(d["text"]) else { return nil }
            var seen = Set<CoachSurface>()
            let targets = strings(d["targets"]).compactMap(CoachSurface.init(rawValue:)).filter { seen.insert($0).inserted }
            return CoachItem(area: str(d["area"]) ?? defaultArea,
                             title: str(d["title"]) ?? String(advice.prefix(14)),
                             advice: advice,
                             evidence: str(d["evidence"]) ?? strings(d["evidence"]).joined(separator: "；"),
                             priority: priority(d["priority"]) ?? .medium,
                             horizon: CoachHorizon(rawValue: (str(d["horizon"]) ?? "").lowercased()) ?? .short,
                             targets: targets.isEmpty ? [.general] : targets)
        }
        .prefix(8).map { $0 }
    }

    static func memoryOps(_ v: Any?) -> [CoachMemoryOp] {
        ((v as? [[String: Any]]) ?? []).compactMap { d in
            let id = str(d["id"])
            let surfaces = d["surfaces"].map { strings($0).compactMap(CoachSurface.init(rawValue:)) }
            let expires = (d["expires_in_days"] as? NSNumber)?.intValue
            switch (str(d["op"]) ?? "").lowercased() {
            case "add":
                guard let text = str(d["text"]) else { return nil }
                return .add(text: text, kind: CoachMemoryKind(rawValue: str(d["kind"]) ?? "") ?? .training,
                            surfaces: surfaces ?? [.general], evidence: str(d["evidence"]) ?? "",
                            confidence: priority(d["confidence"]) ?? .medium, expiresInDays: expires)
            case "update":
                guard let id else { return nil }
                return .update(id: id, text: str(d["text"]), evidence: str(d["evidence"]), surfaces: surfaces,
                               confidence: priority(d["confidence"]), expiresInDays: expires)
            case "resolve":
                guard let id else { return nil }
                return .resolve(id: id, reason: str(d["reason"]) ?? "")
            case "keep":
                return id.map { .keep(id: $0) }
            default:
                return nil
            }
        }
    }

    private static func str(_ v: Any?) -> String? {
        guard let s = v as? String else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
    private static func strings(_ v: Any?) -> [String] {
        if let a = v as? [String] { return a }
        if let s = v as? String { return [s] }
        return []
    }
    private static func priority(_ v: Any?) -> CoachPriority? {
        if let s = v as? String {
            switch s.lowercased() {
            case "high", "高", "1": return .high
            case "medium", "中", "2": return .medium
            case "low", "低", "3": return .low
            default: return nil
            }
        }
        if let n = v as? NSNumber { return n.intValue <= 1 ? .high : n.intValue == 2 ? .medium : .low }
        return nil
    }
}
