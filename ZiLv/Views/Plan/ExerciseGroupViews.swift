import SwiftUI
import SwiftData

// MARK: - 动作组：几个常一起练的动作，整组加到力量日 / 训练中

/// 动作组列表：新建、编辑、复制、重命名、删除
struct ExerciseGroupListView: View {
    @Bindable var profile: UserProfile
    @Environment(\.modelContext) private var context
    @Query(sort: \ExerciseGroup.updatedAt, order: .reverse) private var groups: [ExerciseGroup]
    @Query private var plans: [WorkoutPlan]
    @State private var editing: ExerciseGroup?
    @State private var creating = false
    @State private var deleting: ExerciseGroup?
    @State private var renaming: ExerciseGroup?
    @State private var renameText = ""
    /// 引导：示例力量日（没插入数据库）
    @State private var demoDay: DemoDay?
    private struct DemoDay: Identifiable { let id = UUID(); let plan: WorkoutPlan; let day: PlanDay }

    /// 引导中在前面加上示例动作组（只显示，不保存）
    private var shown: [ExerciseGroup] { (TutorialCenter.isActive ? TourDemo.exerciseGroups : []) + groups }

    var body: some View {
        List {
            if !shown.isEmpty {
                Section {
                    ForEach(shown) { g in
                        Button { editing = g } label: { row(g) }
                            .foregroundStyle(.primary)
                            .tourAnchor(g === shown.first ? "groups.first" : nil)
                            .swipeActions(edge: .trailing) {
                                Button("删除", role: .destructive) { deleting = g }
                                Button("复制") { duplicate(g) }.tint(.gray)
                            }
                            .contextMenu {
                                Button { renameText = g.name; renaming = g } label: { Label("重命名", systemImage: "pencil") }
                                Button { duplicate(g) } label: {
                                    Label("复制", systemImage: "plus.square.on.square")
                                }
                                Button(role: .destructive) { deleting = g } label: { Label("删除", systemImage: "trash") }
                            }
                    }
                } footer: {
                    Text("在训练日的编辑页或训练中点「添加动作组」整组加入。左滑删除或复制，长按可重命名。")
                }
            }
        }
        .overlay {
            if shown.isEmpty {
                ContentUnavailableView {
                    Label("还没有动作组", systemImage: "square.stack.3d.up")
                } description: {
                    Text("把常一起练的几个动作和组数、次数存成一组，力量日和训练中可以整组加入。也可以在训练日里「存为动作组」。")
                } actions: {
                    Button("新建动作组") { creating = true }.buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle("动作组")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { creating = true } label: { Label("新建动作组", systemImage: "plus") }
                .tourAnchor("groups.new")
        }
        .tourScreen("groupList")
        .onTourRequest("groups.openDemoDay") {
            let d = TourDemo.groupPlanDay
            demoDay = DemoDay(plan: d.0, day: d.1)
        }
        .sheet(item: $demoDay) { d in PlanDayEditView(plan: d.plan, profile: profile, draft: d.day) }
        .sheet(isPresented: $creating) { ExerciseGroupEditorView(profile: profile, newDraft: ExerciseGroup(name: "")) }
        .sheet(item: $editing) { g in ExerciseGroupEditorView(profile: profile, group: g) }
        .confirmationDialog("删除「\(deleting?.name ?? "")」？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { g in
            Button("删除", role: .destructive) {
                guard !TutorialCenter.isActive else { return }
                ExerciseGroupStore.delete(g, plans: plans, context: context)
                deleting = nil
            }
        } message: { g in
            let n = ExerciseGroupStore.usageCount(g.uid, plans: plans)
            Text(n > 0 ? "已经加到 \(n) 个训练日里的动作会保留，变成普通动作。" : "删除后无法恢复。")
        }
        .alert("重命名", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("动作组名称", text: $renameText)
            Button("取消", role: .cancel) { renaming = nil }
            Button("保存") {
                let t = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                if let g = renaming, !t.isEmpty, !TutorialCenter.isActive { g.name = t; g.updatedAt = .now; try? context.save() }
                renaming = nil
            }
        }
    }

    private func duplicate(_ g: ExerciseGroup) {
        guard !TutorialCenter.isActive else { return }
        ExerciseGroupStore.duplicate(g, context: context)
    }

    private func row(_ g: ExerciseGroup) -> some View {
        let n = ExerciseGroupStore.usageCount(g.uid, plans: plans)
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(g.name).font(.headline)
                Spacer()
                Text("\(g.items.count) 个动作").font(.caption).foregroundStyle(.secondary)
            }
            if !g.items.isEmpty {
                Text(g.itemsSummary).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            if n > 0 {
                Text("用在 \(n) 个训练日").font(.caption2).foregroundStyle(Color.brand)
            }
        }
        .padding(.vertical, 2)
    }
}

/// 编辑中的一个动作：记录方式单独存，没填数字前也知道是按组还是按时长
struct GroupDraftItem: Identifiable, Hashable {
    var pe: PlanExercise
    var bySets: Bool
    var id: UUID { pe.id }

