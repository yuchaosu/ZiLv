import SwiftUI
import SwiftData

/// 动作库：三大类（力量 / 有氧 / 拉伸与恢复），每类再分小类（力量按部位、有氧按跑走球类等），可按器械筛选；内置动作带写死的要领和注意事项，自建动作可编辑
struct ExerciseLibraryView: View {
    @Bindable var profile: UserProfile
    /// 打开时默认选中的部位（如有氧日添加动作时默认「有氧」）
    var initialPart: BodyPart? = nil
    /// 非 nil 时为"选择动作"模式（训练中添加动作）
    var onPick: ((Exercise) -> Void)? = nil
    /// 打开时预填的搜索词
    var initialQuery = ""
    /// 选择模式下放在最上面的动作（如随时练的「最近练过」），不搜索、不筛选时显示
    var pinned: [Exercise] = []
    var pinnedTitle = "最近练过"
    /// 选择模式的标题（nil =「添加动作」）
    var pickTitle: String? = nil
    @Query(sort: \CustomExercise.createdAt, order: .reverse) private var customs: [CustomExercise]
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    /// 选中的大类（nil = 全部）和小类（nil = 这一大类全部）
    @State private var libClass: LibraryClass?
    @State private var section: LibrarySection?
    @State private var equipment: Equipment?
    @State private var showNew = false
    @State private var detail: Exercise?
    /// 从搜索新建动作的底稿
    @State private var createDraft: ExerciseSearch.Prefill?
    /// 选择模式下新建后要选中的动作（等新建表单收起再交给 onPick）
    @State private var pendingPick: Exercise?
    /// 「常用」排名（打开时算一次，见 FrequentExercises）
    @State private var frequent: [ExerciseRef] = []

