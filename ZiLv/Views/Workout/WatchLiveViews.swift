import SwiftUI
import SwiftData

/// 手表上的训练进行中时显示在训练页、首页顶部的卡片
struct WatchLiveBanner: View {
    @State private var showing = false
    private var sync: WatchSync { WatchSync.shared }

    var body: some View {
        if let s = sync.liveFromWatch {
            Button { showing = true } label: {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    HStack(spacing: 10) {
                        Image(systemName: "applewatch.radiowaves.left.and.right").font(.title2).foregroundStyle(Color.brand)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("训练中 · \(s.displayTitle)").font(.subheadline.bold())
                            Text(subtitle(s, now: ctx.date)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .padding(12)
                    .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $showing) { NavigationStack { WatchLiveSessionView() } }
        }
    }

    private func subtitle(_ s: WatchLiveState, now: Date) -> String {
        var parts = [liveClock(s.elapsed(at: now))]
        if let o = s.outdoor {
            if o.indoor != true || o.distanceSource != nil {
                parts.append(String(format: "%.2f km", o.distanceM / 1000) + (o.distanceSource == .estimated ? "（估算）" : ""))
            }
            if o.indoor != true { parts.append("↑\(Int(o.ascentM)) m") }
            if let f = o.fraction { parts.append("\(Int(f * 100))%") }
            if o.isOffRoute { parts.append("已偏离路线") }
        } else {
            parts.append("\(s.doneSetCount)/\(s.totalSetCount) 组")
            if let tm = s.setTimer {
                let st = tm.state
                parts.append("计时 " + st.display(at: now))
            }
        }
        if let end = s.restEnd, end > now { parts.append((s.restIsSideSwitch == true ? "换边 " : "休息 ") + "\(Int(end.timeIntervalSince(now))) 秒") }
        if s.heartRate > 0 { parts.append("心率 \(Int(s.heartRate))") }
        if sync.liveIsStale(now: now) { parts.append("连接中断") }
        return parts.joined(separator: " · ")
    }
}

func liveClock(_ s: Double) -> String {
    let t = Int(s)
    return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%02d:%02d", t / 60, t % 60)
}

/// 在 iPhone 上查看并操作手表进行中的训练：完成组、加组、改重量次数、结束休息、暂停、完成训练
struct WatchLiveSessionView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \WorkoutSession.startedAt) private var sessions: [WorkoutSession]
    @Query private var profiles: [UserProfile]
    /// 选择动作：添加，或替换某个下标的动作
    @State private var picking: PickTarget?
    /// 刚发了「添加动作」，等手表回传后滚到新动作
    @State private var awaitingAdd = false
    private enum PickTarget: Identifiable { case add, replace(Int)
        var id: String { switch self { case .add: return "add"; case .replace(let i): return "r\(i)" } }
    }
    @State private var confirmFinish = false
    /// set 为 nil 时表示一键修改：从 from 组到最后一组（跳过已完成的组）
    @State private var editing: (exercise: Int, set: Int?, from: Int)?
    /// 打开修改表单时这一组的值（保存时只发改动的字段）
    @State private var original: WatchSetDTO?
    @State private var weight: Double = 0
    @State private var weightEntry: WeightAmount?
    @State private var reps = 0
    private var sync: WatchSync { WatchSync.shared }