    init(_ pe: PlanExercise) {
        self.pe = pe
        bySets = pe.sets > 0 || (pe.durationMinutes <= 0 && pe.category == .strength)
    }

    /// 从动作库加入：数字都空着，由自己填；重量按这个动作上次实际做的（lastWeight，带输入原值），没有就空着
    init(exercise e: Exercise, lastWeight: PrefillWeight? = nil) {
        var pe = PlanExercise(name: e.name, categoryRaw: e.category.rawValue, met: e.met, sets: 0,
                              reps: "", durationMinutes: 0, restSeconds: 0, tip: "")
        pe.variant = e.pickedVariant
        if e.isStrength, PlanExercise.weightApplies(e.name) { pe.setPlannedWeight(kg: lastWeight?.kg, entry: lastWeight?.entry) }
        self.pe = pe
        bySets = e.isStrength
    }

    var isComplete: Bool {
        bySets ? !pe.plannedSets.isEmpty : pe.durationMinutes > 0
    }

    /// 这个动作填不填重量：按组的「重量 × 次数」动作
    var usesWeight: Bool { bySets && PlanExercise.weightApplies(pe.name) }

    /// 保存用：按时长的清掉组数、休息和重量；按组的估算时长（热量用）
    var finalized: PlanExercise {
        var e = pe
        if (e.weightKg ?? 0) <= 0 || !usesWeight { e.weightKg = nil; e.weightEntry = nil }
        if bySets {
            // 没填的次数 / 时长按默认记下
            let type = e.setRecordType
            let list = e.plannedSets
            if !list.isEmpty {
                e.setPlannedSets(PlanSetReference.resolved(list, references: PlanSetReference.references(for: list, previous: [], type: type),
                                                           type: type))
            }
            e.recomputeStrengthMinutes()
        } else {
            e.sets = 0
            e.setPlans = nil
            e.restSeconds = 0
            e.schemeRaw = nil
            if e.reps.trimmingCharacters(in: .whitespaces).isEmpty { e.reps = "持续" }
        }
        return e
    }

    var summary: String {
        guard isComplete else { return "还没填安排" }
        return finalized.prescription
    }
}

/// 新建 / 编辑动作组：名称、备注、动作（加、删、排序、改每个动作的安排）
struct ExerciseGroupEditorView: View {
    @Bindable var profile: UserProfile
    /// 正在编辑的动作组；新建时是还没插入数据库的草稿
    private let group: ExerciseGroup
    private let isNew: Bool
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var plans: [WorkoutPlan]
    @Query private var allGroups: [ExerciseGroup]
    @State private var name: String
    @State private var note: String
    @State private var items: [GroupDraftItem]
    private let original: [GroupDraftItem]
    @State private var showPicker = false
    @State private var askSaveMode = false
    @State private var askSync = false
    @State private var askSaveAs = false
    @State private var saveAsText = ""