    var body: some View {
        let showPinned = onPick != nil && !pinned.isEmpty && query.isEmpty && libClass == nil && equipment == nil
        let overridden = Set(customs.map(\.name))
        let search = runSearch(overridden: overridden)
        let hits = search.hits
        let mine = customs.map(\.asExercise).compactMap { hits[Self.key($0)] }.sorted { $0.rank < $1.rank }
        let shownSections = LibrarySection.all.filter { s in
            (libClass == nil || s.libraryClass == libClass) && (section == nil || s == section)
        }
        // 使用指南指向列表里的第一个动作：在哪个分区由下面的顺序决定（最近练过 → 我的动作 → 第一个有动作的小类）
        let firstSection = showPinned || !mine.isEmpty ? nil
            : shownSections.first { s in s.builtins.contains { !overridden.contains($0.name) && hits[Self.key($0)] != nil } }
        List {
            Section {
                // 第一排大类，选了大类后第二排是它的小类
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        chip("全部", selected: libClass == nil) { libClass = nil; section = nil }
                        ForEach(LibraryClass.allCases) { c in
                            chip(c.title, selected: libClass == c) { libClass = c; section = nil }
                        }
                    }
                }
                .tourAnchor(onPick == nil ? "library.parts" : nil)
                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                if let libClass {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            chip("全部\(libClass.title)", selected: section == nil) { section = nil }
                            ForEach(libClass.sections.filter { !$0.builtins.isEmpty }) { s in
                                chip(s.title, selected: section == s) { section = s }
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 2, leading: 12, bottom: 6, trailing: 12))
                }
                Picker("器械", selection: $equipment) {
                    Text("全部器械").tag(Equipment?.none)
                    ForEach(Equipment.allCases) { Text($0.title).tag(Equipment?.some($0)) }
                }
                .tourAnchor(onPick == nil ? "library.equipment" : nil)
                IntentChipsRow(chips: search.result.chips, query: $query)
            }
            if search.result.showsSimilarHeader {
                // 没有字面匹配：不分部位，按相似程度排
                Section(search.result.headerText) {
                    ForEach(Array(search.result.hits.enumerated()), id: \.offset) { i, h in
                        row(h.element, variant: hits[Self.key(h.element)]?.variant, first: i == 0, reason: h.reason)
                    }
                }
            } else {
            // 常用：练得最多的 5 个（没在搜索时显示，跟随部位 / 器械筛选；使用指南进行中不显示）
            if FrequentRanking.shows(query: query, touring: TutorialCenter.isActive) {
                let top = FrequentExercises.resolve(frequent, customs: customs) {
                    matchesFilter($0) && (equipment == nil || $0.equipment == equipment)
                }
                if !top.isEmpty {
                    Section("常用") {
                        // 同一动作的不同变体分开排名（Exercise 相等不看变体），按位置区分
                        ForEach(Array(top.enumerated()), id: \.offset) { _, e in
                            row(e.withVariant(nil), variant: e.pickedVariant)
                        }
                    }
                }
            }
            if showPinned {
                Section(pinnedTitle) {
                    ForEach(Array(pinned.enumerated()), id: \.element) { i, e in
                        row(e.withVariant(nil), variant: e.pickedVariant, first: i == 0)
                    }
                }
            }
            if !mine.isEmpty {
                Section("我的动作") {
                    ForEach(Array(mine.enumerated()), id: \.element.exercise.id) { i, h in
                        row(h.exercise, variant: h.variant, first: !showPinned && i == 0)
                    }
                    .onDelete { idx in for i in idx { if let c = mine[i].exercise.custom { context.delete(c) } } }
                }
            }
            ForEach(shownSections) { sec in
                // 自己修改过的内置动作只在「我的动作」里显示修改版
                let items = sec.builtins.filter { !overridden.contains($0.name) }.compactMap { hits[Self.key($0)] }
                    .sorted { $0.rank < $1.rank }
                let title = sec.libraryClass == .cardio ? "有氧 · \(sec.title)" : sec.title
                if !items.isEmpty {
                    if section == sec && query.isEmpty && items.count > 12, case .part(let p) = sec, p.isStrength {
                        // 选中某个部位时按主要肌群再分组，动作多也好找
                        let groups = Self.groups(items)
                        ForEach(groups, id: \.title) { g in
                            Section("\(title) · \(g.title)（\(g.items.count)）") {
                                ForEach(g.items, id: \.exercise.id) { h in
                                    row(h.exercise, variant: h.variant,
                                        first: sec == firstSection && g.title == groups.first?.title && h.exercise.id == g.items.first?.exercise.id)
                                }
                            }
                        }
                    } else {
                        Section("\(title)（\(items.count)）") {
                            ForEach(items, id: \.exercise.id) { h in
                                row(h.exercise, variant: h.variant, first: sec == firstSection && h.exercise.id == items.first?.exercise.id,
                                    reason: h.reason)
                            }
                        }
                    }
                }
            }
            }
            if !query.isEmpty && search.result.hits.isEmpty {
                SearchSuggestionsRow(suggestions: search.result.suggestions.map(\.name), query: $query)
            }
            if search.result.offersCreate {
                Section {
                    SearchCreateRow(query: query, subtitle: createSubtitle(search.result)) {
                        createDraft = ExerciseSearch.prefill(name: query, similar: search.result.hits.first?.element,
                                                             intent: ExerciseIntent.parse(query))
                    }
                }
            }
        }
        .searchable(text: $query, prompt: "搜索动作")
        .task { await SemanticEmbedder.prewarmInBackground(ExerciseLibrary.all.map(\.name) + customs.map(\.name)) }
        .sheet(isPresented: Binding(get: { createDraft != nil }, set: { if !$0 { createDraft = nil } }), onDismiss: {
            if let e = pendingPick { pendingPick = nil; onPick?(e) }
        }) {
            CustomExerciseFormView(existing: nil, draft: createDraft) { c in
                if onPick != nil { pendingPick = c.asExercise }
            }
        }
        .onAppear {
            if !TutorialCenter.isActive { frequent = FrequentExercises.ranked(context: context) }
            if libClass == nil, let initialPart { (libClass, section) = LibrarySection.from(initialPart) }
            if query.isEmpty, !initialQuery.isEmpty { query = initialQuery }
        }
        .navigationTitle(onPick == nil ? "动作库" : (pickTitle ?? "添加动作"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if onPick != nil {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.tourAnchor("picker.cancel") }
            }
            ToolbarItem(placement: .primaryAction) {
                Button { showNew = true } label: { Label("新建动作", systemImage: "plus") }
                    .tourAnchor(onPick == nil ? "library.new" : nil)
            }
        }
        .tourScreen(onPick == nil ? "exerciseLibrary" : "exercisePicker")
        // 使用指南：替用户选好筛选 / 搜索词（只改界面）
        .onTourRequest("library.demo.part") { query = ""; equipment = nil; libClass = .strength; section = .part(.back) }
        .onTourRequest("library.demo.search") { libClass = nil; section = nil; equipment = nil; query = "划船" }
        .sheet(isPresented: $showNew) { CustomExerciseFormView(existing: nil) }
        .navigationDestination(item: $detail) { e in ExerciseDetailView(exercise: e, profile: profile) }
    }

    static func key(_ e: Exercise) -> String { (e.isCustom ? "c:" : "b:") + e.name }

    /// 当前选的大类 / 小类包含这个动作
    private func matchesFilter(_ e: Exercise) -> Bool {
        if let section { return section.contains(e) }
        if let libClass { return e.libraryClass == libClass }
        return true
    }

    /// 筛选 + 搜索（模糊 + 意图 + 相近）：结果按名字索引；搜到的是某个变体时带上这个变体（选中时预选）
    private func runSearch(overridden: Set<String>) -> (result: SmartResult<Exercise>, hits: [String: Hit]) {
        let pool = (customs.map(\.asExercise) + ExerciseLibrary.all.filter { !overridden.contains($0.name) })
            .filter { matchesFilter($0) && (equipment == nil || $0.equipment == equipment) }
        // 同分时最近练过的在前
        let recent = Dictionary(pinned.enumerated().map { ($0.element.name, Double(pinned.count - $0.offset)) }, uniquingKeysWith: max)
        let result = ExerciseSearch.run(query, index: ExerciseSearch.index(pool, priority: { recent[$0.name] ?? 0 }))
        var hits: [String: Hit] = [:]
        for (i, h) in result.hits.enumerated() {
            let k = Self.key(h.element)
            if hits[k] == nil {
                let quiet = !result.showsSimilarHeader && (h.reason == "名称" || h.tag != nil)
                hits[k] = Hit(exercise: h.element, variant: h.tag, rank: i, reason: quiet ? nil : h.reason)
            }
        }
        return (result, hits)
    }

    private func createSubtitle(_ r: SmartResult<Exercise>) -> String {
        guard let e = r.hits.first?.element else { return "新建自定义动作" }
        return "参照「\(e.name)」带出部位、器械和记录方式，可修改"
    }

    struct Hit {
        var exercise: Exercise
        var variant: String?
        var rank = 0
        var reason: String? = nil
    }

    /// 按主要肌群分组（顺序同 Muscle.allCases，没有肌群的放最后）
    static func groups(_ items: [Hit]) -> [(title: String, items: [Hit])] {
        let grouped = Dictionary(grouping: items) { $0.exercise.muscles.first }
        var out: [(String, [Hit])] = Muscle.allCases.compactMap { m in grouped[m].map { (m.title, $0) } }
        if let rest = grouped[nil] { out.append(("其他", rest)) }
        return out
    }

    @ViewBuilder
    private func row(_ e: Exercise, variant: String? = nil, first: Bool = false, reason: String? = nil) -> some View {
        rowContent(e, variant: variant, reason: reason).tourAnchor(first ? "exercise.first" : nil)
    }

    @ViewBuilder
    private func rowContent(_ e: Exercise, variant: String? = nil, reason: String? = nil) -> some View {
        let picked = e.withVariant(variant)
        if let onPick {
            // 选择模式：点整行 = 添加；右侧 ⓘ 单独查看详情（同一行里放两个可点控件时必须用 borderless，否则一次点按会触发全部）
            HStack {
                Button { onPick(picked) } label: { label(e, variant: variant, reason: reason).contentShape(Rectangle()) }
                    .buttonStyle(.borderless)
                    .tint(.primary)
                Button { detail = picked } label: {
                    Image(systemName: "info.circle").font(.title3)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("查看\(e.name)详情")
            }
        } else {
            NavigationLink { ExerciseDetailView(exercise: picked, profile: profile) } label: { label(e, variant: variant, reason: reason) }
        }
    }

    private func label(_ e: Exercise, variant: String? = nil, reason: String? = nil) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(e.name).foregroundStyle(.primary)
                    if e.isCustom { Image(systemName: "person.fill").font(.caption2).foregroundStyle(Color.brand) }
                }
                if let variant {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.triangle.branch")
                        Text("变体：\(variant)")
                    }
                    .font(.caption).foregroundStyle(Color.brand)
                }
                let m = e.muscles.prefix(3).map(\.title).joined(separator: "、")
                let n = e.variants.count
                Text([e.equipment == .none ? nil : e.equipment.title, m.isEmpty ? nil : m, n > 0 ? "\(n) 个变体" : nil]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            SearchReasonTag(text: reason)
        }
        .contentShape(Rectangle())
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline)
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(selected ? Color.brand : Color(.tertiarySystemFill), in: Capsule())
                .foregroundStyle(selected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }
}

