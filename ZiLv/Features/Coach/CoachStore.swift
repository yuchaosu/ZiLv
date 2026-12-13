import Foundation
import Observation

/// 智能建议的设置
enum CoachSettings {
    /// 每周自动更新一次（默认关闭）
    static let autoWeeklyKey = "coach_auto_weekly"
    /// 自动更新使用的时段
    static let autoPeriodKey = "coach_auto_period"
    /// 发送经期阶段（默认关闭，只发送聚合后的阶段信息）
    static let includeCycleKey = "coach_include_cycle"
    /// 在其他页面显示智能建议（默认开启；关闭后各页面只显示规则建议）
    static let showInAppKey = "coach_show_in_app"
    /// 页面上次选择的时段
    static let periodKey = "coach_period"

    static var showInApp: Bool { UserDefaults.standard.object(forKey: showInAppKey) as? Bool ?? true }
    static var autoPeriod: CoachPeriod { CoachPeriod(rawValue: UserDefaults.standard.string(forKey: autoPeriodKey) ?? "") ?? .month }
    /// 「智能分析」按钮使用的时段（智能建议详情页上次选的时段，默认近一月）
    static var period: CoachPeriod { CoachPeriod(rawValue: UserDefaults.standard.string(forKey: periodKey) ?? "") ?? .month }

    #if DEBUG
    /// 调试截图：`-coachStub YES` 或 `-debugScreen coach…` 时用内存里的假分析结果（不读写真实数据、不联网）
    static var debugStub: Bool {
        UserDefaults.standard.bool(forKey: "coachStub") || (UserDefaults.standard.string(forKey: "debugScreen")?.hasPrefix("coach") ?? false)
    }
    #endif

    /// 智能建议自己选的服务商（和拍照识别用的「AI 设置 → 服务商」分开）
    static let providerKey = "coach_provider"

    /// 选服务商的规则：选过且还有 Key → 用它；否则「AI 设置」当前服务商有 Key → 用它；否则第一个有 Key 的；都没有 → nil
    static func resolveProvider(saved: AIProvider?, current: AIProvider, configured: [AIProvider]) -> AIProvider? {
        if let saved, configured.contains(saved) { return saved }
        if configured.contains(current) { return current }
        return configured.first
    }

    /// 智能建议实际使用的服务商（没有任何 Key 时为 nil）
    static var provider: AIProvider? {
        #if DEBUG
        if debugStub { return .kimi }
        #endif
        return resolveProvider(saved: AIProvider(rawValue: UserDefaults.standard.string(forKey: providerKey) ?? ""),
                               current: .current, configured: AIProvider.configured)
    }

    /// 可选的服务商（只列出已保存 Key 的）
    static var providerChoices: [AIProvider] {
        #if DEBUG
        if debugStub { return [.kimi, .deepseek] }
        #endif
        return AIProvider.configured
    }

    /// 已配置大模型服务商（调试假数据模式也算）
    static var isConfigured: Bool { provider != nil }
}

/// 持久化的全部状态（Application Support/Coach/coach.json，只在本机）
struct CoachState: Codable, Equatable {
    var results: [CoachPeriod: CoachResult] = [:]
    var memory: [CoachMemoryItem] = []
    var nextMemoryID = 1
    var surfaces: [CoachSurface: SurfaceAdvice] = [:]
}

@Observable
final class CoachStore {
    static let maxActiveMemory = 40
    static let maxStoredMemory = 120
    static let defaultURL: URL = URL.applicationSupportDirectory.appending(path: "Coach/coach.json")
    static let shared: CoachStore = {
        #if DEBUG
        if CoachSettings.debugStub { return CoachStub.store() }
        #endif
        return CoachStore(url: defaultURL)
    }()

    private(set) var state: CoachState
    /// nil = 只在内存里（测试、调试页）
    private let url: URL?

    init(url: URL?, state: CoachState? = nil) {
        self.url = url
        if let state { self.state = state }
        else if let url, let data = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(CoachState.self, from: data) { self.state = s }
        else { self.state = CoachState() }
    }

    private func save() {
        guard let url else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(state).write(to: url, options: [.atomic, .completeFileProtection])
    }

    func result(for p: CoachPeriod) -> CoachResult? { state.results[p] }

