import Foundation
import SwiftData
import WatchConnectivity
import os
import Observation

// MARK: - 计划 / 训练 ⇄ 手表数据的转换（纯逻辑，便于测试）

@MainActor
enum WatchPayloadMapper {
    /// 计划中的一个动作 → 手表动作；动作库里找不到的跳过（与 iPhone 上「开始训练」一致）
    static func exercise(_ pe: PlanExercise) -> WatchPlanExercise? {
        // 有氧 / HIIT 不预设项目：发一个待选的「有氧」，手表上开始前选
        if let k = pe.addOnPick {
            let ph = CardioPick.placeholder(k)
            var w = WatchPlanExercise(name: pe.name, recordType: .time, sets: 0, reps: 0, seconds: Int(pe.durationMinutes * 60),
                                      restSeconds: 0, met: pe.met, isStrength: false,
                                      durationUnit: TimingUnitPrefs.duration(for: ph.name, cardio: true),
                                      healthActivityRaw: ph.healthType.rawValue, prescription: pe.prescription)
            w.pickKind = k.rawValue
            return w
        }
        guard let ex = ExerciseLibrary.named(pe.name) else { return nil }
        let strengthLike = pe.sets > 0
        // 逐组计划（旧计划按「组数 × 每组文字」换算）；旧版手表只认 reps / seconds：取第一个正式组的数
        let planned = strengthLike ? pe.plannedSets : []
        let firstWorking = planned.first { $0.kind == .working } ?? planned.first
        let lower = ex.recordType == .time ? Int(firstWorking?.plannedSeconds ?? 0) : (firstWorking?.plannedReps ?? 0)
        let defaultRest = ex.isStrength ? (ex.equipment == .bodyweight ? 60 : 90) : 60
        let seconds: Int
        if strengthLike {
            seconds = ex.recordType == .time ? lower : 0
        } else {
            seconds = Int(pe.durationMinutes * 60)
        }
        var w = WatchPlanExercise(
            name: ex.name,
            recordType: WatchRecordType(rawValue: ex.recordType.rawValue) ?? .time,
            sets: pe.sets,
            reps: strengthLike && ex.recordType != .time ? lower : 0,
            seconds: seconds,
            restSeconds: strengthLike ? (pe.restSeconds > 0 ? pe.restSeconds : defaultRest) : 0,
            met: pe.met,
            isStrength: ex.isStrength,
            durationUnit: TimingUnitPrefs.duration(for: ex.name, cardio: ex.category == .cardio || ex.recordType == .distanceTime),
            distanceUnit: TimingUnitPrefs.distance(for: ex.name),
            weightStep: [.dumbbell, .kettlebell].contains(ex.equipment) ? 1 : 2.5,
            stepGroup: WeightEquipmentGroup.of(ex.equipment.rawValue)?.rawValue ?? "other",
            stepCustom: WeightStep.custom(WeightEquipmentGroup.of(ex.equipment.rawValue),
                                          WeightUnit.forExercise(name: ex.name, equipment: ex.equipment.rawValue)),
            weightUnit: WeightUnit.forExercise(name: ex.name, equipment: ex.equipment.rawValue),
            scheme: pe.scheme == .straight ? nil : pe.scheme,
            healthActivityRaw: ex.healthType.rawValue,
            prescription: pe.prescription,
            unilateral: pe.sideMode.legacyUnilateral,
            sideMode: pe.sideMode,
            variant: pe.effectiveVariant,
            variantOptions: ex.variants.isEmpty ? nil : ex.variants)
        w.plannedWeight = pe.plannedWeightKg
        w.plannedWeightEntry = pe.plannedWeightEntry
        // 逐组表：设过的才发（旧计划不发，手表按 sets / reps / plannedWeight 换算出同样的表，训练方式的排法也和 iPhone 一致）
        if strengthLike, pe.setPlans != nil { w.setPlans = planned }
        // 手表自动记组：按动作库的部位 / 器械判断手腕会不会动
        w.autoSetMotion = AutoSetMotion.classify(name: ex.name, recordType: w.recordType,
                                                 bodyPart: ex.bodyPart.rawValue, equipment: ex.equipment.rawValue)
        // 训练名称按实际部位（手表上「力量日」不当名称显示）
        if ex.isStrength { w.titlePart = WorkoutTitles.strengthPart(ex) ?? WorkoutTitles.mixedStrength }
        return w
    }

    static func day(_ d: PlanDay) -> WatchPlanDay {
        WatchPlanDay(weekdayIndex: d.weekdayIndex, title: d.title, focus: d.focus, isRest: d.isRest,
                     exercises: d.isRest ? [] : d.exercises.compactMap(exercise), planDayID: d.id.uuidString)
    }

    /// 各动作上次（最近一次已结束的训练）完成的组
    static func previousSets(for names: Set<String>, sessions: [WorkoutSession]) -> [String: [WatchSetDTO]] {
        var result: [String: [WatchSetDTO]] = [:]
        for name in names {
            guard let last = SessionStore.history(of: name, in: sessions).first else { continue }
            result[name] = last.exercise.doneSets.map(dto)
        }
        return result
    }