struct ExerciseDetailView: View {
    let exercise: Exercise
    @Bindable var profile: UserProfile
    @State private var editing = false
    @State private var logging = false
    /// 选中的变体（从搜索结果进来时预选）；历史跟着筛选
    @State private var variant: String?
    @State private var historyFilter: VariantFilter = .all
    @State private var loaded = false

    var body: some View {
        let guide = ExerciseGuides.guide(for: exercise.name)
        List {
            Section {
                if let guide, exercise.custom == nil { Text(guide.summary) }
                LabeledContent("部位", value: exercise.bodyPart.title)
                if exercise.equipment != .none { LabeledContent("器械", value: exercise.equipment.title) }
                LabeledContent("记录方式", value: exercise.recordType.title + { let m = exercise.sideMode(variant: nil); return m == .bilateral ? "" : " · " + m.shortTitle }())
                if !exercise.aliases.isEmpty {
                    LabeledContent("又名", value: exercise.aliases.prefix(6).joined(separator: "、"))
                }
                LabeledContent("强度 MET", value: exercise.met.cleanString)
                LabeledContent("30 分钟约消耗",
                               value: "\(Int(CalorieCalculator.exerciseCalories(met: exercise.met, minutes: 30, body: profile.body))) 千卡")
            }
            if !exercise.variants.isEmpty {
                Section {
                    VariantChips(variants: exercise.variants, selected: $variant).tourAnchor("detail.variants")
                    if let v = variant, let tip = ExerciseLibrary.variantGuide(base: exercise.name, variant: v) {
                        Text(tip.summary).font(.subheadline)
                        ForEach(tip.keyPoints, id: \.self) { Label($0, systemImage: "arrow.triangle.branch").font(.subheadline) }
                    }
                } header: {
                    Text("变体（\(exercise.variants.count)）")
                } footer: {
                    Text("训练时在动作里选择变体。历史和个人纪录默认按动作连续统计，下面的历史可以按变体筛选。")
                }
            }
            if !exercise.muscles.isEmpty {
                Section("目标肌群") {
                    BodyMapView(muscles: Dictionary(uniqueKeysWithValues: exercise.muscles.enumerated().map { ($1, $0 == 0 ? 1.6 : 0.8) }))
                }
            }
            if let guide, exercise.custom == nil {
                listSection("动作要领", guide.steps, numbered: true, icon: nil, color: .primary)
                listSection("注意事项", guide.cautions, numbered: false, icon: "exclamationmark.triangle.fill", color: .orange)
                listSection("常见错误", guide.mistakes, numbered: false, icon: "xmark.circle", color: .red)
                if let b = guide.breathing {
                    Section("呼吸") { Text(b) }
                }
            }
            if let c = exercise.custom {
                if !c.steps.isEmpty { Section("动作要领") { Text(c.steps) } }
                if !c.cautions.isEmpty {
                    Section("注意事项") { Label(c.cautions, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                }
            }
            ExerciseHistoryView(name: exercise.name, recordType: exercise.recordType, filter: $historyFilter)
            if !exercise.isStrength {
                Section {
                    Button { logging = true } label: { Label("快速记录这个运动", systemImage: "plus.circle") }
                }
            }
        }
        .navigationTitle(exercise.name)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            variant = exercise.pickedVariant
            if let v = variant { historyFilter = .only(v) }
        }
        .onChange(of: variant) { _, v in historyFilter = v.map { .only($0) } ?? .all }
        .toolbar { Button("编辑") { editing = true }.tourAnchor("detail.edit") }
        .tourScreen("exerciseDetail")
        .sheet(isPresented: $editing) {
            // 内置动作：以内置内容为底稿，保存后作为「我的动作」替换内置版本
            CustomExerciseFormView(existing: exercise.custom, prefill: exercise.custom == nil ? exercise : nil)
        }
        .sheet(isPresented: $logging) {
            NavigationStack { WorkoutLogView(exercise: exercise, profile: profile) { logging = false } }
        }
    }

    @ViewBuilder
    private func listSection(_ title: String, _ items: [String], numbered: Bool, icon: String?, color: Color) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, t in
                    HStack(alignment: .top, spacing: 8) {
                        if numbered {
                            Text("\(i + 1)").font(.caption.bold()).foregroundStyle(.white)
                                .frame(width: 20, height: 20).background(Color.brand, in: Circle())
                        } else if let icon {
                            Image(systemName: icon).foregroundStyle(color).font(.footnote)
                        }
                        Text(t).font(.subheadline)
                    }
                }
            }
        }
    }
}

