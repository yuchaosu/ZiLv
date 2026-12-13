import SwiftUI

/// 规则建议下方的「用 Kimi 优化」：开关打开且设置了 Key 时才出现，点按才调用
struct AISuggestionView: View {
    /// 发送给模型的数据（同时作为缓存键：数据不变就不重复请求）
    let context: String
    let topic: SuggestionOptimizer.Topic
    @AppStorage(SuggestionOptimizer.enabledKey) private var enabled = false
    @State private var items: [String]?
    @State private var loading = false
    @State private var error: String?
    @State private var consent = AIConsentPrompter()
    /// 使用指南「AI 功能」：没开这项也显示按钮（示例服务商），点按由引导拦下
    @State private var tour = TutorialCenter.shared

    private var demo: Bool { tour.progress?.chapter == TourChapter.aiChapterID }
    private var providerName: String { demo ? TourDemo.providerName : AIProvider.current.shortName }

    var body: some View {
        if demo || (enabled && FoodAIAnalyzer.isConfigured) {
            VStack(alignment: .leading, spacing: 8) {
                if let items, !demo {
                    Label("\(AIProvider.current.shortName) 优化建议", systemImage: "sparkles").font(.subheadline.bold()).foregroundStyle(.purple)
                    ForEach(items, id: \.self) { s in
                        HStack(alignment: .top, spacing: 6) {
                            Text("•")
                            Text(s).fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.subheadline)
                    }
                    Text("由大模型生成，仅供参考，不构成医疗建议。").font(.caption2).foregroundStyle(.secondary)
                } else {
                    Button {
                        Task { await run() }
                    } label: {
                        HStack {
                            Label("用\(providerName)优化建议", systemImage: "sparkles")
                            if loading { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(loading)
                    .tourAnchor(demo && topic == .training ? "calendar.optimize" : nil)
                    if let error { Text(error).font(.caption).foregroundStyle(.red) }
                }
            }
            .task(id: context) {
                items = SuggestionOptimizer.cached(context, topic: topic)
                error = nil
            }
            .aiConsentSheet(consent)
            .id(topic == .training ? "calendar.optimize" : "calendar.optimize.\(topic)")
        }
    }

    private func run() async {
        // 引导中不联网
        guard !TutorialCenter.isActive else { return }
        guard await consent.ensure(.statistics, provider: AIProvider.current) else { return }
        loading = true
        defer { loading = false }
        do { items = try await SuggestionOptimizer.optimize(context: context, topic: topic) }
        catch { self.error = error.localizedDescription }
    }
}
