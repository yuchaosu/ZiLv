import SwiftUI
import SwiftData
import UIKit
import Charts
import HealthKit

/// 训练进行中 / 编辑已结束的训练
struct SessionView: View {
    @Bindable var session: WorkoutSession
    @Bindable var profile: UserProfile
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(HealthKitManager.self) private var health
    @Query private var sessions: [WorkoutSession]
    @Query private var records: [WorkoutRecord]
    @Query private var customs: [CustomExercise]
    @State private var exercises: [SessionExercise] = []
    @State private var showPicker = false
    @State private var showGroupPicker = false
    @State private var replacing: UUID?
    @State private var prMessage: String?
    private struct ReplaceBox: Identifiable { let id: UUID }
    @State private var detailFor: Exercise?
    @State private var restEnd: Date?
    @State private var restTotal: Double = 90
    /// 这段倒计时是逐边动作的「换边」（不是组间休息）
    @State private var restIsSwitch = false
    @State private var summary: FinishSummary?
    /// 按计划的训练和计划不同：完成汇总上先问要不要更新计划
    @State private var planReview: PlanReview.Pending?
    @State private var pendingSummary: FinishSummary?
    @State private var confirmDiscard = false
    @State private var loaded = false
    @State private var finishing = false
    /// 已计入「训练页打开着」（悬浮气泡不显示）
    @State private var countedOpen = false
    private var live: LiveWorkoutManager { LiveWorkoutManager.shared }
    private var watch: WatchWorkoutCoordinator { WatchWorkoutCoordinator.shared }
    /// 使用指南的示例训练（只在内存里）：不连手表、不发通知、不开始实时记录、不保存
    private var isDemo: Bool { TourDemo.isDemo(session) }

    // 训练 / 记录进行中：不弹「第一次用这里？」的引导提示
    var body: some View { mainBody.tourBusy("session") }

