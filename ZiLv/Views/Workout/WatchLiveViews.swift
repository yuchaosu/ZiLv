import SwiftUI
import SwiftData

/// 手表训练进行中时显示在训练页、首页顶部的卡片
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
                            Text("\(s.outdoor == nil ? "手表训练" : "手表户外")进行中 · \(s.displayTitle)").font(.subheadline.bold())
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
            parts.append(String(format: "%.2f km", o.distanceM / 1000))
            parts.append("↑\(Int(o.ascentM)) m")
            if let f = o.fraction { parts.append("\(Int(f * 100))%") }
            if o.isOffRoute { parts.append("已偏离路线") }
        } else {
            parts.append("\(s.doneSetCount)/\(s.totalSetCount) 组")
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
    /// set 为 nil 时表示一键修改该动作所有未完成的组
    @State private var editing: (exercise: Int, set: Int?)?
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
                        if let end = s.restEnd, end > ctx.date { restSection(s, end: end, now: ctx.date) }
                        ForEach(Array(s.exercises.enumerated()), id: \.offset) { ei, e in
                            Section {
                                ForEach(Array(e.sets.enumerated()), id: \.offset) { si, set in
                                    setRow(set, unit: unit(e), index: si, isCurrent: ei == s.current && si == s.currentSet,
                                           toggle: { sync.sendLiveCommand(.toggleSet(exercise: ei, set: si)) },
                                           edit: { editing = (ei, si); weight = set.weight; weightEntry = set.weightEntry(.left); reps = set.reps })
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
                                    if e.recordType == .weightReps, e.sets.contains(where: { !$0.done }) {
                                        Button {
                                            let ref = e.sets.first { !$0.done } ?? e.sets[0]
                                            editing = (ei, nil); weight = ref.weight; weightEntry = ref.weightEntry(.left); reps = ref.reps
                                        } label: { Label("一键修改", systemImage: "square.on.square") }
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
                    NumberField(title: "重量", value: $weight.inWeightUnit(u, entry: $weightEntry), unit: u.symbol, fractionDigits: 1,
                                range: u.range(kg: 0...500))
                    NumberField("次数", value: $reps, unit: "次", range: 0...200)
                }
                .navigationTitle(editing?.set == nil ? "未完成的组都改为" : "修改这一组").navigationBarTitleDisplayMode(.inline)
                .keyboardDoneButton()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { editing = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            if let e = editing {
                                if let i = e.set {
                                    sync.sendLiveCommand(.editSet(exercise: e.exercise, set: i, weight: weight, reps: reps, entry: weightEntry))
                                } else {
                                    sync.sendLiveCommand(.editRemaining(exercise: e.exercise, weight: weight, reps: reps, entry: weightEntry))
                                }
                            }
                            editing = nil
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
    private var editingUnit: WeightUnit {
        guard let i = editing?.exercise, let list = sync.liveFromWatch?.exercises, list.indices.contains(i) else { return .training }
        return unit(list[i])
    }

    private func setRow(_ set: WatchSetDTO, unit: WeightUnit, index: Int, isCurrent: Bool, toggle: @escaping () -> Void, edit: @escaping () -> Void) -> some View {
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
            Button(action: edit) {
                Text((set.weight > 0 ? set.weightText(in: unit) + " × " : "") + "\(set.reps) 次").monospacedDigit()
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
            OutdoorMapPanel(planned: planned, track: outdoor.track,
                            markers: outdoor.track.last.map { [OutdoorMarker(id: "now", kind: .cursor, point: $0, title: "手表")] } ?? [],
                            fitKey: state.uid)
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
                            cell("用时", liveClock(state.elapsed(at: ctx.date)))
                            cell("距离", String(format: "%.2f km", outdoor.distanceM / 1000))
                            cell("配速", GeoMath.paceText(metersPerSecond: outdoor.speed))
                        }
                        GridRow {
                            cell("海拔", outdoor.altitude.map { "\(Int($0)) m" } ?? "--")
                            cell("爬升", "\(Int(outdoor.ascentM)) m")
                            cell("消耗", "\(Int(state.activeEnergy)) 千卡")
                        }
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