    /// 初始化：清空分析结果和记忆（文件由 AppReset 删除；这里也删一次，防止内存里的旧状态写回）
    func resetAll() {
        state = CoachState()
        if let url { try? FileManager.default.removeItem(at: url) }
    }

    var activeMemory: [CoachMemoryItem] { state.memory.filter { $0.isActive() } }

    // MARK: 应用一次分析

    /// 保存结果、更新各页面建议（no_change = 回到规则建议）、执行记忆操作
    @discardableResult
    func apply(_ r: CoachResponse, period: CoachPeriod, provider: String, model: String, snapshotHash: String,
               now: Date = .now) -> CoachResult {
        // 保留用户对同一标题建议的反馈
        let old = state.results[period]?.allItems ?? []
        func carry(_ items: [CoachItem]) -> [CoachItem] {
            items.map { i in
                var i = i
                if let o = old.first(where: { $0.title == i.title && $0.feedback != nil }) {
                    i.feedback = o.feedback; i.feedbackReason = o.feedbackReason; i.feedbackMemoryID = o.feedbackMemoryID
                }
                return i
            }
        }
        let result = CoachResult(period: period, createdAt: now, provider: provider, model: model, snapshotHash: snapshotHash,
                                 summary: r.summary, training: carry(r.training), diet: carry(r.diet))
        state.results[period] = result
        for s in CoachSurface.allCases {
            let text = r.surfaces[s] ?? nil
            state.surfaces[s] = SurfaceAdvice(text: text, updatedAt: now, period: period)
        }
        applyMemoryOps(r.memoryOps, period: period, now: now, persist: false)
        save()
        return result
    }

    /// 执行模型返回的记忆操作：未知 ID 忽略；用户反馈产生的条目模型不能改写，只能标记解决；活跃条目最多 40 条
    func applyMemoryOps(_ ops: [CoachMemoryOp], period: CoachPeriod?, now: Date = .now, persist: Bool = true) {
        for op in ops {
            switch op {
            case let .add(text, kind, surfaces, evidence, confidence, expires):
                let t = String(text.prefix(120))
                // 同样内容的活跃条目不重复添加
                if let i = state.memory.firstIndex(where: { $0.isActive(now: now) && $0.text == t }) {
                    state.memory[i].updatedAt = now
                    continue
                }
                state.memory.append(CoachMemoryItem(
                    id: "m\(state.nextMemoryID)", text: t, kind: kind, surfaces: surfaces.isEmpty ? [.general] : surfaces,
                    evidence: String(evidence.prefix(160)), confidence: confidence, createdAt: now, updatedAt: now,
                    expiresAt: expires.flatMap { $0 > 0 ? now.addingTimeInterval(Double(min($0, 365)) * 86400) : nil },
                    status: .active, sourcePeriod: period))
                state.nextMemoryID += 1
            case let .update(id, text, evidence, surfaces, confidence, expires):
                guard let i = state.memory.firstIndex(where: { $0.id == id && $0.status == .active }),
                      !state.memory[i].fromUser else { continue }
                if let text, !text.isEmpty { state.memory[i].text = String(text.prefix(120)) }
                if let evidence { state.memory[i].evidence = String(evidence.prefix(160)) }
                if let surfaces, !surfaces.isEmpty { state.memory[i].surfaces = surfaces }
                if let confidence { state.memory[i].confidence = confidence }
                if let expires, expires > 0 { state.memory[i].expiresAt = now.addingTimeInterval(Double(min(expires, 365)) * 86400) }
                state.memory[i].updatedAt = now
                if let period { state.memory[i].sourcePeriod = period }
            case let .resolve(id, reason):
                guard let i = state.memory.firstIndex(where: { $0.id == id && $0.status == .active }) else { continue }
                state.memory[i].status = .resolved
                state.memory[i].resolvedReason = reason
                state.memory[i].updatedAt = now
            case .keep(let id):
                if let i = state.memory.firstIndex(where: { $0.id == id && $0.status == .active }) { state.memory[i].updatedAt = now }
            }
        }
        enforceCaps(now: now)
        if persist { save() }
    }

