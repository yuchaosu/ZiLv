import SwiftUI
import SwiftData

extension PlanExercise {
    /// 从动作库添加到计划时的默认安排：力量 3 组 × 10 次（计时 45 秒）、休息 90 秒；其余按时长 20 分钟
    init(from e: Exercise) {
        if e.isStrength {
            let type = WatchRecordType(rawValue: e.recordType.rawValue) ?? .weightReps
            self.init(name: e.name, categoryRaw: e.category.rawValue, met: e.met, sets: 3,
                      reps: "", durationMinutes: 0, restSeconds: 90, tip: "")
            variant = e.pickedVariant
            setPlannedSets(Array(repeating: PlannedSet.libraryDefault(type), count: 3))
        } else {
            self.init(name: e.name, categoryRaw: e.category.rawValue, met: e.met, sets: 0,
                      reps: "持续", durationMinutes: 20, restSeconds: 0, tip: "")
            variant = e.pickedVariant
        }
    }

    /// 力量动作的时长按组数和休息估算（用于热量估算）
    mutating func recomputeStrengthMinutes() {
        if sets > 0 { durationMinutes = CalorieCalculator.strengthMinutes(sets: sets, restSeconds: restSeconds).rounded() }
    }
}

extension WorkoutPlan {
    /// 自己安排的空白计划：7 天都先设为休息日
    static func blank(goal: FitnessGoal) -> WorkoutPlan {
        let days = (0..<7).map { PlanDay(weekdayIndex: $0, title: "休息日", focus: "", isRest: true, exercises: []) }
        return WorkoutPlan(goal: goal, title: "我的训练计划", summary: "", days: days)
    }

    /// 替换某一天（按 id），并同步到手表
    @MainActor
    func update(_ day: PlanDay, context: ModelContext) {
        var all = days
        if let i = all.firstIndex(where: { $0.id == day.id }) { all[i] = day } else { all.append(day) }
        days = all
        try? context.save()
        WatchSync.shared.pushPlan(context: context)
    }
}

/// 编辑计划中的一天：标题、重点、休息日，动作的增删、排序与参数
struct PlanDayEditView: View {
    let plan: WorkoutPlan
    @Bindable var profile: UserProfile
    @State var draft: PlanDay
    /// 打开时的内容：改过就不允许下滑关闭（避免误触丢掉修改，要点「取消」或「保存」）
    private let original: PlanDay
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var showPicker = false
    @State private var showGroupPicker = false
    /// 「存为动作组」的草稿
    @State private var groupDraft: ExerciseGroup?

    init(plan: WorkoutPlan, profile: UserProfile, draft: PlanDay) {
        self.plan = plan
        self.profile = profile
        _draft = State(initialValue: draft)
        original = draft
    }

