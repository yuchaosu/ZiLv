import SwiftUI
import WatchKit

/// 训练中：左右滑动切换 控制 / 动作 / 记录 / 数据，组间休息时覆盖倒计时
struct TrainingView: View {
    let store: WatchStore
    @State private var page = 2
    @State private var confirmEnd = false

    var body: some View {
        TabView(selection: $page) {
            ControlsPage(store: store, confirmEnd: $confirmEnd).tag(0)
            ExerciseListPage(store: store) { page = 2 }.tag(1)
            SetEntryPage(store: store, confirmEnd: $confirmEnd).tag(2)
            MetricsPage(store: store).tag(3)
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

// MARK: - 记录一组

private struct SetEntryPage: View {
    let store: WatchStore
    @Binding var confirmEnd: Bool
    @FocusState private var focus: Field?

    enum Field { case primary, secondary }

    /// 一个可用表冠调整的数值
    struct Value {
        var unit: String
        /// 表冠步长
        var step: Double
        /// 加减按钮步长（nil = 与表冠相同）
        var buttonStep: Double? = nil
        var range: ClosedRange<Double>
        var binding: Binding<Double>
        var format: (Double) -> String
        /// 点单位切换（计时 / 距离）
        var cycleUnit: (() -> Void)? = nil
    }
    @State private var showTimer = false
    @State private var showWristPath = false
    /// 分左右的动作当前记录哪一侧（逐边：先左后右，右侧做完才算完成本组；交替 / 双手各一个展开：点切换）
    @State private var side: BodySide = .left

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

    private func content(_ t: InProgressTraining) -> some View {
        let ex = t.exercises[t.current]
        let set = ex.sets[t.currentSet]
        let mode = ex.recordType == .distanceTime ? SideMode.bilateral : ex.sideMode(plan: t.plan.indices.contains(t.current) ? t.plan[t.current] : nil)
        // 左右各记：交替、逐边；双手各一个展开了左右手不同重量时也可切换
        let uni = mode.recordsSides || (mode == .dual && set.rightWeight != nil)
        let values = self.values(t, side: uni ? side : nil, mode: mode)
        return VStack(spacing: 6) {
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
            setDots(ex, current: t.currentSet)
            Text(hint(t))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                valueBox(.primary, values[0], done: set.done)
                if values.count > 1 { valueBox(.secondary, values[1], done: set.done) }
            }
            Spacer(minLength: 0)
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
                        Text(set.done ? "取消完成" : mode == .sideBySide ? "右侧完成" : "完成本组")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(set.done ? Color.primary : Color.black)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(set.done ? .gray : .brand)
                }
                stepButton("plus", sign: 1, values: values)
            }
            .frame(height: 40)
        }
        .padding(.horizontal, 2)
        .navigationTitle(ex.displayName)
        .heartRateToolbar(store.displayHeartRate)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if focus == nil { focus = .primary } }
        .onChange(of: t.current) { focus = .primary; side = startSide(t) }
        .onChange(of: t.currentSet) { side = startSide(t) }
        // 逐边：左侧完成（手表或 iPhone 上）自动换到右侧；撤销回到左侧
        .onChange(of: set.leftDone) { _, v in if mode == .sideBySide { side = v == true ? .right : .left } }
        .onAppear { if mode == .sideBySide { side = startSide(t) } }
    }

    /// 一组开始时停在哪一侧：逐边左侧已做完 = 右侧
    private func startSide(_ t: InProgressTraining) -> BodySide {
        guard let tr = store.training, tr.exercises.indices.contains(tr.current),
              tr.exercises[tr.current].sets.indices.contains(tr.currentSet) else { return .left }
        return tr.exercises[tr.current].sets[tr.currentSet].leftDone == true ? .right : .left
    }

    /// 组的进度点：实心 = 已完成，白圈 = 当前；点一下切换到那一组，末尾的 + 加一组
    private func setDots(_ ex: WatchFinishedExercise, current: Int) -> some View {
        HStack(spacing: 5) {
            ForEach(Array(ex.sets.enumerated()), id: \.element.id) { i, s in
                Circle()
                    .fill(s.done ? s.kind.color : Color.white.opacity(0.2))
                    .overlay(Circle().stroke(Color.white, lineWidth: i == current ? 2 : 0))
                    .frame(width: 13, height: 13)
                    .contentShape(Rectangle().inset(by: -3))
                    .onTapGesture { store.select(exercise: store.training?.current ?? 0, set: i) }
            }
            Button { store.addSet() } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(Color.brand)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("加一组")
            Spacer(minLength: 0)
            if store.applyToRemainingLabel != nil {
                Button { store.applyCurrentToRemaining() } label: {
                    Image(systemName: "square.on.square").font(.system(size: 14)).foregroundStyle(Color.brand)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("其余未完成的组都改成这一组的重量和次数")
            }
        }
        .frame(height: 18)
    }

    private func valueBox(_ field: Field, _ v: Value, done: Bool) -> some View {
        let focused = focus == field
        return VStack(spacing: 0) {
            Text(v.format(v.binding.wrappedValue))
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .foregroundStyle(done ? Color.brand : .primary)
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
        .focused($focus, equals: field)
        .digitalCrownRotation(v.binding, from: v.range.lowerBound, through: v.range.upperBound, by: v.step,
                              sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
        .onTapGesture { focus = field }
    }

    private func stepButton(_ symbol: String, sign: Double, values: [Value]) -> some View {
        Button {
            let v = values[focus == .secondary && values.count > 1 ? 1 : 0]
            let n = v.binding.wrappedValue + sign * (v.buttonStep ?? v.step)
            v.binding.wrappedValue = min(max(n, v.range.lowerBound), v.range.upperBound)
            WKInterfaceDevice.current().play(.click)
        } label: {
            Image(systemName: symbol).font(.system(size: 16, weight: .bold))
        }
        .buttonStyle(.bordered)
        .frame(width: 44)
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

    /// side 不为 nil 时（单侧动作）重量、次数、时长绑定到这一侧
    private func values(_ t: InProgressTraining, side: BodySide? = nil, mode: SideMode = .bilateral) -> [Value] {
        let e = t.current, i = t.currentSet
        let type = t.exercises[e].recordType
        let planEx = t.plan.indices.contains(e) ? t.plan[e] : nil
        let unit = t.exercises[e].unit
        let sd = side ?? .left
        // 显示单位与输入单位相同时显示原值；表冠 / 加减都按显示单位改，记下数值 + 单位
        let weight = Binding<Double>(get: { store.training?.exercises[e].sets[i].displayWeight(sd, in: unit) ?? 0 },
                                     set: { v in store.update { $0.exercises[e].sets[i].setWeight(v, in: unit, sd) } })
        func bind(_ kp: WritableKeyPath<WatchSetDTO, Double>) -> Binding<Double> {
            Binding(get: { store.training?.exercises[e].sets[i][keyPath: kp] ?? 0 },
                    set: { v in store.update { $0.exercises[e].sets[i][keyPath: kp] = v } })
        }
        let reps = Binding<Double>(get: { Double(store.training?.exercises[e].sets[i].reps(sd) ?? 0) },
                                   set: { v in store.update { $0.exercises[e].sets[i].setReps(Int(v.rounded()), sd) } })
        // 双手各一个：次数只有一个（两手一起）
        let repsShared = Binding<Double>(get: { Double(store.training?.exercises[e].sets[i].reps ?? 0) },
                                         set: { v in store.update { $0.exercises[e].sets[i].reps = Int(v.rounded()) } })
        let plan = t.plan.indices.contains(e) ? t.plan[e] : nil
        let dur = t.exercises[e].resolvedDuration(plan: plan)
        let dist = t.exercises[e].resolvedDistance(plan: plan)
        let duration = Binding<Double>(get: { dur.value(fromSeconds: store.training?.exercises[e].sets[i].seconds(sd) ?? 0) },
                                       set: { v in store.update { $0.exercises[e].sets[i].setSeconds(dur.toSeconds(v), sd) } })
        let distance = Binding<Double>(get: { dist.value(fromKm: store.training?.exercises[e].sets[i].distanceKm ?? 0) },
                                       set: { v in store.update { $0.exercises[e].sets[i].distanceKm = dist.toKm(v) } })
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
        switch type {
        case .weightReps:
            // 双手各一个 / 交替：重量按每手；交替 / 逐边：次数按每边
            let wUnit = mode.perHand ? unit.symbol + " 每手" : unit.symbol
            return [Value(unit: side != nil && mode == .dual ? unit.symbol + (side == .right ? " 右手" : " 左手") : wUnit, step: unit.fineStep, buttonStep: unit.coarseStep(group: planEx?.weightGroup ?? .barbell,
                                                                                 weightKg: store.training?.exercises[e].sets[i].weight(sd) ?? 0,
                                                                                 custom: planEx?.stepCustom),
                          range: unit.range(kg: 0...500), binding: weight, format: { WeightUnit.trimmed(($0 * 100).rounded() / 100) }),
                    Value(unit: mode.perSide ? "次 每边" : "次", step: 1, range: 0...100,
                          binding: mode == .dual ? repsShared : reps, format: int)]
        case .reps:
            return [Value(unit: mode.perSide ? "次 每边" : "次", step: 1, range: 0...200, binding: reps, format: int)]
        case .time:
            return [Value(unit: dur.symbol, step: dur.step, range: 0...dur.maxValue, binding: duration, format: durFormat,
                          cycleUnit: cycleDur)]
        case .distanceTime:
            return [Value(unit: dur.symbol, step: dur.step, range: 0...dur.maxValue, binding: duration, format: durFormat,
                          cycleUnit: cycleDur),
                    Value(unit: dist.symbol + "（可选）", step: dist.step, range: 0...dist.maxValue, binding: distance,
                          format: { dist == .meter ? String(Int($0.rounded())) : String(format: "%.1f", $0) },
                          cycleUnit: cycleDist)]
        }
    }
}

// MARK: - 动作列表

private struct ExerciseListPage: View {
    let store: WatchStore
    var onSelect: () -> Void

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            List {
                if let t = store.training {
                    ForEach(Array(t.exercises.enumerated()), id: \.element.id) { i, e in
                        Button {
                            store.select(exercise: i)
                            onSelect()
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
                        .swipeActions(edge: .trailing) {
                            if i > 0 {
                                Button { store.moveExercise(from: i, to: i - 1) } label: { Label("上移", systemImage: "arrow.up") }
                                    .tint(.brand)
                            }
                            if i < t.exercises.count - 1 {
                                Button { store.moveExercise(from: i, to: i + 1) } label: { Label("下移", systemImage: "arrow.down") }
                            }
                        }
                        .listRowBackground(RoundedRectangle(cornerRadius: 12)
                            .fill(i == t.current ? Color.brand.opacity(0.22) : Color.white.opacity(0.1)))
                    }
                }
            }
            .navigationTitle("动作")
            .heartRateToolbar(store.displayHeartRate)
            // 动作多时列表停在当前动作附近，不用每次从头往下翻
            .onAppear { scrollToCurrent(proxy, animated: false) }
            .onChange(of: store.training?.current) { scrollToCurrent(proxy, animated: true) }
            }
        }
    }

    private func scrollToCurrent(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let t = store.training, t.exercises.indices.contains(t.current) else { return }
        let id = t.exercises[t.current].id
        if animated { withAnimation { proxy.scrollTo(id, anchor: .center) } } else { proxy.scrollTo(id, anchor: .center) }
    }
}

// MARK: - 控制

private struct ControlsPage: View {
    let store: WatchStore
    @Binding var confirmEnd: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 14) {
                    control("结束", symbol: "xmark", color: .red) { confirmEnd = true }
                    control(store.workout.isPaused ? "继续" : "暂停",
                            symbol: store.workout.isPaused ? "play.fill" : "pause.fill",
                            color: .yellow) { store.workout.togglePause() }
                        .disabled(!store.workout.isRunning)
                }
                if let a = store.currentAdvice, let title = a.adviceTitle {
                    Button { store.applyCurrentAdvice() } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("采用建议", systemImage: "chart.line.uptrend.xyaxis").font(.footnote.bold())
                            Text(title).font(.caption2).lineLimit(2)
                        }
                    }
                    .buttonStyle(.bordered).tint(.brand)
                }
                if let label = store.applyToRemainingLabel {
                    Button { store.applyCurrentToRemaining() } label: {
                        Label(label, systemImage: "square.on.square").font(.footnote).lineLimit(2)
                    }
                    .buttonStyle(.bordered)
                }
                if store.mirroringPhone {
                    Text(store.workout.isRunning
                         ? "iPhone 上的训练：心率和消耗由手表测量，操作会立即同步到 iPhone，结束后由 iPhone 保存"
                         : "iPhone 上的训练：在这里的操作会立即同步到 iPhone，结束后由 iPhone 保存")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                } else if !store.workout.isRunning {
                    Text("未连接\"健康\"，只记录组数")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                variantSection
                autoSetSection
            }
            }
            .navigationTitle(store.training.map { WorkoutTitles.watchDisplay($0.title, exercises: $0.exercises, plan: $0.plan) } ?? "训练")
            .heartRateToolbar(store.displayHeartRate)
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

// MARK: - 数据

private struct MetricsPage: View {
    let store: WatchStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let t = store.training
            // iPhone 上的训练按 iPhone 的开始时间计时（手表的测量稍晚开始）
            let elapsed = (store.mirroringPhone ? nil : store.workout.elapsed(at: ctx.date)) ?? ctx.date.timeIntervalSince(t?.startedAt ?? ctx.date)
            VStack(alignment: .leading, spacing: 2) {
                Text(watchClock(elapsed))
                    .font(.system(size: 38, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.yellow)
                metric(store.displayHeartRate > 0 ? "\(Int(store.displayHeartRate))" : "--", "次/分",
                       symbol: "heart.fill", color: .red)
                metric("\(Int(store.workout.activeEnergy))", "千卡", symbol: "flame.fill", color: .orange)
                metric("\(t?.doneSetCount ?? 0)", "组 · \(Int(WeightUnit.training.fromKg(t?.totalVolume ?? 0))) \(WeightUnit.training.symbol)", symbol: "dumbbell.fill", color: .brand)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 6)
        }
    }

    private func metric(_ value: String, _ unit: String, symbol: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(color)
            Text(value).font(.system(size: 28, weight: .semibold, design: .rounded)).monospacedDigit()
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