    /// 活跃条目超过上限：先淘汰模型产生的、置信度低的、最久没更新的；总条数超过上限时删掉最旧的已解决条目
    private func enforceCaps(now: Date) {
        let active = state.memory.enumerated().filter { $0.element.isActive(now: now) }
        if active.count > Self.maxActiveMemory {
            let victims = active.sorted { a, b in
                let x = a.element, y = b.element
                if x.fromUser != y.fromUser { return !x.fromUser }
                if x.confidence != y.confidence { return x.confidence.rank > y.confidence.rank }
                return x.updatedAt < y.updatedAt
            }.prefix(active.count - Self.maxActiveMemory)
            for v in victims {
                state.memory[v.offset].status = .resolved
                state.memory[v.offset].resolvedReason = "超出记忆上限"
            }
        }
        if state.memory.count > Self.maxStoredMemory {
            let removable = state.memory.filter { !$0.isActive(now: now) }.sorted { $0.updatedAt < $1.updatedAt }
                .prefix(state.memory.count - Self.maxStoredMemory).map(\.id)
            state.memory.removeAll { removable.contains($0.id) }
        }
    }

    // MARK: 用户反馈

    /// 👍 / 👎：写在建议上，同时记成一条偏好 / 限制记忆，下次分析时发送给模型
    func setFeedback(_ fb: CoachFeedback?, reason: String? = nil, itemID: UUID, period: CoachPeriod, now: Date = .now) {
        guard var r = state.results[period] else { return }
        func update(_ items: inout [CoachItem]) -> Bool {
            guard let i = items.firstIndex(where: { $0.id == itemID }) else { return false }
            // 先撤掉这条建议之前的反馈记忆
            if let mid = items[i].feedbackMemoryID { state.memory.removeAll { $0.id == mid } }
            items[i].feedback = fb
            items[i].feedbackReason = fb == .notApplicable ? reason : nil
            items[i].feedbackMemoryID = nil
            if let fb {
                let it = items[i]
                let text = fb == .useful
                    ? "用户觉得这条建议有用：「\(it.title)」"
                    : "用户认为「\(it.title)」不适用" + (reason.map { "（\($0)）" } ?? "")
                let id = "m\(state.nextMemoryID)"
                state.nextMemoryID += 1
                state.memory.append(CoachMemoryItem(
                    id: id, text: text, kind: fb == .useful ? .preference : .constraint, surfaces: it.targets,
                    evidence: String(it.advice.prefix(80)), confidence: .high, createdAt: now, updatedAt: now,
                    expiresAt: nil, status: .active, sourcePeriod: nil, fromUser: true))
                items[i].feedbackMemoryID = id
            }
            return true
        }
        if !update(&r.training) { _ = update(&r.diet) }
        state.results[period] = r
        enforceCaps(now: now)
        save()
    }

    /// 不知道建议属于哪个时段时（页面建议框里长按）：在所有时段里找
    func setFeedback(_ fb: CoachFeedback?, reason: String? = nil, itemID: UUID, now: Date = .now) {
        guard let p = state.results.first(where: { $0.value.allItems.contains { $0.id == itemID } })?.key else { return }
        setFeedback(fb, reason: reason, itemID: itemID, period: p, now: now)
    }

    /// 页面建议框里长按一句智能建议：有用 / 不适用（原因）/ 撤销。都会记进教练记忆，下次分析时发送给模型
    func setFeedback(_ fb: CoachFeedback?, reason: String? = nil, line: CoachLine, now: Date = .now) {
        let short = String(line.text.prefix(40))
        switch line.source {
        case .item(let id):
            setFeedback(fb, reason: reason, itemID: id, now: now)
        case .surface(let s):
            guard var a = state.surfaces[s] else { return }
            if let mid = a.feedbackMemoryID { state.memory.removeAll { $0.id == mid } }
            a.feedback = fb
            a.feedbackReason = fb == .notApplicable ? reason : nil
            a.feedbackMemoryID = fb.map { addUserMemory(fb: $0, text: short, reason: reason, surfaces: [s], now: now) }
            state.surfaces[s] = a
            enforceCaps(now: now)
            save()
        case .memory(let id):
            guard let fb else { return }
            if let i = state.memory.firstIndex(where: { $0.id == id && $0.status == .active }) {
                if fb == .notApplicable {
                    state.memory[i].status = .resolved
                    state.memory[i].resolvedReason = "用户认为不适用" + (reason.map { "（\($0)）" } ?? "")
                }
                state.memory[i].updatedAt = now
                _ = addUserMemory(fb: fb, text: short, reason: reason, surfaces: state.memory[i].surfaces, now: now)
            }
            enforceCaps(now: now)
            save()
        }
    }

