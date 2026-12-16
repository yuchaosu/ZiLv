import Foundation
import SwiftData
import Observation

/// iPhone 上开始的训练同步到手表：发送完整训练状态，执行手表发来的操作
@MainActor
@Observable
final class PhoneSessionBridge {
    static let shared = PhoneSessionBridge()

    /// 训练页打开时由训练页处理操作（直接改界面上的数据）；没打开时直接改数据库
    @ObservationIgnored var handler: ((WatchLiveCommand) -> Void)?
    /// iPhone 户外记录页打开时处理手表的暂停 / 结束
    @ObservationIgnored var outdoorHandler: ((WatchLiveCommand) -> Void)?
    @ObservationIgnored var container: ModelContainer?
    /// 训练页的休息倒计时（训练页没打开时为 nil）
    @ObservationIgnored var restEnd: Date?
    @ObservationIgnored var restTotal: Double = 90
    /// 训练页的倒计时是不是逐边动作的「换边」
    @ObservationIgnored var restIsSideSwitch = false
    @ObservationIgnored private var lastSent: Date = .distantPast
    /// 进行中的一组计时（和手表同步：两边显示同一个计时）
    private(set) var setTimer: SetTimerSync?
    /// 训练页打开时：计时变了马上把训练状态推给手表
    @ObservationIgnored var republish: (() -> Void)?

    /// iPhone 上开始 / 暂停 / 继续 / 取消计时（nil = 取消）
    func updateSetTimer(_ t: SetTimerSync?) {
        guard setTimer != t else { return }
        setTimer = t
        republish?()
    }

    /// 计时结束：把用时记入那一组（完成这组，需要时开始组间休息）。返回记入的动作、组下标
    @discardableResult
    static func recordTimer(_ t: SetTimerSync, seconds: Double, in ex: inout [SessionExercise],
                            restEnd: inout Date?, restTotal: inout Double, sideSwitch: inout Bool) -> (Int, Int)? {
        guard seconds > 0 else { return nil }
        var hit: (Int, Int)?
        if let id = t.setID {
            for e in ex.indices { if let i = ex[e].sets.firstIndex(where: { $0.id == id }) { hit = (e, i); break } }
        } else if ex.indices.contains(t.exercise), ex[t.exercise].sets.indices.contains(t.set) {
            hit = (t.exercise, t.set)
        }
        guard let (e, i) = hit else { return nil }
        ex[e].sets[i].seconds = seconds
        if !ex[e].sets[i].done {
            ex[e].sets[i].done = true
            ex[e].sets[i].leftDone = nil
            if ex[e].restSeconds > 0 {
                restTotal = Double(ex[e].restSeconds); restEnd = .now.addingTimeInterval(restTotal); sideSwitch = false
            }
        }
        return (e, i)
    }

    // MARK: 映射

    static func watchExercises(_ list: [SessionExercise]) -> [WatchFinishedExercise] {
        list.map { e in
            WatchFinishedExercise(id: e.id, name: e.name, recordType: WatchRecordType(rawValue: e.recordType.rawValue) ?? .weightReps,
                                  restSeconds: e.restSeconds, sets: e.sets.map(WatchPayloadMapper.dto),
                                  scheme: e.scheme == .straight ? nil : e.scheme,
                                  durationUnit: e.durationUnit, distanceUnit: e.distanceUnit, unilateral: e.sideMode.legacyUnilateral,
                                  sideMode: e.sideMode, variant: e.effectiveVariant, variantOptions: variantOptions(e.name), weightUnit: e.weightUnit)
        }
    }

    /// 发给手表的可选变体（内置动作；自建动作按数据库里的）
    @ObservationIgnored static var customVariants: [String: [String]] = [:]
    static func variantOptions(_ name: String) -> [String]? {
        let list = customVariants[name] ?? ExerciseLibrary.named(name)?.variants ?? []
        return list.isEmpty ? nil : list
    }