    static func payload(plan: WorkoutPlan, sessions: [WorkoutSession], records: [WorkoutRecord] = [], now: Date = .now,
                        rolling: RollingResult? = nil) -> WatchPlanPayload {
        var days = (plan.isRolling ? plan.cycleDays : plan.days).map(day)
        // 附上每个动作的个人纪录和力量增长建议
        let prs = Dictionary(PersonalRecords.all(sessions).map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        for d in days.indices {
            for e in days[d].exercises.indices {
                if let r = prs[days[d].exercises[e].name], r.maxWeight > 0 {
                    days[d].exercises[e].recordWeight = r.maxWeight
                    days[d].exercises[e].record1RM = r.best1RM
                }
                guard let a = ProgressionAdvisor.advice(for: days[d].exercises[e].name, goal: plan.goal, sessions: sessions),
                      a.canApply else { continue }
                days[d].exercises[e].adviceTitle = a.title
                days[d].exercises[e].adviceReason = a.reason
                days[d].exercises[e].adviceWeight = a.weight
                days[d].exercises[e].adviceReps = a.reps
                days[d].exercises[e].adviceExtraSets = a.extraSets
            }
        }
        // 滚动计划：今天练的（循环日 + 附加项目）
        var today: WatchPlanDay?
        var todayLabel: String?
        if plan.isRolling, let r = rolling {
            todayLabel = RollingPlanner.label(r.today, plan: plan)
            if r.today.status == .train || r.today.status == .travel,
               let id = r.today.dayID, var d = days.first(where: { $0.planDayID == id.uuidString }) {
                let settings = plan.rollingSettings
                d.exercises += r.today.addOns.compactMap { RollingPlanner.addOnExercise($0, settings: settings) }.compactMap(exercise)
                today = d
            } else if case .addOnDay(let k) = r.today.status, !r.today.isAddOnDayDone,
                      let pe = RollingPlanner.addOnExercise(k, settings: plan.rollingSettings), let e = exercise(pe) {
                // 单独一天的附加项目（如有氧日）：手表上也能直接开始。不对应循环里的日子（序号 -1、没有计划日 id），
                // 练完不会被当成完成了某个循环日
                today = WatchPlanDay(weekdayIndex: -1, title: k.title, focus: PlanHints.text(.addOn(k, low: false)),
                                     isRest: false, exercises: [e], planDayID: nil)
            }
        }
        let quick = quickExercises(sessions: sessions, plan: days)
        // 今天的有氧没预设项目：带上可选的项目（最近做过的在前）
        var cardioRecent: [WatchPlanExercise]?
        var cardioOthers: [WatchPlanExercise]?
        if today?.needsCardioPick == true {
            let recent = CardioPick.recent(records: records, sessions: sessions)
            let all = CardioPick.options(recent: recent)
            let toWatch: (Exercise) -> WatchPlanExercise? = { e in
                var pe = PlanExercise(from: e)
                pe.durationMinutes = 0
                return exercise(pe)
            }
            cardioRecent = recent.compactMap(toWatch)
            cardioOthers = all.dropFirst(recent.count).compactMap(toWatch)
        }
        let names = Set((days + [today].compactMap { $0 }).flatMap { $0.exercises.map(\.name) } + quick.map(\.name)
                        + (cardioRecent ?? []).map(\.name))
        let deload = DeloadPlanner.isActive || (rolling?.today.deload ?? false)
        return WatchPlanPayload(planTitle: plan.title, generatedAt: now, days: days,
                                previousSets: previousSets(for: names, sessions: sessions),
                                weightUnit: WeightUnit.training, bodyWeightUnit: WeightUnit.body,
                                deload: deload ? true : nil,
                                cycle: plan.isRolling ? true : nil, today: today, todayLabel: todayLabel,
                                quick: quick.isEmpty ? nil : quick, sideSwitchSeconds: SideSwitchPrefs.seconds,
                                cardioRecent: cardioRecent, cardioOthers: cardioOthers)
    }

    /// 手表「随时练」可选的动作：最近练过的力量动作在前，再补计划里的，最多 16 个。
    /// 组数 / 次数 / 时长都清零：手表上只带入上次的成绩，没有就留空（不填建议值）
    static func quickExercises(sessions: [WorkoutSession], plan days: [WatchPlanDay], limit: Int = 16) -> [WatchPlanExercise] {
        var out: [WatchPlanExercise] = []
        var seen = Set<String>()
        func add(_ w: WatchPlanExercise) {
            guard out.count < limit, w.isStrength, !seen.contains(w.displayName) else { return }
            seen.insert(w.displayName)
            var w = w
            w.id = UUID()
            w.sets = QuickTraining.defaultSets
            w.reps = 0
            w.seconds = 0
            w.scheme = nil
            w.prescription = ""
            w.plannedWeight = nil; w.plannedWeightEntry = nil; w.setPlans = nil
            w.adviceTitle = nil; w.adviceReason = nil; w.adviceWeight = nil; w.adviceReps = nil; w.adviceExtraSets = nil
            out.append(w)
        }
        for e in QuickWorkout.recentExercises(sessions, limit: limit) {
            var pe = PlanExercise(from: e)
            pe.restSeconds = 0
            if let w = exercise(pe) { add(w) }
        }
        for d in days { for e in d.exercises { add(e) } }
        return out
    }

    static func dto(_ s: WorkoutSet) -> WatchSetDTO {
        WatchSetDTO(id: s.id, kind: WatchSetKind(rawValue: s.kind.rawValue) ?? .working, weight: s.weight,
                    reps: s.reps, seconds: s.seconds, distanceKm: s.distanceKm, done: s.done, rir: s.rir,
                    rightWeight: s.rightWeight, rightReps: s.rightReps, rightSeconds: s.rightSeconds,
                    weightEntry: s.weightEntry, rightWeightEntry: s.rightWeightEntry, leftDone: s.leftDone,
                    hint: s.hint, filled: s.filled)
    }

    static func workoutSet(_ d: WatchSetDTO) -> WorkoutSet {
        WorkoutSet(id: d.id, kind: SetKind(rawValue: d.kind.rawValue) ?? .working, weight: d.weight,
                   reps: d.reps, seconds: d.seconds, distanceKm: d.distanceKm, done: d.done, rir: d.rir,
                   rightWeight: d.rightWeight, rightReps: d.rightReps, rightSeconds: d.rightSeconds,
                   weightEntry: d.weightEntry, rightWeightEntry: d.rightWeightEntry, leftDone: d.leftDone,
                   hint: d.hint, filled: d.filled)
    }

    /// 手表结束的训练 → 本地 WorkoutSession（已结束，uid 与手表一致以便去重）
    static func workoutSession(from f: WatchFinishedSession) -> WorkoutSession {
        let exercises: [SessionExercise] = f.exercises.compactMap { fe in
            // 没选项目就开始的「有氧」（旧版手表）按综合有氧收下
            guard let ex = ExerciseLibrary.named(fe.name) ?? CardioPick.fallback(fe.name) else { return nil }
            var se = SessionExercise(exercise: ex, sets: fe.sets.map(workoutSet))
            se.restSeconds = fe.restSeconds
            se.variant = fe.variant ?? ExerciseLibrary.impliedVariant(fe.name)
            // 旧版手表没有方式信息：按单侧开关 / 组里实际记录的左右数据判断，不按动作库默认（避免旧数据被当成单侧）
            let m = fe.sideMode(plan: nil)
            se.sideModeRaw = m.rawValue
            se.unilateralRaw = m.legacyUnilateral
            // 旧版手表发来的动作库旧写法
            _ = ExerciseRenames.apply(&se)
            return se
        }
        let s = WorkoutSession(title: WorkoutTitles.storedTitle(f.title), exercises: exercises, startedAt: f.startedAt)
        s.uid = f.uid
        s.endedAt = f.endedAt
        s.isQuick = f.isQuick ?? false
        return s
    }
}

// MARK: - WatchConnectivity（iPhone 端）

/// 把当前训练计划推送到手表，并接收手表上完成的训练
@MainActor
@Observable
final class WatchSync: NSObject, WCSessionDelegate {
    static let shared = WatchSync()
    nonisolated private static let log = Logger(subsystem: "com.ycsu.ZiLv", category: "WatchSync")

