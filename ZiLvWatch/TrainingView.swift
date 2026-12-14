import SwiftUI
import WatchKit

/// 训练中：两页（左右切换）——① 训练（可上下滚动：当前组、各组明细、一键修改、建议、变体、自动记组）
/// ② 控制 + 数据（结束、暂停单独一页防误触）。组间休息时覆盖倒计时。手表上没有滑动操作（调整顺序、换动作、删组只在 iPhone 上）
struct TrainingView: View {
    let store: WatchStore
    @State private var page = 0
    @State private var confirmEnd = false

    var body: some View {
        TabView(selection: $page) {
            TrainingPage(store: store, confirmEnd: $confirmEnd).tag(0)
            ControlsMetricsPage(store: store, confirmEnd: $confirmEnd).tag(1)
        }
        .tabViewStyle(.page)
        .overlay {
            if store.restEnd != nil {
                RestTimerView(store: store)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if store.autoLog != nil {
                AutoLogBanner(store: store)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay {
            if store.isFinishing {
                ZStack {
                    Color.black.opacity(0.85).ignoresSafeArea()
                    ProgressView("正在保存…")
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.restEnd == nil)
        .animation(.easeInOut(duration: 0.2), value: store.autoLog?.id)
        .confirmationDialog("结束这次训练？", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("结束并保存") { Task { await store.finish() } }
            Button("放弃训练", role: .destructive) { store.discard() }
            Button("继续训练", role: .cancel) {}
        }
    }
}

// MARK: - 一组里可输入的一个数值

/// 训练页 / 单组修改页上的一个数值（重量、次数、时长、距离）
struct SetValue {
    var field: SetFields
    var unit: String
    /// 表冠步长
    var step: Double
    /// 加减按钮步长（nil = 与表冠相同）
    var buttonStep: Double? = nil
    var range: ClosedRange<Double>
    var binding: Binding<Double>
    var format: (Double) -> String
    var allowsDecimal: Bool
    /// 显示为灰色参考值（没填、有参考值）
    var isHint: Bool
    /// 点单位切换（计时 / 距离）
    var cycleUnit: (() -> Void)? = nil
    /// 重量：键盘上可切换 kg / lb（切换的是这个动作的重量单位）
    var weightUnit: WeightUnit? = nil
    var setWeightUnit: ((WeightUnit) -> Void)? = nil
    /// 重量：按指定单位记下（键盘上刚切换了单位时用）
    var setInUnit: ((Double, WeightUnit) -> Void)? = nil
}

extension WatchStore {
    /// 第 e 个动作第 i 组可输入的数值。side 不为 nil 时（单侧动作）绑定到这一侧
    func setValues(exercise e: Int, set i: Int, side: BodySide? = nil, mode: SideMode = .bilateral) -> [SetValue] {
        guard let t = training, t.exercises.indices.contains(e), t.exercises[e].sets.indices.contains(i) else { return [] }
        let store = self
        let type = t.exercises[e].recordType
        let planEx = t.plan.indices.contains(e) && t.plan[e].name == t.exercises[e].name ? t.plan[e] : nil
        let unit = t.exercises[e].unit
        let sd = side ?? .left
        let set = t.exercises[e].sets[i]
        func cur() -> WatchSetDTO? {
            guard let x = store.training, x.exercises.indices.contains(e), x.exercises[e].sets.indices.contains(i) else { return nil }
            return x.exercises[e].sets[i]
        }
        // 显示单位与输入单位相同时显示原值；表冠 / 加减 / 键盘都按显示单位改，记下数值 + 单位
        let weight = Binding<Double>(get: { cur()?.displayWeight(sd, in: unit) ?? 0 },
                                     set: { v in store.edit(exercise: e, set: i, .weight) { $0.setWeight(v, in: unit, sd) } })
        let reps = Binding<Double>(get: { Double(cur()?.reps(sd) ?? 0) },
                                   set: { v in store.edit(exercise: e, set: i, .reps) { $0.setReps(Int(v.rounded()), sd) } })
        // 双手各一个：次数只有一个（两手一起）
        let repsShared = Binding<Double>(get: { Double(cur()?.reps ?? 0) },
                                         set: { v in store.edit(exercise: e, set: i, .reps) { $0.reps = Int(v.rounded()) } })
        let dur = t.exercises[e].resolvedDuration(plan: planEx)
        let dist = t.exercises[e].resolvedDistance(plan: planEx)
        let duration = Binding<Double>(get: { dur.value(fromSeconds: cur()?.seconds(sd) ?? 0) },
                                       set: { v in store.edit(exercise: e, set: i, .seconds) { $0.setSeconds(dur.toSeconds(v), sd) } })
        let distance = Binding<Double>(get: { dist.value(fromKm: cur()?.distanceKm ?? 0) },
                                       set: { v in store.edit(exercise: e, set: i, .distance) { $0.distanceKm = dist.toKm(v) } })
        let int: (Double) -> String = { String(Int($0.rounded())) }
        let durFormat: (Double) -> String = dur == .second ? int : { $0.trimmedNumber }
        let name = t.exercises[e].name
        let cycleDur = {
            let all = DurationUnit.allCases
            let next = all[(all.firstIndex(of: dur)! + 1) % all.count]
            TimingUnitPrefs.setDuration(next, for: name)
            store.update { $0.exercises[e].durationUnit = next }
        }
        let cycleDist = {
            let all = DistanceUnit.allCases
            let next = all[(all.firstIndex(of: dist)! + 1) % all.count]
            TimingUnitPrefs.setDistance(next, for: name)
            store.update { $0.exercises[e].distanceUnit = next }
        }
        // 右侧没有参考值：只有左侧（或双侧）按参考值显示灰色
        let hint: (SetFields) -> Bool = { f in sd == .left && !set.done && set.showsHint(f) }
        let perSide = mode.perSide ? "次 每边" : "次"
        switch type {
        case .weightReps:
            // 双手各一个 / 交替：重量按每手
            let wUnit = side != nil && mode == .dual ? unit.symbol + (side == .right ? " 右手" : " 左手")
                : (mode.perHand ? unit.symbol + " 每手" : unit.symbol)
            return [SetValue(field: .weight, unit: wUnit, step: unit.fineStep,
                             buttonStep: unit.coarseStep(group: planEx?.weightGroup ?? .barbell, weightKg: set.weight(sd), custom: planEx?.stepCustom),
                             range: unit.range(kg: 0...500), binding: weight, format: { WeightUnit.trimmed(($0 * 100).rounded() / 100) },
                             allowsDecimal: true, isHint: hint(.weight), weightUnit: unit,
                             setWeightUnit: { u in store.setWeightUnit(u, exercise: e) },
                             setInUnit: { v, u in store.edit(exercise: e, set: i, .weight) { $0.setWeight(v, in: u, sd) } }),
                    SetValue(field: .reps, unit: perSide, step: 1, range: 0...100, binding: mode == .dual ? repsShared : reps,
                             format: int, allowsDecimal: false, isHint: hint(.reps))]
        case .reps:
            return [SetValue(field: .reps, unit: perSide, step: 1, range: 0...200, binding: reps, format: int,
                             allowsDecimal: false, isHint: hint(.reps))]
        case .time:
            return [SetValue(field: .seconds, unit: dur.symbol, step: dur.step, range: 0...dur.maxValue, binding: duration,
                             format: durFormat, allowsDecimal: dur != .second, isHint: hint(.seconds), cycleUnit: cycleDur)]
        case .distanceTime:
            return [SetValue(field: .seconds, unit: dur.symbol, step: dur.step, range: 0...dur.maxValue, binding: duration,
                             format: durFormat, allowsDecimal: dur != .second, isHint: hint(.seconds), cycleUnit: cycleDur),
                    SetValue(field: .distance, unit: dist.symbol + "（可选）", step: dist.step, range: 0...dist.maxValue, binding: distance,
                             format: { dist == .meter ? String(Int($0.rounded())) : String(format: "%.1f", $0) },
                             allowsDecimal: dist != .meter, isHint: hint(.distance), cycleUnit: cycleDist)]
        }
    }
}

// MARK: - 训练页（可上下滚动）

private struct TrainingPage: View {
    let store: WatchStore
    @Binding var confirmEnd: Bool
    @FocusState private var focus: Int?
    @State private var showTimer = false
    @State private var showWristPath = false
    @State private var showExercises = false
    /// 正在用数字键盘输入的数值（当前组第几个数值）
    @State private var keypad: KeypadTarget?
    /// 点开单独修改的一组
    @State private var editingSet: SetRef?
    /// 分左右的动作当前记录哪一侧（逐边：先左后右，右侧做完才算完成本组；交替 / 双手各一个展开：点切换）
    @State private var side: BodySide = .left

    struct KeypadTarget: Identifiable { let id = UUID(); var exercise: Int; var set: Int; var index: Int; var side: BodySide? }
    struct SetRef: Identifiable { var id: UUID; var exercise: Int; var set: Int }

    var body: some View {
        NavigationStack {
            if let t = store.training, t.exercises.indices.contains(t.current),
               t.exercises[t.current].sets.indices.contains(t.currentSet) {
                content(t)
            } else {
                Text("没有动作").foregroundStyle(.secondary)
            }
        }
    }

    private func mode(_ t: InProgressTraining) -> SideMode {
        let ex = t.exercises[t.current]
        return ex.recordType == .distanceTime ? .bilateral : ex.sideMode(plan: t.plan.indices.contains(t.current) ? t.plan[t.current] : nil)
    }

    private func content(_ t: InProgressTraining) -> some View {
        let ex = t.exercises[t.current]
        let set = ex.sets[t.currentSet]
        let mode = self.mode(t)
        // 左右各记：交替、逐边；双手各一个展开了左右手不同重量时也可切换
        let uni = mode.recordsSides || (mode == .dual && set.rightWeight != nil)
        let values = store.setValues(exercise: t.current, set: t.currentSet, side: uni ? side : nil, mode: mode)
        return ScrollView {
            VStack(spacing: 6) {
                // 切换动作：点动作名打开动作列表（只能点选）
                Button { showExercises = true } label: {
                    HStack(spacing: 4) {
                        Text(ex.displayName).font(.system(size: 16, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.brand)
                        Spacer(minLength: 0)
                        Text("\(t.current + 1)/\(t.exercises.count)").font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("watch.exerciseName")
                headerRow(t, ex: ex, set: set, uni: uni)
                Text(hint(t))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 6) {
                    ForEach(values.indices, id: \.self) { k in
                        valueBox(k, values[k], done: set.done) {
                            keypad = KeypadTarget(exercise: t.current, set: t.currentSet, index: k, side: uni ? side : nil)
                        }
                    }
                }
                actionRow(t, ex: ex, set: set, mode: mode, values: values)
                    .frame(height: 40)
                setList(t, ex: ex)
                if let label = store.applyToRemainingLabel {
                    Button { store.applyCurrentToRemaining() } label: {
                        Label(label, systemImage: "square.on.square").font(.footnote).lineLimit(1)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("watch.applyRemaining")
                }
                adviceSection
                variantSection
                autoSetSection
                if store.mirroringPhone {
                    Text(store.workout.isRunning
                         ? "iPhone 上的训练：心率和消耗由手表测量，操作会同步到 iPhone，结束后由 iPhone 保存"
                         : "iPhone 上的训练：在这里的操作会同步到 iPhone，结束后由 iPhone 保存")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 2)
        }
        .navigationTitle(WorkoutTitles.watchDisplay(t.title, exercises: t.exercises, plan: t.plan))
        .heartRateToolbar(store.displayHeartRate)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showExercises) { ExercisePickerSheet(store: store) }
        .sheet(item: $keypad) { k in keypadSheet(k) }
        .sheet(item: $editingSet) { r in SetDetailSheet(store: store, exercise: r.exercise, setID: r.id) }
        .sheet(isPresented: $showTimer) {
            let plan = t.plan.indices.contains(t.current) ? t.plan[t.current] : nil
            WatchSetTimerView(store: store, exercise: t.current, set: t.currentSet, setID: set.id, title: ex.name,
                              target: set.seconds > 0 ? set.seconds : Double(plan?.seconds ?? 0),
                              unit: ex.resolvedDuration(plan: plan))
        }
        .onChange(of: store.setTimer?.setID) { _, id in
            // iPhone 上开始了计时：手表也打开同一个计时
            guard id != nil, !showTimer, let tm = store.setTimer, let cur = store.training,
                  let (e, i) = SetTimerRules.locate(tm, in: cur.exercises) else { return }
            store.select(exercise: e, set: i)
            showTimer = true
        }
        .sheet(isPresented: $showWristPath) {
            NavigationStack { WristPathView(store: store, exercise: t.current, set: t.currentSet) }
        }
        // 表冠微调当前组的第一个数值（手指上下滑动页面）
        .onAppear { if focus == nil { focus = 0 } }
        .onChange(of: t.current) { focus = 0; side = startSide() }
        .onChange(of: t.currentSet) { side = startSide() }
        // 逐边：左侧完成（手表或 iPhone 上）自动换到右侧；撤销回到左侧
        .onChange(of: set.leftDone) { _, v in if mode == .sideBySide { side = v == true ? .right : .left } }
        .onAppear { if mode == .sideBySide { side = startSide() } }
    }

    private func headerRow(_ t: InProgressTraining, ex: WatchFinishedExercise, set: WatchSetDTO, uni: Bool) -> some View {
        HStack(spacing: 6) {
            Button { store.cycleKind() } label: {
                Text(set.kind.title)
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .foregroundStyle(set.kind.color)
                    .background(set.kind.color.opacity(0.2), in: Capsule())
            }
            .buttonStyle(.plain)
            Text("第 \(t.currentSet + 1)/\(ex.sets.count) 组")
                .font(.system(size: 13, weight: .medium))
                .monospacedDigit()
            if uni { UnilateralSideToggle(side: $side) }
            Spacer(minLength: 0)
            if store.autoSetMotion(exercise: t.current).isSupported {
                let on = store.isAutoSetOn(ex.name)
                Button { store.setAutoSet(!on, for: ex.name) } label: {
                    Image(systemName: on ? "a.circle.fill" : "a.circle")
                        .font(.system(size: 15))
                        .foregroundStyle(on ? Color.brand : Color.secondary)
                        .symbolEffect(.pulse, options: .repeating, isActive: on && store.autoSet.liveReps > 0)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(on ? "关闭自动记组" : "打开自动记组")
            }
            if ex.recordType == .weightReps {
                Button { showWristPath = true } label: {
                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.system(size: 15)).foregroundStyle(Color.brand)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("测量腕部轨迹")
            }
            if ex.recordType == .time || ex.recordType == .distanceTime {
                Button { showTimer = true } label: {
                    Image(systemName: store.setTimer != nil ? "stopwatch.fill" : "stopwatch").font(.system(size: 15)).foregroundStyle(Color.brand)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("计时")
            }
        }
    }

    @ViewBuilder
    private func actionRow(_ t: InProgressTraining, ex: WatchFinishedExercise, set: WatchSetDTO, mode: SideMode, values: [SetValue]) -> some View {
        HStack(spacing: 6) {
            stepButton("minus", sign: -1, values: values)
            if t.allDone {
                Button { confirmEnd = true } label: {
                    Text("结束训练").font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            } else if mode == .sideBySide && !set.done && set.leftDone != true {
                // 逐边：左侧做完先换边（短倒计时），不开始组间休息
                Button { store.completeLeftSide(); side = .right } label: {
                    Text("左侧完成 → 换边").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.black)
                        .frame(maxWidth: .infinity).minimumScaleFactor(0.7)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
            } else if (ex.recordType == .time || ex.recordType == .distanceTime) && !set.done {
                // 计时类：不打对钩，开始正计时 / 倒计时，到时（或点完成）即完成这组
                Button { showTimer = true } label: {
                    Label(store.setTimer != nil ? "计时中" : "开始计时", systemImage: "stopwatch")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.black)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.brand)
            } else {
                Button { store.toggleCurrentSet() } label: {
                    Text(set.done ? "取消完成" : mode == .sideBySide ? "右侧完成" : "完成")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(set.done ? Color.primary : Color.black)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(set.done ? .gray : .brand)
                .accessibilityIdentifier("watch.completeSet")
            }
            stepButton("plus", sign: 1, values: values)
        }
    }

    /// 这个动作的各组：点一下单独修改；当前组高亮；没填的显示灰色参考值
    private func setList(_ t: InProgressTraining, ex: WatchFinishedExercise) -> some View {
        VStack(spacing: 4) {
            ForEach(Array(ex.sets.enumerated()), id: \.element.id) { i, s in
                Button { editingSet = SetRef(id: s.id, exercise: t.current, set: i) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: s.done ? "checkmark.circle.fill" : (i == t.currentSet ? "circle.inset.filled" : "circle"))
                            .font(.system(size: 13))
                            .foregroundStyle(s.done || i == t.currentSet ? Color.brand : .secondary)
                        Text("\(i + 1)").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                        if s.kind != .working { Text(s.kind.title).font(.system(size: 11)).foregroundStyle(s.kind.color) }
                        Spacer(minLength: 2)
                        Text(ex.summary(s))
                            .font(.system(size: 14, weight: .medium, design: .rounded)).monospacedDigit()
                            .foregroundStyle(!s.done && (s.showsHint(.weight) || s.showsHint(.reps) || s.showsHint(.seconds)) ? Color.secondary : Color.primary)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(Color.white.opacity(i == t.currentSet ? 0.16 : 0.08), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("第 \(i + 1) 组 \(ex.summary(s))\(s.done ? " 已完成" : "")")
            }
            Button { store.addSet() } label: {
                Label("加一组", systemImage: "plus").font(.footnote).frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
    }

    private func valueBox(_ k: Int, _ v: SetValue, done: Bool, onTap: @escaping () -> Void) -> some View {
        let focused = focus == k
        return VStack(spacing: 0) {
            Text(v.format(v.binding.wrappedValue))
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .foregroundStyle(done ? Color.brand : v.isHint ? Color.secondary : .primary)
            if let cycle = v.cycleUnit {
                Button(action: cycle) {
                    HStack(spacing: 1) {
                        Text(v.unit)
                        Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 8))
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(Color.brand)
                }
                .buttonStyle(.plain)
            } else {
                Text(v.unit)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
        .background(Color.white.opacity(focused ? 0.16 : 0.08), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(focused ? Color.brand : .clear, lineWidth: 2))
        .focusable()
        .focused($focus, equals: k)
        .digitalCrownRotation(v.binding, from: v.range.lowerBound, through: v.range.upperBound, by: v.step,
                              sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
        // 点一下：数字键盘输入（表冠 / ± 微调这个数值）
        .onTapGesture { focus = k; onTap() }
        .accessibilityAddTraits(.isButton)
    }

    private func stepButton(_ symbol: String, sign: Double, values: [SetValue]) -> some View {
        Button {
            guard !values.isEmpty else { return }
            let v = values[min(focus ?? 0, values.count - 1)]
            let n = v.binding.wrappedValue + sign * (v.buttonStep ?? v.step)
            v.binding.wrappedValue = min(max(n, v.range.lowerBound), v.range.upperBound)
            WKInterfaceDevice.current().play(.click)
        } label: {
            Image(systemName: symbol).font(.system(size: 16, weight: .bold))
        }
        .buttonStyle(.bordered)
        .frame(width: 44)
    }

    private func keypadSheet(_ k: KeypadTarget) -> some View {
        let values = store.setValues(exercise: k.exercise, set: k.set, side: k.side,
                                     mode: store.training.map { mode($0) } ?? .bilateral)
        return Group {
            if values.indices.contains(k.index) {
                NumberPadView(value: values[k.index], exercise: k.exercise, store: store) { keypad = nil }
            }
        }
    }

    /// 一组开始时停在哪一侧：逐边左侧已做完 = 右侧
    private func startSide() -> BodySide {
        guard let tr = store.training, tr.exercises.indices.contains(tr.current),
              tr.exercises[tr.current].sets.indices.contains(tr.currentSet) else { return .left }
        return tr.exercises[tr.current].sets[tr.currentSet].leftDone == true ? .right : .left
    }

    /// 上次成绩或计划（有力量增长建议时显示建议）
    private func hint(_ t: InProgressTraining) -> String {
        let ex = t.exercises[t.current]
        if let r = store.recordMessage { return r }
        if store.isAutoSetOn(ex.name), store.autoSetMotion(exercise: t.current).isSupported {
            if let b = store.autoSetBlocker { return b }
            let n = store.autoSet.liveReps
            return n > 0 ? "自动记组 · 已检测 \(n) 次" : "自动记组 · 开始做就行"
        }
        // 逐边：标出正在做哪一侧
        let plan = t.plan.indices.contains(t.current) ? t.plan[t.current] : nil
        if ex.recordType != .distanceTime, ex.sideMode(plan: plan) == .sideBySide, ex.sets.indices.contains(t.currentSet),
           !ex.sets[t.currentSet].done {
            return ex.sets[t.currentSet].leftDone == true ? "逐边 · 现在做右侧" : "逐边 · 先做左侧"
        }
        if let a = store.currentAdvice?.adviceTitle { return "↑ " + a }
        if let sc = ex.scheme, sc != .straight {
            if sc == .superset, t.current + 1 < t.exercises.count { return "超级组 → 接着做 \(t.exercises[t.current + 1].name)" }
            if let prev = t.previousSets[ex.name], !prev.isEmpty { return sc.title + " · 上次 " + ex.summary(prev[min(t.currentSet, prev.count - 1)]) }
            return sc.title
        }
        if let prev = t.previousSets[ex.name], !prev.isEmpty {
            let p = t.currentSet < prev.count ? prev[t.currentSet] : prev[prev.count - 1]
            return "上次 " + ex.summary(p)
        }
        if t.plan.indices.contains(t.current) { return t.plan[t.current].prescription }
        return ""
    }

    // MARK: 建议、变体、自动记组

    @ViewBuilder private var adviceSection: some View {
        if let a = store.currentAdvice, let title = a.adviceTitle {
            Button { store.applyCurrentAdvice() } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Label("采用建议", systemImage: "chart.line.uptrend.xyaxis").font(.footnote.bold())
                    Text(title).font(.caption2).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.bordered).tint(.brand)
        }
    }

    /// 当前动作的变体（宽握、V把…）
    @ViewBuilder private var variantSection: some View {
        if let t = store.training, t.exercises.indices.contains(t.current) {
            let ex = t.exercises[t.current]
            let options = ex.variantOptions ?? (t.plan.indices.contains(t.current) ? t.plan[t.current].variantOptions : nil) ?? []
            if !options.isEmpty {
                NavigationLink {
                    List {
                        variantRow(nil, current: ex.variant)
                        ForEach(options, id: \.self) { variantRow($0, current: ex.variant) }
                    }
                    .navigationTitle("变体")
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("变体").font(.footnote.bold())
                        Text(ex.variant ?? "标准").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func variantRow(_ v: String?, current: String?) -> some View {
        Button {
            if let t = store.training { store.setVariant(v, exercise: t.current) }
        } label: {
            HStack {
                Text(v ?? "标准")
                Spacer()
                if v == current { Image(systemName: "checkmark").foregroundStyle(Color.brand) }
            }
        }
    }

    /// 当前动作的「自动记组」开关
    @ViewBuilder private var autoSetSection: some View {
        if let t = store.training, t.exercises.indices.contains(t.current), !store.mirroringPhone {
            let ex = t.exercises[t.current]
            if ex.recordType == .weightReps || ex.recordType == .reps {
                VStack(alignment: .leading, spacing: 4) {
                    if store.autoSetMotion(exercise: t.current).isSupported {
                        Toggle(isOn: Binding(get: { store.isAutoSetOn(ex.name) },
                                             set: { store.setAutoSet($0, for: ex.name) })) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("自动记组").font(.footnote.bold())
                                Text(ex.name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        .tint(.brand)
                        Text(store.isAutoSetOn(ex.name) ? (store.autoSetBlocker ?? "做完一组停下约 7 秒后自动记录，可撤销")
                                                        : "检测到完成一组后自动记录，次数与计划不同时提醒")
                            .font(.caption2).foregroundStyle(.secondary)
                    } else {
                        Label("自动记组", systemImage: "a.circle").font(.footnote.bold()).foregroundStyle(.secondary)
                        Text("\(ex.name)：手腕基本不动，不支持自动记组").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}

// MARK: - 动作列表（只能点选切换）

private struct ExercisePickerSheet: View {
    let store: WatchStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if let t = store.training {
                    ForEach(Array(t.exercises.enumerated()), id: \.element.id) { i, e in
                        Button {
                            store.select(exercise: i)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(e.displayName).font(.headline).lineLimit(1)
                                    Text("\(e.doneSets.count)/\(e.sets.count) 组")
                                        .font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 4)
                                if !e.sets.isEmpty && e.sets.allSatisfy(\.done) {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.brand)
                                } else if i == t.current {
                                    Image(systemName: "figure.strengthtraining.traditional").foregroundStyle(Color.brand)
                                }
                            }
                        }
                        .listRowBackground(RoundedRectangle(cornerRadius: 12)
                            .fill(i == t.current ? Color.brand.opacity(0.22) : Color.white.opacity(0.1)))
                        .id(e.id)
                    }
                }
            }
            .navigationTitle("动作")
            // 动作多时列表停在当前动作附近
            .onAppear {
                guard let t = store.training, t.exercises.indices.contains(t.current) else { return }
                proxy.scrollTo(t.exercises[t.current].id, anchor: .center)
            }
        }
    }
}

// MARK: - 单独修改一组

private struct SetDetailSheet: View {
    let store: WatchStore
    let exercise: Int
    let setID: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var keypadIndex: KeypadIndex?

    struct KeypadIndex: Identifiable { var id: Int }

    private var index: Int? {
        guard let t = store.training, t.exercises.indices.contains(exercise) else { return nil }
        return t.exercises[exercise].sets.firstIndex { $0.id == setID }
    }

    var body: some View {
        if let t = store.training, let i = index {
            let ex = t.exercises[exercise]
            let s = ex.sets[i]
            let values = store.setValues(exercise: exercise, set: i)
            ScrollView {
                VStack(spacing: 8) {
                    HStack {
                        Text("第 \(i + 1) 组").font(.headline)
                        Spacer()
                        Button {
                            store.update { $0.exercises[exercise].sets[i].kind = s.kind.next }
                        } label: {
                            Text(s.kind.title).font(.system(size: 13, weight: .semibold))
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .foregroundStyle(s.kind.color)
                                .background(s.kind.color.opacity(0.2), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    HStack(spacing: 6) {
                        ForEach(values.indices, id: \.self) { k in
                            let v = values[k]
                            Button { keypadIndex = KeypadIndex(id: k) } label: {
                                VStack(spacing: 0) {
                                    Text(v.format(v.binding.wrappedValue))
                                        .font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit()
                                        .minimumScaleFactor(0.5).lineLimit(1)
                                        .foregroundStyle(s.done ? Color.brand : v.isHint ? Color.secondary : .primary)
                                    Text(v.unit).font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if !s.done && (s.showsHint(.weight) || s.showsHint(.reps) || s.showsHint(.seconds)) {
                        Text("灰色是参考值，不改直接完成就按它记录").font(.caption2).foregroundStyle(.secondary)
                    }
                    Button {
                        store.select(exercise: exercise, set: i)
                        dismiss()
                    } label: {
                        Label("做这一组", systemImage: "arrow.up.circle").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(t.current == exercise && t.currentSet == i)
                }
            }
            .navigationTitle(ex.displayName)
            .sheet(item: $keypadIndex) { k in
                if values.indices.contains(k.id) {
                    NumberPadView(value: values[k.id], exercise: exercise, store: store) { keypadIndex = nil }
                }
            }
        } else {
            Text("这一组已被删除").foregroundStyle(.secondary)
        }
    }
}

// MARK: - 九宫格数字键盘

/// 自己做的数字键盘：0–9、小数点、删除、确定；重量可切换 kg / lb（这个动作的重量单位）
struct NumberPadView: View {
    let value: SetValue
    let exercise: Int
    let store: WatchStore
    var onClose: () -> Void
    @State private var text = ""
    @State private var unit: WeightUnit?

    var body: some View {
        GeometryReader { geo in
            let rowH = max(22, (geo.size.height - 8 * 4) / 6)
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    Text(text.isEmpty ? value.format(value.binding.wrappedValue) : text)
                        .font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(text.isEmpty ? Color.secondary : .primary)
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    if let u = unit {
                        // kg / lb：切换这个动作的重量单位（按动作记住，iPhone 同步）
                        Button {
                            let n = u.toggled
                            unit = n
                            value.setWeightUnit?(n)
                            WKInterfaceDevice.current().play(.click)
                        } label: {
                            Text(u.symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(Color.black)
                                .frame(width: 34, height: rowH * 0.8)
                                .background(Color.brand, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("重量单位 \(u.symbol)，点按切换")
                    } else {
                        Text(value.unit).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(height: rowH)
                ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], [value.allowsDecimal ? "." : "", "0", "⌫"]], id: \.self) { row in
                    HStack(spacing: 4) {
                        ForEach(row, id: \.self) { key in key_(key, height: rowH) }
                    }
                }
                Button { confirm() } label: {
                    Text("确定").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.black)
                        .frame(maxWidth: .infinity, minHeight: rowH)
                        .background(Color.brand, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("watch.keypad.ok")
            }
        }
        .padding(.horizontal, 2)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { unit = value.weightUnit }
    }

    @ViewBuilder
    private func key_(_ key: String, height: CGFloat) -> some View {
        if key.isEmpty {
            Color.clear.frame(maxWidth: .infinity, minHeight: height)
        } else {
            Button { tap(key) } label: {
                Group {
                    if key == "⌫" { Image(systemName: "delete.left") } else { Text(key) }
                }
                .font(.system(size: 18, weight: .medium, design: .rounded))
                .frame(maxWidth: .infinity, minHeight: height)
                .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(key == "⌫" ? "删除" : key == "." ? "小数点" : key)
        }
    }

    private func tap(_ key: String) {
        WKInterfaceDevice.current().play(.click)
        switch key {
        case "⌫": if !text.isEmpty { text.removeLast() }
        case ".": if !text.contains(".") { text = (text.isEmpty ? "0" : text) + "." }
        default:
            // 最多 5 位数字、小数点后 2 位
            if let dot = text.firstIndex(of: "."), text.distance(from: dot, to: text.endIndex) > 2 { return }
            if text.filter(\.isNumber).count >= 5 { return }
            text = text == "0" ? key : text + key
        }
    }

    /// 确定：输入了就记下（填 0 也算填了）；什么都没输入 = 不改
    private func confirm() {
        if let v = Double(text) {
            if let u = unit, let f = value.setInUnit {
                f(min(max(v, 0), u.fromKg(500)), u)
            } else {
                value.binding.wrappedValue = min(max(v, value.range.lowerBound), value.range.upperBound)
            }
            WKInterfaceDevice.current().play(.success)
        }
        onClose()
    }
}

// MARK: - 控制 + 数据

private struct ControlsMetricsPage: View {
    let store: WatchStore
    @Binding var confirmEnd: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    HStack(spacing: 14) {
                        control("结束", symbol: "xmark", color: .red) { confirmEnd = true }
                        control(store.workout.isPaused ? "继续" : "暂停",
                                symbol: store.workout.isPaused ? "play.fill" : "pause.fill",
                                color: .yellow) { store.workout.togglePause() }
                            .disabled(!store.workout.isRunning)
                    }
                    if !store.mirroringPhone && !store.workout.isRunning {
                        Text("未连接\"健康\"，只记录组数")
                            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    MetricsBlock(store: store)
                }
            }
            .navigationTitle("控制")
            .heartRateToolbar(store.displayHeartRate)
        }
    }

    private func control(_ title: String, symbol: String, color: Color, action: @escaping () -> Void) -> some View {
        VStack(spacing: 6) {
            Button(action: action) {
                Image(systemName: symbol)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 64, height: 50)
            }
            .buttonStyle(.plain)
            .background(color.opacity(0.22), in: RoundedRectangle(cornerRadius: 16))
            Text(title).font(.footnote)
        }
    }
}

/// 用时、心率、消耗、组数 / 容量
private struct MetricsBlock: View {
    let store: WatchStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let t = store.training
            // iPhone 上的训练按 iPhone 的开始时间计时（手表的测量稍晚开始）
            let elapsed = (store.mirroringPhone ? nil : store.workout.elapsed(at: ctx.date)) ?? ctx.date.timeIntervalSince(t?.startedAt ?? ctx.date)
            VStack(alignment: .leading, spacing: 2) {
                Text(watchClock(elapsed))
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.yellow)
                metric(store.displayHeartRate > 0 ? "\(Int(store.displayHeartRate))" : "--", "次/分",
                       symbol: "heart.fill", color: .red)
                metric("\(Int(store.workout.activeEnergy))", "千卡", symbol: "flame.fill", color: .orange)
                metric("\(t?.doneSetCount ?? 0)", "组 · \(Int(WeightUnit.training.fromKg(t?.totalVolume ?? 0))) \(WeightUnit.training.symbol)", symbol: "dumbbell.fill", color: .brand)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
        }
    }

    private func metric(_ value: String, _ unit: String, symbol: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(color)
            Text(value).font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(unit).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}


// MARK: - 右上角实时心率

/// 训练中右上角的实时心率
struct HeartRateBadge: View {
    let bpm: Double
    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "heart.fill").foregroundStyle(.red)
                .symbolEffect(.pulse, options: .repeating, isActive: bpm > 0)
            Text(bpm > 0 ? "\(Int(bpm))" : "--").monospacedDigit()
        }
        .font(.caption.bold())
        .accessibilityLabel(bpm > 0 ? "心率 \(Int(bpm))" : "心率测量中")
    }
}

extension View {
    /// 在导航栏右上角显示实时心率
    func heartRateToolbar(_ bpm: Double) -> some View {
        toolbar { ToolbarItem(placement: .topBarTrailing) { HeartRateBadge(bpm: bpm) } }
    }
}

// MARK: - 自动记组横幅

/// 自动记录一组后显示几秒：记录了什么、与计划的差异、撤销和 ± 次数
private struct AutoLogBanner: View {
    let store: WatchStore

    var body: some View {
        if let n = store.autoLog, let set = store.autoLogSet,
           let ex = store.training?.exercises[safe: n.exercise] {
            let cmp = AutoSetComparison(detected: set.reps, planned: n.planned)
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: cmp == .asPlanned ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(cmp == .asPlanned ? Color.brand : .orange)
                    Text("已自动记录第 \(n.setNumber) 组").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                HStack(spacing: 4) {
                    Text(ex.summary(set))
                        .font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
                    Text(cmp.note ?? "与计划一致")
                        .font(.system(size: 12)).foregroundStyle(cmp == .asPlanned ? Color.secondary : Color.orange)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                }
                HStack(spacing: 6) {
                    pill(Text("撤销").foregroundStyle(.red), tint: .red) { store.undoAutoLog() }
                    pill(Image(systemName: "minus"), tint: .white) { store.adjustAutoLog(-1) }
                        .accessibilityLabel("少一次")
                    pill(Image(systemName: "plus"), tint: .white) { store.adjustAutoLog(1) }
                        .accessibilityLabel("多一次")
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.13)))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(cmp == .asPlanned ? Color.brand : .orange, lineWidth: 1.5))
            .padding(.horizontal, 2)
        }
    }
}

extension AutoLogBanner {
    /// 横幅里的小按钮（系统按钮在手表上太高）
    func pill(_ label: some View, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label
                .font(.system(size: 14, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 30)
                .background(tint.opacity(0.2), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