    init(profile: UserProfile, group: ExerciseGroup) {
        self.profile = profile
        self.group = group
        isNew = false
        _name = State(initialValue: group.name)
        _note = State(initialValue: group.note)
        let list = group.items.map(GroupDraftItem.init)
        _items = State(initialValue: list)
        original = list
    }

    /// 新建（空白或「从这一天存为动作组」的草稿）
    init(profile: UserProfile, newDraft: ExerciseGroup) {
        self.profile = profile
        self.group = newDraft
        isNew = true
        _name = State(initialValue: newDraft.name)
        _note = State(initialValue: newDraft.note)
        let list = newDraft.items.map(GroupDraftItem.init)
        _items = State(initialValue: list)
        original = list
    }

    private var incomplete: Int { items.filter { !$0.isComplete }.count }
    private var usage: Int { ExerciseGroupStore.usageCount(group.uid, plans: plans) }
    private var changed: Bool { name != group.name || note != group.note || items != original }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            Form {
                Section {
                    TextField("名称，如：胸 · 推", text: $name)
                    TextField("备注（可选）", text: $note, axis: .vertical).lineLimit(1...4)
                }
                Section {
                    ForEach($items) { $item in
                        NavigationLink {
                            GroupItemEditView(item: $item)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.pe.displayName)
                                Text(item.summary).font(.caption)
                                    .foregroundStyle(item.isComplete ? Color.secondary : Color.orange)
                            }
                        }
                        .tourAnchor(item.id == items.first?.id ? "groupEditor.firstItem" : nil)
                    }
                    .onDelete { items.remove(atOffsets: $0) }
                    .onMove { items.move(fromOffsets: $0, toOffset: $1) }
                    Button {
                        dismissKeyboard()
                        showPicker = true
                    } label: {
                        Label("添加动作", systemImage: "plus.circle.fill")
                    }
                    .id(AppendAnchor.add)
                    .tourAnchor("groupEditor.add")
                } header: {
                    HStack {
                        Text("动作（\(items.count)）")
                        Spacer()
                        if !items.isEmpty { EditButton().font(.caption) }
                    }
                } footer: {
                    if incomplete > 0 {
                        Text("还有 \(incomplete) 个动作没填组数 / 次数或时长，点进去填写后才能保存。")
                    } else if !isNew && usage > 0 {
                        Text("这个动作组用在 \(usage) 个训练日。保存时可以选择同步更新它们。")
                    }
                }
            }
            .sheet(isPresented: $showPicker) {
                NavigationStack {
                    ExerciseLibraryView(profile: profile, onPick: { e in
                        items.append(GroupDraftItem(exercise: e, lastWeight: PlanWeightPrefill.lastWeight(for: e, context: context)))
                        showPicker = false
                        proxy.scrollAfterAppend(to: AppendAnchor.add)
                    })
                }
            }
            }
            .navigationTitle(isNew ? "新建动作组" : "编辑动作组")
            .navigationBarTitleDisplayMode(.inline)
            .keyboardDoneButton()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.tourAnchor("groupEditor.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard !TutorialCenter.isActive else { return }
                        dismissKeyboard()
                        if isNew { overwrite(sync: false) } else { askSaveMode = true }
                    }
                    .bold()
                    .disabled(items.isEmpty || incomplete > 0)
                    .tourAnchor("groupEditor.save")
                }
            }
            .tourScreen("groupEditor")
            #if DEBUG
            .onAppear {
                // 截图：`-debugScreen groupsync|groupmode|groupsaveas` 直接显示保存时的提示
                switch UserDefaults.standard.string(forKey: "debugScreen") {
                case "groupsync": DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { askSync = true }
                case "groupmode": DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { askSaveMode = true }
                case "groupsaveas":
                    saveAsText = ExerciseGroupStore.saveAsName(group.name, existing: allGroups.map(\.name))
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { askSaveAs = true }
                default: break
                }
            }
            #endif
            .onTourRequest("groupEditor.demoItems") {
                // 引导：新建页里放两个示例动作（一个填好、一个没填），不保存
                guard isNew else { return }
                name = "示例 · 腿"
                items = TourDemo.newGroupItems.map(GroupDraftItem.init)
            }
            .interactiveDismissDisabled(changed)
            .confirmationDialog("保存修改", isPresented: $askSaveMode, titleVisibility: .visible) {
                Button("覆盖「\(group.name)」") {
                    if usage > 0 { askSync = true } else { overwrite(sync: false) }
                }
                Button("另存为新的动作组") {
                    saveAsText = ExerciseGroupStore.saveAsName(group.name, existing: allGroups.map(\.name))
                    askSaveAs = true
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("覆盖：改这个动作组本身。另存为：存成一个新的动作组，原来的和用到它的训练日都不变。")
            }
            .alert("同步更新使用这个动作组的 \(usage) 个训练日？", isPresented: $askSync) {
                Button("同步") { overwrite(sync: true) }
                Button("只改动作组") { overwrite(sync: false) }
                Button("取消", role: .cancel) {}
            } message: {
                Text("动作和顺序按动作组更新；动作组改了的安排用新的，没改的动作保留训练日里单独做的调整。已有的训练记录不会改。")
            }
            .alert("另存为", isPresented: $askSaveAs) {
                TextField("动作组名称", text: $saveAsText)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    guard !TutorialCenter.isActive else { return }
                    ExerciseGroupStore.saveAs(name: saveAsText, note: note, items: items.map(\.finalized), context: context)
                    dismiss()
                }
            } message: {
                Text("原来的「\(group.name)」不变。")
            }
        }
    }

    private func overwrite(sync: Bool) {
        guard !TutorialCenter.isActive else { return }
        ExerciseGroupStore.save(group, name: name, note: note, items: items.map(\.finalized), isNew: isNew,
                                syncDays: sync, plans: plans, context: context)
        dismiss()
    }
}

