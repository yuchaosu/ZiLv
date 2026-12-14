import Foundation
import WatchConnectivity
import WidgetKit
import os

/// 手表端 WatchConnectivity：接收 iPhone 推送的计划，把结束的训练可靠地传回 iPhone
@MainActor
final class PhoneConnector: NSObject, WCSessionDelegate {
    static let shared = PhoneConnector()

    private static let outboxKey = "watchOutboxByUID"
    nonisolated private static let log = Logger(subsystem: "com.ycsu.ZiLv.watchkitapp", category: "PhoneConnector")
    private var session: WCSession? { WCSession.isSupported() ? WCSession.default : nil }

    /// 已经交给 transferUserInfo 排队的 uid（本次运行内只排队一次）
    private var queuedUIDs = Set<String>()

    #if DEBUG
    /// 调试：`-watchHoldOutbox YES` 时不自动发送，模拟"训练只在手表上"的情况（手动同步或 iPhone 请求时仍会发送）
    private var holdAutomaticSend: Bool { UserDefaults.standard.bool(forKey: "watchHoldOutbox") }
    #else
    private var holdAutomaticSend: Bool { false }
    #endif

    func activate() {
        // 旧版本的待发送队列（数组）迁移到按 uid 存的新队列
        if let old = UserDefaults.standard.array(forKey: "watchOutbox") as? [Data] {
            var outbox = Self.loadOutbox()
            for data in old {
                if let f = WatchCoding.decode(WatchFinishedSession.self, from: data) { outbox[f.uid] = data }
            }
            saveOutbox(outbox)
            UserDefaults.standard.removeObject(forKey: "watchOutbox")
        }
        WatchStore.shared.pendingSyncCount = Self.loadOutbox().count
        guard let session, session.delegate == nil else { return }
        session.delegate = self
        session.activate()
    }

    /// 发送结束的训练：先放进待发送队列（持久化，按 uid），再尝试发送
    func send(_ f: WatchFinishedSession) {
        guard let data = WatchCoding.encode(f) else { return }
        var outbox = Self.loadOutbox()
        outbox[f.uid] = data
        saveOutbox(outbox)
        flush()
    }

    static let outdoorPrefix = "outdoor:"

    /// 发送户外记录（与力量训练同一个待发送队列，键加前缀区分）
    func sendOutdoor(_ o: WatchOutdoorResult) {
        guard let data = WatchCoding.encode(o) else { return }
        var outbox = Self.loadOutbox()
        outbox[Self.outdoorPrefix + o.uid] = data
        saveOutbox(outbox)
        flush()
    }

    /// 腕部轨迹：用 transferUserInfo 排队发送（系统负责送达，iPhone 不在身边也会稍后送到；iPhone 按 uid 去重）
    func sendBarPath(_ p: WatchBarPathPayload) {
        guard let session, session.activationState == .activated, let data = WatchCoding.encode(p) else { return }
        Self.log.info("腕部轨迹 \(p.uid, privacy: .public) 排队发送，\(data.count) 字节")
        session.transferUserInfo([WatchBarPathPayload.userInfoKey: data])
    }

    // MARK: 实时状态（握手确认）

    /// iPhone 装了紫律（否则完全不做训练同步：不发、不等回执、不重发）
    var canSyncTraining: Bool {
        guard let session, session.activationState == .activated else { return false }
        return session.isCompanionAppInstalled
    }

    private var transport: LiveLink.Transport {
        LiveLink.Transport(canSync: { [weak self] in self?.canSyncTraining ?? false },
                           isReachable: { [weak self] in self?.session?.isReachable ?? false },
                           send: { [weak self] message, reply, failure in
                               guard let session = self?.session else { return }
                               session.sendMessage(message, replyHandler: { reply(LiveReply($0)) }, errorHandler: failure)
                           })
    }

