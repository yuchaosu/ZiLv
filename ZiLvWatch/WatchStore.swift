import Foundation
import HealthKit
import Observation
import WatchKit

/// 进行中的训练（保存在内存，并写入 JSON 文件以防 App 意外退出）
struct InProgressTraining: Codable {
    var uid = UUID().uuidString
    var title: String
    var weekdayIndex: Int?
    /// 计划日 id（滚动计划）
    var planDayID: String? = nil
    /// 随时练（不属于计划；旧数据没有 = 否）
    var isQuick: Bool? = nil
    var activityTypeRaw: UInt
    var startedAt: Date
    var exercises: [WatchFinishedExercise]
    /// 计划中每个动作的设置（步长等），与 exercises 一一对应
    var plan: [WatchPlanExercise]
    /// 动作名 → 上次完成的组（用于"上次"提示）
    var previousSets: [String: [WatchSetDTO]]
    /// 当前动作、当前组
    var current = 0
    var currentSet = 0

    var doneSetCount: Int { exercises.reduce(0) { $0 + $1.doneSets.count } }
    var totalVolume: Double { exercises.reduce(0) { $0 + $1.volume } }
    var allDone: Bool { exercises.allSatisfy { $0.sets.allSatisfy(\.done) } }
}

/// 自动记录一组后的提示（可撤销 / 调整次数）
struct AutoLogNotice: Identifiable {
    let id = UUID()
    var exercise: Int
    var exerciseName: String
    var setID: UUID
    /// 第几组（从 1 开始）
    var setNumber: Int
    /// 计划次数（0 = 没有计划）
    var planned: Int
    /// 检测到的动作（横幅消失后用于学习）
    var reps: [AutoSetRep]
}

/// 手表 App 的全部状态：计划、进行中的训练、组间休息、训练总结
@MainActor
@Observable
final class WatchStore {
    static let shared = WatchStore()

    private(set) var plan: WatchPlanPayload?
    private(set) var training: InProgressTraining?
    var summary: WatchFinishedSession?
    private(set) var restEnd: Date?
    private(set) var restTotal: Double = 90
    /// 这段倒计时是逐边动作的「换边」（不是组间休息）
    private(set) var restIsSideSwitch = false
    private(set) var isFinishing = false
    /// 还没确认送达 iPhone 的训练数（由 PhoneConnector 维护）
    var pendingSyncCount = 0
    let workout = WorkoutManager()
    /// 自动记组的传感器检测
    let autoSet = AutoSetMonitor()
    /// 开了「自动记组」的动作名
    private(set) var autoSetExercises: Set<String>
    /// 刚自动记录的一组（显示撤销 / 调整横幅）
    private(set) var autoLog: AutoLogNotice?
    @ObservationIgnored private var autoSetProfiles: [String: AutoSetProfile]
    @ObservationIgnored private var autoLogTask: Task<Void, Never>?
    private static let autoSetKey = "autoSetExercises"
    private static let autoSetProfilesKey = "autoSetProfiles"
    /// 自动记录后横幅显示多久（秒），之后用这组的动作更新个人档案
    static let autoLogBannerSeconds = 6.0
    /// iPhone 发来的户外路线（最近 10 条）
    private(set) var routes: [OutdoorRoutePayload] = []
    private(set) var outdoor: WatchOutdoorSession?
    var outdoorSummary: WatchOutdoorResult?
    private static let routesKey = "watchOutdoorRoutes"

    @ObservationIgnored private var restTask: Task<Void, Never>?
    @ObservationIgnored private var liveTask: Task<Void, Never>?
    /// 正在显示 iPhone 上开始的训练（手表只做显示和操作，数据以 iPhone 为准）
    private(set) var mirroringPhone = false
    /// iPhone 上正在进行的户外记录（手表显示数据和地图，可暂停 / 结束）
    private(set) var phoneOutdoor: WatchLiveState?
    private(set) var phoneHeartRate: Double = 0
    /// 右上角显示的心率（手表在为 iPhone 训练测量时用手表自己测的）
    var displayHeartRate: Double { mirroringPhone && !workout.isRunning ? phoneHeartRate : workout.heartRate }
    @ObservationIgnored private var applyingRemote = false
    @ObservationIgnored private var ignoredPhoneUID: String?
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    private static let planKey = "watchPlan"
    private static var inProgressURL: URL {
        URL.applicationSupportDirectory.appending(path: "in-progress-training.json")
    }

    init() {
        plan = WatchCoding.decode(WatchPlanPayload.self, from: UserDefaults.standard.data(forKey: Self.planKey))
        training = WatchCoding.decode(InProgressTraining.self, from: try? Data(contentsOf: Self.inProgressURL))
        routes = WatchCoding.decode([OutdoorRoutePayload].self, from: UserDefaults.standard.data(forKey: Self.routesKey)) ?? []
        autoSetExercises = Set(UserDefaults.standard.stringArray(forKey: Self.autoSetKey) ?? [])
        autoSetProfiles = WatchCoding.decode([String: AutoSetProfile].self,
                                             from: UserDefaults.standard.data(forKey: Self.autoSetProfilesKey)) ?? [:]
        autoSet.onSet = { [weak self] e in self?.handleAutoSet(e) }
        #if DEBUG
        // 调试：启动参数 `-watchSamplePlan YES` 注入示例计划，便于在模拟器里查看
        if UserDefaults.standard.bool(forKey: "watchSamplePlan") { plan = WatchSampleData.plan() }
        // `-watchSampleRoute YES` 注入示例户外路线；再加 `-watchOutdoorStart YES` 直接开始
        if UserDefaults.standard.bool(forKey: "watchSampleRoute") {
            let r = WatchSampleData.route()
            routes = [r]
            if UserDefaults.standard.bool(forKey: "watchOutdoorStart") {
                Task { @MainActor in
                    self.startOutdoor(CardioProfiles.profile(activityRaw: CardioActivityRaw.hiking)!, route: r)
                    await self.beginOutdoor()
                }
            }
        }
        #endif
    }

    // MARK: 户外

    func addRoute(_ r: OutdoorRoutePayload) {
        routes.removeAll { $0.id == r.id }
        routes.insert(r, at: 0)
        if routes.count > 10 { routes.removeLast(routes.count - 10) }
        UserDefaults.standard.set(WatchCoding.encode(routes), forKey: Self.routesKey)
    }

    func removeRoutes(at offsets: IndexSet) {
        routes.remove(atOffsets: offsets)
        UserDefaults.standard.set(WatchCoding.encode(routes), forKey: Self.routesKey)
    }

    /// 选了项目 / 路线：进入准备开始（开始看定位判断室内 / 户外），点「开始」才计时
    func startOutdoor(_ profile: CardioProfile, route: OutdoorRoutePayload?) {
        guard outdoor == nil, training == nil else { return }
        let s = WatchOutdoorSession(profile: profile, route: route)
        outdoor = s
        s.prepare()
    }

    /// 准备页点「开始」
    func beginOutdoor() async {
        guard let s = outdoor, !s.started else { return }
        await s.start()
        startLiveUpdates()
    }

    /// 准备页点「取消」
    func cancelOutdoor() {
        guard let s = outdoor, !s.started else { return }
        s.discard()
        outdoor = nil
    }

    /// 结束：停止计时，进入结束提交表单。fromPhone = iPhone 上点的结束（手表上没人填表，直接按自动数据保存）
    func finishOutdoor(fromPhone: Bool = false) async {
        guard let s = outdoor, s.started else { return }
        await s.stop()
        publishLive()
        if fromPhone { await submitOutdoor(manualKm: nil, extras: [:]) }
    }

    /// 结束提交表单点「保存」：写入「健康」，结果发给 iPhone
    func submitOutdoor(manualKm: Double?, extras: [CardioField: Double]) async {
        guard let s = outdoor, s.started else { return }
        let result = await s.save(manualKm: manualKm, extras: extras)
        PhoneConnector.shared.sendOutdoor(result)
        outdoor = nil
        stopLiveUpdates(uid: s.uid)
        outdoorSummary = result
    }

    // MARK: 初始化

