import Foundation
import os

// 训练进行中 iPhone ⇄ 手表的「握手确认」同步（两台设备共用，纯逻辑便于测试）
//
// - 状态：每次变化带单调递增的版本号（每场训练 uid 内）。发出方保留最新一版，对方回执确认前一直重发；
//   连续改动只发最新一版（合并）。接收方只应用比自己更新的版本，乱序到达的旧版本直接丢弃。
// - 操作（命令）：按顺序编号排队，对方确认收到某个编号前一直重发；接收方按编号去重，同一条不会执行两次。
//   状态里带上「已执行到对方的哪条操作」，本地还没被确认的操作在收到的状态上重放，旧回传不会盖掉正在改的值。
// - 没有手表（未配对 / 没装紫律）：完全不做训练同步；已配对但暂时连不上：排队，变为可连接时补发最新完整状态。

let liveSyncLog = Logger(subsystem: "com.ycsu.ZiLv", category: "LiveSync")

// MARK: - 版本号

enum LiveClock {
    /// 下一个版本号 / 操作编号：毫秒时间戳，且一定比上一个大（App 重启后计数不会从头开始被当成旧版本）
    static func next(after last: Int, now: Date = .now) -> Int {
        max(last + 1, Int(now.timeIntervalSince1970 * 1000))
    }
}

/// 接收方：每场训练只应用比当前更新的版本
struct LiveVersionGate: Equatable, Sendable {
    private(set) var uid: String?
    private(set) var applied = 0

    enum Verdict: Equatable { case apply, stale }

    /// version 为 nil = 旧版本对方没有版本号：照旧应用
    mutating func check(uid: String, version: Int?) -> Verdict {
        guard let version else { return .apply }
        if uid != self.uid {
            self.uid = uid
            applied = version
            return .apply
        }
        guard version > applied else { return .stale }
        applied = version
        return .apply
    }

    mutating func reset() { uid = nil; applied = 0 }
}

/// 发送方：最新一版状态，对方确认前一直保留（连续改动合并：只保留最新一版）
struct LiveStateOutbox: Sendable {
    private(set) var uid: String?
    private(set) var version = 0
    private(set) var acked = 0
    private(set) var data: Data?
    /// 已经结束的训练：之后再来的状态一律不发（结束后的收尾期间还会有定时刷新）
    private(set) var ended: Set<String> = []

    /// 记下新的一版：encode 用分配好的版本号编码。返回版本号；训练已结束时返回 nil
    @discardableResult
    mutating func stage(uid: String, now: Date = .now, encode: (Int) -> Data?) -> Int? {
        guard !ended.contains(uid) else { return nil }
        if uid != self.uid { self.uid = uid; acked = 0 }
        let v = LiveClock.next(after: version, now: now)
        guard let d = encode(v) else { return nil }
        version = v
        data = d
        return v
    }

    /// 对方确认收到了 version（及更早的版本）
    mutating func ack(uid: String, version v: Int) {
        guard uid == self.uid else { return }
        acked = max(acked, v)
    }

    /// 还没被确认的最新一版
    var pending: (uid: String, version: Int, data: Data)? {
        guard let uid, let data, version > acked else { return nil }
        return (uid, version, data)
    }

    mutating func clear() { uid = nil; data = nil; acked = 0 }

    /// 训练结束：清掉待发的状态，并且以后不再为它排队
    mutating func end(uid: String) {
        ended.insert(uid)
        clear()
    }
}

// MARK: - 操作队列

/// 一条带编号的操作
struct LiveCommandItem: Codable, Sendable, Equatable {
    var seq: Int
    var command: WatchLiveCommand
}

/// 一次发送的一批操作（对方确认前一直重发；对方按编号去重）
struct LiveCommandBatch: Codable, Sendable, Equatable {
    /// iPhone → 手表（操作手表上的训练）与 手表 → iPhone（操作 iPhone 上的训练）共用
    static let key = "liveCommandBatch"
    var uid: String
    var items: [LiveCommandItem]
}

/// 发送方的操作队列
struct LiveCommandQueue: Sendable {
    private(set) var uid: String?
    private(set) var items: [LiveCommandItem] = []
    private(set) var lastSeq = 0

    /// 排队一条操作，返回编号。紧挨着的、改同一组的修改合并为一条（字段合并、新值优先，换新编号）
    @discardableResult
    mutating func enqueue(_ c: WatchLiveCommand, uid: String, now: Date = .now) -> Int {
        if uid != self.uid { self.uid = uid; items = [] }
        lastSeq = LiveClock.next(after: lastSeq, now: now)
        var command = c
        if case .patchSet(let e, let i, let id?, let p) = c, let last = items.last,
           case .patchSet(_, _, let lid?, let lp) = last.command, lid == id {
            command = .patchSet(exercise: e, set: i, setID: id, patch: lp.merged(with: p))
            items.removeLast()
        }
        items.append(LiveCommandItem(seq: lastSeq, command: command))
        return lastSeq
    }