    /// 手表训练的状态：最新一版，iPhone 确认前一直重发
    private(set) var stateOutbox = LiveStateOutbox()
    private lazy var stateLink: LiveLink = {
        let l = LiveLink(name: "手表训练状态 → iPhone", transport: transport)
        l.next = { [weak self] in
            guard let p = self?.stateOutbox.pending else { return nil }
            return ([WatchLiveState.key: p.data], p.version, p.uid)
        }
        l.onAck = { [weak self] uid, v, _ in self?.stateOutbox.ack(uid: uid, version: v) }
        return l
    }()

    /// 对 iPhone 训练的操作：排队，iPhone 确认前一直重发
    private(set) var commandQueue = LiveCommandQueue()
    private lazy var commandLink: LiveLink = {
        let l = LiveLink(name: "手表操作 → iPhone", transport: transport)
        l.next = { [weak self] in
            guard let b = self?.commandQueue.batch, let d = WatchCoding.encode(b), let top = b.items.last?.seq else { return nil }
            return ([LiveCommandBatch.key: d], top, b.uid)
        }
        l.onAck = { [weak self] uid, seq, _ in self?.commandQueue.ack(uid: uid, upTo: seq) }
        return l
    }()

    /// iPhone 对手表训练的操作（按编号去重）
    private(set) var inbox = LiveCommandInbox()

    /// 训练进行中把状态发给 iPhone：带版本号，iPhone 确认前一直重发；连不上时排队，连上后补发最新一版
    func publishLive(_ s: WatchLiveState) {
        guard canSyncTraining else { return }
        var st = s
        stateOutbox.stage(uid: s.uid, encode: { v in st.version = v; return WatchCoding.encode(st) })
        stateLink.kick()
    }

    /// 对 iPhone 上训练的操作：排队，iPhone 确认前一直重发
    func sendPhoneCommand(_ c: WatchLiveCommand) {
        guard canSyncTraining, let uid = WatchStore.shared.phoneLiveUID else { return }
        let seq = commandQueue.enqueue(c, uid: uid)
        Self.log.info("操作排队 \(uid, privacy: .public) #\(seq)")
        commandLink.kick()
    }

    /// 还没被 iPhone 执行的操作（seq 之后的）
    func unackedCommands(after seq: Int?, uid: String) -> [WatchLiveCommand] {
        commandQueue.unacked(after: seq, uid: uid)
    }

    /// iPhone 已执行到对方的哪条操作
    func appliedPhoneCommand(uid: String) -> Int? { inbox.appliedSeq(uid: uid) }

    // MARK: 为 iPhone 训练测量

    /// 实时心率、消耗（只在可连接时发送）
    func sendWorkoutMetrics(_ m: WatchWorkoutMetrics) {
        guard let session, session.activationState == .activated, session.isReachable,
              let data = WatchCoding.encode(m) else { return }
        session.sendMessage([WatchWorkoutMetrics.key: data], replyHandler: nil, errorHandler: nil)
    }

    /// 测量结果：可连接时即时发送，同时用 transferUserInfo 排队保证送达（iPhone 按 uid 去重）
    func sendWorkoutResult(_ r: WatchWorkoutResult) {
        guard let session, session.activationState == .activated, let data = WatchCoding.encode(r) else { return }
        Self.log.info("测量结果 \(r.uid, privacy: .public) → iPhone：\(Int(r.activeEnergyKcal)) 千卡，放弃 \(r.discarded ?? false)")
        let payload: [String: Any] = [WatchWorkoutResult.key: data]
        if session.isReachable {
            session.sendMessage(payload, replyHandler: { _ in }, errorHandler: { error in
                Self.log.error("测量结果即时发送失败：\(error.localizedDescription, privacy: .public)")
            })
        }
        session.transferUserInfo(payload)
    }

    func publishLiveEnded(uid: String) {
        if stateOutbox.uid == uid { stateOutbox.clear(); stateLink.reset() }
        guard canSyncTraining, let session, session.isReachable else { return }
        session.sendMessage([WatchLiveState.endedKey: uid], replyHandler: nil, errorHandler: nil)
    }

