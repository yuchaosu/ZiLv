import SwiftUI

/// 一次待确认的同意请求
struct AIConsentRequest: Identifiable {
    let category: AIConsent.Category
    let provider: AIProvider
    let providerName: String
    var id: String { AIConsent.providerID(provider) + "|" + category.rawValue }
}

/// 在发送前询问同意：已同意直接放行；否则弹出同意页，等用户点「同意并继续」或「取消」。
/// 用法：视图里 `@State private var consent = AIConsentPrompter()`，加 `.aiConsentSheet(consent)`，
/// 发送前 `guard await consent.ensure(.photo, provider: p) else { return }`。
@MainActor @Observable
final class AIConsentPrompter {
    var pending: AIConsentRequest?
    @ObservationIgnored private var continuation: CheckedContinuation<Bool, Never>?

    func ensure(_ category: AIConsent.Category, provider: AIProvider) async -> Bool {
        if AIConsent.isGranted(category, provider: provider) { return true }
        resolve(false)   // 上一个没回答的请求按取消处理
        return await withCheckedContinuation { c in
            continuation = c
            pending = AIConsentRequest(category: category, provider: provider, providerName: AIConsent.providerName(provider))
        }
    }

    func resolve(_ agreed: Bool) {
        // 引导中只演示，不记同意
        if agreed, !TutorialCenter.isActive, let r = pending { AIConsent.grant(r.category, provider: r.provider) }
        pending = nil
        continuation?.resume(returning: agreed)
        continuation = nil
    }
}

extension AIConsentPrompter {
    /// 智能分析：发给智能建议选的服务商（调试假数据模式不联网，不用询问）
    func ensureCoach() async -> Bool {
        #if DEBUG
        if CoachSettings.debugStub { return true }
        #endif
        guard let p = CoachSettings.provider else { return true }   // 没有服务商时由 CoachService 报「未配置」
        return await ensure(.statistics, provider: p)
    }
}

extension View {
    func aiConsentSheet(_ prompter: AIConsentPrompter) -> some View {
        modifier(AIConsentSheetModifier(prompter: prompter))
    }
}

private struct AIConsentSheetModifier: ViewModifier {
    @Bindable var prompter: AIConsentPrompter

    func body(content: Content) -> some View {
        content.sheet(item: $prompter.pending, onDismiss: { prompter.resolve(false) }) { r in
            AIConsentSheet(request: r) { prompter.resolve($0) }
                .interactiveDismissDisabled()
        }
    }
}

/// 数据共享同意页
struct AIConsentSheet: View {
    let request: AIConsentRequest
    var onAnswer: (Bool) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label {
                        Text("「\(request.category.title)」需要把数据发送给第三方 AI 服务商 **\(request.providerName)** 处理。发送前需要你的同意。")
                    } icon: {
                        Image(systemName: "hand.raised.fill").foregroundStyle(.tint)
                    }
                }
                Section("会发送的内容") {
                    Text(request.category.sentData)
                    Text(request.category.notSent).foregroundStyle(.secondary)
                }
                .font(.subheadline)
                Section("发送给谁") {
                    Text("\(request.providerName)：使用你在「AI 设置」里填写的你自己的 API Key，从手机直接发送到该服务商的接口，不经过本 App 开发者的任何服务器。")
                    Text("数据到达服务商后适用 \(request.providerName) 自己的隐私政策和服务条款（包括是否保存、保存多久、是否用于训练），请在其官网查看。")
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
                Section {
                    Text("同意只对这个服务商和这类数据有效；换服务商时会再次询问。可以随时在「我的 → AI 设置 → 已同意的数据共享」里撤销。不同意时不会发送任何内容，其他功能照常使用。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("发送数据给 AI 服务商")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    Button { onAnswer(true) } label: {
                        Text("同意并继续").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tourAnchor("aiConsent.agree")
                    Button("取消") { onAnswer(false) }
                        .tourAnchor("aiConsent.cancel")
                }
                .padding()
                .background(.bar)
            }
        }
        .tourScreen("aiConsent")
    }
}

/// AI 设置里的「已同意的数据共享」：逐条撤销
struct AIConsentListSection: View {
    @State private var grants = AIConsent.grants()

    var body: some View {
        Section {
            if grants.isEmpty {
                Text("还没有同意向任何服务商发送数据").foregroundStyle(.secondary)
                    .tourAnchor("ai.consents").id("ai.consents")
            }
            ForEach(grants) { g in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(g.providerName)
                        Text("\(g.category.title) · \(g.date.formatted(date: .abbreviated, time: .omitted)) 同意")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("撤销", role: .destructive) {
                        guard !TutorialCenter.isActive else { return }
                        AIConsent.revoke(g)
                        grants = AIConsent.grants()
                    }
                    .buttonStyle(.borderless)
                }
                .tourAnchor(g.id == grants.first?.id ? "ai.consents" : nil)
                .id(g.id == grants.first?.id ? "ai.consents" : g.id)
            }
        } header: {
            Text("已同意的数据共享")
        } footer: {
            Text("撤销后，下次使用该功能时会重新询问；没有同意的服务商和数据类别不会发送任何内容。已经发送的数据由服务商按其隐私政策处理。")
        }
        .onAppear { grants = AIConsent.grants() }
    }
}