    /// iPhone 上「初始化紫律」：放弃进行中的训练 / 户外记录（停止传感器和体能训练会话），清空计划、路线、自动记组档案。
    /// UserDefaults 和文件由 PhoneConnector 清空
    func resetForAppReset() {
        if let o = outdoor {
            o.discard()
            outdoor = nil
            stopLiveUpdates(uid: o.uid)
        }
        endPhoneWorkout(uid: nil, save: false)
        if mirroringPhone || phoneOutdoor != nil { phoneLiveCleared() }
        if training != nil { discard() }
        workout.discard()
        autoSet.stop()
        dismissAutoLog(learn: false)
        restTask?.cancel()
        restEnd = nil
        summary = nil
        outdoorSummary = nil
        plan = nil
        routes = []
        autoSetExercises = []
        autoSetProfiles = [:]
        ignoredPhoneUID = nil
        pendingSyncCount = 0
        clearSaved()
    }

    // MARK: 计划

    func setPlan(_ p: WatchPlanPayload?) {
        plan = p
        // 训练单位 / 体重单位跟随 iPhone（旧版 iPhone 只有一个单位）
        if let u = p?.weightUnit { WeightUnit.setTraining(u); WeightUnit.setBody(p?.bodyWeightUnit ?? u) }
        // 进行中的训练：动作单位跟随 iPhone 最新设置（iPhone 上刚把某个动作切换成磅）
        if let p, let t = training {
            let units = Dictionary(p.days.flatMap(\.exercises).map { ($0.name, $0.unit) }, uniquingKeysWith: { a, _ in a })
            if t.exercises.contains(where: { e in units[e.name].map { $0 != e.unit } ?? false }) {
                update { t in for i in t.exercises.indices { if let u = units[t.exercises[i].name] { t.exercises[i].weightUnit = u } } }
            }
        }
        UserDefaults.standard.set(p.flatMap { WatchCoding.encode($0) }, forKey: Self.planKey)
    }

    // MARK: 开始 / 结束

    /// 随时练：计划外临时练一个动作 n 组。数值只带入这个动作上次的成绩，没有就留空
    func startQuick(_ e: WatchPlanExercise, sets n: Int) {
        guard training == nil else { return }
        let previous = plan?.previousSets ?? [:]
        var pe = e
        pe.sets = max(1, min(20, n))
        pe.reps = 0
        pe.seconds = 0
        pe.scheme = nil
        let prev = previous[pe.name] ?? []
        let base = pe.hintedSets(previous: prev)
        let sets: [WatchSetDTO] = (0..<pe.sets).map { i in
            var s = i < base.count ? base[i] : (base.last ?? WatchSetDTO())
            if i >= base.count { s.kind = .working }
            s.id = UUID()
            s.done = false
            return s
        }
        let ex = WatchFinishedExercise(name: pe.name, recordType: pe.recordType,
                                       restSeconds: pe.restSeconds > 0 ? pe.restSeconds : 60, sets: sets,
                                       durationUnit: pe.durationUnit, distanceUnit: pe.distanceUnit,
                                       unilateral: pe.unilateral, sideMode: pe.sideMode, variant: pe.variant, variantOptions: pe.variantOptions,
                                       weightUnit: pe.weightUnit)
        var t = InProgressTraining(title: QuickTraining.title([pe.displayName]), weekdayIndex: nil,
                                   activityTypeRaw: WatchPlanDay(weekdayIndex: 0, title: "", focus: "", isRest: false, exercises: [pe]).activityTypeRaw,
                                   startedAt: .now, exercises: [ex], plan: [pe], previousSets: previous)
        t.isQuick = true
        training = t
        saveNow()
        Task {
            await workout.start(activityRaw: t.activityTypeRaw, at: t.startedAt)
            refreshAutoSet()
        }
        startLiveUpdates()
    }

    func start(day: WatchPlanDay) {
        guard training == nil else { return }
        let previous = plan?.previousSets ?? [:]
        let exercises = day.exercises.map {
            WatchFinishedExercise(name: $0.name, recordType: $0.recordType, restSeconds: $0.restSeconds,
                                  sets: $0.hintedSets(previous: previous[$0.name] ?? []), scheme: $0.scheme,
                                  durationUnit: $0.durationUnit, distanceUnit: $0.distanceUnit,
                                  unilateral: $0.resolvedSideMode.legacyUnilateral, sideMode: $0.resolvedSideMode,
                                  variant: $0.variant, variantOptions: $0.variantOptions, weightUnit: $0.weightUnit)
        }
        var list = exercises
        if plan?.deload == true {
            // 减量周：正式组约 60%，重量 90%
            for i in list.indices where list[i].recordType == .weightReps || list[i].recordType == .reps {
                let pe = day.exercises.indices.contains(i) ? day.exercises[i] : nil
                let unit = list[i].unit
                var kept = 0
                let keep = max(1, Int((Double(list[i].sets.filter { $0.kind == .working }.count) * 0.6).rounded()))
                list[i].sets = list[i].sets.compactMap { s in
                    var s = s
                    if s.kind == .drop || s.kind == .failure { return nil }
                    if s.kind == .working { kept += 1; if kept > keep { return nil } }
                    if s.kind != .warmup && s.weight > 0 {
                        let step = unit.coarseStep(group: pe?.weightGroup ?? .barbell, weightKg: s.weight * 0.9, custom: pe?.stepCustom)
                        let v = (unit.fromKg(s.weight * 0.9) / step).rounded() * step
                        s.setWeight(kg: unit.toKg(v), entry: unit.amount(v))
                        // 参考值跟着减量
                        if s.hint?.weight != nil { s.hint?.weight = s.weight; s.hint?.weightEntry = s.weightEntry }
                    }
                    // 计划带入的灰色参考重量同样按 90%
                    if s.kind != .warmup, let hw = s.hint?.weight, hw > 0 {
                        let step = unit.coarseStep(group: pe?.weightGroup ?? .barbell, weightKg: hw * 0.9, custom: pe?.stepCustom)
                        let v = (unit.fromKg(hw * 0.9) / step).rounded() * step
                        s.hint?.weight = unit.toKg(v); s.hint?.weightEntry = unit.amount(v)
                    }
                    return s
                }
            }
        }
        let t = InProgressTraining(title: plan?.deload == true ? day.title + "（减量）" : day.title, weekdayIndex: day.weekdayIndex,
                                   activityTypeRaw: day.activityTypeRaw,
                                   startedAt: .now, exercises: list, plan: day.exercises, previousSets: previous)
        var started = t
        started.planDayID = day.planDayID
        training = started
        saveNow()
        Task {
            await workout.start(activityRaw: t.activityTypeRaw, at: t.startedAt)
            refreshAutoSet()
        }
        startLiveUpdates()
    }

    /// App 重新启动后接回进行中的训练
    func recoverIfNeeded() async {
        if await recoverPhoneWorkoutIfNeeded() { return }
        guard let t = training, !mirroringPhone, !workout.isRunning else { return }
        await workout.recover(activityRaw: t.activityTypeRaw)
        startLiveUpdates()
        refreshAutoSet()
    }

    func finish() async {
        if mirroringPhone {
            // iPhone 上的训练：由 iPhone 汇总保存
            PhoneConnector.shared.sendPhoneCommand(.finish)
            endPhoneMirror()
            return
        }
        guard let t = training, !isFinishing else { return }
        isFinishing = true
        dismissAutoLog()
        autoSet.stop()
        skipRest()
        setTimerTask?.cancel()
        setTimer = nil
        let result = await workout.end()
        let exercises = t.exercises.compactMap { e -> WatchFinishedExercise? in
            var e = e
            e.sets = e.doneSets
            return e.sets.isEmpty ? nil : e
        }
        let f = WatchFinishedSession(uid: t.uid, title: t.title, planWeekdayIndex: t.weekdayIndex,
                                     startedAt: t.startedAt, endedAt: max(result.endDate, t.startedAt),
                                     exercises: exercises, healthWorkoutUUID: result.workoutUUID?.uuidString,
                                     activeEnergyKcal: result.activeEnergyKcal, averageHeartRate: result.averageHeartRate,
                                     planDayID: t.planDayID, isQuick: t.isQuick,
                                     heartRateZones: plan?.heartRateZoneModel.flatMap {
                                         HeartRateZoneSummary.compute(samples: result.heartRateSamples, start: t.startedAt,
                                                                      end: max(result.endDate, t.startedAt), model: $0, source: .watch)
                                     })
        if !exercises.isEmpty {
            PhoneConnector.shared.send(f)
            // 手机还没回传新计划前，下次训练也能看到这次的成绩
            if var p = plan {
                for e in exercises { p.previousSets[e.name] = e.sets }
                setPlan(p)
            }
        }
        training = nil
        clearSaved()
        isFinishing = false
        stopLiveUpdates(uid: t.uid)
        summary = f
    }

