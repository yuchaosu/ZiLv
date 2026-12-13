import SwiftUI
import SwiftData

/// 智能建议：选时段 → 发送统计摘要和教练记忆给大模型 → 训练 / 饮食建议（可反馈）
struct CoachView: View {
    var store: CoachStore = .shared
    /// 调试页：没有 Key 也显示，并用假的模型回答
    var forceConfigured = false
    var send: CoachService.Sender = CoachService.liveSender

    @Environment(\.modelContext) private var context
    @Query private var profiles: [UserProfile]
    @AppStorage(CoachSettings.periodKey) private var periodRaw = CoachPeriod.month.rawValue
    @AppStorage(CoachSettings.autoWeeklyKey) private var autoWeekly = false
    @AppStorage(CoachSettings.includeCycleKey) private var includeCycle = false
    @AppStorage(CoachSettings.showInAppKey) private var showInApp = true
    @State private var loading = false
    @State private var error: String?
    @State private var snapshot: CoachSnapshot?

    private var period: CoachPeriod { CoachPeriod(rawValue: periodRaw) ?? .month }
    private var configured: Bool { forceConfigured || FoodAIAnalyzer.isConfigured }
    private var profile: UserProfile? { profiles.first }

    var body: some View {
        Group {
            if configured {
                content
            } else {
                List {
                    ContentUnavailableView {
                        Label("先在 AI 设置里配置服务商", systemImage: "sparkles")
                    } description: {
                        Text("智能建议会把训练、饮食、体重的统计摘要发送给你选择的大模型服务商，需要先填写 API Key。")
                    }
                    NavigationLink { AISettingsView() } label: { Label("AI 设置", systemImage: "gearshape") }
                }
            }
        }
        .navigationTitle("智能建议")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var content: some View {
        let result = store.result(for: period)
        return List {
            Section {
                Picker("时段", selection: $periodRaw) {
                    ForEach(CoachPeriod.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            Section {
                if let result {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(Self.ageText(result, now: .now))
                            .font(.caption).foregroundStyle(.secondary)
                        if !result.summary.isEmpty { Text(result.summary).font(.subheadline) }
                        if let snapshot, snapshot.hash == result.snapshotHash {
                            Text("数据和上次分析时一样，不需要重新分析。").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Button {
                    Task { await run() }
                } label: {
                    HStack {
                        Label(result == nil ? "开始分析" : "重新分析", systemImage: "sparkles")
                        if loading { Spacer(); ProgressView() }
                    }
                }
                .disabled(loading || profile == nil)
                .accessibilityIdentifier("coach-run")
                if let error {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(error).font(.caption).foregroundStyle(.red)
                        Button("重试") { Task { await run() } }.font(.caption)
                    }
                }
            }

            if let result {
                itemSection("训练", items: result.training)
                itemSection("饮食", items: result.diet)
            }

            Section {
                NavigationLink { CoachMemoryView(store: store) } label: {
                    LabeledContent { Text("\(store.activeMemory.count) 条") } label: {
                        Label("教练记忆", systemImage: "brain")
                    }
                }
                Toggle("每周自动更新一次", isOn: $autoWeekly)
                if autoWeekly {
                    Picker("自动更新的时段", selection: Binding(
                        get: { CoachSettings.autoPeriod.rawValue },
                        set: { UserDefaults.standard.set($0, forKey: CoachSettings.autoPeriodKey) })) {
                        ForEach(CoachPeriod.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                }
                Toggle("在其他页面显示智能建议", isOn: $showInApp)
                if let profile, CycleSettings.isEnabled(for: profile) {
                    Toggle("包含经期阶段", isOn: $includeCycle)
                }
            } footer: {
                Text(autoWeekly ? "打开 App 时，如果上次分析已超过 7 天，会自动发送一次。" : "默认只在点「重新分析」时发送。")
            }

            Section {
                DisclosureGroup("查看发送内容") {
                    Text(payloadText).font(.caption2.monospaced()).textSelection(.enabled)
                }
            } footer: {
                Text(privacyText)
            }
        }
        .task(id: "\(periodRaw)-\(includeCycle)") { refreshSnapshot() }
    }

    @ViewBuilder
    private func itemSection(_ title: String, items: [CoachItem]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items.sorted { $0.priority.rank < $1.priority.rank }) { item in
                    CoachItemRow(item: item) { fb, reason in
                        store.setFeedback(fb, reason: reason, itemID: item.id, period: period)
                    }
                }
            }
        }
    }

    static func ageText(_ r: CoachResult, now: Date) -> String {
        let days = Calendar.current.dateComponents([.day], from: r.createdAt.startOfDay, to: now.startOfDay).day ?? 0
        let when = days <= 0 ? "今天生成" : "\(days) 天前生成"
        return "基于\(r.period.title)的数据，\(when) · \(r.provider)\(r.model.isEmpty ? "" : "（\(r.model)）")"
    }

    private var privacyText: String {
        let p = AIProvider.current
        return "点「重新分析」时发送给\(p.shortName)（\(p.savedModel)）：\(period.title)的统计摘要（训练次数与天数、各部位每周组数和容量、动作库中主要动作的估算 1RM 趋势、有氧时长、日均热量与蛋白质执行率、三大营养素占比、体重 / 体脂 / 围度趋势），年龄段、性别、身高、目的、训练经验\(includeCycle ? "、经期阶段统计" : "")，以及教练记忆（含你的反馈）。不发送姓名、照片、备注、食物名称、自建动作名称、具体日期和位置。分析结果和教练记忆只保存在本机。"
    }

    private var payloadText: String {
        guard let snapshot else { return "（没有数据）" }
        return CoachService.userMessage(snapshot: snapshot, memory: store.memoryPayload())
    }

    private func inputs() -> CoachInputs? {
        guard let profile else { return nil }
        return CoachInputs.load(context, profile: profile, includeCycle: includeCycle)
    }

    private func refreshSnapshot() {
        snapshot = inputs().map { CoachAggregator.snapshot(period, inputs: $0) }
    }

    private func run() async {
        guard let i = inputs() else { return }
        loading = true
        error = nil
        defer { loading = false }
        do {
            _ = try await CoachService.analyze(period, inputs: i, store: store, send: send)
            refreshSnapshot()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// 一条建议：标题、做法、依据，以及「有用 / 不适用」反馈
struct CoachItemRow: View {
    let item: CoachItem
    var onFeedback: (CoachFeedback?, String?) -> Void

    static let reasons = ["不想被提醒", "数据不准", "已经在做", "不适合我"]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(item.priority.title)
                    .font(.caption2.bold())
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(color.opacity(0.15), in: Capsule())
                    .foregroundStyle(color)
                Text(item.title).font(.subheadline.bold())
                Spacer()
                Text("\(item.area) · \(item.horizon.title)").font(.caption2).foregroundStyle(.secondary)
            }
            Text(item.advice).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            if !item.evidence.isEmpty {
                Text("依据：\(item.evidence)").font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 14) {
                Text(item.targets.map(\.title).joined(separator: " · ")).font(.caption2).foregroundStyle(.tertiary)
                Spacer()
                Button {
                    onFeedback(item.feedback == .useful ? nil : .useful, nil)
                } label: {
                    Label("有用", systemImage: item.feedback == .useful ? "hand.thumbsup.fill" : "hand.thumbsup")
                }
                Menu {
                    ForEach(Self.reasons, id: \.self) { r in
                        Button(r) { onFeedback(.notApplicable, r) }
                    }
                    if item.feedback == .notApplicable {
                        Button("撤销反馈", role: .destructive) { onFeedback(nil, nil) }
                    }
                } label: {
                    Label(item.feedback == .notApplicable ? (item.feedbackReason ?? "不适用") : "不适用",
                          systemImage: item.feedback == .notApplicable ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                }
            }
            .font(.caption)
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 2)
        .opacity(item.feedback == .notApplicable ? 0.55 : 1)
    }

    private var color: Color {
        switch item.priority {
        case .high: return .red
        case .medium: return .purple
        case .low: return .secondary
        }
    }
}

/// 教练记忆：模型记下的长期认识和你的反馈，可以修改、删除、标记已解决
struct CoachMemoryView: View {
    var store: CoachStore = .shared
    @State private var editing: CoachMemoryItem?
    @State private var draft = ""
    @State private var confirmClear = false

    var body: some View {
        let active = store.activeMemory
        let resolved = store.state.memory.filter { $0.status == .resolved || ($0.status == .active && !$0.isActive()) }
        List {
            if active.isEmpty {
                Text("还没有记忆。每次分析后，模型记下的长期规律和你对建议的反馈会出现在这里。")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(CoachMemoryKind.allCases, id: \.self) { kind in
                let list = active.filter { $0.kind == kind }.sorted { $0.updatedAt > $1.updatedAt }
                if !list.isEmpty {
                    Section(kind.title) {
                        ForEach(list) { m in
                            row(m)
                                .contentShape(Rectangle())
                                .onTapGesture { draft = m.text; editing = m }
                                .swipeActions {
                                    Button("删除", role: .destructive) { store.dismissMemory(id: m.id) }
                                    Button("已解决") { store.resolveMemory(id: m.id) }.tint(.green)
                                }
                        }
                    }
                }
            }
            if !resolved.isEmpty {
                Section("已解决 / 已过期") {
                    ForEach(resolved) { m in
                        row(m).foregroundStyle(.secondary)
                            .swipeActions {
                                Button("删除", role: .destructive) { store.dismissMemory(id: m.id) }
                                Button("恢复") { store.reactivateMemory(id: m.id) }.tint(.purple)
                            }
                    }
                }
            }
            Section {
                Button("清空记忆", role: .destructive) { confirmClear = true }
                    .disabled(store.state.memory.isEmpty)
            } footer: {
                Text("记忆只保存在本机。分析时会把活跃的记忆（不含已解决和删除的）一起发送给所选服务商，让建议前后连贯。点按一条可以修改，左滑可以删除或标记已解决。")
            }
        }
        .navigationTitle("教练记忆")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("清空全部教练记忆？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清空", role: .destructive) { store.clearMemory() }
        } message: {
            Text("包括你对建议的反馈。之后的分析会从头开始积累。")
        }
        .alert("修改记忆", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("内容", text: $draft)
            Button("取消", role: .cancel) { editing = nil }
            Button("保存") {
                if let m = editing { store.editMemory(id: m.id, text: draft) }
                editing = nil
            }
        }
    }

    private func row(_ m: CoachMemoryItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(m.text).font(.subheadline)
            if !m.evidence.isEmpty {
                Text("依据：\(m.evidence)").font(.caption).foregroundStyle(.secondary).lineLimit(3)
            }
            Text(meta(m)).font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }

    private func meta(_ m: CoachMemoryItem) -> String {
        var parts = [m.fromUser ? "你的反馈" : (m.sourcePeriod.map { "来自\($0.title)分析" } ?? "模型")]
        parts.append("更新于 " + m.updatedAt.formatted(.dateTime.month().day().locale(Locale(identifier: "zh_CN"))))
        if let e = m.expiresAt { parts.append("到 " + e.formatted(.dateTime.month().day().locale(Locale(identifier: "zh_CN"))) + " 过期") }
        if let r = m.resolvedReason, !r.isEmpty { parts.append(r) }
        parts.append(m.surfaces.map(\.title).joined(separator: "、"))
        return parts.joined(separator: " · ")
    }
}

#if DEBUG
/// 调试页 `-debugScreen coach` 用的假回答（不联网）
enum CoachStub {
    static let response = #"""
    {"summary": "近一月平均每周练 3.2 天，接近计划；卧推稳定进步，深蹲 4 周没有提高；蛋白质只有目标的八成。",
     "training": [
       {"area": "腿", "title": "深蹲停滞，换个刺激", "advice": "接下来两周深蹲改为 5×5、每组留 2 次余力，另加一组暂停深蹲；第三周再测一次。", "evidence": "深蹲估算 1RM 连续 4 周 100 kg，期间练了 6 次", "priority": "high", "horizon": "short", "targets": ["plan", "workoutExercise"]},
       {"area": "背", "title": "背部组数偏少", "advice": "每周背部正式组数只有胸的一半，可以在推日后加 3 组划船或引体。", "evidence": "背 6.5 组/周，胸 13 组/周", "priority": "medium", "horizon": "long", "targets": ["plan"]},
       {"area": "有氧", "title": "保持有氧", "advice": "每周 2 次、每次 30 分钟的有氧已经够用，继续保持即可。", "evidence": "有氧 8 次，共 245 分钟", "priority": "low", "horizon": "long", "targets": ["cardio"]}
     ],
     "diet": [
       {"area": "蛋白质", "title": "蛋白质再多一点", "advice": "早餐加两个鸡蛋或一杯牛奶，晚餐的瘦肉多半份，基本就能补上差距。", "evidence": "蛋白质 1.3 g/kg，目标 1.6 g/kg；达标天数 35%", "priority": "high", "horizon": "short", "targets": ["diet", "today"]},
       {"area": "记录", "title": "周末记录不完整", "advice": "周末常常只记一餐，热量偏低的天数可能是漏记，尽量补全。", "evidence": "记录完整度 72%", "priority": "medium", "horizon": "short", "targets": ["diet", "calendar"]}
     ],
     "surfaces": {"today": "今天记得把蛋白质吃够，早餐加个蛋。", "plan": "深蹲改 5×5 两周，再测一次。", "cardio": "no_change", "workoutExercise": "深蹲每组留 2 次余力。", "barPath": "no_change", "diet": "蛋白质比目标少约 20%，优先补足。", "dietMode": "no_change", "calendar": "no_change", "weight": "体重每周降 0.4 kg，速度合适。", "general": "no_change"},
     "memory_ops": [
       {"op": "add", "kind": "training", "text": "深蹲估算 1RM 停在 100 kg 已 4 周", "surfaces": ["plan", "workoutExercise"], "evidence": "近一月 6 次深蹲", "confidence": "high", "expires_in_days": 45},
       {"op": "add", "kind": "diet", "text": "蛋白质长期偏低（约 1.3 g/kg）", "surfaces": ["diet", "today"], "evidence": "近一月日均", "confidence": "medium"},
       {"op": "add", "kind": "preference", "text": "周末很少完整记录饮食", "surfaces": ["diet", "calendar"], "evidence": "完整度 72%", "confidence": "medium"}
     ]}
    """#

    @MainActor
    static func store() -> CoachStore {
        let s = CoachStore(url: nil)
        if let r = try? CoachParser.parse(response) {
            s.apply(r, period: .month, provider: "Kimi", model: "kimi-k3.1-pro", snapshotHash: "", now: .now.addingTimeInterval(-3 * 86400))
        }
        if let id = s.result(for: .month)?.training.last?.id {
            s.setFeedback(.useful, itemID: id, period: .month)
        }
        return s
    }

    /// 调试页（-debugScreen coach / coachmemory）
    struct Screen: View {
        var memory = false
        @State private var store = CoachStub.store()
        var body: some View {
            NavigationStack {
                if memory { CoachMemoryView(store: store) }
                else { CoachView(store: store, forceConfigured: true, send: CoachStub.sender) }
            }
        }
    }

    static let sender: CoachService.Sender = { _, _ in
        try await Task.sleep(for: .seconds(1))
        return response
    }
}
#endif

/// 各页面顶部的一句教练建议：只在大模型给这个页面写了新建议时显示（no_change / 过期 / 没配置时不显示，页面保留原来的规则建议）
struct CoachBanner: View {
    let surface: CoachSurface
    /// 放在 List 里时用行样式，放在 ScrollView 里时用卡片样式
    var inList = false
    @State private var showCoach = false

    var body: some View {
        if let text = CoachAdvice.text(for: surface) {
            Button { showCoach = true } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "wand.and.stars").foregroundStyle(Color.brand)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("智能建议").font(.caption.weight(.semibold)).foregroundStyle(Color.brand)
                        Text(text).font(.subheadline).foregroundStyle(.primary).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
                .padding(inList ? 0 : 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    if !inList { RoundedRectangle(cornerRadius: 16).fill(Color.brand.opacity(0.08)) }
                }
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $showCoach) { NavigationStack { CoachView() } }
        }
    }
}
