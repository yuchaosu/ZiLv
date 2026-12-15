import SwiftUI
import SwiftData

// MARK: - 训练 → 计划：已有的训练计划列表

/// 第一层：所有训练计划（可新建、删除、复制、重命名、设为使用中）；点进去是那个计划的页面
struct PlanView: View {
    @Bindable var profile: UserProfile
    /// 在「训练」标签里时，顶部显示记录 / 计划切换
    var segment: Binding<Int>? = nil
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkoutPlan.createdAt, order: .reverse) private var plans: [WorkoutPlan]
    @State private var path: [WorkoutPlan] = []
    @State private var showSetup = false
    @State private var showCustom = false
    /// 新建并设为使用中的滚动计划：建好后问「接入现在的进度」
    @State private var pendingJoin: WorkoutPlan?
    @State private var joinPlan: WorkoutPlan?
    @State private var deleting: WorkoutPlan?
    @State private var renaming: WorkoutPlan?
    @State private var renameText = ""
    /// 引导开始时＋才出现（示例计划），重建一次让引导找到它的位置
    @State private var newMenuID = 0
    /// 引导打开的示例计划页（示例计划不在数据库里，不放进 path）
    @State private var demoOpen = false

    /// 引导讲滚动计划时只显示示例计划（不在数据库里）
    private var shown: [WorkoutPlan] { TourDemo.touringRollingPlans ? TourDemo.rollingPlans : plans }

    /// 新建计划（有计划时才显示；没有计划时页面里有大按钮）
    @ViewBuilder private var newPlanMenu: some View {
        if !shown.isEmpty {
            Menu {
                Button { showSetup = true } label: { Label("按目标自动生成", systemImage: "wand.and.stars") }
                Button { showCustom = true } label: { Label("自定义", systemImage: "square.and.pencil") }
            } label: {
                Image(systemName: segment == nil ? "plus" : "plus.circle.fill")
            }
            .accessibilityLabel("新建计划")
            .tourAnchor("plans.new")
            .id(newMenuID)
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if shown.isEmpty {
                    ContentUnavailableView {
                        Label("还没有训练计划", systemImage: "calendar.badge.plus")
                    } description: {
                        Text("按目标（\(profile.goal.title)）、训练经验和可用时间自动生成，或者从推拉腿、上下肢等模板自己搭")
                    } actions: {
                        Button("按目标自动生成") { showSetup = true }.buttonStyle(.borderedProminent)
                        Button("自定义") { showCustom = true }
                    }
                } else {
                    list
                }
            }
            .contentMargins(.top, 4, for: .scrollContent)
            .safeAreaInset(edge: .top) {
                if let segment {
                    TrainingSegmentPicker(segment: segment) { newPlanMenu.font(.title2) }
                        .background(Color(.systemGroupedBackground))
                }
            }
            .navigationTitle(segment == nil ? "训练计划" : "训练")
            .navigationBarTitleDisplayMode(.inline)
            // 在「训练」标签里照首页不显示标题栏，＋在切换条右边；单独打开时＋还在标题栏上
            .tabRootChrome(segment != nil)
            .navigationDestination(for: WorkoutPlan.self) { p in
                PlanOverview(plan: p, profile: profile)
                    .navigationTitle(p.title)
                    .navigationBarTitleDisplayMode(.inline)
            }
            .toolbar {
                if segment == nil { newPlanMenu }
            }
            .sheet(isPresented: $showSetup, onDismiss: showJoinIfNeeded) {
                PlanSetupView(profile: profile) { newPlan in created(newPlan, activate: true) }
            }
            .sheet(isPresented: $showCustom, onDismiss: showJoinIfNeeded) {
                CustomPlanEditorView(profile: profile, mustActivate: !plans.contains { $0.isActive }) { p, active in
                    created(p, activate: active)
                }
            }
            .sheet(item: $joinPlan) { p in JoinProgressView(plan: p) }
            .onTourRequest("plans.openCustom") { showCustom = true }
            .task(id: TourDemo.touringRollingPlans) {
                // 示例计划出现时＋才出现：等它放进导航栏后重建一次，让引导找到它
                try? await Task.sleep(for: .milliseconds(500))
                newMenuID += 1
            }
            .onTourRequest("plans.openDemo") { demoOpen = true }
            .navigationDestination(isPresented: $demoOpen) {
                PlanOverview(plan: TourDemo.rollingPlan, profile: profile)
                    .navigationTitle(TourDemo.rollingPlan.title)
                    .navigationBarTitleDisplayMode(.inline)
            }
            // 引导结束：退出示例计划页
            .onChange(of: TourDemo.touringRollingPlans) { _, on in if !on { demoOpen = false } }
            .confirmationDialog(deleteTitle, isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible, presenting: deleting) { p in
                if p.isActive {
                    ForEach(plans.filter { $0 !== p }.prefix(3)) { other in
                        Button("删除，改用「\(other.title)」", role: .destructive) { delete(p, replacement: other) }
                    }
                    Button("删除，暂不使用计划", role: .destructive) { delete(p, replacement: nil) }
                } else {
                    Button("删除", role: .destructive) { delete(p, replacement: nil) }
                }
            } message: { p in
                Text(p.isActive ? "这是使用中的计划，删除后首页和手表改用你选的计划。" : "删除后无法恢复。")
            }
            .alert("重命名", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("计划名称", text: $renameText)
                Button("取消", role: .cancel) { renaming = nil }
                Button("保存") {
                    let t = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let p = renaming, !t.isEmpty { p.title = t; try? context.save(); WatchSync.shared.pushPlan(context: context) }
                    renaming = nil
                }
            }
        }
    }

    private var list: some View {
        List {
            Section {
                ForEach(shown) { p in
                    NavigationLink(value: p) { PlanListRow(plan: p) }
                        .tourAnchor(TourDemo.listAnchor(p))
                        .swipeActions(edge: .trailing) {
                            Button("删除", role: .destructive) { guard !TutorialCenter.isActive else { return }; deleting = p }
                            Button("复制") { guard !TutorialCenter.isActive else { return }; PlanLibrary.duplicate(p, in: context) }.tint(.gray)
                        }
                        .swipeActions(edge: .leading) {
                            if !p.isActive {
                                Button("设为使用中") { guard !TutorialCenter.isActive else { return }; PlanLibrary.activate(p, in: context) }.tint(Color.brand)
                            }
                        }
                        .contextMenu {
                            if !p.isActive {
                                Button { PlanLibrary.activate(p, in: context) } label: { Label("设为使用中", systemImage: "checkmark.circle") }
                            }
                            Button { renameText = p.title; renaming = p } label: { Label("重命名", systemImage: "pencil") }
                            Button { PlanLibrary.duplicate(p, in: context) } label: { Label("复制", systemImage: "plus.square.on.square") }
                            Button(role: .destructive) { deleting = p } label: { Label("删除", systemImage: "trash") }
                        }
                }
            } footer: {
                Text("只有「使用中」的计划会出现在首页、手表和排程里。左滑删除或复制，右滑设为使用中，长按可重命名。")
            }
            Section {
                NavigationLink { ExerciseGroupListView(profile: profile) } label: {
                    Label("动作组", systemImage: "square.stack.3d.up")
                }
            } footer: {
                Text("常一起练的几个动作存成一组，力量日里整组加入。")
            }
        }
    }

    private var deleteTitle: String { "删除「\(deleting?.title ?? "")」？" }

    private func created(_ plan: WorkoutPlan, activate: Bool) {
        guard !TutorialCenter.isActive else { return }
        PlanLibrary.add(plan, activate: activate, in: context)
        path = [plan]
        if activate, plan.isRolling, !plan.cycleDays.isEmpty { pendingJoin = plan }
    }

    private func showJoinIfNeeded() {
        joinPlan = pendingJoin
        pendingJoin = nil
    }

    private func delete(_ p: WorkoutPlan, replacement: WorkoutPlan?) {
        guard !TutorialCenter.isActive else { return }
        path.removeAll { $0 === p }
        PlanLibrary.delete(p, replacement: replacement, in: context)
        deleting = nil
    }
}