    func discard() {
        if mirroringPhone {
            // 只是不在手表上显示，iPhone 上的训练继续（手表也不再为它测量）
            ignoredPhoneUID = training?.uid
            endPhoneWorkout(uid: training?.uid, save: false)
            endPhoneMirror()
            return
        }
        let uid = training?.uid
        dismissAutoLog(learn: false)
        autoSet.stop()
        skipRest()
        setTimerTask?.cancel()
        setTimer = nil
        workout.discard()
        training = nil
        clearSaved()
        if let uid { stopLiveUpdates(uid: uid) }
    }

    // MARK: 记录

    /// 修改进行中的训练（并延迟写入文件）
    func update(_ body: (inout InProgressTraining) -> Void) {
        guard var t = training else { return }
        let old = t
        body(&t)
        training = t
        if mirroringPhone {
            if !applyingRemote { sendMirrorChanges(from: old.exercises, to: t.exercises) }
            return
        }
        scheduleSave()
        publishLive()
        refreshAutoSet()
    }

    /// iPhone 上的训练：只把改动的字段发给 iPhone（只改次数就只发次数）；动作 / 组的结构变了才发整份
    private func sendMirrorChanges(from old: [WatchFinishedExercise], to new: [WatchFinishedExercise]) {
        for c in Self.mirrorCommands(from: old, to: new) { PhoneConnector.shared.sendPhoneCommand(c) }
    }

    /// 两份训练之间的差异 → 要发给 iPhone 的操作（纯逻辑，便于测试）
    static func mirrorCommands(from old: [WatchFinishedExercise], to new: [WatchFinishedExercise]) -> [WatchLiveCommand] {
        let sameShape = old.count == new.count && zip(old, new).allSatisfy { a, b in
            var a0 = a, b0 = b
            a0.sets = []; b0.sets = []
            return a0 == b0 && a.sets.map(\.id) == b.sets.map(\.id)
        }
        guard sameShape else { return [.syncTraining(exercises: new, current: 0, currentSet: 0)] }
        var out: [WatchLiveCommand] = []
        for e in new.indices {
            for i in new[e].sets.indices {
                if let p = WatchSetPatch.diff(old[e].sets[i], new[e].sets[i]) {
                    out.append(.patchSet(exercise: e, set: i, setID: new[e].sets[i].id, patch: p))
                }
            }
        }
        return out
    }

    /// 切换这个动作的重量单位（按动作记住：iPhone 收到后也记住）
    func setWeightUnit(_ u: WeightUnit, exercise e: Int) {
        update { t in
            guard t.exercises.indices.contains(e) else { return }
            t.exercises[e].weightUnit = u
            if t.plan.indices.contains(e), t.plan[e].name == t.exercises[e].name { t.plan[e].weightUnit = u }
        }
    }

    /// 改一组的某个字段（用户输入：记为已填，填 0 也算）
    func edit(exercise e: Int, set i: Int, _ field: SetFields, _ change: @escaping (inout WatchSetDTO) -> Void) {
        update { t in
            guard t.exercises.indices.contains(e), t.exercises[e].sets.indices.contains(i) else { return }
            change(&t.exercises[e].sets[i])
            t.exercises[e].sets[i].markFilled(field)
        }
    }

    /// 换当前动作的变体（nil = 标准）
    func setVariant(_ v: String?, exercise e: Int) {
        update { t in
            guard t.exercises.indices.contains(e) else { return }
            t.exercises[e].variant = v
        }
    }

    func select(exercise: Int, set: Int? = nil) {
        update { t in
            guard t.exercises.indices.contains(exercise) else { return }
            t.current = exercise
            let sets = t.exercises[exercise].sets
            t.currentSet = set ?? sets.firstIndex { !$0.done } ?? max(sets.count - 1, 0)
        }
    }

    func cycleKind() {
        update { t in
            guard t.exercises.indices.contains(t.current),
                  t.exercises[t.current].sets.indices.contains(t.currentSet) else { return }
            t.exercises[t.current].sets[t.currentSet].kind = t.exercises[t.current].sets[t.currentSet].kind.next
        }
        WKInterfaceDevice.current().play(.click)
    }

    /// 加一组：复制最后一组（热身组改为正式组）
    func addSet() {
        update { t in
            guard t.exercises.indices.contains(t.current) else { return }
            var s = t.exercises[t.current].sets.last ?? WatchSetDTO()
            s.id = UUID()
            s.done = false
            if s.kind == .warmup { s.kind = .working }
            t.exercises[t.current].sets.append(s)
            t.currentSet = t.exercises[t.current].sets.count - 1
        }
        WKInterfaceDevice.current().play(.click)
    }

    /// 完成本组（已完成的组再点一次则取消完成）
    func toggleCurrentSet() {
        guard let t = training, t.exercises.indices.contains(t.current),
              t.exercises[t.current].sets.indices.contains(t.currentSet) else { return }
        let e = t.current, i = t.currentSet
        if t.exercises[e].sets[i].done {
            update { $0.exercises[e].sets[i].done = false }
            WKInterfaceDevice.current().play(.directionDown)
            return
        }
        // 自动记组开着但这组是手动完成的：丢弃进行中的检测（避免再记一次），并用这组的动作学习
        if autoSet.isRunning, autoSet.exerciseName == t.exercises[e].name {
            let name = t.exercises[e].name, count = t.exercises[e].sets[i].reps
            Task {
                let reps = await autoSet.manualSetCompleted(count: count)
                if !reps.isEmpty { learnAutoSet(reps, for: name) }
            }
        }
        completeCurrentSet(haptic: .success)
    }

    /// 逐边：当前组的左侧做完 → 换边倒计时（iPhone 设置的时间，0 = 不计时），右侧做完才算完成本组
    func completeLeftSide() {
        guard let t = training, t.exercises.indices.contains(t.current),
              t.exercises[t.current].sets.indices.contains(t.currentSet) else { return }
        let e = t.current, i = t.currentSet
        update { t in
            // 没填的字段按灰色参考值记录；旧数据没有参考值时沿用上次同一组的成绩（与完成整组一致）
            let s = t.exercises[e].sets[i]
            if !t.exercises[e].sets[i].adoptHint(), s.weight == 0 && s.reps == 0 && s.seconds == 0,
               let prev = t.previousSets[t.exercises[e].name], !prev.isEmpty {
                let p = prev[min(i, prev.count - 1)]
                t.exercises[e].sets[i].copyWeight(from: p)
                t.exercises[e].sets[i].reps = p.reps
                t.exercises[e].sets[i].seconds = p.seconds
            }
            t.exercises[e].sets[i].leftDone = true
        }
        WKInterfaceDevice.current().play(.click)
        let sec = sideSwitchSeconds
        if sec > 0 { startRest(sec, sideSwitch: true) } else { skipRest() }
    }

    /// 撤销左侧完成
    func undoLeftSide() {
        guard let t = training, t.exercises.indices.contains(t.current),
              t.exercises[t.current].sets.indices.contains(t.currentSet) else { return }
        let e = t.current, i = t.currentSet
        update { $0.exercises[e].sets[i].leftDone = nil }
        if restIsSideSwitch { skipRest() }
    }

    /// 换边时间（iPhone 设置 → 训练；旧版 iPhone 没有 = 默认）
    var sideSwitchSeconds: Int { plan?.sideSwitchSeconds ?? SideSwitch.defaultSeconds }