    /// 手表发来的整份训练 → iPhone 的动作列表（尽量保留原动作的 MET、肌群、备注）
    static func sessionExercises(_ list: [WatchFinishedExercise], existing: [SessionExercise]) -> [SessionExercise] {
        list.map { w in
            w.rememberUnits()
            var base: SessionExercise
            if let old = existing.first(where: { $0.id == w.id }) ?? existing.first(where: { $0.name == w.name }) {
                base = old
            } else if let ex = ExerciseLibrary.named(w.name) {
                base = SessionExercise(exercise: ex)
            } else {
                base = SessionExercise(exercise: Exercise(name: w.name, category: .strength, met: 5, healthType: .traditionalStrengthTraining))
            }
            base.id = w.id
            base.name = w.name
            base.restSeconds = w.restSeconds
            base.scheme = w.scheme ?? .straight
            if let u = w.durationUnit { base.durationUnitRaw = u.rawValue }
            if let u = w.distanceUnit { base.distanceUnitRaw = u.rawValue }
            base.sets = w.sets.map(WatchPayloadMapper.workoutSet)
            if let m = w.sideMode { base.sideModeRaw = m.rawValue; base.unilateralRaw = m.legacyUnilateral }
            else if let u = w.unilateral { base.sideModeRaw = SideMode.legacy(u)?.rawValue; base.unilateralRaw = u }
            base.variant = w.variant
            // 手表上切换了这个动作的重量单位：按动作记住（和 iPhone 上切换一样）
            if let u = w.weightUnit, w.recordType == .weightReps, base.weightUnit != u { base.weightUnit = u }
            return base
        }
    }

    /// 当前动作 / 组：第一个还没做完的组
    static func current(_ list: [SessionExercise]) -> (Int, Int) {
        for (i, e) in list.enumerated() {
            if let j = e.sets.firstIndex(where: { !$0.done }) { return (i, j) }
        }
        return (max(0, list.count - 1), max(0, (list.last?.sets.count ?? 1) - 1))
    }

    static func state(session: WorkoutSession, exercises: [SessionExercise], restEnd: Date?, restTotal: Double,
                      heartRate: Double, energy: Double, previous: [String: [WatchSetDTO]], now: Date = .now,
                      watchMeasure: (activityRaw: UInt, indoor: Bool)? = nil, sideSwitch: Bool = false,
                      setTimer: SetTimerSync? = nil, commandSeq: Int? = nil) -> WatchLiveState {
        let (c, cs) = current(exercises)
        var s = WatchLiveState(uid: session.uid, title: session.displayTitle, startedAt: session.startedAt,
                               elapsed: now.timeIntervalSince(session.startedAt), sentAt: now, heartRate: heartRate,
                               activeEnergy: energy, exercises: watchExercises(exercises), current: c, currentSet: cs,
                               restEnd: restEnd.flatMap { $0 > now ? $0 : nil }, restTotal: restTotal, isPaused: false,
                               origin: .phone, previousSets: previous)
        if sideSwitch, s.restEnd != nil { s.restIsSideSwitch = true }
        s.setTimer = setTimer
        s.commandSeq = commandSeq
        s.applyWatchMeasure(watchMeasure)
        return s
    }

    // MARK: 操作

    /// 执行一条操作（训练页没打开时也可用）
    static func apply(_ c: WatchLiveCommand, to ex: inout [SessionExercise], restEnd: inout Date?, restTotal: inout Double) {
        var sw = false
        apply(c, to: &ex, restEnd: &restEnd, restTotal: &restTotal, sideSwitch: &sw)
    }