    /// 对方确认执行到 seq
    mutating func ack(uid: String, upTo seq: Int) {
        guard uid == self.uid else { return }
        items.removeAll { $0.seq <= seq }
    }

    var batch: LiveCommandBatch? {
        guard let uid, !items.isEmpty else { return nil }
        return LiveCommandBatch(uid: uid, items: items)
    }

    /// 还没被确认的操作（编号大于 seq 的）
    func unacked(after seq: Int?, uid: String) -> [WatchLiveCommand] {
        guard uid == self.uid else { return [] }
        return items.filter { $0.seq > (seq ?? 0) }.map(\.command)
    }

    mutating func clear() { uid = nil; items = [] }
}

/// 接收方：按编号去重，只执行新的
struct LiveCommandInbox: Sendable {
    private(set) var uid: String?
    private(set) var applied = 0

    mutating func accept(_ b: LiveCommandBatch) -> [WatchLiveCommand] {
        if b.uid != uid { uid = b.uid; applied = 0 }
        let fresh = b.items.filter { $0.seq > applied }.sorted { $0.seq < $1.seq }
        if let top = fresh.last?.seq { applied = top }
        if fresh.count < b.items.count {
            liveSyncLog.info("操作去重：\(b.items.count - fresh.count) 条已执行过")
        }
        return fresh.map(\.command)
    }

    /// 这场训练已执行到的编号
    func appliedSeq(uid: String) -> Int? { uid == self.uid ? applied : nil }
}

// MARK: - 只改动的字段

/// 一组里改了哪些字段（只发改动的：只改次数就只发次数，不整组覆盖）
struct WatchSetPatch: Codable, Sendable, Equatable {
    enum Field: String, Codable, Sendable, CaseIterable {
        case weight, reps, seconds, distance, kind, done, rir, right, leftDone
    }
    var fields: [Field]
    /// 字段的新值（只看 fields 里列出的）
    var value: WatchSetDTO

    init(fields: [Field], value: WatchSetDTO) {
        self.fields = Field.allCases.filter { fields.contains($0) }
        self.value = value
    }

    /// 两个版本之间改了什么；没变返回 nil
    static func diff(_ old: WatchSetDTO, _ new: WatchSetDTO) -> WatchSetPatch? {
        var f: [Field] = []
        if old.weight != new.weight || old.weightEntry != new.weightEntry || old.isFilled(.weight) != new.isFilled(.weight) { f.append(.weight) }
        if old.reps != new.reps || old.isFilled(.reps) != new.isFilled(.reps) { f.append(.reps) }
        if old.seconds != new.seconds || old.isFilled(.seconds) != new.isFilled(.seconds) { f.append(.seconds) }
        if old.distanceKm != new.distanceKm || old.isFilled(.distance) != new.isFilled(.distance) { f.append(.distance) }
        if old.kind != new.kind { f.append(.kind) }
        if old.done != new.done { f.append(.done) }
        if old.rir != new.rir { f.append(.rir) }
        if old.rightWeight != new.rightWeight || old.rightWeightEntry != new.rightWeightEntry
            || old.rightReps != new.rightReps || old.rightSeconds != new.rightSeconds { f.append(.right) }
        if old.leftDone != new.leftDone { f.append(.leftDone) }
        return f.isEmpty ? nil : WatchSetPatch(fields: f, value: new)
    }

    /// 合并：later 的字段覆盖自己的
    func merged(with later: WatchSetPatch) -> WatchSetPatch {
        var v = value
        later.apply(to: &v)
        return WatchSetPatch(fields: Array(Set(fields).union(later.fields)), value: v)
    }

    /// 只改列出的字段（其余保持接收方自己的值）
    func apply<S: PatchableSet>(to s: inout S) {
        let v = value
        for f in fields {
            switch f {
            case .weight:
                s.weight = v.weight; s.weightEntry = v.weightEntry
                if v.isFilled(.weight) { s.markFilled(.weight) }
            case .reps:
                s.reps = v.reps
                if v.isFilled(.reps) { s.markFilled(.reps) }
            case .seconds:
                s.seconds = v.seconds
                if v.isFilled(.seconds) { s.markFilled(.seconds) }
            case .distance:
                s.distanceKm = v.distanceKm
                if v.isFilled(.distance) { s.markFilled(.distance) }
            case .kind: s.kindRaw = v.kind.rawValue
            case .done: s.done = v.done
            case .rir: s.rir = v.rir
            case .right:
                s.rightWeight = v.rightWeight; s.rightWeightEntry = v.rightWeightEntry
                s.rightReps = v.rightReps; s.rightSeconds = v.rightSeconds
            case .leftDone: s.leftDone = v.leftDone
            }
        }
    }
}