    /// 把当前组标记为完成：补全数据、跳到下一组、开始组间休息
    private func completeCurrentSet(haptic: WKHapticType?) {
        guard let t = training, t.exercises.indices.contains(t.current),
              t.exercises[t.current].sets.indices.contains(t.currentSet) else { return }
        let e = t.current, i = t.currentSet
        var rest = t.exercises[e].restSeconds
        update { t in
            // 没填的字段按灰色参考值记录（与 iPhone 一致）；旧数据没有参考值时沿用上次同一组的成绩
            let s = t.exercises[e].sets[i]
            if !t.exercises[e].sets[i].adoptHint(), s.weight == 0 && s.reps == 0 && s.seconds == 0,
               let prev = t.previousSets[t.exercises[e].name], !prev.isEmpty {
                let p = prev[min(i, prev.count - 1)]
                t.exercises[e].sets[i].copyWeight(from: p)
                t.exercises[e].sets[i].reps = p.reps
                t.exercises[e].sets[i].seconds = p.seconds
                t.exercises[e].sets[i].distanceKm = p.distanceKm
            }
            t.exercises[e].sets[i].done = true
            t.exercises[e].finalizeSides(set: i, plan: t.plan.indices.contains(e) ? t.plan[e] : nil)  // 单侧：补上右侧
            // 后面没填重量、也没有参考重量的组：参考这组的重量
            let src = t.exercises[e].sets[i]
            for j in t.exercises[e].sets.indices where j > i && !t.exercises[e].sets[j].done && t.exercises[e].sets[j].weight == 0
                && !t.exercises[e].sets[j].isFilled(.weight) && src.weight > 0 {
                t.exercises[e].sets[j].copyWeight(from: src)
                var h = t.exercises[e].sets[j].hint ?? SetHint()
                h.weight = src.weight; h.weightEntry = src.weightEntry
                t.exercises[e].sets[j].hint = h
            }
            // 超级组：接着做下一个动作的同一轮（不休息）；做完下一个动作再回到超级组的第一个动作
            if t.exercises[e].scheme == .superset, e + 1 < t.exercises.count,
               let j = t.exercises[e + 1].sets.firstIndex(where: { !$0.done }) {
                t.current = e + 1
                t.currentSet = j
                rest = 0
            } else if e > 0, t.exercises[e - 1].scheme == .superset,
                      let j = t.exercises[e - 1].sets.firstIndex(where: { !$0.done }) {
                t.current = e - 1
                t.currentSet = j
            } else if let next = t.exercises[e].sets.firstIndex(where: { !$0.done }) {
                t.currentSet = next
            } else if let ne = Self.nextUnfinished(after: e, in: t.exercises) {
                t.current = ne
                t.currentSet = t.exercises[ne].sets.firstIndex { !$0.done } ?? 0
            }
        }
        if let haptic { WKInterfaceDevice.current().play(haptic) }
        checkRecord(exercise: e, set: i)
        if training?.allDone == true { rest = 0 }
        if rest > 0 { startRest(rest) } else if restIsSideSwitch { skipRest() }
    }

    /// 调整训练顺序
    func moveExercise(from: Int, to: Int) {
        update { t in t.current = TrainingEdits.move(&t.exercises, plan: &t.plan, from: from, to: to, current: t.current) }
        WKInterfaceDevice.current().play(.click)
    }

    /// 一键修改：把指定组的重量、次数（或时长、距离）应用到这一组之后到最后一组（跳过已完成的组）
    func applyToRemaining(exercise e: Int, from i: Int) {
        update { t in Self.applyToRemaining(&t.exercises, exercise: e, from: i) }
        WKInterfaceDevice.current().play(.success)
    }

    /// 纯逻辑（便于测试）：第 i 组的数值复制到它后面没做的组，记为已填
    static func applyToRemaining(_ ex: inout [WatchFinishedExercise], exercise e: Int, from i: Int) {
        guard ex.indices.contains(e), ex[e].sets.indices.contains(i) else { return }
        let src = ex[e].sets[i]
        for j in RemainingSets.indices(from: i + 1, done: ex[e].sets.map(\.done)) {
            ex[e].sets[j].copyWeight(from: src)
            ex[e].sets[j].reps = src.reps
            ex[e].sets[j].seconds = src.seconds
            ex[e].sets[j].distanceKm = src.distanceKm
            ex[e].sets[j].markFilled([.weight, .reps, .seconds, .distance])
        }
    }

    /// 当前组之后还没做的组数
    static func remainingAfter(_ ex: [WatchFinishedExercise], exercise e: Int, set i: Int) -> Int {
        guard ex.indices.contains(e), ex[e].sets.indices.contains(i) else { return 0 }
        return RemainingSets.indices(from: i + 1, done: ex[e].sets.map(\.done)).count
    }

    func applyCurrentToRemaining() {
        guard let t = training else { return }
        applyToRemaining(exercise: t.current, from: t.currentSet)
    }

    /// 刚破纪录的提示（几秒后消失）
    private(set) var recordMessage: String?

    private func checkRecord(exercise e: Int, set i: Int) {
        guard let t = training, t.plan.indices.contains(e), t.plan[e].name == t.exercises[e].name,
              t.exercises[e].sets.indices.contains(i) else { return }
        let s = t.exercises[e].sets[i]
        guard s.kind != .warmup, s.weight > 0 else { return }
        let rm = s.weight * (1 + Double(s.reps + (s.rir ?? 0)) / 30)
        var msg: String?
        let unit = t.exercises[e].unit
        if let w = t.plan[e].recordWeight, s.weight > w + 0.01 { msg = "新纪录 " + s.weightText(in: unit) }
        else if let r = t.plan[e].record1RM, rm > r + 0.5 { msg = "1RM 新纪录 " + unit.text(rm) }
        guard let msg else { return }
        recordMessage = "🏆 " + msg
        // 更新本次训练内的纪录，避免同一重量反复提示
        update { t in
            t.plan[e].recordWeight = max(t.plan[e].recordWeight ?? 0, s.weight)
            t.plan[e].record1RM = max(t.plan[e].record1RM ?? 0, rm)
        }
        Task { @MainActor in
            WKInterfaceDevice.current().play(.notification)
            try? await Task.sleep(for: .seconds(4))
            self.recordMessage = nil
        }
    }

    /// 当前动作的力量增长建议（还没采用时）
    var currentAdvice: WatchPlanExercise? {
        guard let t = training, t.plan.indices.contains(t.current), t.plan[t.current].name == t.exercises[t.current].name,
              t.plan[t.current].adviceTitle != nil, !appliedAdvice.contains(t.exercises[t.current].name) else { return nil }
        return t.plan[t.current]
    }
    @ObservationIgnored private var appliedAdvice = Set<String>()

    /// 采用建议：只改当前动作还没做的正式组
    func applyCurrentAdvice() {
        guard let pe = currentAdvice, let t = training else { return }
        let e = t.current
        update { t in
            for i in t.exercises[e].sets.indices where !t.exercises[e].sets[i].done && t.exercises[e].sets[i].kind == .working {
                // 建议作为参考值（灰色），没改过的字段完成时按建议记录
                var h = t.exercises[e].sets[i].hint ?? SetHint()
                if let w = pe.adviceWeight {
                    t.exercises[e].sets[i].setWeight(kg: w, entry: pe.unit.snapped(w))
                    h.weight = w; h.weightEntry = t.exercises[e].sets[i].weightEntry
                }
                if let r = pe.adviceReps { t.exercises[e].sets[i].reps = r; h.reps = r }
                t.exercises[e].sets[i].hint = h.isEmpty ? nil : h
            }
            for _ in 0..<(pe.adviceExtraSets ?? 0) {
                var s = t.exercises[e].sets.last(where: { $0.kind == .working }) ?? WatchSetDTO()
                s.id = UUID(); s.done = false; s.kind = .working
                t.exercises[e].sets.append(s)
            }
        }
        appliedAdvice.insert(t.exercises[e].name)
        WKInterfaceDevice.current().play(.success)
    }

    /// 按钮文字「更新剩余 N 组」（当前组之后没有未完成的组时为 nil）
    var applyToRemainingLabel: String? {
        guard let t = training else { return nil }
        let n = Self.remainingAfter(t.exercises, exercise: t.current, set: t.currentSet)
        return n > 0 ? RemainingSets.label(n) : nil
    }