/// 列表里的一行：名称、安排方式、循环天数、使用中、创建日期
struct PlanListRow: View {
    let plan: WorkoutPlan

    var body: some View {
        let s = plan.rollingSettings
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(plan.title).font(.headline).lineLimit(1)
                if plan.isActive {
                    Text("使用中").font(.caption2.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(Color.brand, in: Capsule())
                        .tourAnchor(TourDemo.isDemo(plan) ? "plans.active" : nil)
                }
            }
            Text([s.mode == .weekday ? "按星期" : s.mode == .rolling ? "滚动" : "固定训练日",
                  s.mode == .weekday ? "每周练 \(plan.days.filter { !$0.isRest }.count) 天" : "\(plan.cycleDays.count) 天循环",
                  plan.createdAt.formatted(.dateTime.year().month(.defaultDigits).day()) + " 创建"].joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - 自定义计划

/// 新建自定义计划：名称、起点模板（推拉腿 / 上下肢 / 全身 / 五分化）、循环日、安排方式、休息、有氧。点「创建」才加进计划列表，取消不留下空计划
struct CustomPlanEditorView: View {
    @Bindable var profile: UserProfile
    /// 还没有使用中的计划：新计划一定设为使用中
    var mustActivate = false
    var onCreate: (WorkoutPlan, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var template: SplitTemplate = .blank
    @State private var days: [PlanDay] = []
    @State private var s = RollingSettings.rollingDefault()
    @State private var activate = true
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section("名称") { TextField("我的训练计划", text: $title) }
                Section {
                    Picker("起点", selection: $template) {
                        ForEach(SplitTemplate.allCases) { t in
                            VStack(alignment: .leading) {
                                Text(t.title)
                                Text(t.detail).font(.caption).foregroundStyle(.secondary)
                            }
                            .tag(t)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    .tourAnchor("custom.template")
                } header: { Text("从模板开始") } footer: { Text("动作按「我的」里的经验和器械生成，创建后每天的动作都能改。") }
                Section {
                    ForEach($days) { $d in
                        HStack {
                            Text("\(d.weekdayIndex + 1)").font(.subheadline.bold()).frame(width: 24)
                            TextField("训练日名称", text: $d.title)
                            Text("\(d.exercises.count) 个动作").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { idx in days.remove(atOffsets: idx); days = RollingPlanner.renumber(days) }
                    .onMove { days.move(fromOffsets: $0, toOffset: $1); days = RollingPlanner.renumber(days) }
                    Button {
                        var d = PlanDay(weekdayIndex: days.count, title: "训练日 \(days.count + 1)", focus: "", isRest: false, exercises: [])
                        d.kind = .strength
                        days.append(d)
                    } label: { Label("添加训练日", systemImage: "plus.circle.fill") }
                } header: { Text("循环（\(days.count) 天）") } footer: { Text("左滑删除，长按拖动排序。") }
                Section {
                    Picker("安排方式", selection: $s.mode) {
                        ForEach(SchedulingMode.allCases) { Text($0.title).tag($0) }
                    }
                } footer: { Text(s.mode.detail) }
                if s.mode == .rolling {
                    Section {
                        Stepper("每周休息 \(s.restBudget) 天", value: Binding(get: { s.restBudget }, set: { n in
                            s.restBudget = n
                            s.restWeekdays = RollingSettings.defaultRestWeekdays(n)
                        }), in: 0...3)
                        WeekdayChips(selection: $s.restWeekdays, limit: s.restBudget)
                    } header: { Text("休息（默认休息日）") }
                }
                if s.mode != .rolling {
                    Section(s.mode == .weekday ? "训练的星期几（循环依次排上）" : "训练日") {
                        WeekdayChips(selection: $s.trainingWeekdays, limit: 7)
                    }
                }
                if s.mode != .weekday {
                    Section {
                        Picker("有氧", selection: $s.cardio.frequency) {
                            ForEach(AddOnFrequency.allCases) { Text($0.title).tag($0) }
                        }
                        if s.cardio.frequency == .everyNDays { Stepper("隔 \(s.cardio.n) 天", value: $s.cardio.n, in: 1...6) }
                        if s.cardio.frequency == .perWeek { Stepper("每周 \(s.cardio.n) 次", value: $s.cardio.n, in: 1...7) }
                        if s.cardio.isOn {
                            Picker("安排在", selection: $s.cardio.placement) {
                                ForEach(AddOnPlacement.allCases) { Text($0.title).tag($0) }
                            }
                        }
                    } header: { Text("有氧附加") } footer: { Text("HIIT、柔韧、减量周和出行可在创建后的「安排」里设置。") }
                }
                Section {
                    Toggle("设为使用中", isOn: $activate).disabled(mustActivate)
                } footer: { Text("使用中的计划会出现在首页和手表上；创建后可以告诉紫律你现在练到哪了。") }
            }
            .navigationTitle("自定义计划")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.tourAnchor("custom.cancel") }
                ToolbarItem(placement: .confirmationAction) {
                    Button("创建") { create() }.bold().disabled(days.isEmpty).tourAnchor("custom.create")
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                days = RollingPlanner.template(template, profile: profile)
                if mustActivate { activate = true }
            }
            .onChange(of: template) {
                days = RollingPlanner.template(template, profile: profile)
                if s.mode == .rolling {
                    s.restBudget = template.restBudget
                    s.restWeekdays = RollingSettings.defaultRestWeekdays(template.restBudget)
                }
            }
        }
        .tourScreen("customPlan")
    }

    private func create() {
        guard !TutorialCenter.isActive else { return }
        let plan = Self.makePlan(title: title, days: days, settings: s, goal: profile.goal)
        onCreate(plan, activate || mustActivate)
        dismiss()
    }

    /// 由编辑页的内容生成计划（按星期固定时把循环依次排到选的星期几）
    static func makePlan(title: String, days: [PlanDay], settings: RollingSettings, goal: FitnessGoal) -> WorkoutPlan {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let plan = WorkoutPlan(goal: goal, title: t.isEmpty ? "我的训练计划" : t, summary: "", days: RollingPlanner.renumber(days))
        var s = settings
        if s.mode == .weekday {
            s.mode = .fixedDays
            plan.rollingSettings = s
            RollingPlanner.convert(plan, to: .weekday)
        } else {
            plan.rollingSettings = s
        }
        return plan
    }
}

/// 周一到周日的圆形选择
struct WeekdayChips: View {
    @Binding var selection: [Int]
    var limit: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<7, id: \.self) { i in
                let on = selection.contains(i)
                Button {
                    var v = selection
                    if on { v.removeAll { $0 == i } } else {
                        v.append(i)
                        if v.count > limit { v.removeFirst(v.count - limit) }
                    }
                    selection = v.sorted()
                } label: {
                    Text(String(Weekday.names[i].suffix(1)))
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .foregroundStyle(on ? Color.white : .primary)
                        .background(on ? Color.brand : Color(.tertiarySystemFill), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Weekday.names[i] + (on ? "，已选" : ""))
            }
        }
    }
}