/// 动作组里一个动作的安排：数字都由自己填（不预填建议值）
struct GroupItemEditView: View {
    @Binding var item: GroupDraftItem
    @Query private var customs: [CustomExercise]

    var body: some View {
        Form {
            Section {
                Picker("记录方式", selection: $item.bySets) {
                    Text("按组").tag(true)
                    Text("按时长").tag(false)
                }
                .pickerStyle(.segmented)
            }
            let options = variantOptions
            if !options.isEmpty {
                Section {
                    Picker("变体", selection: Binding(get: { item.pe.effectiveVariant },
                                                     set: { item.pe.variant = $0; item.pe.name = ExerciseLibrary.canonicalName(item.pe.name) })) {
                        Text("标准").tag(String?.none)
                        ForEach(options, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                }
            }
            if item.bySets {
                Section {
                    Picker("训练方式", selection: $item.pe.scheme) {
                        ForEach(TrainingScheme.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                } footer: {
                    Text(item.pe.scheme.detail)
                }
                Section {
                    PlanSetsEditor(sets: Binding(get: { item.pe.plannedSets }, set: { item.pe.setPlannedSets($0) }),
                                   name: item.pe.name, type: item.pe.setRecordType, perHand: item.pe.sideMode.perHand,
                                   perSide: item.pe.sideMode.perSide,
                                   references: PlanSetReference.references(for: item.pe.plannedSets, previous: [],
                                                                           type: item.pe.setRecordType),
                                   firstSet: item.usesWeight ? PlannedSet(weightKg: item.pe.weightKg, weightEntry: item.pe.weightEntry) : nil)
                } header: {
                    Text("每组（\(item.pe.sets) 组）")
                } footer: {
                    Text("至少一组。灰色是默认值，不填就按它；重量可不填，开始训练时按上次同一组。")
                }
                Section {
                    LabeledContent("组间休息（秒）") {
                        TextField("可不填", text: intText($item.pe.restSeconds)).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    SideModePicker(title: "左右记录", mode: Binding(get: { item.pe.sideMode }, set: { item.pe.changeSideMode($0) }),
                                   recordType: ExerciseLibrary.named(item.pe.name)?.recordType ?? .weightReps)
                } footer: {
                    let f = PlanExerciseEditView.sideModeFooter(item.pe.sideMode)
                    if !f.isEmpty { Text(f) }
                }
            } else {
                Section {
                    LabeledContent("时长（分钟）") {
                        TextField("必填", text: Binding(
                            get: { item.pe.durationMinutes > 0 ? "\(Int(item.pe.durationMinutes))" : "" },
                            set: { item.pe.durationMinutes = Double(Int($0.filter(\.isNumber)) ?? 0) }))
                            .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("强度") {
                        TextField("如：心率 120-140、配速 6:30", text: $item.pe.reps).multilineTextAlignment(.trailing)
                    }
                }
            }
            Section("备注") {
                TextField("要点、重量目标等", text: $item.pe.tip, axis: .vertical).lineLimit(2...5)
            }
        }
        .navigationTitle(item.pe.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .keyboardDoneButton()
    }

    private func intText(_ b: Binding<Int>) -> Binding<String> {
        Binding(get: { b.wrappedValue > 0 ? "\(b.wrappedValue)" : "" },
                set: { b.wrappedValue = min(Int($0.filter(\.isNumber).prefix(4)) ?? 0, 9999) })
    }

    private var variantOptions: [String] {
        let base = ExerciseLibrary.canonicalName(item.pe.name)
        var list = customs.first(where: { $0.name == base })?.variants ?? ExerciseLibrary.builtinVariants(of: base)
        if let v = item.pe.effectiveVariant, !list.contains(v) { list.insert(v, at: 0) }
        return list
    }
}

/// 选一个动作组（加到训练日 / 训练中）
struct ExerciseGroupPickerView: View {
    var onPick: (ExerciseGroup) -> Void
    @Query(sort: \ExerciseGroup.updatedAt, order: .reverse) private var groups: [ExerciseGroup]
    @Environment(\.dismiss) private var dismiss

    /// 引导中在前面加上示例动作组（只显示）
    private var shown: [ExerciseGroup] {
        ((TutorialCenter.isActive ? TourDemo.exerciseGroups : []) + groups).filter { !$0.items.isEmpty }
    }

    var body: some View {
        NavigationStack {
            List(shown) { g in
                Button { onPick(g) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(g.name).font(.headline)
                            Spacer()
                            Text("\(g.items.count) 个动作").font(.caption).foregroundStyle(.secondary)
                        }
                        Text(g.itemsSummary).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                .foregroundStyle(.primary)
                .tourAnchor(g === shown.first ? "groupPicker.first" : nil)
            }
            .overlay {
                if shown.isEmpty {
                    ContentUnavailableView("还没有动作组", systemImage: "square.stack.3d.up",
                                           description: Text("在「训练 → 动作组」里新建，或在训练日里「存为动作组」。"))
                }
            }
            .navigationTitle("添加动作组")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
            // 引导：直接选第一个示例动作组（加到没保存的编辑页里）
            .onTourRequest("groupPicker.demoPick") { if let g = shown.first { onPick(g) } }
        }
        .tourScreen("groupPicker")
    }
}

/// 训练日里动作组块的标题
struct GroupBlockHeader: View {
    let name: String
    var onUnlink: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "square.stack.3d.up.fill")
                Text("动作组 · \(name)")
            }
            .foregroundStyle(Color.brand)
            Spacer()
            if let onUnlink {
                Menu {
                    Button { onUnlink() } label: { Label("取消关联", systemImage: "link.badge.plus") }
                } label: {
                    Image(systemName: "ellipsis.circle").foregroundStyle(Color.brand)
                }
                .accessibilityLabel("动作组选项")
            }
        }
    }
}