    /// 记一条用户反馈（同样内容的活跃条目不重复添加），返回条目 ID
    private func addUserMemory(fb: CoachFeedback, text: String, reason: String?, surfaces: [CoachSurface], now: Date) -> String {
        let t = fb == .useful ? "用户觉得这条建议有用：「\(text)」" : "用户认为「\(text)」不适用" + (reason.map { "（\($0)）" } ?? "")
        if let i = state.memory.firstIndex(where: { $0.isActive(now: now) && $0.text == t }) {
            state.memory[i].updatedAt = now
            return state.memory[i].id
        }
        let id = "m\(state.nextMemoryID)"
        state.nextMemoryID += 1
        state.memory.append(CoachMemoryItem(
            id: id, text: t, kind: fb == .useful ? .preference : .constraint, surfaces: surfaces.isEmpty ? [.general] : surfaces,
            evidence: "", confidence: .high, createdAt: now, updatedAt: now,
            expiresAt: nil, status: .active, sourcePeriod: nil, fromUser: true))
        return id
    }

    // MARK: 记忆管理（教练记忆页）

    func editMemory(id: String, text: String, now: Date = .now) {
        guard let i = state.memory.firstIndex(where: { $0.id == id }) else { return }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // 空的或没改（点开再点「保存」）：不动，免得把模型记的内容标成「你的反馈」
        guard !t.isEmpty, String(t.prefix(120)) != state.memory[i].text else { return }
        state.memory[i].text = String(t.prefix(120))
        state.memory[i].updatedAt = now
        // 用户改过的内容按用户的说法为准，模型不再改写
        state.memory[i].fromUser = true
        save()
    }

    func resolveMemory(id: String, now: Date = .now) {
        applyMemoryOps([.resolve(id: id, reason: "用户标记已解决")], period: nil, now: now)
    }

    func reactivateMemory(id: String, now: Date = .now) {
        guard let i = state.memory.firstIndex(where: { $0.id == id }) else { return }
        state.memory[i].status = .active
        state.memory[i].resolvedReason = nil
        state.memory[i].updatedAt = now
        enforceCaps(now: now)
        save()
    }

    /// 删除：标记为 dismissed（不再显示、不再发送）
    func dismissMemory(id: String, now: Date = .now) {
        guard let i = state.memory.firstIndex(where: { $0.id == id }) else { return }
        state.memory[i].status = .dismissed
        state.memory[i].updatedAt = now
        save()
    }

    func clearMemory() {
        state.memory.removeAll()
        for p in Array(state.results.keys) {
            guard var r = state.results[p] else { continue }
            for i in r.training.indices { r.training[i].feedbackMemoryID = nil }
            for i in r.diet.indices { r.diet[i].feedbackMemoryID = nil }
            state.results[p] = r
        }
        save()
    }

    /// 清掉所有分析结果和记忆（调试 / 测试用）
    func reset() {
        state = CoachState()
        save()
    }

    // MARK: 发给模型的记忆（精简）

    struct MemoryPayload: Codable, Equatable {
        var id: String
        var kind: String
        var text: String
        var surfaces: [String]
        var evidence: String?
        var confidence: String
        var ageDays: Int
        var fromUser: Bool?
    }

    /// 活跃的记忆（不含已解决、已删除、已过期），最近更新的在前
    func memoryPayload(now: Date = .now) -> [MemoryPayload] {
        state.memory.filter { $0.isActive(now: now) }
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(Self.maxActiveMemory)
            .map { m in
                MemoryPayload(id: m.id, kind: m.kind.rawValue, text: m.text, surfaces: m.surfaces.map(\.rawValue),
                              evidence: m.evidence.isEmpty ? nil : m.evidence, confidence: m.confidence.rawValue,
                              ageDays: max(0, Calendar.current.dateComponents([.day], from: m.createdAt, to: now).day ?? 0),
                              fromUser: m.fromUser ? true : nil)
            }
    }
}

// MARK: - 给其他页面用的接口