    static func nextUnfinished(after e: Int, in exercises: [WatchFinishedExercise]) -> Int? {
        let n = exercises.count
        guard n > 0 else { return nil }
        for k in 1...n {
            let idx = (e + k) % n
            if exercises[idx].sets.contains(where: { !$0.done }) { return idx }
        }
        return nil
    }

    // MARK: 自动记组

    /// 当前动作的自动记组类别（计时 / 距离类动作为不支持）
    func autoSetMotion(exercise e: Int) -> AutoSetMotion {
        guard let t = training, t.exercises.indices.contains(e) else { return .unsupported }
        let ex = t.exercises[e]
        if t.plan.indices.contains(e), t.plan[e].name == ex.name, t.plan[e].recordType == ex.recordType {
            return t.plan[e].resolvedAutoSetMotion
        }
        return AutoSetMotion.classify(name: ex.name, recordType: ex.recordType)
    }

    func isAutoSetOn(_ name: String) -> Bool { autoSetExercises.contains(name) }

    /// 打开 / 关闭某个动作的自动记组（默认关闭）
    func setAutoSet(_ on: Bool, for name: String) {
        if on { autoSetExercises.insert(name) } else { autoSetExercises.remove(name) }
        UserDefaults.standard.set(Array(autoSetExercises).sorted(), forKey: Self.autoSetKey)
        WKInterfaceDevice.current().play(on ? .start : .stop)
        refreshAutoSet()
    }

    /// 是否需要（以及能否）采样：手表自己的训练、体能训练会话进行中、当前动作开了自动记组且支持
    var autoSetBlocker: String? {
        guard let t = training, t.exercises.indices.contains(t.current) else { return nil }
        if mirroringPhone { return "iPhone 上的训练不支持自动记组" }
        if !autoSetMotion(exercise: t.current).isSupported { return "这个动作手腕基本不动，不支持自动记组" }
        if !workout.isRunning && !Self.autoSetWithoutWorkout { return "需要连接\"健康\"开始体能训练" }
        if autoSet.unavailable { return "这块手表没有可用的运动传感器" }
        return nil
    }