    /// 手动同步（手表上点"立即同步"，或 iPhone 发来同步请求）。返回 iPhone 当前是否可连接
    @discardableResult
    func syncNow() -> Bool {
        flush(force: true)
        return session?.isReachable ?? false
    }

    /// 待发送队列里的训练只有在 iPhone 回执确认后才删除：
    /// - iPhone 可连接：sendMessage 即时发送，收到回执即确认；
    /// - 不可连接：transferUserInfo 排队一次（手机不在身边也会稍后送达），等变为可连接时再用即时消息补发。
    /// iPhone 按训练 uid 去重，两种方式都送到也不会重复记录。
    private func flush(force: Bool = false) {
        guard let session, session.activationState == .activated else { return }
        if holdAutomaticSend && !force { return }
        for (uid, data) in Self.loadOutbox() {
            let key = uid.hasPrefix(Self.outdoorPrefix) ? WatchOutdoorResult.messageKey : WatchFinishedSession.userInfoKey
            let payload: [String: Any] = [key: data]
            if session.isReachable {
                session.sendMessage(payload, replyHandler: { reply in
                    let ok = reply["ok"] as? Bool == true
                    Task { @MainActor in
                        if ok {
                            Self.log.info("训练 \(uid, privacy: .public) 已送达 iPhone")
                            var outbox = Self.loadOutbox()
                            outbox[uid] = nil
                            self.saveOutbox(outbox)
                        } else {
                            Self.log.error("iPhone 未能处理训练 \(uid, privacy: .public)，稍后重试")
                        }
                    }
                }, errorHandler: { error in
                    Self.log.error("即时发送失败，保留在队列：\(error.localizedDescription, privacy: .public)")
                })
            } else if !queuedUIDs.contains(uid) {
                queuedUIDs.insert(uid)
                session.transferUserInfo(payload)
            }
        }
    }