    /// sideSwitch：执行后的倒计时是不是「换边」
    static func apply(_ c: WatchLiveCommand, to ex: inout [SessionExercise], restEnd: inout Date?, restTotal: inout Double,
                      sideSwitch: inout Bool) {
        switch c {
        case .syncTraining(let list, _, _):
            ex = sessionExercises(list, existing: ex)
        case .toggleSet(let e, let i):
            guard ex.indices.contains(e), ex[e].sets.indices.contains(i) else { return }
            ex[e].sets[i].done.toggle()
            // 没填的字段按灰色参考值记录
            if ex[e].sets[i].done { ex[e].sets[i].adoptHint() }
            if ex[e].sets[i].done, ex[e].isUnilateral { ex[e].sets[i].fillRightSide() }
            if ex[e].sets[i].done { ex[e].sets[i].leftDone = nil }
            if ex[e].sets[i].done, ex[e].restSeconds > 0 {
                restTotal = Double(ex[e].restSeconds); restEnd = .now.addingTimeInterval(restTotal); sideSwitch = false
            }
        case .addSet(let e):
            guard ex.indices.contains(e) else { return }
            var s = ex[e].sets.last ?? WorkoutSet(); s.id = UUID(); s.done = false
            if s.kind == .warmup { s.kind = .working }
            ex[e].sets.append(s)
        case .editSet(let e, let i, let w, let r, let entry):
            guard ex.indices.contains(e), ex[e].sets.indices.contains(i) else { return }
            ex[e].sets[i].setWeight(kg: max(0, w), entry: entry); ex[e].sets[i].reps = max(0, r)
            ex[e].sets[i].markFilled(.weight); ex[e].sets[i].markFilled(.reps)
        case .patchSet(let e, let i, let id, let p):
            guard let (x, j) = locate(e, i, id, in: ex) else { return }
            p.apply(to: &ex[x].sets[j])
        case .editRemaining(let e, let w, let r, let entry, let from):
            guard ex.indices.contains(e) else { return }
            ex[e].applyToRemaining(from: from, weight: w, reps: r, entry: entry)
        case .skipRest:
            restEnd = nil; sideSwitch = false
        case .shiftRest(let s):
            if let end = restEnd { restEnd = max(Date.now.addingTimeInterval(1), end.addingTimeInterval(s)); restTotal = max(1, restTotal + s) }
        case .startRest(let s, let sw):
            if s > 0 { restTotal = Double(s); restEnd = .now.addingTimeInterval(Double(s)) } else { restEnd = nil }
            sideSwitch = s > 0 && sw == true
        case .moveExercise(let from, let to):
            var plan: [Int] = []
            _ = TrainingEdits.move(&ex, plan: &plan, from: from, to: to, current: 0)
        case .replaceExercise(let i, let pe, _):
            guard ex.indices.contains(i), let e = ExerciseLibrary.named(pe.name) else { return }
            let remaining = max(1, ex[i].sets.filter { !$0.done }.count)
            var picked = e
            picked.pickedVariant = pe.variant
            let new = SessionExercise(exercise: picked, sets: (0..<remaining).map { _ in WorkoutSet() })
            if ex[i].sets.contains(where: \.done) { ex[i].sets = ex[i].sets.filter(\.done); ex.insert(new, at: i + 1) } else { ex[i] = new }
        case .addExercise(let pe, _):
            if var e = ExerciseLibrary.named(pe.name) { e.pickedVariant = pe.variant; ex.append(SessionExercise(exercise: e)) }
        case .removeExercise(let i):
            if ex.indices.contains(i), ex.count > 1 { ex.remove(at: i) }
        case .removeSet(let e, let i):
            if ex.indices.contains(e), ex[e].sets.indices.contains(i), ex[e].sets.count > 1 { ex[e].sets.remove(at: i) }
        case .setRest(let e, let s):
            if ex.indices.contains(e) { ex[e].restSeconds = max(0, s) }
        case .finishTimer:
            // 手表上点了「结束并记录」（训练在 iPhone 上，由 iPhone 记录）
            let bridge = PhoneSessionBridge.shared
            guard let tm = bridge.setTimer else { return }
            bridge.setTimer = nil
            recordTimer(tm, seconds: tm.state.recordedSeconds(), in: &ex, restEnd: &restEnd, restTotal: &restTotal, sideSwitch: &sideSwitch)
        case .setTimer, .togglePause, .finish, .adjustTarget:
            break   // 计时状态在 handle 里更新
        }
    }

    /// 找到要改的那一组：先按组的 id，再按下标
    static func locate(_ e: Int, _ i: Int, _ id: UUID?, in ex: [SessionExercise]) -> (Int, Int)? {
        if let id {
            for x in ex.indices { if let j = ex[x].sets.firstIndex(where: { $0.id == id }) { return (x, j) } }
            return nil
        }
        guard ex.indices.contains(e), ex[e].sets.indices.contains(i) else { return nil }
        return (e, i)
    }

    /// 手表发来的操作（按编号去重，同一条不执行两次）
    @ObservationIgnored private(set) var inbox = LiveCommandInbox()

    /// 收到一批操作：执行还没执行过的，返回已执行到的编号（回执给手表）
    func receive(_ b: LiveCommandBatch) -> Int {
        let fresh = inbox.accept(b)
        for c in fresh { _ = handle(c, uid: b.uid) }
        return inbox.appliedSeq(uid: b.uid) ?? 0
    }