    /// 按星期的计划显示星期几；滚动计划显示「第 N 天」
    private var dayName: String {
        plan.isRolling ? "第 \(draft.weekdayIndex + 1) 天" : Weekday.names[min(6, max(0, draft.weekdayIndex))]
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            Form {
                Section {
                    TextField("标题，如：上肢推", text: $draft.title)
                    TextField("训练重点，如：胸、肩、三头", text: $draft.focus)
                    Picker("类型", selection: Binding(
                        get: { draft.kind },
                        set: { k in
                            // 标题还是默认名称时跟着类型改
                            if PlanDay.isDefaultTitle(draft.title) { draft.title = k.title }
                            draft.kind = k
                        })) {
                        ForEach(plan.isRolling ? DayKind.cycleKinds : [.strength, .cardio, .hiit, .mobility, .rest]) {
                            Label($0.title, systemImage: $0.symbol).tag($0)
                        }
                    }
                    .pickerStyle(.menu)
                } header: {
                    Text(dayName)
                }

                Section {
                    ForEach($draft.exercises) { $e in
                        NavigationLink {
                            PlanExerciseEditView(exercise: $e)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                // 动作组块：第一个动作上面写组名，块里的动作左边一条主色竖线
                                if let name = e.groupName, isBlockStart(e) {
                                    GroupBlockHeader(name: name).font(.caption.weight(.semibold)).padding(.bottom, 2)
                                }
                                Text(e.displayName)
                                Text(e.prescription).font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(.leading, e.groupBlock == nil ? 0 : 10)
                            .overlay(alignment: .leading) {
                                if e.groupBlock != nil {
                                    RoundedRectangle(cornerRadius: 1.5).fill(Color.brand.opacity(0.6)).frame(width: 3)
                                }
                            }
                        }
                        .tourAnchor(e.groupBlock != nil && e.groupBlock == draft.exercises.first(where: { $0.groupBlock != nil })?.groupBlock
                                    && isBlockStart(e) ? "planDay.block" : nil)
                        .id(e.id)
                        .swipeActions(edge: .leading) {
                            if let block = e.groupBlock {
                                Button("取消关联") { draft.unlinkGroupBlock(block) }.tint(Color.brand)
                            }
                        }
                        .contextMenu {
                            if let block = e.groupBlock {
                                Button { draft.unlinkGroupBlock(block) } label: {
                                    Label("取消关联「\(e.groupName ?? "")」", systemImage: "link")
                                }
                            }
                        }
                    }
                    .onDelete { draft.exercises.remove(atOffsets: $0) }
                    .onMove { draft.exercises.move(fromOffsets: $0, toOffset: $1) }
                    Button {
                        // 先收起键盘：否则选完动作后焦点回到标题栏，列表跳回顶部
                        dismissKeyboard()
                        showPicker = true
                    } label: {
                        Label("添加动作", systemImage: "plus.circle.fill")
                    }
                    .id(AppendAnchor.add)
                    Button {
                        dismissKeyboard()
                        showGroupPicker = true
                    } label: {
                        Label("添加动作组", systemImage: "square.stack.3d.up.fill")
                    }
                    .tourAnchor("planDay.addGroup")
                } header: {
                    HStack {
                        Text("动作（\(draft.exercises.count)）")
                        Spacer()
                        if !draft.exercises.isEmpty { EditButton().font(.caption) }
                    }
                } footer: {
                    if draft.exercises.contains(where: { $0.groupBlock != nil }) {
                        Text("动作组里的动作左滑「取消关联」后变成普通动作，以后改动作组不再同步到这一天。")
                    }
                }
                if !draft.exercises.isEmpty {
                    Section {
                        Button {
                            groupDraft = ExerciseGroupStore.draft(from: draft)
                        } label: {
                            Label("从这一天存为动作组", systemImage: "square.and.arrow.down.on.square")
                        }
                    }
                }
            }
            .sheet(isPresented: $showPicker) {
                NavigationStack {
                    ExerciseLibraryView(profile: profile, initialPart: draft.kind == .cardio ? .cardio : nil, onPick: { e in
                        add(e)
                        showPicker = false
                        // 滚到新加的动作（和「添加动作」按钮），不停在顶部的标题栏
                        proxy.scrollAfterAppend(to: AppendAnchor.add)
                    })
                }
            }
            .sheet(isPresented: $showGroupPicker) {
                ExerciseGroupPickerView { g in
                    draft.appendGroup(g)
                    showGroupPicker = false
                    proxy.scrollAfterAppend(to: AppendAnchor.add)
                }
            }
            .sheet(item: $groupDraft) { g in ExerciseGroupEditorView(profile: profile, newDraft: g) }
            #if DEBUG
            .onAppear {
                // 截图：`-debugPickExercise 硬拉` 模拟从动作库选了一个动作
                if let n = UserDefaults.standard.string(forKey: "debugPickExercise"), let e = ExerciseLibrary.named(n) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { add(e); proxy.scrollAfterAppend(to: AppendAnchor.add) }
                }
            }
            #endif
            }
            .navigationTitle("编辑 · \(dayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.tourAnchor("planDay.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard !TutorialCenter.isActive else { return }
                        if draft.title.trimmingCharacters(in: .whitespaces).isEmpty {
                            draft.title = draft.kind.title
                        }
                        if plan.isRolling, draft.kind == .rest { draft.kind = .strength }
                        plan.update(draft, context: context)
                        dismiss()
                    }
                    .bold()
                }
            }
            .interactiveDismissDisabled(draft != original)
        }
        .tourScreen("planDayEdit")
    }

    private func add(_ e: Exercise) {
        // 重量按这个动作（同一变体）上次实际做的预填，没有就空着
        draft.appendExercise(e, lastWeight: PlanWeightPrefill.lastWeight(for: e, context: context))
    }

    private func isBlockStart(_ e: PlanExercise) -> Bool {
        guard let i = draft.exercises.firstIndex(where: { $0.id == e.id }) else { return false }
        return i == 0 || draft.exercises[i - 1].groupBlock != e.groupBlock
    }
}