    /// 手表上已完成、但 iPhone 还没收到的训练（手表通过 applicationContext 告知，已和本地记录比对）
    private(set) var pendingFromWatch: [WatchPendingItem] = []
    /// 同步请求的结果提示（例如手表不可连接时提示用户打开手表 App）
    var syncHint: String?
    /// 手表上正在进行的训练（实时）
    private(set) var liveFromWatch: WatchLiveState?
    /// 实时操作的错误提示
    var liveError: String?

    /// 超过 30 秒没收到更新视为连接中断
    func liveIsStale(now: Date = .now) -> Bool {
        guard let s = liveFromWatch else { return false }
        return now.timeIntervalSince(s.sentAt) > 30
    }

    /// 手表发来的最新状态（没叠加 iPhone 还没被确认的操作）
    @ObservationIgnored private var liveBase: WatchLiveState?
    /// 只应用比当前更新的版本
    @ObservationIgnored private(set) var liveGate = LiveVersionGate()
    /// iPhone 对手表训练的操作：排队，手表确认前一直重发
    @ObservationIgnored private(set) var commandQueue = LiveCommandQueue()

    /// 收到手表训练的状态。返回是否应用了（旧版本丢弃）
    @discardableResult
    func handleLive(_ s: WatchLiveState) -> Bool {
        if s.version == nil, let cur = liveBase, cur.uid == s.uid, cur.sentAt > s.sentAt { return false }   // 旧版手表：按发送时间
        guard liveGate.check(uid: s.uid, version: s.version) == .apply else {
            Self.log.info("丢弃手表的旧状态 \(s.uid, privacy: .public) v\(s.version ?? 0)（已有 v\(self.liveGate.applied)）")
            return false
        }
        if liveBase?.uid != s.uid, commandQueue.uid != s.uid { commandQueue.clear() }
        liveBase = s
        Self.rememberUnits(s)
        renderLive()
        return true
    }

    /// 显示的状态 = 手表的状态 + iPhone 还没被手表执行的操作（旧回传不会盖掉刚改的值）
    private func renderLive() {
        guard var s = liveBase else { liveFromWatch = nil; return }
        for c in commandQueue.unacked(after: s.commandSeq, uid: s.uid) {
            LiveCommandReplay.apply(c, to: &s.exercises, current: s.current, currentSet: s.currentSet)
        }
        liveFromWatch = s
    }

    /// 手表上切换了动作的重量单位：iPhone 也按动作记住（和 iPhone 上切换一样），再把计划推给手表保持一致
    static func rememberUnits(_ s: WatchLiveState) {
        var changed = false
        for e in s.exercises {
            guard let u = e.weightUnit, e.recordType == .weightReps else { continue }
            let name = ExerciseLibrary.canonicalName(e.name)
            if WeightUnit.forExercise(name) != u { WeightUnit.setExerciseOverride(u, for: name); changed = true }
        }
        if changed { shared.pushPlanIfPossible() }
    }