/// 变体选择：横向滚动的胶囊按钮，再点一次取消
struct VariantChips: View {
    let variants: [String]
    @Binding var selected: String?
    var standardTitle: String? = nil

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if let standardTitle { chip(standardTitle, on: selected == nil) { selected = nil } }
                ForEach(variants, id: \.self) { v in
                    chip(v, on: selected == v) { selected = selected == v ? nil : v }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func chip(_ t: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.subheadline)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(on ? Color.brand : Color(.tertiarySystemFill), in: Capsule())
                .foregroundStyle(on ? .white : .primary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct CustomExerciseFormView: View {
    let existing: CustomExercise?
    /// 编辑内置动作时的底稿
    var prefill: Exercise? = nil
    /// 从搜索新建：名字用输入的，部位 / 器械 / 记录方式 / 肌群 / 单侧取自最相似的动作（可改）
    var draft: ExerciseSearch.Prefill? = nil
    /// 新建保存后（如选择动作模式下直接选中它）
    var onSave: (CustomExercise) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var name = ""
    @State private var met: Double = 5
    @State private var muscles: [Muscle] = []
    @State private var steps = ""
    @State private var cautions = ""
    @State private var part: BodyPart = .chest
    @State private var equipment: Equipment = .dumbbell
    @State private var recordType: RecordType = .weightReps
    @State private var analyzing = false
    @State private var aiMessage: String?
    @State private var consent = AIConsentPrompter()
    @State private var variants: [String] = []
    @State private var aliases: [String] = []
    /// 默认的左右记录方式：nil = 按名字 / 器械自动判断
    @State private var sideMode: SideMode?
    /// 打开时（填好底稿后）的内容：改过就不允许下滑关闭，点「取消」先确认
    @State private var baseline: Snapshot?
    @State private var confirmDiscard = false

    /// 表单内容快照，用来判断有没有改过
    private struct Snapshot: Equatable {
        var name: String, met: Double, muscles: [Muscle], steps: String, cautions: String
        var part: BodyPart, equipment: Equipment, recordType: RecordType
        var variants: [String], aliases: [String], sideMode: SideMode?
    }
    private var snapshot: Snapshot {
        Snapshot(name: name, met: met, muscles: muscles, steps: steps, cautions: cautions,
                 part: part, equipment: equipment, recordType: recordType,
                 variants: variants, aliases: aliases, sideMode: sideMode)
    }
    private var hasChanges: Bool { baseline.map { $0 != snapshot } ?? false }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        Task { await analyze() }
                    } label: {
                        HStack {
                            Label(existing == nil && prefill == nil ? "用\(AIProvider.current.shortName)分析这个动作" : "用\(AIProvider.current.shortName)更新要点", systemImage: "sparkles")
                            if analyzing { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(analyzing || !FoodAIAnalyzer.isConfigured || name.trimmingCharacters(in: .whitespaces).isEmpty)
                    if let aiMessage {
                        Text(aiMessage).font(.footnote).foregroundStyle(.secondary)
                    } else if !FoodAIAnalyzer.isConfigured {
                        Text("在「我的 → AI 设置」选择大模型并填写 Key 后可用。").font(.footnote).foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("先填动作名称。分析结果会填进下面的表单，检查后再保存。")
                }
                Section {
                    TextField("动作名称", text: $name).tourAnchor("exerciseForm.name")
                    Picker("部位", selection: $part) {
                        ForEach(BodyPart.libraryParts) { Text($0.title).tag($0) }
                    }
                    Picker("器械", selection: $equipment) {
                        ForEach(Equipment.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("记录方式", selection: $recordType) {
                        ForEach(RecordType.allCases) { Text($0.title).tag($0) }
                    }
                    NumberField(title: "强度 MET", value: $met, unit: "", fractionDigits: 1, range: 1...20)
                } footer: {
                    Text("MET 参考：散步 3、快走 4.3、力量训练 3.5-6、慢跑 7、跑步 10、跳绳 11。")
                }
                Section {
                    Picker("左右记录", selection: $sideMode) {
                        Text("自动（\(SideMode.infer(name: name, equipment: equipment.rawValue).shortTitle)）").tag(SideMode?.none)
                        ForEach(SideMode.options(for: recordType)) { Text($0.title).tag(SideMode?.some($0)) }
                    }
                } footer: {
                    Text("双手各一个（哑铃推肩）重量按每手记；交替（交替弯举）记每边次数；逐边（单臂划船、分腿蹲）先做完左侧再做右侧。自动 = 名字带「交替」→ 交替，带「单臂 / 单腿 / 单边…」→ 逐边，哑铃 → 双手各一个，其余双侧。")
                }
                StringListEditor(title: "变体", items: $variants, placeholder: "如：宽握",
                                 suggestions: ["宽握", "窄握", "反手", "对握", "V把", "单臂", "坐姿", "站姿", "上斜", "下斜"],
                                 footer: "同一动作的握法、站姿、器械等变化。训练时在动作里选择，历史默认连续统计，可按变体筛选。")
                StringListEditor(title: "别名", items: $aliases, placeholder: "如：杠铃卧推",
                                 footer: "同一动作的其他叫法，搜索时能找到。")
                Section {
                    ForEach(Muscle.allCases) { m in
                        Button {
                            if let i = muscles.firstIndex(of: m) { muscles.remove(at: i) } else { muscles.append(m) }
                        } label: {
                            HStack {
                                Text(m.title).foregroundStyle(.primary)
                                Spacer()
                                if let i = muscles.firstIndex(of: m) {
                                    Text(i == 0 ? "主要" : "次要").font(.caption).foregroundStyle(Color.brand)
                                }
                            }
                        }
                    }
                } header: { Text("目标肌群") } footer: { Text("第一个选中的为主要肌群。") }
                Section("动作要领") { TextEditor(text: $steps).frame(minHeight: 80) }
                Section {
                    TextEditor(text: $cautions).frame(minHeight: 80)
                } header: {
                    Text("注意事项")
                } footer: {
                    if prefill != nil {
                        Text("保存后，这个动作在你的动作库里会替换为你修改的版本；在「我的动作」里删除它即可恢复内置版本。")
                    }
                }
            }
            .navigationTitle(existing == nil && prefill == nil ? "新建动作" : "编辑动作")
            .keyboardDoneButton()
            .aiConsentSheet(consent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { if hasChanges { confirmDiscard = true } else { dismiss() } }
                        .tourAnchor("exerciseForm.cancel")
                        .confirmationDialog("放弃修改？", isPresented: $confirmDiscard, titleVisibility: .visible) {
                            Button("放弃修改", role: .destructive) { dismiss() }
                            Button("继续编辑", role: .cancel) {}
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                        .tourAnchor("exerciseForm.save")
                }
            }
            .interactiveDismissDisabled(hasChanges)
            .onAppear {
                // 只在第一次出现时填底稿（从 AI 授权等子表单回来不要覆盖已改的内容）
                guard baseline == nil else { return }
                defer { baseline = snapshot }
                if let e = existing {
                    name = e.name; met = e.met; muscles = e.muscles
                    steps = e.steps; cautions = e.cautions
                    part = e.bodyPart; equipment = e.equipment; recordType = e.recordType
                    variants = e.variants; aliases = e.aliases; sideMode = e.sideModeDefault
                } else if let e = prefill {
                    name = e.name; met = e.met; muscles = e.muscles
                    part = e.bodyPart; equipment = e.equipment; recordType = e.recordType
                    // 内置动作：以内置的变体、别名为底稿；单侧按内置默认明确写下
                    variants = e.variants; aliases = e.aliases
                    let m = e.baseSideMode
                    sideMode = m != SideMode.infer(name: e.name, equipment: e.equipment.rawValue) ? m : nil
                    if let g = ExerciseGuides.guide(for: e.name) {
                        steps = Self.numbered(g.steps)
                        cautions = Self.bulleted(g.cautions, mistakes: g.mistakes)
                    }
                } else if let d = draft {
                    name = d.name; met = d.met; muscles = d.muscles
                    part = d.part; equipment = d.equipment; recordType = d.recordType
                    if let u = d.unilateral { sideMode = u ? .sideBySide : .bilateral }
                }
            }
        }
        .tourScreen("exerciseForm")
    }

    private func analyze() async {
        guard !TutorialCenter.isActive else { return }
        guard await consent.ensure(.exerciseText, provider: AIProvider.current) else { return }
        analyzing = true
        aiMessage = nil
        defer { analyzing = false }
        let existingText = [steps.isEmpty ? nil : "动作要领：\n\(steps)", cautions.isEmpty ? nil : "注意事项：\n\(cautions)"]
            .compactMap { $0 }.joined(separator: "\n")
        do {
            let r = try await ExerciseAIAnalyzer.analyze(name: name.trimmingCharacters(in: .whitespaces), existing: existingText)
            part = r.bodyPart; equipment = r.equipment; recordType = r.recordType; met = r.met
            if !r.muscles.isEmpty { muscles = r.muscles }
            if !r.steps.isEmpty { steps = (r.summary.isEmpty ? "" : r.summary + "\n") + Self.numbered(r.steps) }
            if !r.cautions.isEmpty || !r.mistakes.isEmpty { cautions = Self.bulleted(r.cautions, mistakes: r.mistakes) }
            aiMessage = "已用\(AIProvider.current.shortName)分析，请检查下面的内容后保存。"
        } catch {
            aiMessage = "分析失败：\(error.localizedDescription)"
        }
    }

    static func numbered(_ items: [String]) -> String {
        items.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
    }

    static func bulleted(_ cautions: [String], mistakes: [String]) -> String {
        var lines = cautions.map { "• \($0)" }
        if !mistakes.isEmpty { lines.append("常见错误："); lines += mistakes.map { "• \($0)" } }
        return lines.joined(separator: "\n")
    }

    private func save() {
        // 使用指南进行中只演示，不保存
        guard !TutorialCenter.isActive else { return }
        let n = name.trimmingCharacters(in: .whitespaces)
        let category: ExerciseCategory = part.isStrength ? .strength
            : ([.cardio: .cardio, .sports: .ball, .flexibility: .flexibility, .daily: .daily] as [BodyPart: ExerciseCategory])[part] ?? .cardio
        let target = existing ?? CustomExercise(name: n, category: category, met: met, muscles: muscles)
        if existing == nil { context.insert(target) }
        target.name = n; target.category = category; target.met = met; target.muscles = muscles
        target.steps = steps; target.cautions = cautions
        target.bodyPart = part; target.equipment = equipment; target.recordType = recordType
        target.usesDistance = recordType == .distanceTime
        target.variants = variants; target.aliases = aliases.filter { $0 != n }
        target.sideModeDefault = sideMode
        if existing == nil { onSave(target) }
        dismiss()
    }
}

/// 编辑一组文字（变体、别名）：每行一个，可删除、可从建议里快速添加
struct StringListEditor: View {
    let title: String
    @Binding var items: [String]
    var placeholder = ""
    var suggestions: [String] = []
    var footer = ""
    @State private var draft = ""

    var body: some View {
        Section {
            ForEach(Array(items.enumerated()), id: \.offset) { i, _ in
                TextField(placeholder, text: Binding(get: { items.indices.contains(i) ? items[i] : "" },
                                                     set: { if items.indices.contains(i) { items[i] = $0 } }))
            }
            .onDelete { items.remove(atOffsets: $0) }
            .onMove { items.move(fromOffsets: $0, toOffset: $1) }
            HStack {
                TextField("添加\(title)", text: $draft).onSubmit(add)
                Button(action: add) { Image(systemName: "plus.circle.fill") }
                    .buttonStyle(.borderless)
                    .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityLabel("添加\(title)")
            }
            let left = suggestions.filter { !items.contains($0) }
            if !left.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(left, id: \.self) { t in
                            Button { items.append(t) } label: {
                                Label(t, systemImage: "plus").font(.caption)
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background(Color(.tertiarySystemFill), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        } header: {
            Text("\(title)（\(items.count)）")
        } footer: {
            if !footer.isEmpty { Text(footer) }
        }
    }

    private func add() {
        let t = draft.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, !items.contains(t) else { draft = ""; return }
        items.append(t)
        draft = ""
    }
}

/// 编辑一条运动记录（仅本地；从"健康"导入的原始记录不会被改动）
struct WorkoutEditView: View {
    @Bindable var record: WorkoutRecord
    @Bindable var profile: UserProfile
    @Query private var plans: [WorkoutPlan]
    @State private var showTrack = false
    @Environment(HealthKitManager.self) private var health
    /// 这次打开时从「健康」取到的距离（显示说明用）
    @State private var healthFound: HealthDistance.Found?

    var body: some View {
        Form {
            if record.trackData != nil {
                Section {
                    Button { showTrack = true } label: {
                        Label("轨迹地图 · 海拔 · 爬升 \(Int(record.ascentM)) 米", systemImage: "map")
                    }
                }
                .sheet(isPresented: $showTrack) { NavigationStack { OutdoorTrackView(record: record, profile: profile) } }
            }
            Section {
                TextField("名称", text: $record.exerciseName)
                DatePicker("开始时间", selection: $record.date, in: ...Date.now)
                Stepper(value: $record.durationMinutes, in: 1...600, step: 1) {
                    LabeledContent("时长", value: "\(Int(record.durationMinutes)) 分钟")
                }
                if record.category == .strength || record.sets > 0 {
                    Stepper("组数：\(record.sets)", value: $record.sets, in: 0...30)
                    Stepper("每组次数：\(record.reps)", value: $record.reps, in: 0...100)
                    let unit = WeightUnit.forExercise(record.exerciseName)
                    Stepper(value: $record.weightKg.inWeightUnit(unit, entry: $record.weightEntry), in: unit.range(kg: 0...400),
                            step: unit.coarseStep(group: WeightEquipmentGroup.of(ExerciseLibrary.named(record.exerciseName)?.equipment.rawValue), weightKg: record.weightKg)) {
                        LabeledContent("重量", value: record.weightKg > 0 ? unit.text(record.weightKg, entry: record.weightEntry) : "自重")
                    }
                }
                LabeledContent(record.distanceSource?.label.map { "距离（km，\($0)）" } ?? "距离（km）") {
                    TextField("无", value: Binding(get: { record.distanceKm > 0 ? record.distanceKm : nil },
                                                  set: { v in
                                                      guard v != (record.distanceKm > 0 ? record.distanceKm : nil) else { return }
                                                      record.distanceKm = max(0, v ?? 0)
                                                      // 用户改了距离：以用户为准；清空 = 没有距离
                                                      record.distanceSource = record.distanceKm > 0 ? .manual : nil
                                                  }),
                              format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                if let f = healthFound, record.distanceSource == .health {
                    Text(f.note + "，可以修改").font(.caption2).foregroundStyle(.secondary)
                }
                if record.indoor != nil {
                    Picker("场地", selection: Binding(get: { record.indoor ?? true }, set: { record.indoor = $0 })) {
                        Text("室内").tag(true)
                        Text("户外").tag(false)
                    }
                }
            }
            Section {
                LabeledContent("消耗（千卡）") {
                    TextField("千卡", value: Binding(get: { record.calories > 0 ? record.calories.rounded() : nil },
                                                   set: { record.calories = $0 ?? 0; record.caloriesEdited = true; record.markEnergyNotFromHeartRate() }),
                              format: .number)
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
                if record.caloriesEdited {
                    Button("恢复自动计算") { record.caloriesEdited = false; record.markEnergyNotFromHeartRate(); recalc() }
                }
            } footer: {
                Text(record.heartRateZones?.energyFromHeartRate == true && record.caloriesEdited
                     ? "\(HeartRateEnergy.sourceText)：没有设备实测消耗，按这次的平均心率、你的体重、年龄和性别估算。"
                     : record.caloriesEdited ? "已手动修改消耗，调整时长不会再自动重算。"
                                           : "按 MET \(record.met.cleanString) × 你的基础代谢 × 时长自动计算。")
            }
            Section("备注") { TextEditor(text: $record.note).frame(minHeight: 60) }
            Section {
                HeartRateZoneRecordSection(record: record, profile: profile,
                                           kind: HeartRateWorkoutKind.of(category: record.category, names: [record.exerciseName]))
            }
            // 从「健康」导入、分类不是有氧的（如其他 App 记的「其他」「功能性训练」）：可以手动记为有氧，计入有氧日
            if record.importedFromHealth && !record.category.isAerobic {
                Section {
                    Toggle("记为有氧", isOn: $record.countsAsCardio)
                } footer: {
                    Text(cardioFooter)
                }
            }
            if record.importedFromHealth {
                Section { Text("这条记录来自\"健康\"，这里的修改只保存在本 App。").font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("编辑运动")
        .keyboardDoneButton()
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: record.durationMinutes) { _, _ in recalc() }
        .onChange(of: record.distanceKm) { _, _ in recalc() }
        .task(id: "\(record.date.timeIntervalSince1970)|\(record.durationMinutes)") { await lookupDistance() }
    }

    /// 有氧日的标准（和滚动计划用的同一个）：单次达到设定的分钟数才算
    private var cardioMinimum: Double {
        plans.first { $0.isActive && $0.isRolling }.map { RollingPlanner.cardioMinimum($0.rollingSettings) }
            ?? RollingPlanner.defaultCardioMinimum
    }

    private var cardioFooter: String {
        let need = Int(cardioMinimum.rounded())
        let have = Int(record.durationMinutes.rounded())
        let base = "记为有氧后，这次训练也能算作有氧日，但仍按有氧日的标准：单次至少 \(need) 分钟。"
        guard record.countsAsCardio else { return base }
        return base + (record.durationMinutes + 0.5 >= cardioMinimum
                       ? "这次 \(have) 分钟，达标。" : "这次 \(have) 分钟，不够，不算有氧日。")
    }

    /// 跑步等还没有距离（或距离本来就是从「健康」取的、改了时间）：按开始时间 + 时长从「健康」取。
    /// 用户填的、GPS、手表估算的不动；从「健康」导入的训练本身带距离，不再查
    private func lookupDistance() async {
        // 训练生成的记录：距离在结束训练时按各组的时间段取过了，这里不按整段时间重取（会把组间走动算进去）
        guard !TutorialCenter.isActive, !record.importedFromHealth, record.trackData == nil, record.sessionUID == nil,
              record.distanceKm <= 0 || record.distanceSource == .health,
              let req = HealthDistance.request(for: record) else { return }
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        let f = await HealthDistance.lookup(req, provider: health)
        guard !Task.isCancelled, record.distanceKm <= 0 || record.distanceSource == .health else { return }
        if let f {
            record.distanceKm = f.km
            record.distanceSource = .health
        } else if record.distanceSource == .health {
            // 改了时间后这段时间「健康」里没有距离：清掉之前自动填的（不猜）
            record.distanceKm = 0
            record.distanceSource = nil
        }
        healthFound = f
    }

    private func recalc() {
        guard !record.caloriesEdited else { return }
        if let ex = ExerciseLibrary.named(record.exerciseName), record.distanceKm > 0 {
            record.met = CalorieCalculator.adjustedMET(for: ex, minutes: record.durationMinutes, distanceKm: record.distanceKm)
        }
        record.calories = CalorieCalculator.exerciseCalories(met: record.met, minutes: record.durationMinutes, body: profile.body)
    }
}