/// 可以按字段修改的一组（WatchSetDTO、iPhone 的 WorkoutSet）
protocol PatchableSet: HintedSet {
    var kindRaw: String { get set }
    var done: Bool { get set }
    var rir: Int? { get set }
    var rightWeight: Double? { get set }
    var rightWeightEntry: WeightAmount? { get set }
    var rightReps: Int? { get set }
    var rightSeconds: Double? { get set }
    var leftDone: Bool? { get set }
}

extension WatchSetDTO: PatchableSet {
    var kindRaw: String {
        get { kind.rawValue }
        set { kind = WatchSetKind(rawValue: newValue) ?? kind }
    }
}

extension HintedSet {
    /// 用户清空了输入：回到「没填」，数值恢复为参考值（没有参考值为 0）
    mutating func clearFilled(_ f: SetFields) {
        var cur = filled ?? legacyFilled
        cur.remove(f)
        filled = cur
        switch f {
        case .weight: weight = hint?.weight ?? 0; weightEntry = hint?.weight == nil ? nil : hint?.weightEntry
        case .reps: reps = hint?.reps ?? 0
        case .seconds: seconds = hint?.seconds ?? 0
        case .distance: distanceKm = hint?.distanceKm ?? 0
        default: break
        }
    }

    /// 这个字段现在显示为灰色参考值（没填、有参考值）
    func showsHint(_ f: SetFields) -> Bool {
        guard !isFilled(f), let h = hint else { return false }
        switch f {
        case .weight: return h.weight != nil
        case .reps: return h.reps != nil
        case .seconds: return h.seconds != nil
        case .distance: return h.distanceKm != nil
        default: return false
        }
    }

    /// 用当前数值作参考值、标记为没填（开始训练时：计划 / 上次的数值作为灰色参考，不算用户填的）
    mutating func useValuesAsHint(_ fields: SetFields) {
        var h = hint ?? SetHint()
        if fields.contains(.weight), weight > 0 { h.weight = weight; h.weightEntry = weightEntry }
        if fields.contains(.reps), reps > 0 { h.reps = reps }
        if fields.contains(.seconds), seconds > 0 { h.seconds = seconds }
        if fields.contains(.distance), distanceKm > 0 { h.distanceKm = distanceKm }
        hint = h.isEmpty ? nil : h
        filled = []
    }
}

// MARK: - 本地先显示（乐观更新）

/// 还没被对方确认的操作在收到的状态上重放（只处理改数值的操作；结构调整等对方回传）
enum LiveCommandReplay {
    static func apply(_ c: WatchLiveCommand, to ex: inout [WatchFinishedExercise], current: Int? = nil, currentSet: Int? = nil) {
        switch c {
        case .patchSet(let e, let i, let id, let p):
            guard let (ei, si) = locate(e, i, id, in: ex) else { return }
            p.apply(to: &ex[ei].sets[si])
        case .editRemaining(let e, let w, let r, let entry, let from):
            guard ex.indices.contains(e) else { return }
            let start = RemainingSets.start(from: from, sets: ex[e].sets.map(\.done), current: e == current ? currentSet : nil)
            for j in RemainingSets.indices(from: start, done: ex[e].sets.map(\.done)) {
                if ex[e].recordType == .weightReps { ex[e].sets[j].setWeight(kg: max(0, w), entry: entry); ex[e].sets[j].markFilled(.weight) }
                ex[e].sets[j].reps = max(0, r); ex[e].sets[j].markFilled(.reps)
            }
        case .syncTraining(let list, _, _):
            ex = list
        default:
            break
        }
    }

    /// 找到要改的那一组：先按组的 id（对方调整过顺序也能找到），再按下标
    static func locate(_ e: Int, _ i: Int, _ id: UUID?, in ex: [WatchFinishedExercise]) -> (Int, Int)? {
        if let id {
            for x in ex.indices { if let j = ex[x].sets.firstIndex(where: { $0.id == id }) { return (x, j) } }
            return nil
        }
        guard ex.indices.contains(e), ex[e].sets.indices.contains(i) else { return nil }
        return (e, i)
    }
}

// MARK: - 「剩余组」