    #if DEBUG
    /// 截图：`-watchLiveDemo YES` 注入一场手表上进行中的训练
    func injectLiveDemo() {
        let ex = [WatchFinishedExercise(name: "卧推", recordType: .weightReps, restSeconds: 90, sets: [
                      WatchSetDTO(kind: .warmup, weight: 40, reps: 10, done: true), WatchSetDTO(weight: 60, reps: 8, done: true),
                      WatchSetDTO(weight: 60, reps: 8), WatchSetDTO(weight: 60, reps: 8)]),
                  WatchFinishedExercise(name: "哑铃推举", recordType: .weightReps, restSeconds: 90, sets: [
                      WatchSetDTO(weight: 16, reps: 10), WatchSetDTO(weight: 16, reps: 10), WatchSetDTO(weight: 16, reps: 10)])]
        if UserDefaults.standard.bool(forKey: "watchLiveOutdoor") {
            let route = DemoData.demoRoute()
            let pts = Array(route.path.prefix(40))
            let o = OutdoorLive(activityName: "徒步登山", routeID: nil, routeName: route.name, distanceM: GeoMath.length(pts),
                                ascentM: 182, descentM: 6, altitude: 311, speed: 1.2, fraction: 0.32, remainingM: 5300,
                                isOffRoute: false, lastEvent: nil, track: pts)
            liveBase = WatchLiveState(uid: "demo-o", title: route.name, startedAt: .now.addingTimeInterval(-2900), elapsed: 2900,
                                           sentAt: .now, heartRate: 118, activeEnergy: 236, exercises: [], current: 0, currentSet: 0,
                                           restEnd: nil, restTotal: 0, isPaused: false, outdoor: o)
            renderLive()
            return
        }
        liveBase = WatchLiveState(uid: "demo", title: "上肢推", startedAt: .now.addingTimeInterval(-1100), elapsed: 1100,
                                       sentAt: .now, heartRate: 128, activeEnergy: 142, exercises: ex, current: 0, currentSet: 2,
                                       restEnd: .now.addingTimeInterval(64), restTotal: 90, isPaused: false)
        renderLive()
    }
    #endif

    func handleLiveEnded(uid: String) {
        guard liveBase?.uid == uid || liveFromWatch?.uid == uid else { return }
        liveBase = nil
        liveFromWatch = nil
        commandQueue.clear()
        commandLink.reset()
    }

    /// 在 iPhone 上操作手表进行中的训练：排队并先在 iPhone 上显示，手表确认前一直重发（连不上时等连上再发）
    func sendLiveCommand(_ c: WatchLiveCommand) {
        guard canSyncTraining, let uid = liveBase?.uid ?? liveFromWatch?.uid else { return }
        liveError = nil
        let seq = commandQueue.enqueue(c, uid: uid)
        Self.log.info("操作排队 \(uid, privacy: .public) #\(seq)")
        renderLive()
        commandLink.kick()
    }

    /// 手表确认执行到 seq
    func ackCommands(uid: String, upTo seq: Int) {
        commandQueue.ack(uid: uid, upTo: seq)
        renderLive()
    }

    /// 有手表：已配对且装了紫律（否则完全不做训练同步：不发、不等回执、不重发）
    var canSyncTraining: Bool {
        guard let session, session.activationState == .activated else { return false }
        return session.isPaired && session.isWatchAppInstalled
    }

    private var transport: LiveLink.Transport {
        LiveLink.Transport(canSync: { [weak self] in self?.canSyncTraining ?? false },
                           isReachable: { [weak self] in self?.session?.isReachable ?? false },
                           send: { [weak self] message, reply, failure in
                               guard let session = self?.session else { return }
                               session.sendMessage(message, replyHandler: { reply(LiveReply($0)) }, errorHandler: failure)
                           })
    }

    /// iPhone → 手表：操作手表上的训练
    @ObservationIgnored private lazy var commandLink: LiveLink = {
        let l = LiveLink(name: "iPhone 操作 → 手表", transport: transport)
        l.next = { [weak self] in
            guard let b = self?.commandQueue.batch, let d = WatchCoding.encode(b), let top = b.items.last?.seq else { return nil }
            return ([LiveCommandBatch.key: d], top, b.uid)
        }
        l.onAck = { [weak self] uid, seq, reply in
            guard let self else { return }
            self.ackCommands(uid: uid, upTo: seq)
            if let s = WatchCoding.decode(WatchLiveState.self, from: reply.state) { self.handleLive(s) }
            else if reply.ended { self.handleLiveEnded(uid: uid) }
        }
        return l
    }()

    /// iPhone 训练的状态：最新一版，手表确认前一直重发
    @ObservationIgnored private(set) var phoneOutbox = LiveStateOutbox()
    @ObservationIgnored private lazy var phoneStateLink: LiveLink = {
        let l = LiveLink(name: "iPhone 训练状态 → 手表", transport: transport)
        l.next = { [weak self] in
            guard let p = self?.phoneOutbox.pending else { return nil }
            return ([PhoneLive.stateKey: p.data], p.version, p.uid)
        }
        l.onAck = { [weak self] uid, v, _ in self?.phoneOutbox.ack(uid: uid, version: v) }
        return l
    }()

    @ObservationIgnored private var container: ModelContainer?
    private var session: WCSession? { WCSession.isSupported() ? WCSession.default : nil }

    /// App 启动时调用
    func activate(container: ModelContainer) {
        self.container = container
        guard let session, session.delegate == nil else { return }
        session.delegate = self
        session.activate()
    }

    /// 把当前计划和各动作上次的成绩发给手表（只保留最新一份）
    /// 最近一次发给手表的计划和 iPhone 训练状态（applicationContext 每次要带上全部内容）
    @ObservationIgnored private var contextPlan: Data?
    @ObservationIgnored private var contextPhoneLive: Data?
    /// 刚在 iPhone 上放弃的训练 uid（放进 applicationContext：手表晚些收到时也按放弃处理）
    @ObservationIgnored private var contextDiscardedUID: String?
    @ObservationIgnored private var contextToday: Data?

    /// 今天还可以吃多少等摘要发给手表表盘（饮食、运动变化和回到前台时调用）
    func pushToday() {
        guard let c = container?.mainContext, let s = TodaySummary.make(c), let d = WatchCoding.encode(s), d != contextToday else { return }
        contextToday = d
        updateContext()
    }