    /// 手表发来的操作：训练页打开时交给训练页，否则直接改数据库里进行中的训练。uid = 操作针对的训练（旧版手表不带）
    func handle(_ c: WatchLiveCommand, uid: String? = nil) -> WatchLiveState? {
        if case .setTimer(let t) = c { setTimer = t }
        if let outdoorHandler {
            outdoorHandler(c)
            return nil
        }
        if let handler {
            handler(c)
            return nil   // 训练页修改后会自己推送最新状态
        }
        guard let context = container?.mainContext,
              let session = (try? context.fetch(FetchDescriptor<WorkoutSession>()))?.first(where: \.isActive) else { return nil }
        if case .finish = c {
            // 手表上点了结束、训练页没打开：在后台结束并保存（手表那边已经结束，iPhone 不能还在计时）
            guard uid == nil || uid == session.uid else { return nil }
            SessionFinisher.finishInBackground(session, context: context)
            return nil
        }
        var ex = session.exercises
        var end = restEnd
        var total = restTotal
        var sw = restIsSideSwitch
        Self.apply(c, to: &ex, restEnd: &end, restTotal: &total, sideSwitch: &sw)
        session.exercises = ex
        restEnd = end; restTotal = total; restIsSideSwitch = sw
        try? context.save()
        publish(session: session, exercises: ex, restEnd: end, restTotal: total, force: true)
        return nil
    }

    // MARK: 推送

    func publish(session: WorkoutSession, exercises: [SessionExercise], restEnd: Date?, restTotal: Double,
                 heartRate: Double = 0, energy: Double = 0, force: Bool = false) {
        guard session.isActive else { return }
        // 连续修改时合并（至少间隔 0.2 秒），心率等定时刷新时不必强制；被合并掉的改动稍后补发最新一版
        if !force, Date.now.timeIntervalSince(lastSent) < 0.2 {
            pendingPublish = (session, exercises, restEnd, restTotal, heartRate, energy)
            schedulePendingPublish()
            return
        }
        pendingPublish = nil
        lastSent = .now
        let sessions = (try? container?.mainContext.fetch(FetchDescriptor<WorkoutSession>())) ?? []
        let prev = WatchPayloadMapper.previousSets(for: Set(exercises.map(\.name)), sessions: sessions.filter { $0.uid != session.uid })
        WatchSync.shared.sendPhoneLive(Self.state(session: session, exercises: exercises, restEnd: restEnd, restTotal: restTotal,
                                                  heartRate: heartRate, energy: energy, previous: prev,
                                                  watchMeasure: WatchWorkoutCoordinator.shared.measureRequest(session.uid),
                                                  sideSwitch: restIsSideSwitch, setTimer: setTimer,
                                                  commandSeq: inbox.appliedSeq(uid: session.uid)))
    }

    @ObservationIgnored private var pendingPublish: (WorkoutSession, [SessionExercise], Date?, Double, Double, Double)?
    @ObservationIgnored private var pendingTask: Task<Void, Never>?

    private func schedulePendingPublish() {
        guard pendingTask == nil else { return }
        pendingTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard let self else { return }
            self.pendingTask = nil
            guard let p = self.pendingPublish else { return }
            self.publish(session: p.0, exercises: p.1, restEnd: p.2, restTotal: p.3, heartRate: p.4, energy: p.5, force: true)
        }
    }

    func ended(uid: String, discarded: Bool = false) {
        pendingPublish = nil
        setTimer = nil
        WatchSync.shared.sendPhoneLiveEnded(uid: uid, discarded: discarded)
    }
}

extension WorkoutSet: PatchableSet {
    var kindRaw: String {
        get { kind.rawValue }
        set { kind = SetKind(rawValue: newValue) ?? kind }
    }
}

extension SessionExercise {
    /// 一键修改：从 from 组到最后一组（跳过已完成的组）都改成这个重量和次数；没有 from（旧版本）= 从当前组（第一个没做的组）开始
    mutating func applyToRemaining(from: Int?, weight w: Double, reps r: Int, entry: WeightAmount?) {
        let start = RemainingSets.start(from: from, sets: sets.map(\.done), current: nil)
        for j in RemainingSets.indices(from: start, done: sets.map(\.done)) {
            if recordType == .weightReps {
                sets[j].setWeight(kg: max(0, w), entry: entry)
                sets[j].rightWeight = nil; sets[j].rightWeightEntry = nil
                sets[j].markFilled(.weight)
            }
            sets[j].reps = max(0, r)
            sets[j].markFilled(.reps)
            // 单侧：两侧一起改
            if sets[j].rightReps != nil { sets[j].rightReps = max(0, r) }
        }
    }

    /// 「更新剩余 N 组」的 N（从当前组 = 第一个没做的组到最后，跳过已完成的组）
    var remainingCount: Int {
        RemainingSets.indices(from: RemainingSets.start(from: nil, sets: sets.map(\.done), current: nil), done: sets.map(\.done)).count
    }
}
