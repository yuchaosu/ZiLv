import Foundation
import SwiftData

/// 智能建议：把统计摘要 + 教练记忆发给「AI 设置」里选的大模型，解析建议、各页面建议和记忆操作。
/// 每次只分析一个时段（见 README / 报告：单时段的提示更短、建议更聚焦，可以按时段分别缓存）。
enum CoachService {
    typealias Sender = (_ system: String, _ user: String) async throws -> String
    static let feature = "智能建议"

    /// 默认通过 AIClient 发送给智能建议选的服务商（会记录用量）
    static var liveSender: Sender {
        { system, user in
            guard let p = CoachSettings.provider else { throw CoachError.notConfigured }
            return try await AIClient.send(analyzer(for: p), system: system, parts: [.text(user)], feature: feature,
                                       category: .statistics, timeout: 180)
        }
    }

    /// 用指定服务商自己的 Key 和模型发送（不影响拍照识别用的服务商）
    static func analyzer(for p: AIProvider) -> FoodAIAnalyzer {
        var s = FoodAIAnalyzer()
        s.provider = p
        s.apiKey = KeychainStore.get(p.keyAccount)
        s.model = p.savedModel
        return s
    }

    /// 「智能分析」按钮用的发送方式（调试假数据模式下用假回答，不联网）
    static var currentSender: Sender {
        #if DEBUG
        if CoachSettings.debugStub { return CoachStub.sender }
        #endif
        return liveSender
    }

    static var systemPrompt: String {
        let surfaces = CoachSurface.allCases.map { "  - \($0.rawValue)：\($0.promptDescription)" }.joined(separator: "\n")
        return """
        你是注册营养师兼力量体能教练，长期跟进同一位用户。用户消息是一个 JSON：
        - snapshot：App 在本机算好的某个时段的统计摘要（训练频率、各部位每周组数与容量、主要动作估算 1RM 趋势、停滞动作、有氧、心率区间（每周各区间分钟、WHO 中等强度当量）、\
        饮食热量与蛋白质执行率、体重 / 体脂趋势等）；没有出现的字段表示没有数据。
        - memory：你之前记下的长期认识，以及用户的反馈（fromUser = true，必须尊重：用户说不适用的不要再提，说有用的可以延续）。
        请：
        1. 只根据数据给建议，不编造；数据不足时说明需要多记录什么。不做医疗诊断。
        2. training 与 diet 各给 2–5 条建议，按重要性排序。每条：area（如 腿 / 蛋白质 / 有氧）、title（不超过 14 个汉字）、\
        advice（不超过 80 个汉字的具体做法，简体中文）、evidence（引用了哪些数字）、priority（high/medium/low）、\
        horizon（short = 近 1–2 周，long = 长期）、targets（适用的页面，见下）。
        3. 建议只写文字。不要输出要填进输入框的数值字段（如 suggested_weight）；文字里可以提参考范围。
        4. surfaces：对下列每个页面，给出一句不超过 50 个汉字的新建议，或者写 "no_change"（继续用 App 自带的规则提示）。\
        只有数据确实说明需要调整时才更新，没有把握就写 no_change。
        \(surfaces)
        5. memory_ops：维护长期记忆，而不是从头开始。对已有条目：仍然成立用 keep，有新数字用 update，问题已解决或不再成立用 resolve（写 reason）；\
        新发现的长期规律用 add（kind: training/diet/body/preference/constraint，text 不超过 60 个汉字，surfaces，evidence，\
        confidence: high/medium/low，可选 expires_in_days）。不要重复已有内容，总数尽量少于 40 条。
        只输出一个 JSON 对象，格式：
        {"summary": "一两句总体评价",
         "training": [{"area": "", "title": "", "advice": "", "evidence": "", "priority": "high", "horizon": "short", "targets": ["plan"]}],
         "diet": [同上],
         "surfaces": {"today": "……或 no_change", "plan": "no_change", …},
         "memory_ops": [{"op": "add", "kind": "training", "text": "", "surfaces": ["plan"], "evidence": "", "confidence": "medium", "expires_in_days": 60},
                        {"op": "update", "id": "m3", "text": "", "evidence": ""},
                        {"op": "resolve", "id": "m2", "reason": ""},
                        {"op": "keep", "id": "m1"}]}
        """
    }

    struct Payload: Codable {
        var snapshot: CoachSnapshot
        var memory: [CoachStore.MemoryPayload]
    }

    /// 实际发送的用户消息（「查看发送内容」显示的也是它）
    static func userMessage(snapshot: CoachSnapshot, memory: [CoachStore.MemoryPayload]) -> String {
        String(data: (try? CoachSnapshot.encoder.encode(Payload(snapshot: snapshot, memory: memory))) ?? Data(), encoding: .utf8) ?? "{}"
    }

    /// 分析一个时段：发送、解析、保存
    @MainActor
    static func analyze(_ period: CoachPeriod, inputs: CoachInputs, store: CoachStore, now: Date = .now,
                        provider: String = (CoachSettings.provider ?? .current).shortName,
                        model: String = (CoachSettings.provider ?? .current).savedModel,
                        send: Sender = liveSender) async throws -> CoachResult {
        let snap = CoachAggregator.snapshot(period, inputs: inputs, now: now)
        guard !snap.isEmpty else { throw CoachError.noData }
        let text = try await send(systemPrompt, userMessage(snapshot: snap, memory: store.memoryPayload(now: now)))
        let response = try CoachParser.parse(text)
        return store.apply(response, period: period, provider: provider, model: model, snapshotHash: snap.hash, now: now)
    }

    /// 打开 App 时：开启了「每周自动更新一次」、已配置服务商、上次结果超过 7 天时自动分析一次
    @MainActor
    static func runIfDue(_ ctx: ModelContext, store: CoachStore = .shared, now: Date = .now) async {
        guard UserDefaults.standard.bool(forKey: CoachSettings.autoWeeklyKey), CoachSettings.isConfigured,
              let p = CoachSettings.provider, AIConsent.isGranted(.statistics, provider: p),   // 没同意过就不在后台发送
              let profile = (try? ctx.fetch(FetchDescriptor<UserProfile>()))?.first else { return }
        #if DEBUG
        if UserDefaults.standard.string(forKey: "debugScreen") != nil { return }
        #endif
        let period = CoachSettings.autoPeriod
        if let last = store.result(for: period)?.createdAt, now.timeIntervalSince(last) < 7 * 86400 { return }
        let inputs = CoachInputs.load(ctx, profile: profile, includeCycle: UserDefaults.standard.bool(forKey: CoachSettings.includeCycleKey))
        _ = try? await analyze(period, inputs: inputs, store: store, now: now)
    }
}