    private func updateContext() {
        guard let session, session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else {
            Self.log.info("applicationContext 未发送：激活 \(self.session?.activationState.rawValue ?? -1)，配对 \(self.session?.isPaired ?? false)，已安装 \(self.session?.isWatchAppInstalled ?? false)")
            return
        }
        var message: [String: Any] = [:]
        if let contextPlan { message[WatchPlanPayload.contextKey] = contextPlan }
        if let contextPhoneLive { message[PhoneLive.stateKey] = contextPhoneLive }
        if let contextDiscardedUID { message[PhoneLive.discardedKey] = contextDiscardedUID }
        if let contextToday { message[TodaySnapshot.contextKey] = contextToday }
        try? session.updateApplicationContext(message)
    }

    /// iPhone 训练状态发给手表：带版本号，手表确认前一直重发（连不上时排队，连上后补发最新一版）；
    /// 同时放进 applicationContext，手表打开 App 时也能接上。没有手表时什么都不做
    func sendPhoneLive(_ s: WatchLiveState) {
        guard canSyncTraining else { return }
        var st = s
        guard let v = phoneOutbox.stage(uid: s.uid, encode: { v in st.version = v; return WatchCoding.encode(st) }),
              let data = phoneOutbox.pending?.data else { return }
        Self.log.debug("iPhone 训练状态 v\(v) → 手表：\(s.exercises.count) 个动作，\(data.count) 字节，可连接 \(self.session?.isReachable ?? false)")
        contextPhoneLive = data
        contextDiscardedUID = nil
        updateContext()
        phoneStateLink.kick()
    }

    /// discarded：在 iPhone 上放弃了这场训练（手表也放弃测量，不保存）
    func sendPhoneLiveEnded(uid: String, discarded: Bool = false) {
        // 结束后 iPhone 还要收尾几秒（等手表结果、查「健康」），期间的定时刷新不能再把这场训练发给手表
        phoneOutbox.end(uid: uid)
        phoneStateLink.reset()
        contextPhoneLive = nil
        contextDiscardedUID = discarded ? uid : nil
        guard canSyncTraining else { return }
        updateContext()
        guard let session, session.activationState == .activated, session.isReachable else { return }
        var m: [String: Any] = [PhoneLive.endedKey: uid]
        if discarded { m[PhoneLive.discardedKey] = true }
        session.sendMessage(m, replyHandler: nil, errorHandler: nil)
    }

    // MARK: 手表测量 iPhone 训练

    /// 手表是否配对、是否装了紫律
    var watchAvailability: (paired: Bool, installed: Bool) {
        guard let session, session.activationState == .activated else { return (false, false) }
        return (session.isPaired, session.isWatchAppInstalled)
    }

    var isReachable: Bool { session?.isReachable ?? false }

    /// 控制手表上的测量（结束 / 放弃 / 暂停）。可连接时即时发送；连不上时手表会在
    /// iPhone 训练状态消失（applicationContext）时自行结束并保存
    /// 可连接时即时发送；连不上（手表熄屏等）时排队，手表下次能收时送达。结束 / 放弃不能丢
    func sendWorkoutControl(_ c: PhoneWorkoutControl) {
        guard let session, session.activationState == .activated, let data = WatchCoding.encode(c) else { return }
        let payload: [String: Any] = [PhoneWorkoutControl.key: data]
        let queueIfNeeded = c.action == .end || c.action == .discard
        guard session.isReachable else {
            if queueIfNeeded, session.isPaired, session.isWatchAppInstalled { session.transferUserInfo(payload) }
            return
        }
        session.sendMessage(payload, replyHandler: nil, errorHandler: { error in
            Self.log.error("手表测量控制未送达：\(error.localizedDescription, privacy: .public)")
            if queueIfNeeded { session.transferUserInfo(payload) }
        })
    }

    /// 手表回传的测量结果：有结束流程在等就交给它；否则是晚到的结果，补到已保存的运动记录上
    func receiveWorkoutResult(_ r: WatchWorkoutResult, context: ModelContext) {
        let coordinator = WatchWorkoutCoordinator.shared
        if coordinator.receive(r) { return }
        guard r.discarded != true else { return }
        if coordinator.wasDiscarded(r.uid) {
            // iPhone 上已放弃这场训练：手表那条不导入（尽量删掉）
            if let id = r.healthWorkoutUUID {
                HealthAutoSync.ignoreWorkout(id)
                Task { await HealthKitManager.shared.deleteWorkout(id: id) }
            }
            return
        }
        let uid = r.uid
        let records = (try? context.fetch(FetchDescriptor<WorkoutRecord>())) ?? []
        guard let record = records.first(where: { $0.sessionUID == uid }) ?? coordinator.lateRecord(uid) else {
            // 训练还没结束：结果留在 coordinator 里，结束时采用
            return
        }
        let coverage = WorkoutMeasurement.coverage(sessionStart: record.date,
                                                   sessionEnd: record.date.addingTimeInterval(record.durationMinutes * 60),
                                                   watchStart: r.startedAt, watchEnd: r.endedAt)
        // 按心率估算（Keytel）的消耗也让位给手表实测
        let autoCalories = !record.caloriesEdited || record.note.contains(SessionStore.sourcePrefix + "iPhone 实时记录")
            || record.note.contains(SessionStore.sourcePrefix + HeartRateEnergy.sourceText)
        let action = WorkoutMeasurement.late(watchWorkoutID: r.healthWorkoutUUID, watchCalories: r.activeEnergyKcal,
                                             coverage: coverage, recordWorkoutID: record.healthWorkoutID,
                                             importedFromHealth: record.importedFromHealth, autoCalories: autoCalories)
        guard case .adopt(let old, let replace) = action, let hid = r.healthWorkoutUUID else { return }
        Self.log.info("手表结果晚到，运动记录改为引用手表的体能训练 \(hid, privacy: .public)")
        if let old { Task { await HealthKitManager.shared.deleteWorkout(id: old) } }
        record.healthWorkoutID = hid
        record.importedFromHealth = true
        if replace, let m = r.measured {
            record.calories = m.calories
            record.caloriesEdited = true
            record.markEnergyNotFromHeartRate()
            let lines = record.note.components(separatedBy: "\n").filter { !$0.hasPrefix(SessionStore.sourcePrefix) }
            record.note = (lines + [SessionStore.sourceLine(m)]).joined(separator: "\n")
        }
        for dup in records where dup.healthWorkoutID == hid && dup.sessionUID == nil && dup !== record { context.delete(dup) }
        coordinator.clear(uid: uid)
        try? context.save()
        pushToday()
    }