    var body: some View {
        Group {
            if let s = sync.liveFromWatch, let o = s.outdoor {
                OutdoorLivePanel(state: s, outdoor: o)
                    .safeAreaInset(edge: .bottom) { controls(s, finishTitle: "结束") }
                    .navigationTitle(s.displayTitle)
                    .navigationBarTitleDisplayMode(.inline)
            } else if let s = sync.liveFromWatch {
                ScrollViewReader { proxy in
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    List {
                        header(s, now: ctx.date)
                        if let tm = s.setTimer { timerSection(s, tm, now: ctx.date) }
                        if let end = s.restEnd, end > ctx.date { restSection(s, end: end, now: ctx.date) }
                        ForEach(Array(s.exercises.enumerated()), id: \.offset) { ei, e in
                            Section {
                                ForEach(Array(e.sets.enumerated()), id: \.offset) { si, set in
                                    setRow(set, unit: unit(e), index: si, isCurrent: ei == s.current && si == s.currentSet,
                                           timer: (e.recordType == .time || e.recordType == .distanceTime) && !set.done && s.setTimer == nil
                                               ? { startTimer(exercise: ei, set: si, dto: set) } : nil,
                                           toggle: { sync.sendLiveCommand(.toggleSet(exercise: ei, set: si)) },
                                           edit: { editing = (ei, si, si); original = set; weight = set.weight; weightEntry = set.weightEntry(.left); reps = set.reps })
                                        .swipeActions {
                                            if e.sets.count > 1 {
                                                Button(role: .destructive) { sync.sendLiveCommand(.removeSet(exercise: ei, set: si)) } label: {
                                                    Label("删除", systemImage: "trash")
                                                }
                                            }
                                        }
                                }
                                HStack {
                                    Button { sync.sendLiveCommand(.addSet(exercise: ei)) } label: { Label("加一组", systemImage: "plus") }
                                    Spacer()
                                    let from = RemainingSets.start(from: nil, sets: e.sets.map(\.done), current: ei == s.current ? s.currentSet : nil)
                                    let n = RemainingSets.indices(from: from, done: e.sets.map(\.done)).count
                                    if e.recordType == .weightReps || e.recordType == .reps, n > 0 {
                                        Button {
                                            let ref = e.sets.indices.contains(from) ? e.sets[from] : (e.sets.first { !$0.done } ?? e.sets[0])
                                            editing = (ei, nil, from); original = nil
                                            weight = ref.weight; weightEntry = ref.weightEntry(.left); reps = ref.reps
                                        } label: { Label(RemainingSets.label(n), systemImage: "square.on.square") }
                                    }
                                }
                                .font(.subheadline).buttonStyle(.borderless)
                            } header: {
                                HStack {
                                    Text(e.displayName)
                                    if ei == s.current { Text("当前").font(.caption2.bold()).foregroundStyle(Color.brand) }
                                    Spacer()
                                    exerciseMenu(e, index: ei, count: s.exercises.count)
                                }
                            }
                        }
                        Section {
                            Button { picking = .add } label: { Label("添加动作", systemImage: "plus.circle") }
                                .id(AppendAnchor.add)
                        }
                        if let err = sync.liveError { Text(err).font(.footnote).foregroundStyle(.red) }
                    }
                }
                .onChange(of: s.exercises.count) { old, new in
                    // 手表确认加上动作后滚到新动作（在「添加动作」上方）
                    if awaitingAdd, new > old { awaitingAdd = false; proxy.scrollAfterAppend(to: AppendAnchor.add, delay: 0.1) }
                }
                }
                .safeAreaInset(edge: .bottom) { controls(s, finishTitle: "完成训练") }
                .navigationTitle(s.displayTitle)
                .navigationBarTitleDisplayMode(.inline)
            } else {
                ContentUnavailableView("手表上的训练已结束", systemImage: "applewatch",
                                       description: Text("结束后的训练会自动同步到记录里。"))
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        // 实时页打开着：不显示「训练中」悬浮气泡
        .onAppear { TrainingBubbleState.shared.watchLiveOpen += 1 }
        .onDisappear { TrainingBubbleState.shared.watchLiveOpen = max(0, TrainingBubbleState.shared.watchLiveOpen - 1) }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let s = sync.liveFromWatch {
                    Label(s.heartRate > 0 ? "\(Int(s.heartRate))" : "--", systemImage: "heart.fill")
                        .labelStyle(.titleAndIcon).foregroundStyle(.red).font(.subheadline.monospacedDigit().bold())
                        .symbolEffect(.pulse, options: .repeating, isActive: s.heartRate > 0)
                }
                Button("关闭") { dismiss() }
            }
        }
        .sheet(item: $picking) { target in
            if let profile = profiles.first {
                NavigationStack {
                    ExerciseLibraryView(profile: profile, onPick: { ex in send(ex, target); picking = nil })
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { picking = nil } } }
                }
            }
        }
        .confirmationDialog(sync.liveFromWatch?.outdoor == nil ? "在手表上完成这次训练？" : "结束手表上的户外记录？",
                            isPresented: $confirmFinish, titleVisibility: .visible) {
            Button(sync.liveFromWatch?.outdoor == nil ? "完成训练" : "结束并保存") { sync.sendLiveCommand(.finish) }
        } message: {
            Text(sync.liveFromWatch?.outdoor == nil ? "只保存已完成的组，结束后自动同步到 iPhone。" : "轨迹和数据保存在手表上，并自动同步到 iPhone。")
        }
        .sheet(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            NavigationStack {
                Form {
                    let u = editingUnit
                    if editingRecordType == .weightReps {
                        NumberField(title: "重量", value: $weight.inWeightUnit(u, entry: $weightEntry), unit: u.symbol, fractionDigits: 1,
                                    range: u.range(kg: 0...500))
                    }
                    NumberField("次数", value: $reps, unit: "次", range: 0...200)
                    if editing?.set == nil {
                        Text("从当前组到最后一组，跳过已完成的组。").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .navigationTitle(editing?.set == nil ? "更新剩余的组" : "修改这一组").navigationBarTitleDisplayMode(.inline)
                .keyboardDoneButton()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { editing = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            if let e = editing {
                                if let i = e.set {
                                    // 只发改动的字段（只改次数就只发次数，手表上的重量不动）
                                    if let o = original, let p = Self.patch(original: o, weight: weight, entry: weightEntry, reps: reps) {
                                        sync.sendLiveCommand(.patchSet(exercise: e.exercise, set: i, setID: o.id, patch: p))
                                    }
                                } else {
                                    sync.sendLiveCommand(.editRemaining(exercise: e.exercise, weight: weight, reps: reps, entry: weightEntry, from: e.from))
                                }
                            }
                            editing = nil
                            original = nil
                        }
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private func controls(_ s: WatchLiveState, finishTitle: String) -> some View {
        VStack(spacing: 6) {
            if let err = sync.liveError, s.outdoor != nil { Text(err).font(.footnote).foregroundStyle(.red) }
            HStack(spacing: 12) {
                Button { sync.sendLiveCommand(.togglePause) } label: {
                    Label(s.isPaused ? "继续" : "暂停", systemImage: s.isPaused ? "play.fill" : "pause.fill").frame(maxWidth: .infinity).frame(height: 40)
                }
                .buttonStyle(.bordered)
                Button { confirmFinish = true } label: {
                    Label(finishTitle, systemImage: "checkmark").frame(maxWidth: .infinity).frame(height: 40)
                }
                .buttonStyle(.borderedProminent).tint(.brand)
            }
        }
        .padding().background(.bar)
    }

    /// 动作的操作：调整顺序、替换（器械被占用时）、组间休息、删除
    private func exerciseMenu(_ e: WatchFinishedExercise, index i: Int, count: Int) -> some View {
        Menu {
            if i > 0 { Button { sync.sendLiveCommand(.moveExercise(from: i, to: i - 1)) } label: { Label("上移", systemImage: "arrow.up") } }
            if i < count - 1 { Button { sync.sendLiveCommand(.moveExercise(from: i, to: i + 1)) } label: { Label("下移", systemImage: "arrow.down") } }
            if i < count - 1 { Button { sync.sendLiveCommand(.moveExercise(from: i, to: count - 1)) } label: { Label("移到最后", systemImage: "arrow.down.to.line") } }
            Button { picking = .replace(i) } label: { Label("替换动作", systemImage: "arrow.triangle.swap") }
            Menu("组间休息 \(e.restSeconds) 秒") {
                ForEach([0, 30, 45, 60, 90, 120, 150, 180, 240], id: \.self) { sec in
                    Button(sec == 0 ? "不计时" : "\(sec) 秒") { sync.sendLiveCommand(.setRest(exercise: i, seconds: sec)) }
                }
            }
            if count > 1 {
                Button(role: .destructive) { sync.sendLiveCommand(.removeExercise(index: i)) } label: { Label("删除动作", systemImage: "trash") }
            }
        } label: {
            Image(systemName: "ellipsis.circle").font(.body)
        }
    }

    private func send(_ ex: Exercise, _ target: PickTarget) {
        guard let pe = WatchPayloadMapper.exercise(PlanExercise(from: ex)) else { return }
        let prev = WatchPayloadMapper.previousSets(for: [ex.name], sessions: sessions)[ex.name] ?? []
        switch target {
        case .add: awaitingAdd = true; sync.sendLiveCommand(.addExercise(pe, previous: prev))
        case .replace(let i): sync.sendLiveCommand(.replaceExercise(index: i, with: pe, previous: prev))
        }
    }

    private func header(_ s: WatchLiveState, now: Date) -> some View {
        Section {
            HStack {
                stat("用时", liveClock(s.elapsed(at: now)))
                stat("完成", "\(s.doneSetCount)/\(s.totalSetCount) 组")
                stat("消耗", "\(Int(s.activeEnergy)) 千卡")
            }
            if sync.liveIsStale(now: now) {
                Label("超过 30 秒没收到手表数据，可能已断开连接", systemImage: "wifi.exclamationmark").font(.footnote).foregroundStyle(.orange)
            }
            if s.isPaused { Label("已暂停", systemImage: "pause.circle").foregroundStyle(.orange) }
        }
    }

    /// 手表上（或从这里）开始的一组计时：和手表显示同一个计时
    private func timerSection(_ s: WatchLiveState, _ tm: SetTimerSync, now: Date) -> some View {
        let st = tm.state
        let name = SetTimerRules.locate(tm, in: s.exercises).map { "\(s.exercises[$0.0].displayName) 第 \($0.1 + 1) 组" } ?? "计时"
        return Section {
            VStack(spacing: 8) {
                Text(name + " · " + tm.mode.title).font(.caption).foregroundStyle(.secondary)
                Text(st.display(at: now))
                    .font(.system(size: 40, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(st.finished(at: now) ? Color.orange : st.isRunning ? Color.brand : .primary)
                if st.finished(at: now) {
                    Text("时间到，超出的时间继续记，点「完成」记入").font(.caption).foregroundStyle(.orange)
                } else if st.nearEnd(at: now, warn: TimerPrefs.warnSeconds) {
                    Text("快到了，要加时吗？").font(.caption)
                }
                if tm.mode == .countDown {
                    HStack {
                        Button("−1 分") { adjustTimer(tm, -60) }
                        ForEach(TimerPrefs.extendMinutes, id: \.self) { m in Button("+\(m) 分") { adjustTimer(tm, Double(m) * 60) } }
                    }
                    .buttonStyle(.bordered).font(.footnote)
                }
                HStack {
                    Button(st.isRunning ? "暂停" : "继续") {
                        var n = st
                        if n.isRunning { n.pause() } else { n.start() }
                        var t = tm
                        t.startedAt = n.startedAt; t.accumulated = n.accumulated
                        sync.sendLiveCommand(.setTimer(t))
                    }
                    Spacer()
                    Button("完成") { sync.sendLiveCommand(.finishTimer) }.bold()
                    Spacer()
                    Button("取消", role: .destructive) { sync.sendLiveCommand(.setTimer(nil)) }
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func adjustTimer(_ tm: SetTimerSync, _ seconds: Double) {
        var st = tm.state
        st.adjust(by: seconds)
        var t = tm
        t.target = st.target
        sync.sendLiveCommand(.setTimer(t))
    }

    /// 从 iPhone 给手表上的训练开始一组计时（按计时页上次选的方式；倒计时目标用这组的时长）
    private func startTimer(exercise e: Int, set i: Int, dto: WatchSetDTO) {
        let mode = SetTimerMode(rawValue: UserDefaults.standard.string(forKey: "set_timer_mode") ?? "") ?? .countUp
        var st = SetTimerState(mode: mode, target: dto.seconds > 0 ? dto.seconds : 60)
        st.start()
        sync.sendLiveCommand(.setTimer(SetTimerSync(exercise: e, set: i, setID: dto.id, state: st)))
    }

    private func restSection(_ s: WatchLiveState, end: Date, now: Date) -> some View {
        Section {
            VStack(spacing: 8) {
                Text((s.restIsSideSwitch == true ? "换边 " : "组间休息 ") + "\(Int(end.timeIntervalSince(now))) 秒").font(.title3.monospacedDigit().bold())
                ProgressView(value: max(0, s.restTotal - end.timeIntervalSince(now)), total: max(s.restTotal, 1)).tint(.brand)
                HStack {
                    Button("-15 秒") { sync.sendLiveCommand(.shiftRest(-15)) }
                    Spacer()
                    Button("结束休息") { sync.sendLiveCommand(.skipRest) }.bold()
                    Spacer()
                    Button("+15 秒") { sync.sendLiveCommand(.shiftRest(15)) }
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func stat(_ t: String, _ v: String) -> some View {
        VStack(spacing: 2) {
            Text(t).font(.caption2).foregroundStyle(.secondary)
            Text(v).font(.subheadline.monospacedDigit().bold())
        }
        .frame(maxWidth: .infinity)
    }

    /// 动作的重量单位：手表发来的；旧版手表没有时按 iPhone 的设置解析
    private func unit(_ e: WatchFinishedExercise) -> WeightUnit { e.weightUnit ?? WeightUnit.forExercise(e.name) }
    private var editingRecordType: WatchRecordType {
        guard let i = editing?.exercise, let list = sync.liveFromWatch?.exercises, list.indices.contains(i) else { return .weightReps }
        return list[i].recordType
    }

    /// 修改表单 → 只含改动字段的操作；什么都没改返回 nil
    static func patch(original o: WatchSetDTO, weight: Double, entry: WeightAmount?, reps: Int) -> WatchSetPatch? {
        var v = o
        var fields: [WatchSetPatch.Field] = []
        if abs(weight - o.weight) > 1e-9 || (entry != nil && entry != o.weightEntry(.left)) {
            v.setWeight(kg: max(0, weight), entry: entry)
            v.markFilled(.weight)
            fields.append(.weight)
        }
        if reps != o.reps {
            v.reps = max(0, reps)
            v.markFilled(.reps)
            fields.append(.reps)
        }
        return fields.isEmpty ? nil : WatchSetPatch(fields: fields, value: v)
    }

    private var editingUnit: WeightUnit {
        guard let i = editing?.exercise, let list = sync.liveFromWatch?.exercises, list.indices.contains(i) else { return .training }
        return unit(list[i])
    }

    private func setRow(_ set: WatchSetDTO, unit: WeightUnit, index: Int, isCurrent: Bool, timer: (() -> Void)? = nil,
                        toggle: @escaping () -> Void, edit: @escaping () -> Void) -> some View {
        HStack {
            Button(action: toggle) {
                Image(systemName: set.done ? "checkmark.circle.fill" : "circle").font(.title2)
                    .foregroundStyle(set.done ? Color.brand : .secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(set.done ? "取消完成第 \(index + 1) 组" : "完成第 \(index + 1) 组")
            Text("第 \(index + 1) 组").foregroundStyle(isCurrent ? Color.brand : .primary).bold(isCurrent)
            if set.kind != .working { Text(set.kind.title).font(.caption).foregroundStyle(.secondary) }
            Spacer()
            if let timer {
                Button(action: timer) { Image(systemName: "stopwatch") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("计时")
            }
            Button(action: edit) {
                // 没填的显示灰色参考值
                Text((set.weight > 0 ? set.weightText(in: unit) + " × " : "") + "\(set.reps) 次").monospacedDigit()
                    .foregroundStyle(!set.done && (set.showsHint(.weight) || set.showsHint(.reps)) ? Color.secondary : Color.brand)
            }
            .buttonStyle(.borderless)
        }
        .listRowBackground(isCurrent ? Color.brand.opacity(0.08) : nil)
    }
}

/// 手表户外进行中：地图（计划路线 + 实时轨迹）和数据
struct OutdoorLivePanel: View {
    let state: WatchLiveState
    let outdoor: OutdoorLive
    @Query private var routes: [OutdoorRoute]

    init(state: WatchLiveState, outdoor: OutdoorLive) {
        self.state = state
        self.outdoor = outdoor
        let id = outdoor.routeID ?? "-"
        _routes = Query(filter: #Predicate<OutdoorRoute> { $0.uid == id })
    }

    var body: some View {
        let planned = routes.first?.expanded.points ?? []
        VStack(spacing: 0) {
            if outdoor.indoor != true {
            OutdoorMapPanel(planned: planned, track: outdoor.track,
                            markers: outdoor.track.last.map { [OutdoorMarker(id: "now", kind: .cursor, point: $0, title: "手表")] } ?? [],
                            fitKey: state.uid)
            }
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                VStack(spacing: 10) {
                    if let f = outdoor.fraction {
                        ProgressView(value: f).tint(outdoor.isOffRoute ? .red : .brand)
                        HStack {
                            Text("已完成 \(Int(f * 100))%")
                            Spacer()
                            if let r = outdoor.remainingM { Text("剩余 \(GeoMath.distanceText(r))") }
                        }
                        .font(.caption).foregroundStyle(.secondary)
                    }
                    if let e = outdoor.lastEvent {
                        Label(e, systemImage: outdoor.isOffRoute ? "exclamationmark.triangle.fill" : "info.circle")
                            .font(.subheadline.bold()).foregroundStyle(outdoor.isOffRoute ? .red : .orange)
                    }
                    Grid(horizontalSpacing: 12, verticalSpacing: 8) {
                        GridRow {
                            cell(outdoor.targetSeconds == nil ? "用时" : "倒计时",
                                 CardioGoal.display(elapsed: state.elapsed(at: ctx.date), target: outdoor.targetSeconds))
                            if outdoor.indoor == true && outdoor.distanceSource == nil {
                                // 室内、没有自动距离（椭圆机、动感单车等）：以计时为主
                                cell("心率", state.heartRate > 0 ? "\(Int(state.heartRate))" : "--")
                                cell("消耗", "\(Int(state.activeEnergy)) 千卡")
                            } else {
                                cell(outdoor.distanceSource == .estimated ? "距离（估算）" : "距离", String(format: "%.2f km", outdoor.distanceM / 1000))
                                cell(outdoor.indoor == true ? "平均配速" : "配速", GeoMath.paceText(metersPerSecond: outdoor.speed))
                            }
                        }
                        if outdoor.indoor != true {
                            GridRow {
                                cell("海拔", outdoor.altitude.map { "\(Int($0)) m" } ?? "--")
                                cell("爬升", "\(Int(outdoor.ascentM)) m")
                                cell("消耗", "\(Int(state.activeEnergy)) 千卡")
                            }
                        } else if outdoor.distanceSource != nil {
                            GridRow {
                                cell("心率", state.heartRate > 0 ? "\(Int(state.heartRate))" : "--")
                                cell("消耗", "\(Int(state.activeEnergy)) 千卡")
                                cell("场地", "室内")
                            }
                        }
                    }
                    if outdoor.targetSeconds != nil {
                        let e = state.elapsed(at: ctx.date)
                        if CardioGoal.reached(elapsed: e, target: outdoor.targetSeconds) {
                            Text("时间到，超出的时间继续记；在手表上或下方点「结束」完成").font(.footnote).foregroundStyle(.orange)
                        } else if CardioGoal.nearEnd(elapsed: e, target: outdoor.targetSeconds, warn: TimerPrefs.warnSeconds) {
                            Text("快到了，要加时吗？").font(.footnote)
                        }
                        // 加 / 减时间：和手表同步
                        HStack {
                            ForEach([-60.0, 60, 300, 600], id: \.self) { s in
                                Button((s < 0 ? "−" : "+") + "\(Int(abs(s) / 60)) 分") { WatchSync.shared.sendLiveCommand(.adjustTarget(s)) }
                            }
                        }
                        .buttonStyle(.bordered).font(.footnote)
                    }
                    if WatchSync.shared.liveIsStale(now: ctx.date) {
                        Label("超过 30 秒没收到手表数据，可能已断开连接", systemImage: "wifi.exclamationmark").font(.footnote).foregroundStyle(.orange)
                    }
                }
                .padding()
            }
        }
    }

    private func cell(_ t: String, _ v: String) -> some View {
        VStack(spacing: 2) {
            Text(t).font(.caption2).foregroundStyle(.secondary)
            Text(v).font(.headline.monospacedDigit())
        }
        .frame(maxWidth: .infinity)
    }
}