    /// 调试：启动参数 `-autoSetNoWorkout YES` 允许没有体能训练会话时也采样
    private static var autoSetWithoutWorkout: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "autoSetNoWorkout")
        #else
        false
        #endif
    }

    /// 按当前状态开始 / 更新 / 停止采样
    func refreshAutoSet() {
        guard let t = training, !isFinishing, t.exercises.indices.contains(t.current) else { autoSet.stop(); return }
        let ex = t.exercises[t.current]
        let motion = autoSetMotion(exercise: t.current)
        guard isAutoSetOn(ex.name), !mirroringPhone, motion.isSupported,
              workout.isRunning || Self.autoSetWithoutWorkout else { autoSet.stop(); return }
        autoSet.start(exercise: ex.name, motion: motion, profile: autoSetProfiles[ex.name] ?? AutoSetProfile(),
                      plannedReps: plannedReps(exercise: t.current, set: t.currentSet))
    }

    /// 计划次数：这一组预填的次数，没有时按计划
    private func plannedReps(exercise e: Int, set i: Int) -> Int {
        guard let t = training, t.exercises.indices.contains(e) else { return 0 }
        let sets = t.exercises[e].sets
        if sets.indices.contains(i), sets[i].reps > 0 { return sets[i].reps }
        return t.plan.indices.contains(e) && t.plan[e].name == t.exercises[e].name ? t.plan[e].reps : 0
    }

    /// 检测到一组结束：与计划比较后自动记录
    /// - Parameter requireMonitor: 只接受正在检测的动作的结果（调试注入时为 false）
    func handleAutoSet(_ ev: AutoSetEvent, requireMonitor: Bool = true) {
        guard let t0 = training, !mirroringPhone, t0.exercises.indices.contains(t0.current), ev.count > 0,
              !requireMonitor || autoSet.exerciseName == t0.exercises[t0.current].name else { return }
        dismissAutoLog()
        let e = t0.current
        // 当前组已完成：换到下一个未完成的组；都完成了就加一组
        if !t0.exercises[e].sets.indices.contains(t0.currentSet) || t0.exercises[e].sets[t0.currentSet].done {
            if let j = t0.exercises[e].sets.firstIndex(where: { !$0.done }) {
                update { $0.currentSet = j }
            } else {
                update { t in
                    var s = t.exercises[e].sets.last ?? WatchSetDTO()
                    s.id = UUID(); s.done = false
                    if s.kind == .warmup { s.kind = .working }
                    t.exercises[e].sets.append(s)
                    t.currentSet = t.exercises[e].sets.count - 1
                }
            }
        }
        guard let t = training else { return }
        let i = t.currentSet
        let planned = plannedReps(exercise: e, set: i)
        let setID = t.exercises[e].sets[i].id
        let name = t.exercises[e].name
        update { t in
            t.exercises[e].sets[i].reps = ev.count
            t.exercises[e].sets[i].markFilled(.reps)
            // 没填重量：沿用这个动作上一组（或上次同一组）的重量
            if t.exercises[e].sets[i].weight == 0 {
                if let src = t.exercises[e].sets[..<i].last(where: { $0.done && $0.weight > 0 }) {
                    t.exercises[e].sets[i].copyWeight(from: src)
                } else if let prev = t.previousSets[name], !prev.isEmpty {
                    t.exercises[e].sets[i].copyWeight(from: prev[min(i, prev.count - 1)])
                }
            }
        }
        let cmp = AutoSetComparison(detected: ev.count, planned: planned)
        completeCurrentSet(haptic: cmp == .asPlanned ? .success : .notification)
        autoLog = AutoLogNotice(exercise: e, exerciseName: name, setID: setID, setNumber: i + 1, planned: planned,
                                reps: ev.reps)
        scheduleAutoLogDismiss()
    }

    /// 撤销自动记录：这组恢复为未完成，回到这一组，取消休息
    func undoAutoLog() {
        guard let n = autoLog else { return }
        autoLogTask?.cancel()
        autoLog = nil
        update { t in
            guard t.exercises.indices.contains(n.exercise), t.exercises[n.exercise].name == n.exerciseName,
                  let i = t.exercises[n.exercise].sets.firstIndex(where: { $0.id == n.setID }) else { return }
            t.exercises[n.exercise].sets[i].done = false
            if n.planned > 0 { t.exercises[n.exercise].sets[i].reps = n.planned }
            t.current = n.exercise
            t.currentSet = i
        }
        skipRest()
        autoSet.resetSet()
        WKInterfaceDevice.current().play(.directionDown)
    }

    /// 调整自动记录的次数
    func adjustAutoLog(_ delta: Int) {
        guard let n = autoLog else { return }
        update { t in
            guard t.exercises.indices.contains(n.exercise), t.exercises[n.exercise].name == n.exerciseName,
                  let i = t.exercises[n.exercise].sets.firstIndex(where: { $0.id == n.setID }) else { return }
            t.exercises[n.exercise].sets[i].reps = max(0, t.exercises[n.exercise].sets[i].reps + delta)
            t.exercises[n.exercise].sets[i].markFilled(.reps)
        }
        WKInterfaceDevice.current().play(.click)
        scheduleAutoLogDismiss()
    }

    /// 自动记录的那一组（当前值）
    var autoLogSet: WatchSetDTO? {
        guard let n = autoLog, let t = training, t.exercises.indices.contains(n.exercise),
              t.exercises[n.exercise].name == n.exerciseName else { return nil }
        return t.exercises[n.exercise].sets.first { $0.id == n.setID }
    }

    /// 关闭横幅；learn = 用这组的动作更新个人档案（撤销时不学）
    func dismissAutoLog(learn: Bool = true) {
        autoLogTask?.cancel()
        guard let n = autoLog else { return }
        autoLog = nil
        if learn { learnAutoSet(n.reps, for: n.exerciseName) }
    }

    private func scheduleAutoLogDismiss() {
        autoLogTask?.cancel()
        autoLogTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.autoLogBannerSeconds))
            guard !Task.isCancelled else { return }
            self?.dismissAutoLog()
        }
    }

    private func learnAutoSet(_ reps: [AutoSetRep], for name: String) {
        guard !reps.isEmpty else { return }
        var p = autoSetProfiles[name] ?? AutoSetProfile()
        p.learn(reps)
        autoSetProfiles[name] = p
        UserDefaults.standard.set(WatchCoding.encode(autoSetProfiles), forKey: Self.autoSetProfilesKey)
        refreshAutoSet()
    }

    // MARK: 一组的计时（和 iPhone 同步）

    /// 进行中的一组计时（手表自己的训练由手表做主；为 iPhone 训练显示时以 iPhone 为准）
    private(set) var setTimer: SetTimerSync?
    @ObservationIgnored private var setTimerTask: Task<Void, Never>?

    /// 手表上开始 / 暂停 / 继续 / 取消计时（nil = 取消）
    func updateSetTimer(_ t: SetTimerSync?) {
        setTimer = t
        scheduleSetTimerEnd()
        if mirroringPhone {
            if !applyingRemote { PhoneConnector.shared.sendPhoneCommand(.setTimer(t)) }
            return
        }
        publishLive()
    }

    /// 结束计时并把用时记入那一组（完成这组）
    func completeSetTimer() {
        guard let tm = setTimer else { return }
        let seconds = tm.state.recordedSeconds()
        updateSetTimer(nil)
        guard let t = training, let (e, i) = SetTimerRules.locate(tm, in: t.exercises), seconds > 0 else { return }
        update { $0.exercises[e].sets[i].seconds = seconds }
        if training?.exercises[e].sets[i].done == false {
            select(exercise: e, set: i)
            toggleCurrentSet()
        }
    }

    /// 倒计时快到时、到点时振动提醒（锁屏时训练会话让 App 保持运行）。到点不自动结束：
    /// 继续记超出的时间（显示 +mm:ss），等用户点「完成」或加时
    private func scheduleSetTimerEnd() {
        setTimerTask?.cancel()
        guard let tm = setTimer, tm.mode == .countDown, tm.startedAt != nil else { return }
        let st = tm.state
        let remaining = st.remaining()
        let warn = TimerPrefs.warnSeconds
        setTimerTask = Task { [weak self] in
            if warn > 0, remaining > warn {
                try? await Task.sleep(for: .seconds(remaining - warn))
                guard !Task.isCancelled, self?.setTimer == tm else { return }
                WKInterfaceDevice.current().play(.directionUp)
            }
            try? await Task.sleep(for: .seconds(max(0, min(remaining, warn > 0 ? warn : remaining))))
            guard !Task.isCancelled, self?.setTimer == tm else { return }
            WKInterfaceDevice.current().play(.notification)
        }
    }

    /// 加 / 减计时的时间（倒计时目标），同步给对方
    func adjustSetTimer(by seconds: Double) {
        guard var tm = setTimer else { return }
        var st = tm.state
        st.adjust(by: seconds)
        tm.target = st.target
        updateSetTimer(tm)
    }

    /// 收到对方的计时状态
    private func applyRemoteSetTimer(_ t: SetTimerSync?) {
        guard setTimer != t else { return }
        setTimer = t
        scheduleSetTimerEnd()
    }

    // MARK: 组间休息

    func startRest(_ seconds: Int, sideSwitch: Bool = false) {
        restTotal = Double(seconds)
        restIsSideSwitch = sideSwitch
        restEnd = .now.addingTimeInterval(Double(seconds))
        scheduleRestEnd()
        if mirroringPhone {
            if !applyingRemote { PhoneConnector.shared.sendPhoneCommand(.startRest(seconds: seconds, sideSwitch: sideSwitch ? true : nil)) }
            return
        }
        publishLive()
    }

    func shiftRest(_ s: Double) {
        guard let end = restEnd else { return }
        restEnd = max(Date.now.addingTimeInterval(1), end.addingTimeInterval(s))
        restTotal = max(restTotal + s, 1)
        scheduleRestEnd()
        if mirroringPhone { if !applyingRemote { PhoneConnector.shared.sendPhoneCommand(.shiftRest(s)) }; return }
        publishLive()
    }

    func skipRest() {
        restTask?.cancel()
        let had = restEnd != nil
        restEnd = nil
        restIsSideSwitch = false
        if mirroringPhone { if !applyingRemote && had { PhoneConnector.shared.sendPhoneCommand(.skipRest) }; return }
        publishLive()
    }

    /// 倒计时结束时振动提醒（训练会话让 App 在熄屏时也保持运行）
    private func scheduleRestEnd() {
        restTask?.cancel()
        guard let end = restEnd else { return }
        restTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            guard !Task.isCancelled, let self, self.restEnd == end else { return }
            WKInterfaceDevice.current().play(.notification)
            self.restEnd = nil
            self.restIsSideSwitch = false
        }
    }

    // MARK: 实时同步到 iPhone

    /// 当前状态（没有进行中的训练时为 nil）
    func liveState(now: Date = .now) -> WatchLiveState? {
        if let o = outdoor {
            guard o.started else { return nil }
            var s = o.liveState(now: now)
            s.commandSeq = PhoneConnector.shared.appliedPhoneCommand(uid: s.uid)
            return s
        }
        guard let t = training else { return nil }
        var s = WatchLiveState(uid: t.uid, title: t.title, startedAt: t.startedAt,
                              elapsed: workout.elapsed(at: now) ?? now.timeIntervalSince(t.startedAt), sentAt: now,
                              heartRate: workout.heartRate, activeEnergy: workout.activeEnergy,
                              exercises: t.exercises, current: t.current, currentSet: t.currentSet,
                              restEnd: restEnd, restTotal: restTotal, isPaused: workout.isPaused,
                              restIsSideSwitch: restIsSideSwitch && restEnd != nil ? true : nil,
                              setTimer: setTimer)
        s.commandSeq = PhoneConnector.shared.appliedPhoneCommand(uid: t.uid)
        return s
    }

    /// 正在显示的 iPhone 训练 / 户外记录的 uid（手表对它的操作发给 iPhone）
    var phoneLiveUID: String? { mirroringPhone ? training?.uid : phoneOutdoor?.uid }

    func publishLive() {
        guard !mirroringPhone, let s = liveState() else { return }
        PhoneConnector.shared.publishLive(s)
    }

    /// 训练进行中每 5 秒推送一次（心率、用时），状态变化时立即推送
    private func startLiveUpdates() {
        liveTask?.cancel()
        publishLive()
        liveTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled, let self, self.training != nil || self.outdoor != nil else { return }
                self.publishLive()
            }
        }
    }

    private func stopLiveUpdates(uid: String) {
        liveTask?.cancel()
        liveTask = nil
        PhoneConnector.shared.publishLiveEnded(uid: uid)
    }

    /// 执行 iPhone 发来的操作
    func apply(_ c: WatchLiveCommand) async {
        if let o = outdoor {
            switch c {
            case .togglePause: o.togglePause(); publishLive()
            case .adjustTarget(let s): o.adjustTarget(by: s)
            case .finish: await finishOutdoor(fromPhone: true)
            default: break
            }
            return
        }
        guard training != nil else { return }
        switch c {
        case .toggleSet(let e, let i):
            select(exercise: e, set: i)
            toggleCurrentSet()
        case .addSet(let e):
            select(exercise: e)
            addSet()
        case .editSet(let e, let i, let w, let r, let entry):
            update { t in
                guard t.exercises.indices.contains(e), t.exercises[e].sets.indices.contains(i) else { return }
                t.exercises[e].sets[i].setWeight(kg: max(0, w), entry: entry)
                t.exercises[e].sets[i].reps = max(0, r)
                t.exercises[e].sets[i].markFilled([.weight, .reps])
            }
        case .patchSet, .editRemaining:
            // 只改列出的字段 / 从起始组到最后一组（没有起始组 = 当前组）
            update { t in LiveCommandReplay.apply(c, to: &t.exercises, current: t.current, currentSet: t.currentSet) }
        case .skipRest:
            skipRest()
        case .shiftRest(let s):
            shiftRest(s)
        case .togglePause:
            workout.togglePause()
            publishLive()
        case .finish:
            await finish()
        case .moveExercise(let from, let to):
            moveExercise(from: from, to: to)
        case .replaceExercise(let i, let pe, let prev):
            update { t in
                let ni = TrainingEdits.replace(&t.exercises, plan: &t.plan, index: i, with: pe, previous: prev)
                t.previousSets[pe.name] = prev
                if t.current == i { t.current = ni; t.currentSet = t.exercises[ni].sets.firstIndex { !$0.done } ?? 0 }
                else if t.current > i && ni != i { t.current += 1 }
            }
        case .addExercise(let pe, let prev):
            update { t in
                t.exercises.append(WatchFinishedExercise(name: pe.name, recordType: pe.recordType, restSeconds: pe.restSeconds,
                                                         sets: pe.hintedSets(previous: prev),
                                                         durationUnit: pe.durationUnit, distanceUnit: pe.distanceUnit,
                                                         unilateral: pe.resolvedSideMode.legacyUnilateral, sideMode: pe.resolvedSideMode,
                                                         weightUnit: pe.weightUnit))
                if t.plan.count == t.exercises.count - 1 { t.plan.append(pe) }
                t.previousSets[pe.name] = prev
            }
        case .removeExercise(let i):
            update { t in
                guard t.exercises.indices.contains(i), t.exercises.count > 1 else { return }
                t.exercises.remove(at: i)
                if t.plan.indices.contains(i) { t.plan.remove(at: i) }
                if t.current > i || t.current >= t.exercises.count { t.current = max(0, t.current - 1) }
                t.currentSet = t.exercises[t.current].sets.firstIndex { !$0.done } ?? 0
            }
        case .removeSet(let e, let i):
            update { t in
                guard t.exercises.indices.contains(e), t.exercises[e].sets.indices.contains(i), t.exercises[e].sets.count > 1 else { return }
                t.exercises[e].sets.remove(at: i)
                if t.current == e { t.currentSet = min(t.currentSet, t.exercises[e].sets.count - 1) }
            }
        case .setRest(let e, let s):
            update { t in
                guard t.exercises.indices.contains(e) else { return }
                t.exercises[e].restSeconds = max(0, s)
            }
        case .setTimer(let tm):
            applyRemoteSetTimer(tm)
            publishLive()
        case .finishTimer:
            completeSetTimer()
        case .syncTraining, .startRest, .adjustTarget:
            break   // 只用于手表 → iPhone / 有氧记录
        }
    }

    // MARK: iPhone 上的训练

    /// 收到 iPhone 训练的最新状态：自动进入训练模式（手表自己有训练在进行时不打扰）
    @ObservationIgnored private var phoneGate = LiveVersionGate()

    func applyPhoneState(_ s: WatchLiveState) {
        guard s.origin == .phone, s.uid != ignoredPhoneUID, outdoor == nil else { return }
        // 只应用比当前更新的版本：乱序到达的旧状态（包括 applicationContext 里留着的）不盖掉新的
        guard phoneGate.check(uid: s.uid, version: s.version) == .apply else {
            liveSyncLog.info("丢弃 iPhone 的旧状态 \(s.uid, privacy: .public) v\(s.version ?? 0)（已有 v\(self.phoneGate.applied)）")
            return
        }
        syncPhoneWorkout(with: s)
        if s.outdoor != nil {
            guard training == nil else { return }
            if phoneOutdoor?.uid != s.uid { WKInterfaceDevice.current().play(.start) }
            phoneOutdoor = s
            return
        }
        if training != nil && !mirroringPhone { return }
        let isNew = training?.uid != s.uid
        applyingRemote = true
        defer { applyingRemote = false }
        var t = InProgressTraining(uid: s.uid, title: s.title, weekdayIndex: nil, activityTypeRaw: 0, startedAt: s.startedAt,
                                   exercises: s.exercises, plan: [], previousSets: s.previousSets ?? [:])
        // 手表上刚改、iPhone 还没执行到的操作：在 iPhone 的状态上重放（旧回传不会盖掉正在改的值）
        let unacked = PhoneConnector.shared.unackedCommands(after: s.commandSeq, uid: s.uid)
        for c in unacked { LiveCommandReplay.apply(c, to: &t.exercises) }
        let restPending = unacked.contains { c in
            switch c { case .startRest, .skipRest, .shiftRest: return true; default: return false }
        }
        let timerPending = unacked.contains { c in if case .setTimer = c { return true } else { return false } }
        // 保留手表上正在看的动作和组（还有效时）
        if !isNew, let old = training, t.exercises.indices.contains(old.current),
           t.exercises[old.current].sets.indices.contains(old.currentSet) {
            t.current = old.current
            t.currentSet = old.currentSet
        } else {
            t.current = min(max(0, s.current), max(0, s.exercises.count - 1))
            t.currentSet = s.currentSet
        }
        training = t
        mirroringPhone = true
        autoSet.stop()
        phoneHeartRate = s.heartRate
        if !restPending {
            restIsSideSwitch = s.restEnd != nil && s.restIsSideSwitch == true
            if restEnd != s.restEnd {
                restEnd = s.restEnd
                if s.restEnd != nil { restTotal = max(s.restTotal, 1); scheduleRestEnd() } else { restTask?.cancel() }
            }
        }
        if !timerPending { applyRemoteSetTimer(s.setTimer) }
        if isNew { WKInterfaceDevice.current().play(.start) }
    }

    func endPhoneOutdoor(uid: String? = nil) {
        if uid == nil || phoneOutdoor?.uid == uid { phoneOutdoor = nil }
    }

    /// 只在手表上不显示（iPhone 继续记录，手表也不再为它测量）
    func hidePhoneOutdoor() {
        ignoredPhoneUID = phoneOutdoor?.uid
        endPhoneWorkout(uid: phoneOutdoor?.uid, save: false)
        phoneOutdoor = nil
    }

    /// iPhone 上的训练结束了（iPhone 通知或在手表上结束）：手表的测量也结束并保存，结果回传 iPhone
    func endPhoneMirror(uid: String? = nil) {
        endPhoneWorkout(uid: uid, save: true)
        endPhoneOutdoor(uid: uid)
        guard mirroringPhone, uid == nil || training?.uid == uid else { return }
        restTask?.cancel()
        restEnd = nil
        setTimerTask?.cancel()
        setTimer = nil
        training = nil
        mirroringPhone = false
    }

    /// iPhone 上放弃了这场训练：手表的测量也放弃（不存「健康」），镜像界面关掉
    func discardPhoneMirror(uid: String) {
        endPhoneWorkout(uid: uid, save: false)
        endPhoneOutdoor(uid: uid)
        guard mirroringPhone, training?.uid == uid else { return }
        restTask?.cancel()
        restEnd = nil
        setTimerTask?.cancel()
        setTimer = nil
        training = nil
        mirroringPhone = false
    }

    /// iPhone 上已经没有进行中的训练
    func phoneLiveCleared() {
        endPhoneWorkout(uid: nil, save: true)
        phoneOutdoor = nil
        if mirroringPhone { endPhoneMirror() }
        ignoredPhoneUID = nil
    }

    // MARK: 为 iPhone 上的训练测量（手表优先）

    /// 正在为哪场 iPhone 训练测量心率和消耗（HKWorkoutSession 由手表运行，结束后写入「健康」）
    private(set) var phoneWorkoutUID: String?
    /// 由 iPhone 的 startWatchApp 启动、还没收到对应训练状态（等绑定 uid）
    @ObservationIgnored private var phoneWorkoutPendingSince: Date?
    @ObservationIgnored private var finishedPhoneWorkouts = Set<String>()
    @ObservationIgnored private var lastPhonePaused: Bool?
    @ObservationIgnored private var metricsTask: Task<Void, Never>?
    private static let phoneWorkoutKey = "phoneWorkoutUID"

    /// 正在为 iPhone 的训练测量（或正在启动）
    var measuringPhone: Bool { phoneWorkoutUID != nil || phoneWorkoutPendingSince != nil }

    /// 手表自己开始的训练 / 户外记录正在进行
    private var ownSessionActive: Bool { (training != nil && !mirroringPhone) || outdoor != nil }

    /// iPhone 用 startWatchApp 启动了手表（WKApplicationDelegate.handle(_ workoutConfiguration:)）：马上开始体能训练会话
    func handleWorkoutLaunch(activityRaw: UInt, indoor: Bool) {
        guard PhoneWorkoutRules.acceptsLaunch(ownSessionActive: ownSessionActive,
                                              workoutRunning: workout.isRunning || measuringPhone) else { return }
        // 已经收到 iPhone 的训练状态时直接绑定，否则等第一份请求测量的状态
        let uid = mirroringPhone ? training?.uid : phoneOutdoor?.uid
        startPhoneWorkout(uid: uid.flatMap { finishedPhoneWorkouts.contains($0) ? nil : $0 }, activityRaw: activityRaw, indoor: indoor)
    }

    /// 收到 iPhone 训练状态：需要时开始测量 / 绑定 uid，并跟随 iPhone 的暂停
    private func syncPhoneWorkout(with s: WatchLiveState) {
        if PhoneWorkoutRules.shouldBind(state: s, boundUID: phoneWorkoutUID, pendingBind: phoneWorkoutPendingSince != nil,
                                        finished: finishedPhoneWorkouts) {
            bindPhoneWorkout(s.uid)
        } else if PhoneWorkoutRules.shouldStart(state: s, boundUID: phoneWorkoutUID, workoutRunning: workout.isRunning || measuringPhone,
                                                ownSessionActive: ownSessionActive, finished: finishedPhoneWorkouts) {
            let raw = s.activityTypeRaw ?? (s.outdoor != nil ? HKWorkoutActivityType.hiking.rawValue
                                                             : HKWorkoutActivityType.traditionalStrengthTraining.rawValue)
            startPhoneWorkout(uid: s.uid, activityRaw: raw, indoor: s.indoor ?? (s.outdoor == nil))
        }
        guard phoneWorkoutUID == s.uid else { return }
        if let target = PhoneWorkoutRules.pauseTarget(phonePaused: s.isPaused, lastPhonePaused: lastPhonePaused,
                                                      workoutPaused: workout.isPaused) {
            workout.setPaused(target)
        }
        lastPhonePaused = s.isPaused
    }

    private func bindPhoneWorkout(_ uid: String) {
        phoneWorkoutUID = uid
        phoneWorkoutPendingSince = nil
        UserDefaults.standard.set(uid, forKey: Self.phoneWorkoutKey)
        sendPhoneMetrics()
    }

    private func startPhoneWorkout(uid: String?, activityRaw: UInt, indoor: Bool) {
        if let uid { bindPhoneWorkout(uid) } else { phoneWorkoutPendingSince = .now }
        lastPhonePaused = nil
        autoSet.stop()
        Task {
            let ok = await workout.start(activityRaw: activityRaw, at: .now, indoor: indoor)
            if ok {
                startPhoneMetrics()
            } else {
                // 没能开始（没有「健康」权限等）：告诉 iPhone，iPhone 退回实时记录或估算
                let reason = workout.lastError ?? "未知原因"
                if let uid = phoneWorkoutUID {
                    finishedPhoneWorkouts.insert(uid)
                    PhoneConnector.shared.sendWorkoutResult(WatchWorkoutResult(uid: uid, healthWorkoutUUID: nil, activeEnergyKcal: 0,
                                                                               startedAt: .now, endedAt: .now, discarded: true,
                                                                               failure: reason))
                }
                clearPhoneWorkout()
            }
        }
    }

    /// 每 3 秒把心率、消耗发给 iPhone；启动后 90 秒还没绑定到 iPhone 训练就放弃
    private func startPhoneMetrics() {
        metricsTask?.cancel()
        metricsTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.measuringPhone else { return }
                if self.phoneWorkoutUID == nil, let since = self.phoneWorkoutPendingSince,
                   Date.now.timeIntervalSince(since) > PhoneWorkoutRules.bindTimeout {
                    self.workout.discard()
                    self.clearPhoneWorkout()
                    return
                }
                self.sendPhoneMetrics()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func sendPhoneMetrics() {
        guard let uid = phoneWorkoutUID, workout.isRunning else { return }
        PhoneConnector.shared.sendWorkoutMetrics(WatchWorkoutMetrics(uid: uid, heartRate: workout.heartRate,
                                                                     activeEnergy: workout.activeEnergy,
                                                                     isPaused: workout.isPaused, sentAt: .now,
                                                                     distanceM: workout.distance, indoor: workout.indoor))
    }

    /// iPhone 的控制：结束 / 放弃 / 暂停 / 继续
    func handlePhoneControl(_ c: PhoneWorkoutControl) {
        // 被 iPhone 唤起、还没绑定到训练时就收到放弃：放弃这次测量
        if c.action == .discard, phoneWorkoutUID == nil, phoneWorkoutPendingSince != nil, !finishedPhoneWorkouts.contains(c.uid) {
            finishedPhoneWorkouts.insert(c.uid)
            workout.discard()
            clearPhoneWorkout()
            return
        }
        guard c.uid == phoneWorkoutUID else { return }
        switch c.action {
        case .end: endPhoneWorkout(uid: c.uid, save: true)
        case .discard: endPhoneWorkout(uid: c.uid, save: false)
        case .pause: workout.setPaused(true); sendPhoneMetrics()
        case .resume: workout.setPaused(false); sendPhoneMetrics()
        }
    }

    /// 结束为 iPhone 训练进行的测量。save = 写入「健康」并把结果回传；否则放弃
    func endPhoneWorkout(uid: String?, save: Bool) {
        // 还没绑定（刚被唤起）时放弃：直接停掉
        if !save, phoneWorkoutUID == nil, phoneWorkoutPendingSince != nil {
            if let uid { finishedPhoneWorkouts.insert(uid) }
            workout.discard()
            clearPhoneWorkout()
            return
        }
        guard let bound = phoneWorkoutUID, uid == nil || uid == bound else { return }
        finishedPhoneWorkouts.insert(bound)
        clearPhoneWorkout()
        guard save else {
            workout.discard()
            PhoneConnector.shared.sendWorkoutResult(WatchWorkoutResult(uid: bound, healthWorkoutUUID: nil, activeEnergyKcal: 0,
                                                                       startedAt: .now, endedAt: .now, discarded: true))
            return
        }
        Task {
            let r = await workout.end()
            PhoneConnector.shared.sendWorkoutResult(WatchWorkoutResult(uid: bound, healthWorkoutUUID: r.workoutUUID?.uuidString,
                                                                       activeEnergyKcal: r.activeEnergyKcal,
                                                                       averageHeartRate: r.averageHeartRate,
                                                                       maxHeartRate: r.maxHeartRate,
                                                                       startedAt: r.startDate ?? r.endDate, endedAt: r.endDate,
                                                                       distanceM: r.distanceM, indoor: r.indoor))
        }
    }

    private func clearPhoneWorkout() {
        metricsTask?.cancel()
        metricsTask = nil
        phoneWorkoutUID = nil
        phoneWorkoutPendingSince = nil
        lastPhonePaused = nil
        UserDefaults.standard.removeObject(forKey: Self.phoneWorkoutKey)
    }

    /// App 被系统重新启动：接回为 iPhone 训练进行的测量
    private func recoverPhoneWorkoutIfNeeded() async -> Bool {
        guard !ownSessionActive, !workout.isRunning,
              let uid = UserDefaults.standard.string(forKey: Self.phoneWorkoutKey) else { return false }
        guard await workout.recoverExisting() else {
            UserDefaults.standard.removeObject(forKey: Self.phoneWorkoutKey)
            return false
        }
        phoneWorkoutUID = uid
        startPhoneMetrics()
        return true
    }

    // MARK: 文件

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    private func saveNow() {
        guard let training, let data = WatchCoding.encode(training) else { return }
        try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        try? data.write(to: Self.inProgressURL, options: .atomic)
    }

    private func clearSaved() {
        saveTask?.cancel()
        try? FileManager.default.removeItem(at: Self.inProgressURL)
    }
}