/// 其他页面读取智能建议。都可能返回 nil：调用方保持自己的规则建议文字。
///
/// ```swift
/// if let s = CoachAdvice.text(for: .today) { Text(s) } else { Text(ruleBasedTip) }
/// ```
enum CoachAdvice {
    /// 超过这么多天的结果不再显示
    static let maxAgeDays = 30

    private static func fresh(_ d: Date, now: Date) -> Bool { now.timeIntervalSince(d) < Double(maxAgeDays) * 86400 }

    /// 这个页面的最新一句建议；没有分析过、模型认为不需要更新（no_change）、结果过期或用户关闭时为 nil
    static func text(for surface: CoachSurface, store: CoachStore = .shared, now: Date = .now) -> String? {
        guard CoachSettings.showInApp, let a = store.state.surfaces[surface], let t = a.text, fresh(a.updatedAt, now: now),
              a.feedback != .notApplicable else { return nil }
        return t
    }

    /// 把有氧的通用时长提示接到智能建议（强度说明等其余提示保持内置文字）
    static func installPlanHints() {
        PlanHints.override = { key in
            if case .duration(.cardio) = key { return CoachAdvice.text(for: .cardio) }
            return nil
        }
    }

    /// 这个页面要放进原有建议框的智能建议（0 或 1 句）
    static func lines(for surface: CoachSurface, store: CoachStore = .shared, now: Date = .now) -> [CoachLine] {
        guard let t = text(for: surface, store: store, now: now) else { return [] }
        return [CoachLine(source: .surface(surface), text: t, feedback: store.state.surfaces[surface]?.feedback)]
    }

    /// 把智能建议放在规则建议前面；没有智能建议时原样返回规则建议
    static func merged(rules: [String], coach: [CoachLine]) -> [AdviceLine] {
        coach.map { AdviceLine(text: $0.text, coach: $0) } + rules.map { AdviceLine(text: $0) }
    }

    static func merged(rules: [String], surface: CoachSurface, store: CoachStore = .shared, now: Date = .now) -> [AdviceLine] {
        merged(rules: rules, coach: lines(for: surface, store: store, now: now))
    }

    /// 训练中某个动作的智能建议：提到这个动作的页面建议、建议条目和教练记忆（最多 3 句）
    static func exerciseLines(_ name: String, store: CoachStore = .shared, now: Date = .now) -> [CoachLine] {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return [] }
        let s = CoachSurface.workoutExercise
        var out = lines(for: s, store: store, now: now).filter { $0.text.contains(name) }
        out += (items(for: s, store: store, now: now) ?? [])
            .filter { $0.title.contains(name) || $0.advice.contains(name) }
            .map { CoachLine(source: .item($0.id), text: $0.advice, feedback: $0.feedback) }
        out += memory(for: s, store: store, now: now).filter { $0.text.contains(name) }
            .map { CoachLine(source: .memory($0.id), text: $0.text) }
        var seen = Set<String>()
        return Array(out.filter { seen.insert($0.text).inserted }.prefix(3))
    }

    /// 适用于这个页面的建议条目（最近的分析结果里，按优先级排序；用户点过「不适用」的不返回）；没有则为 nil
    static func items(for surface: CoachSurface, store: CoachStore = .shared, now: Date = .now) -> [CoachItem]? {
        guard CoachSettings.showInApp else { return nil }
        var seen = Set<String>()
        let list = store.state.results.values.filter { fresh($0.createdAt, now: now) }
            .sorted { $0.createdAt > $1.createdAt }
            .flatMap(\.allItems)
            .filter { seen.insert($0.title).inserted }   // 同标题只看最近一次分析的那条
            .filter { $0.targets.contains(surface) && $0.feedback != .notApplicable }
            .sorted { $0.priority.rank < $1.priority.rank }
        return list.isEmpty ? nil : list
    }

    /// 与这个页面相关的活跃记忆（例如训练中显示「深蹲已停滞 4 周」）
    static func memory(for surface: CoachSurface, store: CoachStore = .shared, now: Date = .now) -> [CoachMemoryItem] {
        guard CoachSettings.showInApp else { return [] }
        return store.state.memory.filter { $0.isActive(now: now) && !$0.fromUser && $0.surfaces.contains(surface) }
    }
}