    /// iPhone 上初始化了紫律：手表也回到刚安装的状态（训练、计划、路线、待发送队列、设置、文件）
    func resetForAppReset() {
        Self.log.info("iPhone 请求清空手表数据")
        queuedUIDs = []
        session?.outstandingUserInfoTransfers.forEach { $0.cancel() }
        WatchStore.shared.resetForAppReset()
        if let id = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: id) }
        UserDefaults(suiteName: TodaySnapshot.appGroup)?.removePersistentDomain(forName: TodaySnapshot.appGroup)
        WeightUnit.migrateIfNeeded()
        let fm = FileManager.default
        for dir in [URL.documentsDirectory, .applicationSupportDirectory, .cachesDirectory, .temporaryDirectory] {
            for url in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            where !url.lastPathComponent.hasPrefix("com.apple") {
                try? fm.removeItem(at: url)
            }
        }
        publishPending([:])
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func loadOutbox() -> [String: Data] {
        UserDefaults.standard.dictionary(forKey: outboxKey) as? [String: Data] ?? [:]
    }

    /// 保存待发送队列，同时更新手表上的提示，并把待同步清单告诉 iPhone
    private func saveOutbox(_ outbox: [String: Data]) {
        if outbox.isEmpty { UserDefaults.standard.removeObject(forKey: Self.outboxKey) }
        else { UserDefaults.standard.set(outbox, forKey: Self.outboxKey) }
        WatchStore.shared.pendingSyncCount = outbox.count
        publishPending(outbox)
    }

    /// 通过 applicationContext 把"手表上还没送达的训练"清单发给 iPhone（只保留最新一份，iPhone 打开时就能看到）
    private func publishPending(_ outbox: [String: Data]? = nil) {
        guard let session, session.activationState == .activated else { return }
        let all = outbox ?? Self.loadOutbox()
        let strength = all.filter { !$0.key.hasPrefix(Self.outdoorPrefix) }.values
            .compactMap { WatchCoding.decode(WatchFinishedSession.self, from: $0) }
            .map { WatchPendingItem(uid: $0.uid, title: $0.title, endedAt: $0.endedAt) }
        let outdoor = all.filter { $0.key.hasPrefix(Self.outdoorPrefix) }.values
            .compactMap { WatchCoding.decode(WatchOutdoorResult.self, from: $0) }
            .map { WatchPendingItem(uid: $0.uid, title: $0.routeName ?? $0.activityName, endedAt: $0.end) }
        let items = (strength + outdoor).sorted { $0.endedAt < $1.endedAt }
        guard let data = WatchCoding.encode(items) else { return }
        do {
            try session.updateApplicationContext([WatchPendingItem.contextKey: data])
        } catch {
            Self.log.error("待同步清单发送失败：\(error.localizedDescription, privacy: .public)")
        }
    }

    private func apply(_ data: Data?, clearIfMissing: Bool) {
        if let p = WatchCoding.decode(WatchPlanPayload.self, from: data) {
            WatchStore.shared.setPlan(p)
        } else if clearIfMissing {
            // iPhone 上没有进行中的计划
            WatchStore.shared.setPlan(nil)
        }
    }

    // MARK: WCSessionDelegate

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let data = session.receivedApplicationContext[WatchPlanPayload.contextKey] as? Data
        let live = session.receivedApplicationContext[PhoneLive.stateKey] as? Data
        Task { @MainActor in
            self.apply(data, clearIfMissing: false)
            // 打开手表 App 时 iPhone 上已有进行中的训练：直接接上（超过 3 小时的旧状态不接）
            if let s = WatchCoding.decode(WatchLiveState.self, from: live), Date.now.timeIntervalSince(s.sentAt) < 3 * 3600 {
                WatchStore.shared.applyPhoneState(s)
            }
            self.publishPending()
            self.flush()
        }
    }

    /// iPhone 发来的户外路线，或「初始化紫律」后的清空请求
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        if userInfo[WatchResetRequest.userInfoKey] != nil {
            Task { @MainActor in self.resetForAppReset() }
            return
        }
        // iPhone 连不上时排队发来的结束 / 放弃
        if let d = userInfo[PhoneWorkoutControl.key] as? Data {
            Task { @MainActor in
                if let c = WatchCoding.decode(PhoneWorkoutControl.self, from: d) { WatchStore.shared.handlePhoneControl(c) }
            }
            return
        }
        guard let data = userInfo[OutdoorRoutePayload.userInfoKey] as? Data else { return }
        Task { @MainActor in
            if let r = WatchCoding.decode(OutdoorRoutePayload.self, from: data) { WatchStore.shared.addRoute(r) }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let data = applicationContext[WatchPlanPayload.contextKey] as? Data
        let live = applicationContext[PhoneLive.stateKey] as? Data
        let today = applicationContext[TodaySnapshot.contextKey] as? Data
        let discardedUID = applicationContext[PhoneLive.discardedKey] as? String
        Task { @MainActor in
            self.apply(data, clearIfMissing: true)
            if let s = WatchCoding.decode(TodaySnapshot.self, from: today) {
                s.save()
                WidgetCenter.shared.reloadAllTimelines()
            }
            if let s = WatchCoding.decode(WatchLiveState.self, from: live) {
                WatchStore.shared.applyPhoneState(s)
            } else if let discardedUID {
                WatchStore.shared.discardPhoneMirror(uid: discardedUID)
            } else {
                WatchStore.shared.phoneLiveCleared()
            }
        }
    }

    /// iPhone 上训练的实时状态（旧版 iPhone 不要回执）
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if let d = message[PhoneLive.stateKey] as? Data {
            Task { @MainActor in if let s = WatchCoding.decode(WatchLiveState.self, from: d) { WatchStore.shared.applyPhoneState(s) } }
        } else if let uid = message[PhoneLive.endedKey] as? String {
            let discarded = message[PhoneLive.discardedKey] as? Bool == true
            Task { @MainActor in
                if discarded { WatchStore.shared.discardPhoneMirror(uid: uid) } else { WatchStore.shared.endPhoneMirror(uid: uid) }
            }
        } else if let d = message[PhoneWorkoutControl.key] as? Data {
            Task { @MainActor in
                if let c = WatchCoding.decode(PhoneWorkoutControl.self, from: d) { WatchStore.shared.handlePhoneControl(c) }
            }
        }
    }

    /// iPhone 发来的请求（目前只有"立即补发待同步的训练"）
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        // iPhone 训练的状态（带版本号）：回执确认收到的版本（旧版本也确认，iPhone 不用再重发）
        if let d = message[PhoneLive.stateKey] as? Data {
            let s = WatchCoding.decode(WatchLiveState.self, from: d)
            Task { @MainActor in
                if let s { WatchStore.shared.applyPhoneState(s) }
                replyHandler(["ack": s?.version ?? 0])
            }
            return
        }
        // iPhone 对手表训练的一批操作：按编号去重执行，回执已执行到的编号和最新状态
        if let bd = message[LiveCommandBatch.key] as? Data {
            let b = WatchCoding.decode(LiveCommandBatch.self, from: bd)
            Task { @MainActor in
                guard let b else { replyHandler([:]); return }
                let fresh = self.inbox.accept(b)
                for c in fresh { await WatchStore.shared.apply(c) }
                var reply: [String: Any] = ["ack": self.inbox.appliedSeq(uid: b.uid) ?? 0]
                if let s = WatchStore.shared.liveState() {
                    // 执行操作后已排好的最新一版状态顺带回传（iPhone 按版本号判断新旧）
                    if let p = self.stateOutbox.pending, p.uid == s.uid { reply["state"] = p.data }
                } else {
                    reply["ended"] = true
                }
                replyHandler(reply)
            }
            return
        }
        // 旧版 iPhone：单条操作，执行后回传最新状态
        if let data = message[WatchLiveCommand.key] as? Data {
            Task { @MainActor in
                guard let c = WatchCoding.decode(WatchLiveCommand.self, from: data) else { replyHandler([:]); return }
                await WatchStore.shared.apply(c)
                if let s = WatchStore.shared.liveState(), let d = WatchCoding.encode(s) {
                    replyHandler([WatchLiveState.key: d])
                } else {
                    replyHandler(["ended": true])
                }
            }
            return
        }
        guard message[WatchSyncRequest.key] as? String == WatchSyncRequest.flushPending else {
            replyHandler([:])
            return
        }
        Task { @MainActor in
            let count = Self.loadOutbox().count
            Self.log.info("iPhone 请求同步，待发送 \(count) 条")
            self.syncNow()
            replyHandler(["pending": count])
        }
    }

    /// iPhone 变为可连接时，把还没发出的训练补发
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        Task { @MainActor in
            self.flush()
            // 补发还没被确认的训练状态（最新完整的一版）和操作
            Self.log.info("iPhone 可连接：补发训练状态 / 操作")
            if WatchStore.shared.training != nil || WatchStore.shared.outdoor != nil { WatchStore.shared.publishLive() }
            self.stateLink.kick()
            self.commandLink.kick()
        }
    }

    /// 排队传输失败：允许下次 flush 再排队（训练仍在待发送队列里）
    nonisolated func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
        guard let error else { return }
        let uid = WatchCoding.decode(WatchFinishedSession.self,
                                     from: userInfoTransfer.userInfo[WatchFinishedSession.userInfoKey] as? Data)?.uid
        Self.log.error("排队传输失败：\(error.localizedDescription, privacy: .public)")
        Task { @MainActor in if let uid { self.queuedUIDs.remove(uid) } }
    }
}