extension PlanDay {
    /// 加一个动作；在休息日里加：按动作类型改成力量日或有氧日。返回新动作的 id（用来滚过去）
    /// lastWeight：这个动作上次实际做的重量连同输入原值（预填为计划重量；nil = 留空）
    @discardableResult
    mutating func appendExercise(_ e: Exercise, lastWeight: PrefillWeight? = nil) -> UUID {
        var pe = PlanExercise(from: e)
        if pe.usesWeight, let w = lastWeight {
            // 正式组 / 力竭组的重量按上次的
            pe.setPlannedSets(pe.plannedSets.map { s in
                var s = s
                if s.kind == .working || s.kind == .failure { s.setWeight(kg: w.kg, entry: w.entry) }
                return s
            })
        }
        exercises.append(pe)
        if kind == .rest {
            let k: DayKind = e.isStrength ? .strength : .cardio
            if title == DayKind.rest.title { title = k.title }
            kind = k
        }
        return pe.id
    }

    /// 还是默认名称（类型名、「训练日」或新加训练日的「训练日 N」）：改类型时标题跟着改
    static func isDefaultTitle(_ title: String) -> Bool {
        DayKind.allCases.map(\.title).contains(title) || title.wholeMatch(of: /训练日( \d+)?/) != nil
    }
}

/// 编辑单个动作：力量动作逐组改重量 / 次数（或时长）、休息；有氧等改时长 / 强度；都可写备注
struct PlanExerciseEditView: View {
    @Binding var exercise: PlanExercise
    @Environment(\.modelContext) private var context
    /// 这个动作上次完成的组（每组参考值用）
    @State private var previous: [WorkoutSet] = []

    private var isStrength: Bool { exercise.sets > 0 }
    private var type: WatchRecordType { exercise.setRecordType }
    private var references: [SetHint] {
        PlanSetReference.references(for: exercise.plannedSets, previous: previous, type: type)
    }