    private var mainBody: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 14) {
                    header
                    if session.isActive { liveCard }
                    ForEach($exercises) { $ex in
                        ExerciseCard(exercise: $ex, sessionUID: session.uid, sessions: sessions,
                                     tour: isDemo && ex.id == exercises.first?.id,
                                     live: session.isActive && !isDemo,
                                     onSetDone: { setDone(ex.id) },
                                     onSideDone: { sideDone(ex.id) },
                                     onDetail: { detailFor = ExerciseLibrary.named(ex.name)?.withVariant(ex.effectiveVariant) },
                                     onDelete: { exercises.removeAll { $0.id == ex.id } },
                                     onMove: { delta in
                                         // 移动后跟着这个动作滚动，卡片顶部留在屏幕里（等菜单收起、新位置布局好）
                                         if move(ex.id, by: delta) { proxy.scrollAfterAppend(to: ex.id, anchor: .top, delay: 0.25) }
                                     },
                                     onReplace: { replacing = ex.id },
                                     onScheme: { applyScheme(ex.id, $0) },
                                     advice: session.isActive
                                        ? ProgressionAdvisor.advice(for: ex.name, goal: profile.goal, sessions: sessions, excluding: session.uid)
                                        : nil,
                                     coach: session.isActive ? CoachAdvice.exerciseLines(ex.baseName) : [])
                        .id(ex.id)
                    }
                    if !session.isActive { zoneSection }
                    Button {
                        // 先收起键盘：否则选完动作后焦点回到标题或重量输入框，页面跳回去
                        hideKeyboard()
                        showPicker = true
                    } label: {
                        Label("添加动作", systemImage: "plus").frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.brand)
                    Button {
                        hideKeyboard()
                        showGroupPicker = true
                    } label: {
                        Label("添加动作组", systemImage: "square.stack.3d.up.fill").frame(maxWidth: .infinity).padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                    .tint(.brand)
                    if session.isActive {
                        Button("放弃这次训练", role: .destructive) { confirmDiscard = true }.font(.footnote).padding(.top, 8)
                    }
                }
                .padding()
                .padding(.bottom, restEnd == nil ? 0 : 80)
            }
            .background(Color(.systemGroupedBackground))
            .scrollDismissesKeyboard(.interactively)
            // 点进数字输入框：已有的数值全选，直接输入就替换
            .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { n in
                guard let tf = n.object as? UITextField, tf.keyboardType == .decimalPad || tf.keyboardType == .numberPad else { return }
                DispatchQueue.main.async { tf.selectAll(nil) }
            }
            .overlay(alignment: .bottom) {
                if let restEnd {
                    RestTimerBar(end: $restEnd, total: $restTotal, endDate: restEnd, title: restIsSwitch ? "换边 · 接着做右侧" : "组间休息")
                        .tourAnchor(isDemo ? "session.rest" : nil)
                }
            }
            .overlay(alignment: .top) {
                if let prMessage {
                    Text(prMessage).font(.subheadline.bold()).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Color.orange.gradient, in: Capsule())
                        .padding(.top, 6)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.spring, value: prMessage)
            .navigationTitle(session.isActive ? "训练中" : "编辑训练")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.isActive ? "收起" : "取消") { dismiss() }
                        .tourAnchor(isDemo ? "session.close" : nil)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(session.isActive ? "完成" : "保存") { finish() }.bold().disabled(finishing)
                        .tourAnchor(isDemo ? "session.finish" : nil)
                }
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("完成") { hideKeyboard() } }
            }
            .sheet(isPresented: $showPicker) {
                NavigationStack {
                    ExerciseLibraryView(profile: profile, onPick: { e in
                        // 随时练里加的动作也是默认 2 组（小组），不加热身
                        let added = session.isQuick ? QuickWorkout.newExercise(e) : SessionExercise(exercise: e)
                        exercises.append(added)
                        prefillFromHistory()
                        showPicker = false
                        // 滚到新加的动作卡片顶部（下面紧跟「添加动作」按钮）
                        proxy.scrollAfterAppend(to: added.id, anchor: .top)
                    })
                }
            }
            .sheet(isPresented: $showGroupPicker) {
                ExerciseGroupPickerView { g in
                    // 动作组的安排（组数、次数、休息），有上次成绩的按上次带出
                    let added = PlanSessionBuilder.exercises(from: g.items, sessions: sessions)
                    exercises += added
                    prefillFromHistory()
                    showGroupPicker = false
                    if let first = added.first { proxy.scrollAfterAppend(to: first.id, anchor: .top) }
                }
            }
            .sheet(item: Binding(get: { replacing.map { ReplaceBox(id: $0) } }, set: { if $0 == nil { replacing = nil } })) { box in
                NavigationStack {
                    ExerciseLibraryView(profile: profile, onPick: { e in replace(box.id, with: e); prefillFromHistory(); replacing = nil })
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { replacing = nil } } }
                }
            }
            .sheet(item: $detailFor) { e in NavigationStack { ExerciseDetailView(exercise: e, profile: profile) } }
            .sheet(item: Binding(get: { summary.map { SummaryBox(value: $0) } }, set: { if $0 == nil { summary = nil } })) { box in
                FinishSummaryView(summary: box.value) { dismiss() }
                    .presentationDetents(box.value.zones == nil ? [.medium] : [.medium, .large])
            }
            // 和计划不同：先问要不要更新计划，处理完再出完成汇总
            .sheet(item: $planReview, onDismiss: {
                if let s = pendingSummary { pendingSummary = nil; summary = s }
            }) { p in
                PlanDiffSheet(dayTitle: p.day.title, items: p.items) { sel in
                    PlanReview.resolve(p, selected: sel, context: context)
                    planReview = nil
                }
            }
            .confirmationDialog("放弃后这次训练不会保存", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("放弃训练", role: .destructive) {
                    guard !isDemo else { return dismiss() }
                    if live.isRecording(session.uid) { live.discard() }
                    watch.discard(uid: session.uid)
                    PhoneSessionBridge.shared.ended(uid: session.uid, discarded: true)
                    LiveActivityManager.end(id: session.uid)
                    RestNotifier.schedule(at: nil)
                    context.delete(session); dismiss()
                }
            }
            .onAppear {
                if !loaded {
                    loaded = true
                    exercises = session.exercises
                    if session.isActive { prefillFromHistory() }
                }
                // 训练页打开着：不显示「训练中」悬浮气泡
                if session.isActive, !isDemo, !countedOpen { countedOpen = true; TrainingBubbleState.shared.sessionOpen += 1 }
                // 手表上对这场训练的操作直接改这里的数据
                if session.isActive, !isDemo {
                    // 自建动作的变体也发给手表（手表上可以换）
                    PhoneSessionBridge.customVariants = Dictionary(customs.map { ($0.name, $0.variants) }, uniquingKeysWith: { a, _ in a })
                    PhoneSessionBridge.shared.handler = { c in applyRemote(c) }
                    PhoneSessionBridge.shared.republish = { publishToWatch(force: true) }
                    // 手表优先：同时在 Apple Watch 上开始体能训练，测量心率和消耗（设置里可关）
                    startWatch(manual: false)
                    publishToWatch(force: true)
                }
            }
            .onDisappear {
                if countedOpen { countedOpen = false; TrainingBubbleState.shared.sessionOpen = max(0, TrainingBubbleState.shared.sessionOpen - 1) }
                guard !isDemo else { return }
                PhoneSessionBridge.shared.handler = nil
                PhoneSessionBridge.shared.republish = nil
                PhoneSessionBridge.shared.restEnd = restEnd
                PhoneSessionBridge.shared.restTotal = restTotal
                PhoneSessionBridge.shared.restIsSideSwitch = restIsSwitch
            }
            .onChange(of: exercises) { old, new in
                // 随时练：标题还是自动的就跟着动作变（「随时练 · 平板支撑 + 俯卧撑」）
                if session.isQuick, let t = QuickWorkout.updatedTitle(current: session.title, old: old, new: new) { session.title = t }
                session.exercises = new
                publishToWatch()
            }
            .onChange(of: restEnd) { _, end in
                if end == nil { restIsSwitch = false }
                guard !isDemo else { return }
                RestNotifier.schedule(at: end, sideSwitch: restIsSwitch); publishToWatch(force: true)
            }
            .task(id: session.isActive) {
                // 训练进行中每 5 秒刷新一次手表（用时、心率）
                while session.isActive, !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(5))
                    publishToWatch(force: true)
                }
            }
            }
        }
        .tourScreen("session")
        // 使用指南：在示例训练上演示（只改内存里的示例，不保存）
        .onTourRequest("session.demo.variant") { demo { ex in
            // 示例换一个不改左右记录方式的变体
            let options = ExerciseLibrary.builtinVariants(of: ex.baseName).filter { !UnilateralNames.matches($0) && !$0.contains("交替") }
            ex.setVariant(options.first { $0 != ex.effectiveVariant })
        } }
        .onTourRequest("session.demo.unilateral") { demo { ex in
            // 示例训练只在内存里改，不记住到动作
            ex.sideMode = ex.sideMode == .sideBySide ? (ExerciseLibrary.named(ex.name)?.defaultSideMode(variant: ex.effectiveVariant) ?? .bilateral) : .sideBySide
        } }
        .onTourRequest("session.demo.addSet") { demo { ex in
            var s = ex.sets.last ?? WorkoutSet()
            s.id = UUID(); s.done = false
            ex.sets.append(s)
        } }
        .onTourRequest("session.demo.setDone") {
            guard isDemo, let ex = exercises.first, let i = ex.sets.firstIndex(where: { !$0.done }) else { return }
            exercises[0].sets[i].done = true
            exercises[0].sets[i].leftDone = nil
            if exercises[0].isUnilateral { exercises[0].sets[i].fillRightSide() }
            setDone(ex.id)
        }
    }

    /// 改示例训练的第一个动作
    private func demo(_ change: (inout SessionExercise) -> Void) {
        guard isDemo, !exercises.isEmpty else { return }
        withAnimation { change(&exercises[0]) }
    }

    /// 已结束的训练：心率区间分析（示例训练显示示例数据）
    @ViewBuilder private var zoneSection: some View {
        let record = records.first { $0.sessionUID == session.uid }
        let demoZones = isDemo ? TourDemo.heartRateZones(start: session.startedAt, minutes: session.duration / 60, kind: .strength) : nil
        if record != nil || demoZones != nil {
            HeartRateZoneRecordSection(record: record, profile: profile,
                                       kind: HeartRateWorkoutKind.of(category: record?.category ?? .strength, names: exercises.map(\.name)),
                                       anchors: exercises.flatMap { $0.doneSets.compactMap(\.doneAt) }, demo: demoZones, boxed: true)
        }
    }

    private var header: some View {
        Card {
            TextField(session.displayTitle, text: $session.title).font(.title3.bold())
            if session.isQuick {
                Label("随时练 · 不算计划里的训练日", systemImage: "bolt.fill")
                    .font(.caption).foregroundStyle(Color.brand)
            }
            HStack {
                if session.isActive {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        stat(Self.clock(session.duration), "用时")
                    }
                } else {
                    DatePicker("", selection: $session.startedAt).labelsHidden()
                }
                stat("\(exercises.reduce(0) { $0 + $1.doneSets.count })", "完成组数")
                stat("\(Int(WeightUnit.training.fromKg(exercises.reduce(0) { $0 + $1.volume })))", "容量 \(WeightUnit.training.symbol)")
            }
        }
    }

    private var activity: HKWorkoutActivityType {
        session.activityTypeRaw > 0
            ? HKWorkoutActivityType(rawValue: UInt(session.activityTypeRaw)) ?? .traditionalStrengthTraining
            : FitnessActivities.suggested(for: exercises)
    }

    /// 动作的变体决定的室内 / 户外（「跑步 · 户外」等；没有 = nil）
    private var variantIndoor: Bool? { SessionStore.variantIndoor(exercises) }

    /// 测量位置：动作选了室内 / 户外变体的按变体；否则有室内 / 户外之分的类别按选择，其余按室内
    private var indoor: Bool { variantIndoor ?? (FitnessActivities.activity(activity).hasLocation ? session.indoor : true) }

    /// 实时测量：优先由 Apple Watch 测量（iPhone 开始训练时自动启动）；没有手表时可用 iPhone「健身」实时记录（iOS 26+）
    private var liveCard: some View {
        Card {
            let current = FitnessActivities.activity(activity)
            let byWatch = watch.isWatchMeasuring(session.uid)
            let recording = live.isRecording(session.uid)
            HStack {
                if byWatch {
                    Label("Apple Watch 测量中", systemImage: "applewatch.radiowaves.left.and.right")
                        .font(.subheadline.bold()).foregroundStyle(Color.red)
                } else {
                    Label(recording ? "实时记录中" : "「健身」实时记录", systemImage: recording ? "record.circle" : "applewatch.and.arrow.forward")
                        .font(.subheadline.bold())
                        .foregroundStyle(recording ? Color.red : Color.primary)
                }
                Spacer()
                Menu {
                    ForEach(FitnessActivities.all) { a in
                        Button { session.activityTypeRaw = Int(a.type.rawValue) } label: { Label(a.name, systemImage: a.symbol) }
                    }
                } label: {
                    Label(current.name, systemImage: current.symbol).font(.subheadline)
                }
                .disabled(recording || byWatch)
            }
            if current.hasLocation && !recording && !byWatch && variantIndoor == nil {
                Picker("", selection: $session.indoor) {
                    Text("室内").tag(true)
                    Text("户外").tag(false)
                }
                .pickerStyle(.segmented)
            }
            if byWatch {
                let m = watch.metrics(for: session.uid)
                HStack {
                    stat(m.map { "\(Int($0.activeEnergy))" } ?? "--", "活动千卡")
                    stat(m.map { $0.heartRate > 0 ? "\(Int($0.heartRate))" : "--" } ?? "--", "心率")
                    if let d = m?.distanceM, d > 0 {
                        stat(String(format: "%.2f", d / 1000), m?.indoor == false ? "公里" : "公里（估算）")
                    }
                }
                if let m {
                    Button {
                        watch.setPaused(!m.isPaused, uid: session.uid)
                    } label: {
                        Label(m.isPaused ? "继续手表测量" : "暂停手表测量", systemImage: m.isPaused ? "play.fill" : "pause.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            } else if recording {
                HStack {
                    stat("\(Int(live.activeEnergy))", "活动千卡")
                    stat(live.heartRate.map { "\(Int($0))" } ?? "--", "心率")
                }
            } else {
                if WatchSync.shared.watchAvailability.installed {
                    Button {
                        guard !isDemo else { return }
                        startWatch(manual: true)
                        publishToWatch(force: true)
                    } label: {
                        Label("在 Apple Watch 上测量", systemImage: "applewatch").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                if LiveWorkoutManager.isSupported {
                    Button {
                        guard !isDemo else { return }
                        Task {
                            await live.start(uid: session.uid, activity: activity, location: indoor ? .indoor : .outdoor)
                        }
                    } label: {
                        Label("开始 iPhone 实时记录", systemImage: "play.circle.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(live.sessionUID != nil)
                }
            }
            if let n = watch.note(session.uid), !byWatch { Text(n).font(.caption2).foregroundStyle(.orange) }
            Text(liveFootnote(byWatch: byWatch)).font(.caption2).foregroundStyle(.secondary)
            if let err = live.lastError, !byWatch { Text(err).font(.caption2).foregroundStyle(.orange) }
        }
    }

    private func liveFootnote(byWatch: Bool) -> String {
        if byWatch {
            return watch.metrics(for: session.uid) == nil
                ? "正在启动手表上的紫律…请戴好 Apple Watch。心率、消耗由手表测量，结束时写入「健康」。"
                : "心率、消耗由手表测量，结束时采用手表的数据并写入「健康」（只写一条）。"
        }
        if !LiveWorkoutManager.isSupported {
            return "可以在 Apple Watch 上测量（结束时优先采用手表的数据）；否则按动作强度估算。"
        }
        return "优先采用 Apple Watch 的测量；没有手表时可用 iPhone 实时记录（连接心率设备时含心率），否则按动作强度估算。"
    }

    /// 在 Apple Watch 上开始测量（自动：按设置，训练刚开始时；手动：点按钮）
    private func startWatch(manual: Bool) {
        guard session.isActive, !isDemo else { return }
        watch.startIfNeeded(uid: session.uid, startedAt: session.startedAt, activity: activity, indoor: indoor,
                            isDemo: isDemo, manual: manual)
    }

    private func stat(_ v: String, _ t: String) -> some View {
        VStack {
            Text(v).font(.title3.bold().monospacedDigit())
            Text(t).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    static func clock(_ t: TimeInterval) -> String {
        let s = Int(t)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) : String(format: "%02d:%02d", s / 60, s % 60)
    }

    /// 完成一组后：超级组接着做下一个动作（不休息），一轮做完再休息
    private func setDone(_ id: UUID) {
        guard let i = exercises.firstIndex(where: { $0.id == id }) else { return }
        // 破纪录提示
        let prev = PersonalRecords.all(sessions.filter { $0.uid != session.uid }).first { $0.name == exercises[i].baseName }
        if let last = exercises[i].sets.last(where: \.done), let msg = PersonalRecords.isRecord(last, previous: prev, unit: exercises[i].weightUnit) {
            prMessage = "🏆 \(exercises[i].displayName) \(msg)"
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            Task { try? await Task.sleep(for: .seconds(4)); prMessage = nil }
        }
        if exercises[i].scheme == .superset, i + 1 < exercises.count, exercises[i + 1].sets.contains(where: { !$0.done }) {
            restEnd = nil
            return
        }
        startRest(exercises[i].restSeconds)
    }

    /// 逐边：左侧做完 → 换边倒计时（设置 → 训练；0 = 不计时），两侧都做完才组间休息
    private func sideDone(_ id: UUID) {
        guard exercises.contains(where: { $0.id == id }) else { return }
        let s = SideSwitchPrefs.seconds
        if s > 0 { startRest(s, sideSwitch: true) } else { restEnd = nil }
    }

    /// 改训练方式：没做的组按新方式重新生成（重量按历史预测，之后可以改）
    private func applyScheme(_ id: UUID, _ scheme: TrainingScheme) {
        guard let i = exercises.firstIndex(where: { $0.id == id }), let ex = ExerciseLibrary.named(exercises[i].name) else { return }
        exercises[i].scheme = scheme
        guard ex.recordType == .weightReps else { return }
        let done = exercises[i].sets.filter(\.done)
        let pending = exercises[i].sets.filter { !$0.done && $0.kind == .working }
        let reps = pending.first?.reps ?? done.last?.reps ?? 10
        let n = max(1, exercises[i].sets.filter { $0.kind == .working }.count)
        let base = pending.first.map(\.weight).flatMap { $0 > 0 && scheme == .straight ? $0 : nil }
        let generated = SchemePlanner.sets(for: ex, scheme: scheme, reps: max(reps, 1), sets: n, base: base,
                                           baseEntry: pending.first?.weightEntry(.left), sessions: sessions, excluding: session.uid)
        let doneWorking = done.filter { $0.kind == .working }.count
        exercises[i].sets = done + generated.dropFirst(min(doneWorking, generated.count))
    }

    /// 还没做的组：计划 / 上次同一组的数值作为灰色参考值（没填），完成时没改的字段按参考值记录
    private func prefillFromHistory() {
        for e in exercises.indices {
            for i in exercises[e].sets.indices where !exercises[e].sets[i].done && exercises[e].sets[i].filled == nil {
                let p = SessionStore.previousSet(exercises[e].name, variant: exercises[e].effectiveVariant, index: i,
                                                 sessions: sessions, excluding: session.uid)
                SessionHints.prepare(&exercises[e].sets[i], recordType: exercises[e].recordType, mode: exercises[e].sideMode, previous: p)
            }
        }
    }

    private func publishToWatch(force: Bool = false) {
        guard session.isActive, !isDemo else { return }
        PhoneSessionBridge.shared.restIsSideSwitch = restIsSwitch && restEnd != nil
        LiveActivityManager.update(id: session.uid, title: session.displayTitle,
                                   state: LiveActivityManager.strengthState(exercises, startedAt: session.startedAt, restEnd: restEnd,
                                                                            sideSwitch: restIsSwitch))
        let recording = live.isRecording(session.uid) && !watch.isWatchMeasuring(session.uid)
        PhoneSessionBridge.shared.publish(session: session, exercises: exercises, restEnd: restEnd, restTotal: restTotal,
                                          heartRate: recording ? (live.heartRate ?? 0) : 0,
                                          energy: recording ? live.activeEnergy : 0, force: force)
    }

    /// 执行手表发来的操作
    private func applyRemote(_ c: WatchLiveCommand) {
        if case .finish = c { finish(); return }
        var end = restEnd, total = restTotal, sw = restIsSwitch
        PhoneSessionBridge.apply(c, to: &exercises, restEnd: &end, restTotal: &total, sideSwitch: &sw)
        restTotal = total
        restIsSwitch = sw
        restEnd = end
        publishToWatch(force: true)
    }

    /// 调整顺序；返回是否移动了
    @discardableResult
    private func move(_ id: UUID, by delta: Int) -> Bool {
        guard let i = exercises.firstIndex(where: { $0.id == id }) else { return false }
        let j = i + delta
        guard exercises.indices.contains(j) else { return false }
        withAnimation { exercises.swapAt(i, j) }
        return true
    }

    /// 替换：没做过的组换成新动作；已做过的组保留在原动作，新动作插在后面
    private func replace(_ id: UUID, with e: Exercise) {
        guard let i = exercises.firstIndex(where: { $0.id == id }) else { return }
        let old = exercises[i]
        let remaining = max(1, old.sets.filter { !$0.done }.count)
        var new = SessionExercise(exercise: e, sets: (0..<remaining).map { _ in WorkoutSet() })
        if old.sets.contains(where: \.done) {
            exercises[i].sets = old.sets.filter(\.done)
            exercises.insert(new, at: i + 1)
        } else {
            // 整个换掉：记下换的是计划里哪个动作（结束后问「更新计划」时算作替换）
            new.planExerciseID = old.planExerciseID
            exercises[i] = new
        }
    }

    private func startRest(_ seconds: Int, sideSwitch: Bool = false) {
        guard session.isActive, seconds > 0 else { return }
        restIsSwitch = sideSwitch
        // 示例训练：只显示倒计时，不请求通知权限
        if isDemo { restTotal = Double(seconds); restEnd = .now.addingTimeInterval(Double(seconds)); return }
        restTotal = Double(seconds)
        Task {
            // 第一次开始组间休息时才请求通知权限
            await RestNotifier.requestPermission()
            restEnd = .now.addingTimeInterval(Double(seconds))
        }
    }

    private func finish() {
        // 使用指南进行中只演示，不结束、不保存
        guard !TutorialCenter.isActive, !isDemo else { return }
        hideKeyboard()
        session.exercises = exercises
        // 一组都没做就结束 = 放弃：手表的测量也放弃，不存「健康」
        let nothingDone = !exercises.contains { !$0.doneSets.isEmpty }
        PhoneSessionBridge.shared.ended(uid: session.uid, discarded: session.isActive && nothingDone)
        if session.isActive {
            // 训练结束：锁屏实时活动和还没响的休息提醒一起收掉
            LiveActivityManager.end(id: session.uid)
            RestNotifier.schedule(at: nil)
            guard !finishing else { return }
            finishing = true
            Task {
                defer { finishing = false }
                let hasSets = exercises.contains { !$0.doneSets.isEmpty }
                guard hasSets else {
                    if live.isRecording(session.uid) { live.discard() }
                    watch.discard(uid: session.uid)
                    context.delete(session); dismiss(); return
                }
                // 数据优先级（WorkoutMeasurement）：紫律手表 > 其他设备（Apple Watch「体能训练」等）> iPhone 实时记录 > 估算
                let end = Date.now
                let watchResult = await watch.end(uid: session.uid)
                let watchMeasured = watchResult?.measured
                let coverage = watchResult.map {
                    WorkoutMeasurement.coverage(sessionStart: session.startedAt, sessionEnd: end, watchStart: $0.startedAt, watchEnd: $0.endedAt)
                } ?? 0
                let external = WorkoutMeasurement.usable(watchMeasured) && coverage >= WorkoutMeasurement.minimumCoverage
                    ? nil : await health.overlappingExternalWorkout(start: session.startedAt, end: end)
                let plan = WorkoutMeasurement.plan(watch: watchMeasured, watchCoverage: coverage, external: external,
                                                   iPhoneLiveRecording: live.isRecording(session.uid))
                var measured = plan.measured
                switch plan.liveAction {
                case .discard: live.discard()
                case .finishAndUse: measured = await live.finish()
                case .none: break
                }
                // 心率区间（「健康」样本 + 训练中实时心率）；没有设备实测消耗时按心率估算
                let zones = await HeartRateAnalysis.zones(start: session.startedAt, end: end, uid: session.uid,
                                                          profile: profile, health: health)
                HeartRateLiveBuffer.shared.clear(uid: session.uid)
                // 距离：跑步 / 步行 / 骑行 / 游泳没填距离的组，从「健康」取这段时间的距离（紫律手表已测到距离的不再取）
                if (measured?.distanceM ?? 0) <= 0 {
                    var ex = session.exercises
                    if await HealthDistance.fill(&ex, sessionStart: session.startedAt, sessionEnd: end, provider: health) {
                        session.exercises = ex
                    }
                }
                session.endedAt = end
                // 先问更新计划（再由首页按更新后的计划判断滚动计划算不算完成）
                let review = PlanReview.pending(session, plan: PlanLibrary.active(in: context))
                let result = SessionStore.finish(session, profile: profile, sessions: sessions, context: context, health: health,
                                              measured: measured, linkHealthWorkoutID: plan.linkHealthWorkoutID, zones: zones,
                                              heartRateKcal: HeartRateAnalysis.energyFallback(zones, measured: measured != nil,
                                                                                              body: profile.body))
                if let review { pendingSummary = result; planReview = review } else { summary = result }
                watch.clear(uid: session.uid)
                // 手表 / Apple Watch 的距离同步到 iPhone 要一会儿：现在没取到的，过一会儿再补一次
                if (measured?.distanceM ?? 0) <= 0, SessionStore.needsHealthDistance(session) {
                    SessionStore.backfillDistanceSoon(sessionUID: session.uid, context: context, provider: health, delays: [.seconds(90)])
                }
                // 手表下次训练也带出这次的成绩
                WatchSync.shared.pushPlan(context: context)
            }
        } else {
            SessionStore.refreshRecord(for: session, records: records, profile: profile, sessions: sessions)
            dismiss()
        }
    }

    private func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

private struct SummaryBox: Identifiable {
    let id = UUID()
    let value: FinishSummary
}

struct ExerciseCard: View {
    @Binding var exercise: SessionExercise
    let sessionUID: String
    let sessions: [WorkoutSession]
    /// 使用指南指向这张卡片上的控件（示例训练的第一个动作）
    var tour = false
    /// 训练进行中（不是编辑旧记录、不是引导示例）：能录轨迹的动作下多一行「录制轨迹」
    var live = false
    var onSetDone: () -> Void
    /// 逐边：左侧做完（开始换边倒计时）
    var onSideDone: () -> Void = {}
    var onDetail: () -> Void
    var onDelete: () -> Void
    /// 调整顺序（-1 上移，+1 下移）
    var onMove: ((Int) -> Void)? = nil
    /// 替换动作（器械被占用时）
    var onReplace: (() -> Void)? = nil
    /// 改训练方式
    var onScheme: ((TrainingScheme) -> Void)? = nil
    /// 力量增长建议（只是建议，可以忽略）
    var advice: ProgressionAdvice? = nil
    /// 提到这个动作的智能建议（放在同一个建议框里，排在规则建议前面）
    var coach: [CoachLine] = []
    @State private var adviceDismissed = false
    @Query(sort: \BarPathSession.date) private var barPaths: [BarPathSession]
    @Query private var customs: [CustomExercise]
    @State private var bulkEditing = false
    @State private var bulkWeight: Double = 0
    @State private var bulkEntry: WeightAmount?
    @State private var bulkReps = 0
    @State private var analyzing = false
    @State private var viewing: BarPathSession?
    /// 双手各一个：展开左右手不同重量
    @State private var splitHands = false
    private var showsHandSplit: Bool {
        exercise.sideMode == .dual && exercise.recordType == .weightReps && (splitHands || exercise.sets.contains { $0.rightWeight != nil })
    }

    /// 杠铃 / 史密斯 / 哑铃 / 壶铃类动作可以分析轨迹（nil = 不能）
    private var pathImplement: BarPathImplement? { BarPathLift.implement(for: exercise, customs: customs) }
    private var supportsBarPath: Bool { pathImplement != nil }
    private var linkedPaths: [BarPathSession] {
        barPaths.filter { $0.belongs(toSession: sessionUID, exercise: exercise.name) }
    }
    /// 可选的变体：自建（或改过的内置）动作用自己的；内置用动作库的；旧数据里的变体不在列表里时也列出来
    private var variantOptions: [String] {
        var list = customs.first(where: { $0.name == exercise.baseName })?.variants
            ?? ExerciseLibrary.builtinVariants(of: exercise.baseName)
        if let v = exercise.effectiveVariant, !list.contains(v) { list.insert(v, at: 0) }
        return list
    }
    private var currentWeight: Double {
        exercise.sets.last(where: \.done)?.weight ?? exercise.sets.first?.weight ?? 0
    }

    var body: some View {
        Card {
            HStack {
                Button(action: onDetail) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(exercise.displayName).font(.headline).foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                            if exercise.scheme != .straight {
                                Label(exercise.scheme.title, systemImage: exercise.scheme.symbol)
                                    .font(.caption2.bold()).foregroundStyle(Color.brand)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.brand.opacity(0.12), in: Capsule())
                            }
                        }
                        if let best = bestText { Text(best).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                Spacer()
                Menu {
                    Button { onDetail() } label: { Label("动作详情与历史", systemImage: "info.circle") }
                    if let onMove {
                        Button { onMove(-1) } label: { Label("上移", systemImage: "arrow.up") }
                        Button { onMove(1) } label: { Label("下移", systemImage: "arrow.down") }
                    }
                    if let onReplace { Button(action: onReplace) { Label("替换动作", systemImage: "arrow.triangle.swap") } }
                    if let onScheme, exercise.recordType == .weightReps || exercise.recordType == .reps {
                        Menu("训练方式：\(exercise.scheme.title)") {
                            ForEach(TrainingScheme.allCases) { sc in
                                Button { onScheme(sc) } label: { Label(sc.title, systemImage: sc.symbol) }
                            }
                        }
                    }
                    if (exercise.recordType == .weightReps || exercise.recordType == .reps) && exercise.remainingCount > 0 {
                        Button {
                            let ref = exercise.sets.first { !$0.done } ?? exercise.sets.last ?? WorkoutSet()
                            bulkWeight = ref.weight; bulkEntry = ref.weightEntry(.left); bulkReps = ref.reps; bulkEditing = true
                        } label: { Label(RemainingSets.label(exercise.remainingCount), systemImage: "square.on.square") }
                    }
                    if exercise.recordType == .weightReps {
                        // 这台器械 / 这副哑铃是磅（或公斤）：只改显示，记住到这个动作
                        Button { exercise.weightUnit = exercise.weightUnit.toggled } label: {
                            Label("重量单位：\(exercise.weightUnit.symbol) → 改用 \(exercise.weightUnit.toggled.symbol)", systemImage: "scalemass")
                        }
                    }
                    if exercise.recordType != .distanceTime {
                        // 左右记录方式：改了按动作记住（示例训练不记）
                        Picker(selection: Binding(get: { exercise.sideMode }, set: { m in
                            if tour || TutorialCenter.isActive { exercise.sideMode = m } else { exercise.changeSideMode(m) }
                            if m != .dual { splitHands = false }
                        })) {
                            ForEach(SideMode.options(for: exercise.recordType)) { m in
                                Label(m.title, systemImage: m.symbol).tag(m)
                            }
                        } label: {
                            Label("左右记录：\(exercise.sideMode.shortTitle)", systemImage: exercise.sideMode.symbol)
                        }
                        .pickerStyle(.menu)
                        if exercise.sideMode == .dual && exercise.recordType == .weightReps {
                            Button {
                                if showsHandSplit {
                                    splitHands = false
                                    for i in exercise.sets.indices { exercise.sets[i].rightWeight = nil; exercise.sets[i].rightWeightEntry = nil }
                                } else { splitHands = true }
                            } label: {
                                Label(showsHandSplit ? "左右手同重量" : "左右手不同重量", systemImage: "hand.raised")
                            }
                        }
                    }
                    // 训练进行中用卡片上的「录制轨迹」开关；编辑旧记录时可从这里补一段视频分析
                    if supportsBarPath && !live {
                        Button { analyzing = true } label: { Label("分析轨迹", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
                    }
                    Menu("组间休息 \(exercise.restSeconds) 秒") {
                        ForEach([0, 30, 60, 90, 120, 180, 240], id: \.self) { s in
                            Button(s == 0 ? "不计时" : "\(s) 秒") { exercise.restSeconds = s }
                        }
                    }
                    Button(role: .destructive) { onDelete() } label: { Label("删除动作", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3)
                }
                .tourAnchor(tour ? "session.more" : nil)
            }

            if !variantOptions.isEmpty { variantMenu.tourAnchor(tour ? "session.variant" : nil) }
            if !adviceDismissed, advice != nil || !coach.isEmpty { adviceBox(advice) }
            if exercise.sideMode != .bilateral && exercise.recordType != .distanceTime {
                HStack(spacing: 6) {
                    Label(Self.modeHint(exercise.sideMode, split: showsHandSplit), systemImage: exercise.sideMode.symbol)
                    Spacer()
                    if let b = exercise.sideBalance {
                        Text(b.text).foregroundStyle(b.weaker == nil ? Color.secondary : Color.orange)
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("session.sideMode")
            }

            HStack {
                Text("组").frame(width: 30)
                Spacer()
                switch exercise.recordType {
                case .time:
                    durationMenu.frame(width: 64)
                    Color.clear.frame(width: 30)
                case .distanceTime:
                    // 有氧以计时为主：时长在前，距离选填
                    durationMenu.frame(width: 64)
                    VStack(spacing: 0) { distanceMenu; Text("选填").font(.caption2) }.frame(width: 64)
                    Color.clear.frame(width: 30)
                case .weightReps:
                    VStack(spacing: 0) {
                        weightUnitMenu
                        // 双手各一个 / 交替：重量是每手的
                        if exercise.sideMode.perHand && !showsHandSplit { Text("每手").font(.caption2) }
                    }
                    .frame(width: 64).tourAnchor(tour ? "session.unit" : nil)
                    Text(exercise.sideMode.perSide ? "每边次" : "次").frame(width: 64)
                    Color.clear.frame(width: 30)
                default:
                    ForEach(columns, id: \.self) { Text($0).frame(width: 64) }
                    Color.clear.frame(width: 30)
                }
                Image(systemName: "checkmark").frame(width: 34)
            }
            .font(.caption).foregroundStyle(.secondary)

            ForEach(Array(exercise.sets.enumerated()), id: \.element.id) { i, _ in
                SetRow(set: $exercise.sets[i], index: workingIndex(i), recordType: exercise.recordType,
                       durationUnit: exercise.durationUnit, distanceUnit: exercise.distanceUnit,
                       weightUnit: exercise.weightUnit, exerciseName: exercise.name, mode: exercise.sideMode, splitHands: showsHandSplit,
                       previous: SessionStore.previousSet(exercise.name, variant: exercise.effectiveVariant, index: i,
                                                                 sessions: sessions, excluding: sessionUID),
                       onDone: onSetDone, onSideDone: onSideDone, doneAnchor: tour && i == 0 ? "session.setDone" : nil)
                    .tourAnchor(tour && i == 0 ? "session.firstSet" : nil)
                    .contextMenu {
                        Button(role: .destructive) { exercise.sets.remove(at: i) } label: { Label("删除这组", systemImage: "trash") }
                    }
            }

            if !linkedPaths.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(linkedPaths) { p in
                            Button { viewing = p } label: {
                                Label("\(exercise.weightUnit.text(p.weightKg)) · \(p.repCount)次" + (p.meanVelocity > 0 ? String(format: " · %.2fm/s", p.meanVelocity) : ""),
                                      systemImage: p.isWrist ? "applewatch" : "point.topleft.down.to.point.bottomright.curvepath")
                                    .font(.caption)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }

            if live && supportsBarPath { pathRecordRow }

            HStack {
                Button {
                    var s = exercise.sets.last ?? WorkoutSet()
                    s.id = UUID(); s.done = false
                    if s.kind == .warmup { s.kind = .working }
                    exercise.sets.append(s)
                } label: { Label("加一组", systemImage: "plus") }
                Spacer()
                if exercise.sets.count > 1 {
                    Button { exercise.sets.removeLast() } label: { Label("减一组", systemImage: "minus") }
                        .foregroundStyle(.secondary)
                }
            }
            .font(.subheadline)
            .buttonStyle(.borderless)
            .tourAnchor(tour ? "session.addSet" : nil)
        }
        .tourAnchor(tour ? "session.card" : nil)
        .sheet(isPresented: $bulkEditing) {
            NavigationStack {
                Form {
                    if exercise.recordType == .weightReps {
                        NumberField(title: "重量", value: $bulkWeight.inWeightUnit(exercise.weightUnit, entry: $bulkEntry), unit: exercise.weightUnit.symbol,
                                    fractionDigits: 1, range: exercise.weightUnit.range(kg: 0...500))
                    }
                    NumberField("次数", value: $bulkReps, unit: "次", range: 0...200)
                    Text("从当前组到最后一组，跳过已完成的组（\(exercise.remainingCount) 组）。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .navigationTitle(RemainingSets.label(exercise.remainingCount)).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { bulkEditing = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("应用") {
                            exercise.applyToRemaining(from: nil, weight: bulkWeight, reps: bulkReps, entry: bulkEntry)
                            bulkEditing = false
                        }
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $analyzing) {
            BarPathNewView(exerciseName: exercise.name, weightKg: currentWeight, workoutSessionUID: sessionUID,
                           implement: pathImplement)
        }
        .sheet(item: $viewing) { p in
            NavigationStack {
                BarPathSessionDetailView(session: p)
                    .toolbar { Button("关闭") { viewing = nil } }
            }
        }
    }

    /// 「录制轨迹」：默认关（只用手表加速度计记腕部轨迹 / 自动计组，照旧）；
    /// 打开 → 进入轨迹分析的拍摄页（预填这个动作和器械，不自动开相机）；关掉拍摄页开关回到关
    private var pathRecordRow: some View {
        Toggle(isOn: $analyzing) {
            VStack(alignment: .leading, spacing: 1) {
                Label("录制轨迹", systemImage: "video")
                Text(analyzing ? "拍视频分析\(pathImplement?.title ?? "")轨迹" : "不录制，只用手表加速度计")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .tint(.brand)
        .accessibilityIdentifier("session.recordPath")
    }

    /// 卡片上的一行说明
    static func modeHint(_ m: SideMode, split: Bool) -> String {
        switch m {
        case .bilateral: return ""
        case .dual: return split ? "双手各一个：左右手分别填重量" : "双手各一个：重量填每手的，容量 × 2"
        case .alternating: return "交替：一组里左右交替，记每边次数"
        case .sideBySide: return "逐边：先做左侧，勾选后换边，再做右侧"
        }
    }

    /// 变体选择（标准 / 宽握 / V把…），在动作内部切换，历史按动作连续
    private var variantMenu: some View {
        Menu {
            Picker("变体", selection: Binding(get: { exercise.effectiveVariant }, set: { exercise.setVariant($0) })) {
                Text("标准").tag(String?.none)
                ForEach(variantOptions, id: \.self) { Text($0).tag(String?.some($0)) }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.triangle.branch")
                Text("变体：\(exercise.effectiveVariant ?? "标准")")
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9))
            }
            .font(.caption.bold())
            .foregroundStyle(Color.brand)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Color.brand.opacity(0.1), in: Capsule())
        }
        .accessibilityLabel("变体：\(exercise.effectiveVariant ?? "标准")")
    }

    /// 只是建议：智能建议（星光）在前，规则建议（加重 / 保持 / 减量）在后；不会自动填进输入框
    private func adviceBox(_ a: ProgressionAdvice?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(coach) { CoachLineView(line: $0) }
            if let a {
                Label(a.title, systemImage: a.kind == .deload ? "arrow.down.right.circle" : a.kind == .keep ? "checkmark.seal" : "chart.line.uptrend.xyaxis")
                    .font(.subheadline.bold())
                    .foregroundStyle(a.kind == .deload ? Color.orange : Color.brand)
                Text(a.reason).font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                if let a, a.canApply {
                    Button("采用") {
                        ProgressionAdvisor.apply(a, to: &exercise.sets)
                        adviceDismissed = true
                    }
                    .buttonStyle(.borderedProminent).tint(.brand)
                }
                Button(a?.canApply == true ? "忽略" : "知道了") { adviceDismissed = true }.buttonStyle(.bordered)
                Spacer()
                Text("只是建议").font(.caption2).foregroundStyle(.tertiary)
            }
            .font(.subheadline)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.brand.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    private var durationMenu: some View {
        Menu {
            Picker("时长单位", selection: Binding(get: { exercise.durationUnit }, set: { exercise.durationUnit = $0 })) {
                ForEach(DurationUnit.allCases) { Text($0.symbol).tag($0) }
            }
        } label: {
            HStack(spacing: 1) { Text(exercise.durationUnit.symbol); Image(systemName: "chevron.down").font(.system(size: 8)) }
        }
        .accessibilityLabel("时长单位：\(exercise.durationUnit.symbol)")
    }

    /// 重量单位（kg / lb）：记住到这个动作，可恢复为跟随器械 / 训练单位
    private var weightUnitMenu: some View {
        let name = exercise.baseName
        return Menu {
            Picker("重量单位", selection: Binding(get: { exercise.weightUnit }, set: { exercise.weightUnit = $0 })) {
                ForEach(WeightUnit.allCases) { Text($0.title).tag($0) }
            }
            if WeightUnit.exerciseOverride(name) != nil {
                Button("恢复默认（按器械 / 训练单位）") { WeightUnit.setExerciseOverride(nil, for: name) }
            }
        } label: {
            HStack(spacing: 1) { Text(exercise.weightUnit.symbol); Image(systemName: "chevron.down").font(.system(size: 8)) }
        }
        .accessibilityLabel("重量单位：\(exercise.weightUnit.symbol)")
    }

    private var distanceMenu: some View {
        Menu {
            Picker("距离单位", selection: Binding(get: { exercise.distanceUnit }, set: { exercise.distanceUnit = $0 })) {
                ForEach(DistanceUnit.allCases) { Text($0.symbol).tag($0) }
            }
        } label: {
            HStack(spacing: 1) { Text(exercise.distanceUnit.symbol); Image(systemName: "chevron.down").font(.system(size: 8)) }
        }
        .accessibilityLabel("距离单位：\(exercise.distanceUnit.symbol)")
    }

    private var columns: [String] {
        switch exercise.recordType {
        case .weightReps: return [exercise.weightUnit.symbol, "次"]
        case .reps: return ["次"]
        case .time: return ["秒"]
        case .distanceTime: return ["分钟", "km"]
        }
    }

    /// 正式组编号（热身组显示"热"）
    private func workingIndex(_ i: Int) -> String {
        let s = exercise.sets[i]
        if s.kind != .working { return s.kind.short }
        return "\(exercise.sets[...i].filter { $0.kind == .working }.count)"
    }

    private var bestText: String? {
        guard exercise.recordType == .weightReps else { return nil }
        let best = SessionStore.best1RM(exercise.name, sessions: sessions, excluding: sessionUID)
        guard best > 0 else { return nil }
        let u = exercise.weightUnit
        // 选了变体：同时给出这个变体自己的最佳
        if let v = exercise.effectiveVariant {
            let vb = SessionStore.best1RM(exercise.name, sessions: sessions, excluding: sessionUID, variant: .only(v))
            if vb > 0 && abs(vb - best) > 0.01 { return "历史最佳 1RM ≈ \(u.text(best))（\(v) \(u.text(vb))）" }
        }
        return "历史最佳 1RM ≈ \(u.text(best))"
    }
}

struct SetRow: View {
    @Binding var set: WorkoutSet
    let index: String
    let recordType: RecordType
    var durationUnit: DurationUnit = .second
    var distanceUnit: DistanceUnit = .km
    var weightUnit: WeightUnit
    var exerciseName: String = ""
    /// 左右记录方式：交替左右各一行、一个勾选框管一对；逐边左右各一行、各有勾选框；双手各一个展开时左右手各一行重量
    var mode: SideMode = .bilateral
    /// 双手各一个：展开了左右手不同重量
    var splitHands = false
    let previous: WorkoutSet?
    var onDone: () -> Void
    /// 逐边：左侧做完
    var onSideDone: () -> Void = {}
    /// 使用指南指向勾选框
    var doneAnchor: TourAnchor? = nil
    @State private var showTimer = false

    /// 左右各一行（交替、逐边，或双手各一个展开了左右手重量）
    private var sided: Bool { recordType != .distanceTime && (mode.recordsSides || (mode == .dual && splitHands && recordType == .weightReps)) }
    /// 逐边：左右各有勾选框
    private var bySide: Bool { mode == .sideBySide && recordType != .distanceTime }

    var body: some View {
        HStack {
            Button { set.kind = set.kind.next } label: {
                Text(index).font(.subheadline.bold())
                    .frame(width: 30, height: 30)
                    .background(kindColor.opacity(0.18), in: RoundedRectangle(cornerRadius: 6))
                    .foregroundStyle(kindColor)
            }
            .buttonStyle(.borderless)

            Spacer(minLength: 0)

            if sided {
                VStack(spacing: 4) {
                    sideRow(.left)
                    sideRow(.right)
                }
            } else {
                fields
            }

            if (recordType == .weightReps || recordType == .reps) && !bySide {
                rirColumn
            }
            if bySide {
                // 逐边：勾选框在每一侧的行里
                EmptyView()
            } else if (recordType == .time || recordType == .distanceTime) && !set.done {
                // 计时类：不打对钩，开始正计时 / 倒计时，到时（或点完成）即完成这组；长按可直接记为完成（已手动填了时长时）
                Button { showTimer = true } label: {
                    Image(systemName: PhoneSessionBridge.shared.setTimer?.setID == set.id ? "stopwatch.fill" : "play.circle.fill")
                        .font(.title2).foregroundStyle(Color.brand)
                }
                .buttonStyle(.borderless)
                .frame(width: 34)
                .accessibilityLabel("开始计时")
                .contextMenu {
                    if set.seconds > 0 {
                        Button { set.done = true; onDone() } label: { Label("按填的时长记为完成", systemImage: "checkmark") }
                    }
                }
                .tourAnchor(doneAnchor)
            } else {
            Button {
                if !set.done { complete() }
                set.done.toggle()
                // 交替：左右都做完才勾选（一个勾选框管一对），右侧没单独改过就与左侧相同
                if set.done && mode.recordsSides && recordType != .distanceTime { set.fillRightSide() }
                if set.done {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    onDone()
                }
            } label: {
                Image(systemName: set.done ? "checkmark.square.fill" : "square")
                    .font(.title2)
                    .foregroundStyle(set.done ? Color.brand : .secondary)
            }
            .buttonStyle(.borderless)
            .frame(width: 34)
            .accessibilityLabel(set.done ? "已完成这组" : "完成这组")
            .accessibilityIdentifier("set.done")
            .tourAnchor(doneAnchor)
            }
        }
        .padding(.vertical, 2)
        .background(set.done ? Color.brand.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 6))
    }

    /// 双侧（普通）组的输入框
    @ViewBuilder
    private var fields: some View {
        switch recordType {
        case .weightReps:
            field($set.weight.inWeightUnit(weightUnit, entry: $set.weightEntry), filled: .weight, placeholder: weightPlaceholder(.left))
            intField($set.reps, filled: .reps, placeholder: set.hint?.reps ?? previous?.reps)
        case .reps:
            intField($set.reps, filled: .reps, placeholder: set.hint?.reps ?? previous?.reps)
        case .time:
            field(durationBinding, filled: .seconds, placeholder: secondsPlaceholder)
            timerButton
        case .distanceTime:
            // 时长在前；距离选填，输入框起始为空，不显示上次的距离作建议
            field(durationBinding, filled: .seconds, placeholder: set.hint?.seconds.map { durationUnit.value(fromSeconds: $0) })
            // 用户改了距离：以用户为准（不再标「来自健康」）
            field(Binding(get: { distanceUnit.value(fromKm: set.distanceKm) },
                          set: { v in
                              let km = distanceUnit.toKm(v)
                              guard abs(km - set.distanceKm) > 0.0005 else { return }
                              set.distanceKm = km
                              set.distanceSource = nil
                          }),
                  filled: .distance, placeholder: nil, emptyHint: "选填")
                .overlay(alignment: .bottomTrailing) {
                    if set.distanceFromHealth {
                        Text("健康").font(.system(size: 8)).foregroundStyle(.secondary).offset(y: 9)
                            .accessibilityLabel("距离来自健康")
                    }
                }
            timerButton
        }
    }

    /// 余力（完成后才可选）；没完成的组也留出位置，完成前后输入框不左右跳（单侧组尤其明显）
    @ViewBuilder
    private var rirColumn: some View {
        if !set.done {
            Color.clear.frame(width: 30)
        } else {
            Menu {
                Picker("余力", selection: $set.rir) {
                    Text("不记").tag(Int?.none)
                    ForEach(0..<5) { n in Text(n == 4 ? "还能 4 次以上" : "还能 \(n) 次").tag(Int?.some(n)) }
                }
            } label: {
                Text(set.rir.map { "余\($0 == 4 ? "4+" : "\($0)")" } ?? "余?").font(.caption2.monospacedDigit())
                    .foregroundStyle(set.rir == nil ? Color.secondary : Color.brand)
                    .frame(width: 30)
            }
            .accessibilityLabel("余力：这组做完还能做几次")
        }
    }

    /// 逐边：这一侧的勾选框。左侧勾选 = 左侧做完（开始换边）；右侧勾选 = 整组完成（开始组间休息）
    private func sideCheck(_ side: BodySide) -> some View {
        let on = side == .left ? (set.done || set.leftDone == true) : set.done
        return Button {
            if side == .left {
                if set.done { return }   // 整组已完成：先取消右侧
                if set.leftDone == true { set.leftDone = nil; return }
                complete()
                set.leftDone = true
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onSideDone()
            } else {
                if !set.done { complete() }
                set.done.toggle()
                if set.done {
                    set.leftDone = nil
                    set.fillRightSide()
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    onDone()
                } else {
                    set.leftDone = true
                }
            }
        } label: {
            Image(systemName: on ? "checkmark.square.fill" : "square")
                .font(.title2)
                .foregroundStyle(on ? (side == .left && !set.done ? Color.orange : Color.brand) : .secondary)
        }
        .buttonStyle(.borderless)
        .frame(width: 34)
        .accessibilityLabel(side == .left ? "左侧完成" : "右侧完成")
        .tourAnchor(side == .left ? doneAnchor : nil)
    }

    /// 单侧组的一行：左 / 右标签 + 这一侧的重量、次数（或时长）。右侧没单独填时显示与左侧相同
    private func sideRow(_ side: BodySide) -> some View {
        let weight = Binding<Double>(get: { set.displayWeight(side, in: weightUnit) }, set: { set.setWeight($0, in: weightUnit, side) })
        let reps = Binding<Int>(get: { set.reps(side) }, set: { set.setReps($0, side) })
        let seconds = Binding<Double>(get: { (durationUnit.value(fromSeconds: set.seconds(side)) * 100).rounded() / 100 },
                                      set: { set.setSeconds(durationUnit.toSeconds($0), side) })
        return HStack(spacing: 8) {  // 与普通组输入框间距一致，左右列对齐
            Text(side.title)
                .font(.caption.bold())
                .frame(width: 20, height: 20)
                .background((side == .left ? Color.brand : Color.orange).opacity(0.18), in: Circle())
                .foregroundStyle(side == .left ? Color.brand : Color.orange)
                .accessibilityLabel(side == .left ? "左侧" : "右侧")
            switch recordType {
            case .weightReps:
                field(weight, filled: side == .left ? .weight : nil, placeholder: weightPlaceholder(side))
                if mode == .dual {
                    // 双手各一个：次数只有一个（左手一行）
                    if side == .left { intField($set.reps, filled: .reps, placeholder: set.hint?.reps ?? previous?.reps) } else { Text("同").font(.caption).foregroundStyle(.tertiary).frame(width: 64) }
                } else {
                    intField(reps, filled: side == .left ? .reps : nil, placeholder: (side == .left ? set.hint?.reps : nil) ?? previous.map { $0.reps(side) })
                }
            case .reps:
                intField(reps, filled: side == .left ? .reps : nil, placeholder: (side == .left ? set.hint?.reps : nil) ?? previous.map { $0.reps(side) })
            case .time:
                field(seconds, filled: side == .left ? .seconds : nil,
                      placeholder: (side == .left ? set.hint?.seconds : nil).map { durationUnit.value(fromSeconds: $0) }
                        ?? previous.map { durationUnit.value(fromSeconds: $0.seconds(side)) })
                if side == .left { timerButton } else { Color.clear.frame(width: 30) }
            case .distanceTime:
                EmptyView()
            }
            if bySide {
                // 余力在右侧一行（整组完成后），与表头的列对齐
                if side == .right && (recordType == .weightReps || recordType == .reps) { rirColumn }
                else if recordType == .weightReps || recordType == .reps { Color.clear.frame(width: 30) }
                sideCheck(side)
            }
        }
        .opacity(bySide && side == .right && set.leftDone != true && !set.done ? 0.55 : 1)
    }

    private var durationBinding: Binding<Double> {
        Binding(get: { (durationUnit.value(fromSeconds: set.seconds) * 100).rounded() / 100 },
                set: { set.seconds = durationUnit.toSeconds($0) })
    }

    private var timerButton: some View {
        Button { showTimer = true } label: {
            Image(systemName: "stopwatch").font(.body)
        }
        .buttonStyle(.borderless)
        .frame(width: 30)
        .accessibilityLabel("计时")
        .onChange(of: PhoneSessionBridge.shared.setTimer?.setID) { _, id in
            // 手表上开始了这组的计时：iPhone 也打开同一个计时
            if id == set.id, !showTimer { showTimer = true }
        }
        .sheet(isPresented: $showTimer) {
            SetTimerSheet(title: exerciseName, target: set.seconds > 0 ? set.seconds : (previous?.seconds ?? 0),
                          unit: durationUnit, setID: set.id) { seconds in
                set.seconds = seconds
                set.markFilled(.seconds)
                if !set.done {
                    set.done = true
                    onDone()
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    /// 输入框里显示数值（否则空着，显示灰色参考值）：填过的（填 0 也显示）；完成了的非 0 值
    private func shown(_ value: Double, _ f: SetFields?) -> Bool {
        guard let f else { return value != 0 }
        if set.done { return value != 0 || set.isFilled(f) }
        return set.isFilled(f) && (value != 0 || set.filled != nil)
    }

    private var kindColor: Color {
        switch set.kind {
        case .warmup: return .orange
        case .working: return .primary
        case .drop: return .purple
        case .failure: return .red
        }
    }

    private var isEmpty: Bool {
        switch recordType {
        case .weightReps: return set.reps == 0
        case .reps: return set.reps == 0
        case .time: return set.seconds == 0
        case .distanceTime: return set.seconds == 0
        }
    }

    /// 完成这一组时：没填的字段按灰色参考值记录；旧数据没有参考值、又没填时按上次同一组
    private func complete() {
        set.adoptHint()
        if let previous, isEmpty { fill(from: previous) }
    }

    /// 灰色参考值（没有时按上次同一组）
    private func weightPlaceholder(_ side: BodySide) -> Double? {
        if side == .left, let w = set.hint?.weight { return weightUnit.value(w, entry: set.hint?.weightEntry) }
        return previous.map { $0.displayWeight(side, in: weightUnit) }
    }

    private var secondsPlaceholder: Double? {
        (set.hint?.seconds ?? previous?.seconds).map { durationUnit.value(fromSeconds: $0) }
    }

    private func fill(from p: WorkoutSet) {
        if set.weight == 0 { set.copyWeight(from: p) }
        if set.reps == 0 { set.reps = p.reps }
        // 右侧按上次（重量连同输入原值）；双手各一个只带右手重量
        if mode != .bilateral, recordType != .distanceTime, p.hasSides, !set.hasSides {
            if recordType == .weightReps { set.copyRightWeight(from: p) }
            if mode.recordsSides { set.rightReps = p.rightReps; set.rightSeconds = p.rightSeconds }
        }
        if set.seconds == 0 { set.seconds = p.seconds }
        // 有氧距离不按上次补（没填 = 没有，不是上次的值）
    }

    /// filled：这个输入框对应的字段（没填时显示灰色参考值；输入了就记为已填，填 0 也算；清空 = 回到没填）
    private func field(_ v: Binding<Double>, filled f: SetFields?, placeholder: Double?, emptyHint: String = "0") -> some View {
        TextField(placeholder.map { $0.cleanString } ?? emptyHint,
                  value: Binding(get: { shown(v.wrappedValue, f) ? v.wrappedValue : nil },
                                 set: { n in
                                     guard let f else { v.wrappedValue = n ?? 0; return }
                                     if let n { v.wrappedValue = n; set.markFilled(f) } else { set.clearFilled(f) }
                                 }),
                  format: .number)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.center)
            .frame(width: 64)
            .padding(.vertical, 5)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 6))
    }

    private func intField(_ v: Binding<Int>, filled f: SetFields?, placeholder: Int?) -> some View {
        TextField(placeholder.map(String.init) ?? "0",
                  value: Binding(get: { shown(Double(v.wrappedValue), f) ? v.wrappedValue : nil },
                                 set: { n in
                                     guard let f else { v.wrappedValue = n ?? 0; return }
                                     if let n { v.wrappedValue = n; set.markFilled(f) } else { set.clearFilled(f) }
                                 }),
                  format: .number)
            .keyboardType(.numberPad)
            .multilineTextAlignment(.center)
            .accessibilityIdentifier("set.int")
            .frame(width: 64)
            .padding(.vertical, 5)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 6))
    }
}

/// 组间休息倒计时
struct RestTimerBar: View {
    @Binding var end: Date?
    @Binding var total: Double
    let endDate: Date
    var title = "组间休息"

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            let left = max(0, endDate.timeIntervalSince(ctx.date))
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(Color.brand.opacity(0.2), lineWidth: 4)
                    Circle().trim(from: 0, to: left / max(total, 1))
                        .stroke(Color.brand, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 34, height: 34)
                VStack(alignment: .leading) {
                    Text(title).font(.caption).foregroundStyle(.secondary)
                    Text(SessionView.clock(left)).font(.title2.bold().monospacedDigit())
                }
                Spacer()
                Button("-15") { shift(-15) }.buttonStyle(.bordered)
                Button("+15") { shift(15) }.buttonStyle(.bordered)
                Button("跳过") { end = nil }.buttonStyle(.borderedProminent).tint(.brand)
            }
            .padding()
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
        .task(id: endDate) {
            let wait = endDate.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled, end == endDate else { return }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            end = nil
        }
    }

    private func shift(_ s: Double) {
        guard let e = end else { return }
        let n = max(Date.now.addingTimeInterval(1), e.addingTimeInterval(s))
        total = max(total + s, 1)
        end = n
    }
}

struct FinishSummaryView: View {
    let summary: FinishSummary
    var onClose: () -> Void

    var body: some View {
        NavigationStack {
        ScrollView {
        VStack(spacing: 18) {
            Image(systemName: "checkmark.seal.fill").font(.system(size: 48)).foregroundStyle(Color.brand)
            Text("训练完成").font(.title2.bold())
            HStack {
                item("\(Int(summary.minutes))", "分钟")
                item("\(summary.sets)", "组")
                item("\(Int(WeightUnit.training.fromKg(summary.volume)))", "容量 \(WeightUnit.training.symbol)")
                item("\(Int(summary.calories))", "千卡")
            }
            Text("消耗来源：\(summary.source)" + (summary.averageHeartRate.map { " · 平均心率 \(Int($0.rounded()))" } ?? "")
                 + (summary.maxHeartRate.map { " · 最高 \(Int($0.rounded()))" } ?? ""))
                .font(.caption).foregroundStyle(.secondary)
            if !summary.prs.isEmpty {
                Label("破纪录：\(summary.prs.joined(separator: "、"))", systemImage: "trophy.fill")
                    .foregroundStyle(.orange).font(.subheadline)
            }
            if let z = summary.zones {
                // 上拉看完整的心率区间分析
                HeartRateZoneCard(zones: z, kind: summary.zoneKind, anchors: summary.setTimes)
                    .padding()
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
        }
        .toolbar {
            // 关闭按钮放右上角
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") { onClose() }.bold().accessibilityIdentifier("finish-summary-done")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled()
    }

    private func item(_ v: String, _ t: String) -> some View {
        VStack {
            Text(v).font(.title3.bold().monospacedDigit())
            Text(t).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// 动作历史：最大重量、估算 1RM、容量曲线、每次的组。默认所有变体连续统计，可以按变体筛选
struct ExerciseHistoryView: View {
    let name: String
    let recordType: RecordType
    @Binding var filter: VariantFilter
    @Query(sort: \WorkoutSession.startedAt, order: .reverse) private var sessions: [WorkoutSession]

    init(name: String, recordType: RecordType, filter: Binding<VariantFilter> = .constant(.all)) {
        self.name = name
        self.recordType = recordType
        _filter = filter
    }

    /// 这个动作的重量单位
    private var unit: WeightUnit { WeightUnit.forExercise(name) }

    var body: some View {
        let all = SessionStore.history(of: name, in: sessions)
        let usedVariants = SessionStore.bestByVariant(all)
        let items = all.filter { filter.includes($0.variant) }
        if usedVariants.count > 1 || usedVariants.contains(where: { $0.variant != nil }) {
            Section {
                Picker("变体", selection: $filter) {
                    Text("全部").tag(VariantFilter.all)
                    ForEach(usedVariants.map(\.variant), id: \.self) { v in Text(v ?? "标准").tag(VariantFilter.only(v)) }
                }
                if recordType == .weightReps {
                    ForEach(usedVariants, id: \.variant) { b in
                        LabeledContent(b.variant ?? "标准", value: "1RM \(unit.text(b.best1RM)) · \(b.count) 次")
                    }
                }
            } header: {
                Text("按变体")
            } footer: {
                Text("个人纪录默认把所有变体放在一起算；这里可以只看某个变体。")
            }
        }
        if items.isEmpty {
            Section("历史") { Text(all.isEmpty ? "还没有记录" : "这个变体还没有记录").foregroundStyle(.secondary) }
        } else {
            if recordType == .weightReps {
                let best1RM = items.map(\.exercise.best1RM).max() ?? 0
                let maxW = items.map(\.exercise.maxWeight).max() ?? 0
                let maxVol = items.map(\.exercise.volume).max() ?? 0
                Section(filter == .all ? "个人纪录" : "个人纪录（\(filterTitle)）") {
                    LabeledContent("最大重量", value: unit.text(maxW))
                    LabeledContent("估算 1RM（Epley）", value: unit.text(best1RM))
                    LabeledContent("单次最大容量", value: "\(Int(unit.fromKg(maxVol))) \(unit.symbol)")
                    LabeledContent("训练次数", value: "\(items.count)")
                    if let best = SideBests.of(items.map(\.exercise)) {
                        LabeledContent("左 / 右最佳 1RM", value: "\(unit.text(best.left)) / \(unit.text(best.right))")
                    }
                }
                Section("趋势") {
                    HistoryChart(items: items, unit: unit)
                }
            }
            Section("历史记录") {
                ForEach(items.prefix(30)) { h in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(h.date.formatted(.dateTime.year().month().day().locale(.zhCN)))
                            if let v = h.variant {
                                Text(v).font(.caption.bold()).foregroundStyle(Color.brand)
                                    .padding(.horizontal, 6).padding(.vertical, 1)
                                    .background(Color.brand.opacity(0.12), in: Capsule())
                            }
                            Spacer()
                            if recordType == .weightReps { Text("容量 \(Int(unit.fromKg(h.exercise.volume))) \(unit.symbol)").foregroundStyle(.secondary) }
                        }
                        .font(.subheadline)
                        Text(h.exercise.doneSets.map { ($0.kind == .warmup ? "热 " : "") + h.exercise.summary($0) }.joined(separator: "  "))
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        if let b = h.exercise.sideBalance {
                            Label("左右：" + b.text, systemImage: "arrow.left.arrow.right")
                                .font(.caption).foregroundStyle(b.weaker == nil ? Color.secondary : Color.orange)
                        }
                    }
                }
            }
        }
    }

    private var filterTitle: String {
        if case .only(let v) = filter { return v ?? "标准" }
        return "全部"
    }
}

private struct HistoryChart: View {
    let items: [ExerciseHistoryItem]
    let unit: WeightUnit
    var body: some View {
        Chart {
            ForEach(items) { h in
                LineMark(x: .value("日期", h.date), y: .value("1RM", unit.fromKg(h.exercise.best1RM)))
                    .foregroundStyle(by: .value("指标", "估算 1RM"))
                PointMark(x: .value("日期", h.date), y: .value("1RM", unit.fromKg(h.exercise.best1RM)))
                    .foregroundStyle(by: .value("指标", "估算 1RM"))
                LineMark(x: .value("日期", h.date), y: .value("最大重量", unit.fromKg(h.exercise.maxWeight)))
                    .foregroundStyle(by: .value("指标", "最大重量"))
            }
        }
        .chartForegroundStyleScale(["估算 1RM": Color.exerciseRing, "最大重量": Color.brand])
        .chartYScale(domain: .automatic(includesZero: false))
        .frame(height: 160)
    }
}

import UserNotifications

/// 组间休息结束的本地通知：锁屏或切到其他 App 时也能提醒
enum RestNotifier {
    private static let id = "rest-timer"
    private static let queue = DispatchQueue(label: "rest-notifier", qos: .userInitiated)

    static func requestPermission() async {
        #if DEBUG
        // 界面测试：不弹通知权限（系统弹窗出现时会挡住训练结束后的汇总）
        if UserDefaults.standard.bool(forKey: "skipNotifyAuth") { return }
        #endif
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    static func schedule(at end: Date?, sideSwitch: Bool = false) {
        let on = NotifyPrefs.isOn(NotifyPrefs.restKey)
        // 通知中心的调用是同步 XPC：通知权限还在询问时会卡住，放到后台串行队列做（保持先后顺序），不卡训练页（例如点「完成」结束训练）
        queue.async {
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: [id])
            guard let end, end.timeIntervalSinceNow > 1, on else { return }
            let content = UNMutableNotificationContent()
            content.title = sideSwitch ? "换边" : "休息结束"
            content.body = sideSwitch ? "开始做右侧" : "开始下一组吧 💪"
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: end.timeIntervalSinceNow, repeats: false)
            center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }
}