    /// 设置变化（减量周等）后重新推送计划
    func pushPlanIfPossible() {
        if let c = container?.mainContext { pushPlan(context: c) }
    }

    func pushPlan(context: ModelContext) {
        guard let session, session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        try? context.save()
        contextPlan = nil
        if let plan = PlanLibrary.active(in: context) {
            let sessions = (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? []
            let since = Date.now.adding(days: -180)
            let records = (try? context.fetch(FetchDescriptor<WorkoutRecord>(predicate: #Predicate { $0.date >= since }))) ?? []
            var payload = WatchPayloadMapper.payload(plan: plan, sessions: sessions, records: records,
                                                     rolling: plan.isRolling ? RollingPlanner.result(plan: plan) : nil)
            if let profile = (try? context.fetch(FetchDescriptor<UserProfile>()))?.first {
                payload.heartRateZoneModel = HeartRateSettings.model(profile: profile)
            }
            contextPlan = WatchCoding.encode(payload)
        }
        updateContext()
    }

    /// 初始化：清掉发给手表的计划 / 今日摘要 / 待同步提示，取消还在排队的传输，并请手表清空本地数据
    func resetForAppReset() {
        pendingFromWatch = []
        syncHint = nil
        liveBase = nil
        liveFromWatch = nil
        liveGate.reset()
        commandQueue.clear()
        commandLink.reset()
        phoneOutbox.clear()
        phoneStateLink.reset()
        liveError = nil
        contextPlan = nil
        contextPhoneLive = nil
        contextToday = nil
        guard let session, session.activationState == .activated else { return }
        session.outstandingUserInfoTransfers.forEach { $0.cancel() }
        updateContext()
        guard session.isPaired, session.isWatchAppInstalled else { return }
        session.transferUserInfo([WatchResetRequest.userInfoKey: Date.now.timeIntervalSince1970])
        Self.log.info("已请求手表清空本地数据")
    }

    /// 把户外路线发给手表（排队传输，手表不在身边时下次连接送达）
    func sendRoute(_ p: OutdoorRoutePayload) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              let data = WatchCoding.encode(p) else { return }
        WCSession.default.transferUserInfo([OutdoorRoutePayload.userInfoKey: data])
        Self.log.info("发送路线到手表：\(p.name, privacy: .public)，\(p.points.count) 个点")
    }

    /// 收到手表的户外记录：生成运动记录（按 uid 去重）
    func receiveOutdoor(_ o: WatchOutdoorResult, context: ModelContext) {
        let records = (try? context.fetch(FetchDescriptor<WorkoutRecord>())) ?? []
        handleLiveEnded(uid: o.uid)
        pendingFromWatch.removeAll { $0.uid == o.uid }
        guard !records.contains(where: { $0.sessionUID == o.uid }) else { return }
        // 之前从「健康」导入过同一条训练：先移除，避免重复
        if let hid = o.healthWorkoutID {
            for r in records where r.healthWorkoutID == hid && r.sessionUID == nil { context.delete(r) }
        }
        let profile = (try? context.fetch(FetchDescriptor<UserProfile>()))?.first ?? UserProfile()
        let minutes = max(1, o.movingSeconds > 0 ? o.end.timeIntervalSince(o.start) / 60 : 1)
        let r = OutdoorSave.record(activity: o.activityName, start: o.start, minutes: minutes, distanceM: o.distanceM,
                                   ascent: o.ascentM, descent: o.descentM, track: o.track, routeName: o.routeName, profile: profile)
        if o.activeEnergyKcal > 0 { r.calories = o.activeEnergyKcal }
        OutdoorSave.applyCardioDetails(r, result: o)
        r.sessionUID = o.uid
        if let hid = o.healthWorkoutID {
            // 手表已写入「健康」（含路线）：只引用
            r.healthWorkoutID = hid
            r.importedFromHealth = true
        }
        context.insert(r)
        try? context.save()
        // 没有距离（室内骑行、手表没测到等）：从「健康」取这段时间的距离（取不到保持空）
        if r.distanceKm <= 0, let req = HealthDistance.request(for: r) {
            Task { @MainActor in
                if await HealthDistance.fill(r, request: req, provider: HealthKitManager.shared) != nil { try? context.save() }
            }
        }
        Self.log.info("收到手表户外记录 \(o.uid, privacy: .public)：\(Int(o.distanceM)) 米")
    }

    /// 收到手表结束的训练：生成 WorkoutSession 和运动记录（按 uid 去重，重复传输不会多出记录）
    func receive(_ f: WatchFinishedSession, context: ModelContext) {
        // 结束的训练送到了：实时状态也收起（「训练结束」的即时消息可能没送到）
        handleLiveEnded(uid: f.uid)
        let sessions = (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? []
        guard !sessions.contains(where: { $0.uid == f.uid }) else {
            Self.log.info("手表训练 \(f.uid, privacy: .public) 已存在，跳过")
            pendingFromWatch.removeAll { $0.uid == f.uid }
            return
        }
        let s = WatchPayloadMapper.workoutSession(from: f)
        guard s.doneSetCount > 0 else {
            Self.log.error("手表训练 \(f.uid, privacy: .public) 没有可识别的完成组（动作 \(f.exercises.map(\.name), privacy: .public)），未保存")
            return
        }
        Self.log.info("收到手表训练 \(f.uid, privacy: .public)：\(s.doneSetCount) 组")
        pendingFromWatch.removeAll { $0.uid == f.uid }

        // 如果之前已从"健康"手动导入过手表的这条体能训练，先移除那条，避免重复
        if let hid = f.healthWorkoutUUID {
            let records = (try? context.fetch(FetchDescriptor<WorkoutRecord>())) ?? []
            for r in records where r.healthWorkoutID == hid && r.sessionUID == nil { context.delete(r) }
        }

        // 按计划开始的：记下计划里那一天（首页问「上次训练和计划不同，要更新吗」）
        s.planDayID = PlanReview.planDayID(f, plan: PlanLibrary.active(in: context))
        context.insert(s)
        let profile = (try? context.fetch(FetchDescriptor<UserProfile>()))?.first ?? UserProfile()
        let health = HealthKitManager.shared
        if let hid = f.healthWorkoutUUID.flatMap(UUID.init(uuidString:)) {
            // 手表已把体能训练写入「健康」：只引用，不重复写入，删除记录时也不删手表的数据
            let measured = f.activeEnergyKcal > 0
                ? MeasuredWorkout(calories: f.activeEnergyKcal, healthWorkoutID: hid,
                                  source: .watch, averageHeartRate: f.averageHeartRate)
                : nil
            _ = SessionStore.finish(s, profile: profile, sessions: sessions, context: context, health: health,
                                    measured: measured, zones: f.heartRateZones,
                                    heartRateKcal: HeartRateAnalysis.energyFallback(f.heartRateZones, measured: measured != nil, body: profile.body))
            if measured == nil, let r = (try? context.fetch(FetchDescriptor<WorkoutRecord>()))?.first(where: { $0.sessionUID == s.uid }) {
                r.healthWorkoutID = hid.uuidString
                r.importedFromHealth = true
            }
        } else {
            _ = SessionStore.finish(s, profile: profile, sessions: sessions, context: context, health: health,
                                    zones: f.heartRateZones,
                                    heartRateKcal: HeartRateAnalysis.energyFallback(f.heartRateZones, measured: false, body: profile.body))
        }
        // 手表没算区间（旧版本 / 没有计划）：打开这条记录时从「健康」补算（手表的心率样本同步到 iPhone 要一会儿）
        // 跑步等没填距离：从「健康」取这次训练时间段的距离（手表的体能训练 / 距离样本），填进组和运动记录
        SessionStore.backfillDistanceSoon(sessionUID: s.uid, context: context, provider: health)

        // 标记计划中这一天已完成（滚动计划：按计划日 id，旧版手表按循环位置）
        if let plan = PlanLibrary.active(in: context) {
            Self.markCompleted(f, plan: plan)
        }
        try? context.save()
        // 上次成绩变了，重新推送
        pushPlan(context: context)
    }

    /// 手表完成的计划训练 → 计划里对应的一天
    static func markCompleted(_ f: WatchFinishedSession, plan: WorkoutPlan) {
        guard f.isQuick != true, f.planWeekdayIndex != nil || f.planDayID != nil else { return }
        // 有氧日等附加项目日（序号 -1、没有计划日 id）：不算完成了哪天
        if f.planDayID == nil, let i = f.planWeekdayIndex, i < 0 { return }
        var dayID = f.planDayID.flatMap(UUID.init(uuidString:))
        if plan.isRolling, dayID == nil || !plan.cycleDays.contains(where: { $0.id == dayID }), let i = f.planWeekdayIndex {
            dayID = plan.cycleDays.first { $0.weekdayIndex == i }?.id
        }
        plan.recordCompletion(dayID: dayID, date: f.startedAt)
    }

    /// 收到手表测量的腕部轨迹：保存为一条杠铃轨迹记录（按 uid 去重）
    func receive(_ p: WatchBarPathPayload, context: ModelContext) {
        let uid = p.uid
        let existing = (try? context.fetch(FetchDescriptor<BarPathSession>(predicate: #Predicate { $0.sourceUID == uid }))) ?? []
        guard existing.isEmpty else { return }
        Self.log.info("收到手表腕部轨迹 \(uid, privacy: .public)：\(p.result.reps.count) 次")
        context.insert(BarPathSession(wrist: p))
        try? context.save()
    }

    /// 手表告知的待同步清单 → 去掉 iPhone 已经有的，剩下的就是"只在手表上"的训练
    func updatePending(from data: Data?) {
        guard let items = WatchCoding.decode([WatchPendingItem].self, from: data) else { return }
        let have = Set(((try? container?.mainContext.fetch(FetchDescriptor<WorkoutSession>())) ?? []).map(\.uid))
        pendingFromWatch = items.filter { !have.contains($0.uid) }
        Self.log.info("手表待同步 \(items.count) 条，其中 iPhone 未收到 \(self.pendingFromWatch.count) 条")
    }

    /// 请手表立即补发待同步的训练（手表 App 需要在前台或可被唤醒）
    func requestWatchSync() {
        guard let session, session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else {
            syncHint = "没有找到已配对并安装了紫律的 Apple Watch"
            return
        }
        guard session.isReachable else {
            syncHint = "手表暂时连不上。请在 Apple Watch 上打开紫律，并让手表靠近 iPhone，训练会自动同步。"
            return
        }
        session.sendMessage([WatchSyncRequest.key: WatchSyncRequest.flushPending], replyHandler: { reply in
            Self.log.info("手表已响应同步请求：\(reply, privacy: .public)")
        }, errorHandler: { error in
            Task { @MainActor in
                self.syncHint = "同步请求没有送到手表（\(error.localizedDescription)）。请在 Apple Watch 上打开紫律后再试。"
            }
        })
    }

    // MARK: WCSessionDelegate

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let pending = session.receivedApplicationContext[WatchPendingItem.contextKey] as? Data
        Task { @MainActor in
            self.pushIfPossible()
            self.updatePending(from: pending)
        }
    }

    /// 手表更新了待同步清单
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let pending = applicationContext[WatchPendingItem.contextKey] as? Data
        Task { @MainActor in self.updatePending(from: pending) }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.pushIfPossible() }
    }

    /// 手表变为可连接：补发还没被确认的训练状态和操作
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        Task { @MainActor in
            Self.log.info("手表可连接：补发训练状态 / 操作")
            self.phoneStateLink.kick()
            self.commandLink.kick()
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // 切换配对的手表后重新激活
        session.activate()
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        // 手表为 iPhone 训练测量的结果（排队送达的那一份）
        if let rd = userInfo[WatchWorkoutResult.key] as? Data {
            Task { @MainActor in
                if let r = WatchCoding.decode(WatchWorkoutResult.self, from: rd), let context = self.container?.mainContext {
                    self.receiveWorkoutResult(r, context: context)
                }
            }
            return
        }
        // 手表测量的腕部轨迹
        if let pathData = userInfo[WatchBarPathPayload.userInfoKey] as? Data {
            Task { @MainActor in
                guard let p = WatchCoding.decode(WatchBarPathPayload.self, from: pathData),
                      let context = self.container?.mainContext else {
                    Self.log.error("腕部轨迹解码失败或数据库未就绪")
                    return
                }
                self.receive(p, context: context)
            }
            return
        }
        let data = userInfo[WatchFinishedSession.userInfoKey] as? Data
        Self.log.info("didReceiveUserInfo：键 \(Array(userInfo.keys), privacy: .public)")
        if let od = userInfo[WatchOutdoorResult.messageKey] as? Data {
            Task { @MainActor in
                if let o = WatchCoding.decode(WatchOutdoorResult.self, from: od), let context = self.container?.mainContext {
                    self.receiveOutdoor(o, context: context)
                }
            }
            return
        }
        Task { @MainActor in
            guard let f = WatchCoding.decode(WatchFinishedSession.self, from: data) else {
                Self.log.error("手表训练数据解码失败（\(data?.count ?? 0) 字节）")
                return
            }
            guard let context = self.container?.mainContext else {
                Self.log.error("收到手表训练时数据库还没准备好")
                return
            }
            self.receive(f, context: context)
        }
    }

    /// 手表即时发来的实时状态（不需要回执）
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if let data = message[WatchLiveState.key] as? Data, let s = WatchCoding.decode(WatchLiveState.self, from: data) {
            Task { @MainActor in self.handleLive(s) }
        } else if let uid = message[WatchLiveState.endedKey] as? String {
            Task { @MainActor in self.handleLiveEnded(uid: uid) }
        } else if let md = message[WatchWorkoutMetrics.key] as? Data, let m = WatchCoding.decode(WatchWorkoutMetrics.self, from: md) {
            Task { @MainActor in WatchWorkoutCoordinator.shared.receive(m) }
        }
    }

    /// 手表在 iPhone 可连接时用 sendMessage 即时发来的训练：处理后回执，手表据此确认送达
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        // 手表训练的状态（带版本号）：回执确认收到的版本，旧版本也确认（手表不用再重发）
        if let data = message[WatchLiveState.key] as? Data {
            let s = WatchCoding.decode(WatchLiveState.self, from: data)
            Task { @MainActor in
                if let s { self.handleLive(s) }
                replyHandler(["ack": s?.version ?? 0])
            }
            return
        }
        // 手表对 iPhone 训练的操作（按编号去重，回执确认执行到哪一条）
        if let bd = message[LiveCommandBatch.key] as? Data {
            let b = WatchCoding.decode(LiveCommandBatch.self, from: bd)
            Task { @MainActor in
                guard let b else { replyHandler([:]); return }
                let ack = PhoneSessionBridge.shared.receive(b)
                replyHandler(["ack": ack])
            }
            return
        }
        // 旧版手表：单条操作
        if let cd = message[PhoneLive.commandKey] as? Data {
            Task { @MainActor in
                if let c = WatchCoding.decode(WatchLiveCommand.self, from: cd) { _ = PhoneSessionBridge.shared.handle(c) }
                replyHandler(["ok": true])
            }
            return
        }
        if let rd = message[WatchWorkoutResult.key] as? Data {
            Task { @MainActor in
                if let r = WatchCoding.decode(WatchWorkoutResult.self, from: rd), let context = self.container?.mainContext {
                    self.receiveWorkoutResult(r, context: context)
                    replyHandler(["ok": true])
                } else {
                    replyHandler(["ok": false])
                }
            }
            return
        }
        let data = message[WatchFinishedSession.userInfoKey] as? Data
        Self.log.info("didReceiveMessage：\(data?.count ?? 0) 字节")
        if let od = message[WatchOutdoorResult.messageKey] as? Data {
            Task { @MainActor in
                if let o = WatchCoding.decode(WatchOutdoorResult.self, from: od), let context = self.container?.mainContext {
                    self.receiveOutdoor(o, context: context)
                    replyHandler(["ok": true])
                } else {
                    replyHandler(["ok": false])
                }
            }
            return
        }
        Task { @MainActor in
            if let f = WatchCoding.decode(WatchFinishedSession.self, from: data), let context = self.container?.mainContext {
                self.receive(f, context: context)
                replyHandler(["ok": true])
            } else {
                Self.log.error("即时消息无法处理（解码失败或数据库未就绪）")
                replyHandler(["ok": false])
            }
        }
    }

    private func pushIfPossible() {
        guard let context = container?.mainContext else { return }
        pushPlan(context: context)
    }
}