/// 一键修改的范围：从当前组到最后一组，跳过已完成的组（手表、iPhone 共用）
enum RemainingSets {
    /// 起始组：命令里带了就用；没有（旧版本）按当前组；不是当前动作按第一个没做的组
    static func start(from: Int?, sets done: [Bool], current: Int?) -> Int {
        if let from { return max(0, from) }
        if let current { return max(0, current) }
        return done.firstIndex(of: false) ?? done.count
    }

    static func indices(from start: Int, done: [Bool]) -> [Int] {
        guard start < done.count else { return [] }
        return (max(0, start)..<done.count).filter { !done[$0] }
    }

    static func label(_ n: Int) -> String { "更新剩余 \(n) 组" }
}

// MARK: - 发送（握手确认、失败重发）

/// 对方回执里的内容
struct LiveReply: Sendable {
    /// 对方确认收到的版本 / 操作编号
    var ack: Int?
    /// 对方的训练已经结束
    var ended = false
    /// 对方顺带回传的最新状态
    var state: Data?

    init(_ reply: [String: Any]) {
        ack = (reply["ack"] as? Int) ?? (reply["ack"] as? NSNumber)?.intValue
        ended = reply["ended"] as? Bool == true
        state = reply["state"] as? Data
    }

    init(ack: Int?, ended: Bool = false, state: Data? = nil) {
        self.ack = ack; self.ended = ended; self.state = state
    }
}

/// 一条「发出去、等确认、没确认就重发」的通道。WatchConnectivity 由 transport 注入（测试里用假的）
@MainActor
final class LiveLink {
    struct Transport {
        /// 对方设备在不在（iOS：已配对且装了手表 App；手表：iPhone 装了紫律）。不在就完全不发
        var canSync: () -> Bool
        /// 现在能不能即时发送；不能就排队，变为可连接时再发
        var isReachable: () -> Bool
        var send: (_ message: [String: Any], _ reply: @escaping (LiveReply) -> Void, _ failure: @escaping (Error) -> Void) -> Void
    }

    /// 下一份要发的内容（消息、版本 / 最大编号、uid）；没有待确认的返回 nil
    typealias Outgoing = (message: [String: Any], version: Int, uid: String)

    let name: String
    var transport: Transport
    var next: () -> Outgoing? = { nil }
    /// 对方确认收到（uid、确认的版本、回执）
    var onAck: (String, Int, LiveReply) -> Void = { _, _, _ in }
    var retryDelay: Duration = .seconds(1.5)
    /// 发出后这么久既没回执也没报错：当作丢了，重发
    var inFlightTimeout: TimeInterval = 8

    private var inFlight: (version: Int, since: Date)?
    private var retryTask: Task<Void, Never>?
    /// 发送次数（测试用）
    private(set) var sendCount = 0

    init(name: String, transport: Transport) {
        self.name = name
        self.transport = transport
    }

    /// 有新内容 / 变为可连接 / 定时：需要时发送最新一版
    func kick(now: Date = .now) {
        guard transport.canSync() else { return }
        guard transport.isReachable() else { return }
        if let f = inFlight, now.timeIntervalSince(f.since) < inFlightTimeout { return }
        guard let out = next() else { return }
        inFlight = (out.version, now)
        sendCount += 1
        let name = self.name
        liveSyncLog.info("\(name, privacy: .public) 发送 \(out.uid, privacy: .public) v\(out.version)")
        transport.send(out.message, { [weak self] reply in
            Task { @MainActor in self?.replied(out.uid, out.version, reply) }
        }, { [weak self] error in
            let msg = error.localizedDescription
            Task { @MainActor in self?.failed(out.version, msg) }
        })
    }

    private func replied(_ uid: String, _ version: Int, _ reply: LiveReply) {
        if inFlight?.version == version { inFlight = nil }
        let v = reply.ack ?? version
        liveSyncLog.info("\(self.name, privacy: .public) 已确认 \(uid, privacy: .public) v\(v)")
        onAck(uid, v, reply)
        // 等回执期间又有新改动：接着发最新一版
        kick()
    }

    private func failed(_ version: Int, _ message: String) {
        if inFlight?.version == version { inFlight = nil }
        liveSyncLog.error("\(self.name, privacy: .public) v\(version) 未送达，稍后重发：\(message, privacy: .public)")
        scheduleRetry()
    }

    private func scheduleRetry() {
        retryTask?.cancel()
        let delay = retryDelay
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.kick()
        }
    }

    /// 训练结束 / 换了训练：不再重发
    func reset() {
        inFlight = nil
        retryTask?.cancel()
        retryTask = nil
    }
}