    var body: some View {
        Form {
            Section {
                Picker("记录方式", selection: Binding(
                    get: { isStrength },
                    set: { strength in
                        if strength {
                            if exercise.restSeconds == 0 { exercise.restSeconds = 90 }
                            if exercise.reps == "持续" { exercise.reps = "" }
                            exercise.setPlans = nil
                            exercise.setPlannedSets(Array(repeating: PlannedSet.libraryDefault(type), count: 3))
                        } else {
                            exercise.sets = 0
                            exercise.setPlans = nil
                            exercise.restSeconds = 0
                            exercise.reps = "持续"
                            exercise.durationMinutes = max(exercise.durationMinutes, 10)
                        }
                    })) {
                    Text("按组").tag(true)
                    Text("按时长").tag(false)
                }
                .pickerStyle(.segmented)
            }

            let options = variantOptions
            if !options.isEmpty {
                Section {
                    Picker("变体", selection: Binding(get: { exercise.effectiveVariant },
                                                     set: { exercise.variant = $0; exercise.name = ExerciseLibrary.canonicalName(exercise.name) })) {
                        Text("标准").tag(String?.none)
                        ForEach(options, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                } footer: {
                    Text("训练时默认用这个变体，也可以在训练中再换。")
                }
            }
            if isStrength {
                Section {
                    PlanSetsEditor(sets: Binding(get: { exercise.plannedSets }, set: { exercise.setPlannedSets($0) }),
                                   name: exercise.name, type: type, perHand: exercise.sideMode.perHand,
                                   perSide: exercise.sideMode.perSide, references: references)
                } header: {
                    Text("每组（\(exercise.sets) 组）")
                } footer: {
                    Text("灰色是参考值（上次同一组的成绩，没有就按默认），不填就按它。重量不填，开始训练时按上次同一组。左滑或点组号可删除、改成热身 / 递减 / 力竭组。")
                }
                Section {
                    Picker("训练方式", selection: $exercise.scheme) {
                        ForEach(TrainingScheme.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                    if exercise.scheme != .straight, type == .weightReps {
                        Button("按训练方式重排各组") { arrangeByScheme() }
                            .disabled(baseWeight == nil)
                    }
                } footer: {
                    Text(exercise.scheme.detail + (exercise.scheme == .straight || type != .weightReps ? ""
                        : "。「按训练方式重排各组」按第一个正式组的重量和次数排出各组；各组都没填重量时，开始训练按历史成绩预测各组重量。"))
                }
                Section {
                    Stepper("组间休息 \(exercise.restSeconds) 秒", value: Binding(
                        get: { exercise.restSeconds },
                        set: { exercise.restSeconds = $0; exercise.recomputeStrengthMinutes() }), in: 15...300, step: 15)
                    SideModePicker(title: "左右记录", mode: Binding(get: { exercise.sideMode }, set: { exercise.changeSideMode($0) }),
                                   recordType: ExerciseLibrary.named(exercise.name)?.recordType ?? .weightReps)
                } footer: {
                    let f = Self.sideModeFooter(exercise.sideMode)
                    if !f.isEmpty { Text(f) }
                }
            } else {
                Section {
                    Stepper("\(Int(exercise.durationMinutes)) 分钟", value: $exercise.durationMinutes, in: 5...180, step: 5)
                    LabeledContent("强度") {
                        TextField("如：心率 120-140、配速 6:30", text: $exercise.reps).multilineTextAlignment(.trailing)
                    }
                }
            }

            Section("备注") {
                TextField("要点、重量目标等", text: $exercise.tip, axis: .vertical)
                    .lineLimit(2...5)
            }
        }
        .navigationTitle(exercise.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .keyboardDoneButton()
        .onAppear { previous = PlanSetReference.previousSets(name: exercise.name, variant: exercise.effectiveVariant, context: context) }
        .onDisappear {
            // 没填的次数 / 时长按灰色参考值记下
            guard isStrength else { return }
            exercise.setPlannedSets(PlanSetReference.resolved(exercise.plannedSets, references: references, type: type))
        }
    }

    /// 重排用的基准重量：第一个正式组填的 → 它的参考值
    private var baseWeight: Double? {
        let list = exercise.plannedSets
        let i = list.firstIndex { $0.kind == .working } ?? 0
        guard list.indices.contains(i) else { return nil }
        return list[i].plannedWeight ?? (i < references.count ? references[i].weight : nil)
    }

    private func arrangeByScheme() {
        guard let w = baseWeight else { return }
        let list = exercise.plannedSets
        let i = list.firstIndex { $0.kind == .working } ?? 0
        let r = list.indices.contains(i) ? (list[i].plannedReps ?? references[i].reps ?? 10) : 10
        let n = max(1, list.filter { $0.kind == .working }.count)
        let ex = ExerciseLibrary.named(exercise.name)
        let group = ex.flatMap { WeightEquipmentGroup.of($0.equipment.rawValue) }
        let unit = exercise.weightUnit
        let warmups = list.filter { $0.kind == .warmup }
        let arranged = exercise.scheme.sets(baseWeight: w, reps: r, sets: n) { ProgressionAdvisor.round($0, group: group, unit: unit) }
            .map { PlannedSet(kind: $0.kind, weightKg: $0.weight, weightEntry: unit.snapped($0.weight), reps: $0.reps) }
        exercise.setPlannedSets(warmups + arranged)
    }

    /// 左右记录方式的说明（计划、动作组共用）
    static func sideModeFooter(_ m: SideMode) -> String {
        switch m {
        case .bilateral: return ""
        case .dual: return "双手各一个：重量填每手的，容量按两手算。"
        case .alternating: return "交替：每组记每边次数，次数写每边的；组数按「一对」计。"
        case .sideBySide: return "逐边：先做完左侧再做右侧，每组分别记录左、右，次数写每边的；组数按「一对」计。"
        }
    }

    @Query private var customs: [CustomExercise]
    /// 可选的变体：自建动作用自己的，内置用动作库的
    private var variantOptions: [String] {
        let base = ExerciseLibrary.canonicalName(exercise.name)
        var list = customs.first(where: { $0.name == base })?.variants ?? ExerciseLibrary.builtinVariants(of: base)
        if let v = exercise.effectiveVariant, !list.contains(v) { list.insert(v, at: 0) }
        return list
    }
}

/// 计划 / 动作组里一个动作的重量：按这个动作的单位显示和输入，＋/− 步长和训练中一致；空着 = 没填。
/// 输入的数值和单位原样记下（weightEntry），公斤精确换算；切换单位只改显示，不改存的数据，切回来仍是原数
struct PlanWeightRow: View {
    @Binding var weightKg: Double?
    @Binding var entry: WeightAmount?
    let name: String
    /// 双手各一个 / 交替：重量按每手
    var perHand: Bool = false

    /// 当前显示单位；切换时记成这个动作的单位（和训练中切 kg / lb 是同一个设置）
    @State private var unit: WeightUnit = .kg
    @State private var loaded = false

    var body: some View {
        let group = WeightEquipmentGroup.of(ExerciseLibrary.named(name)?.equipment.rawValue)
        Picker("重量单位", selection: Binding(get: { unit }, set: { u in
            unit = u
            WeightUnit.setExerciseOverride(u, for: ExerciseLibrary.canonicalName(name))
        })) {
            ForEach(WeightUnit.allCases) { Text($0.symbol).tag($0) }
        }
        .pickerStyle(.segmented)
        .onAppear { if !loaded { unit = WeightUnit.forExercise(name); loaded = true } }
        Stepper {
            LabeledContent((perHand ? "每手重量" : "重量") + "（\(unit.symbol)）") {
                TextField("可不填", value: Binding<Double?>(
                    get: { Self.display(weightKg, unit, entry: entry) },
                    set: { set(Self.amount(fromDisplay: $0, unit)) }), format: .number)
                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
            }
        } onIncrement: {
            set(Self.stepped(weightKg, entry: entry, by: 1, unit: unit, group: group))
        } onDecrement: {
            set(Self.stepped(weightKg, entry: entry, by: -1, unit: unit, group: group))
        }
    }

    private func set(_ a: WeightAmount?) { weightKg = a?.kg; entry = a }

    /// 显示数值：单位与输入相同用原值，否则精确换算取到 0.01；没填 = nil
    static func display(_ kg: Double?, _ unit: WeightUnit, entry: WeightAmount? = nil) -> Double? {
        guard let kg, kg > 0 else { return nil }
        return unit.value(kg, entry: entry)
    }

    /// 输入的数值 → 数值 + 单位；清空或 0 = 没填
    static func amount(fromDisplay v: Double?, _ unit: WeightUnit) -> WeightAmount? {
        guard let v, v > 0 else { return nil }
        return unit.amount(v)
    }

    /// 输入的数值 → 公斤（精确换算）；清空或 0 = 没填
    static func kg(fromDisplay v: Double?, _ unit: WeightUnit) -> Double? { amount(fromDisplay: v, unit)?.kg }

    /// 加减一档（按显示的数值和单位，步长按器械和当前重量，见 WeightStep）；减到 0 = 没填
    static func stepped(_ kg: Double?, entry: WeightAmount? = nil, by dir: Int, unit: WeightUnit,
                        group: WeightEquipmentGroup?) -> WeightAmount? {
        let cur = display(kg, unit, entry: entry) ?? 0
        let step = unit.coarseStep(group: group, weightKg: kg ?? 0)
        return amount(fromDisplay: max(0, cur + Double(dir) * step), unit)
    }
}

/// 编辑计划名称与说明
struct PlanInfoEditView: View {
    @Bindable var plan: WorkoutPlan
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var summary = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("名称") { TextField("计划名称", text: $title) }
                Section("说明") {
                    TextField("目标、进阶方法、注意事项等", text: $summary, axis: .vertical).lineLimit(4...12)
                }
            }
            .navigationTitle("编辑计划")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { title = plan.title; summary = plan.summary }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        plan.title = t.isEmpty ? plan.title : t
                        plan.summary = summary
                        dismiss()
                    }
                    .bold()
                }
            }
        }
    }
}
