import SwiftUI
import SwiftData

struct PlanSetupView: View {
    @Bindable var profile: UserProfile
    var onCreate: (WorkoutPlan) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var goal: FitnessGoal = .loseFat
    @State private var experience: ExperienceLevel = .beginner
    @State private var days = 3
    @State private var minutes = 45
    @State private var gym = true
    @State private var mode: SchedulingMode = .rolling
    @State private var cardio = AddOnRule(kind: .cardio, frequency: .everyNDays, n: 1, placement: .separateDay)

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("目的", selection: $goal) {
                        ForEach(FitnessGoal.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: { Text("健身目的") } footer: { Text(goalDescription) }
                Section("条件") {
                    Picker("训练经验", selection: $experience) {
                        ForEach(ExperienceLevel.allCases) { Text($0.title).tag($0) }
                    }
                    Stepper("每周 \(days) 天", value: $days, in: 2...6)
                    Stepper("每次 \(minutes) 分钟", value: $minutes, in: 20...120, step: 5)
                    Toggle("可以去健身房", isOn: $gym)
                }
                Section {
                    Picker("安排方式", selection: $mode) {
                        ForEach(SchedulingMode.allCases) { Text($0.title).tag($0) }
                    }
                } footer: {
                    Text(mode == .rolling && days <= 3
                         ? "每周 \(days) 天时休息超过 3 天，会改为「固定训练日 + 滚动内容」。"
                         : mode.detail + (mode == .rolling ? " 每周休息 \(7 - days) 天，之后可改。" : ""))
                }
                if mode != .weekday {
                    Section {
                        Picker("有氧", selection: $cardio.frequency) {
                            ForEach(AddOnFrequency.allCases) { Text($0.title).tag($0) }
                        }
                        if cardio.frequency == .everyNDays { Stepper("隔 \(cardio.n) 天", value: $cardio.n, in: 1...6) }
                        if cardio.frequency == .perWeek { Stepper("每周 \(cardio.n) 次", value: $cardio.n, in: 1...7) }
                        if cardio.isOn {
                            Picker("安排在", selection: $cardio.placement) {
                                ForEach(AddOnPlacement.allCases) { Text($0.title).tag($0) }
                            }
                        }
                    } header: { Text("有氧附加") } footer: {
                        Text("隔天有氧从实际最近一次有氧算起。HIIT、柔韧和出行可在生成后的「安排」里设置。")
                    }
                }
            }
            .navigationTitle("生成计划")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("生成") {
                        // 同步回个人资料，饮食目标会随目的一起调整
                        profile.goal = goal
                        profile.experience = experience
                        profile.trainingDaysPerWeek = days
                        profile.minutesPerSession = minutes
                        profile.hasGymAccess = gym
                        let plan = RollingPlanner.generate(
                            options: PlanOptions(goal: goal, experience: experience, daysPerWeek: days,
                                                 minutesPerSession: minutes, hasGym: gym),
                            profile: profile, mode: mode, cardio: cardio)
                        onCreate(plan)
                        dismiss()
                    }
                }
            }
            .onAppear {
                goal = profile.goal; experience = profile.experience; days = profile.trainingDaysPerWeek
                minutes = profile.minutesPerSession; gym = profile.hasGymAccess
            }
        }
    }

    private var goalDescription: String {
        switch goal {
        case .loseFat: return "力量训练保留肌肉 + 有氧/HIIT 扩大热量缺口，饮食按每周减重速度留出缺口。"
        case .recomp: return "以力量训练为主、少量有氧，饮食小缺口 + 高蛋白，同时减脂和增肌。"
        case .gainMuscle: return "分化训练、渐进超负荷，饮食按每周增重速度略有盈余，高蛋白。"
        case .keepFit: return "全身力量 + 有氧 + 柔韧，均衡发展，饮食维持热量平衡。"
        case .endurance: return "以跑步为主，80/20 强度分配，搭配跑者力量与交叉训练。"
        }
    }
}

struct PlanOverview: View {
    let plan: WorkoutPlan
    @Bindable var profile: UserProfile
    @State private var editInfo = false
    @State private var editDay: PlanDay?
    /// 接入进度 / 调整过去的日子：同一个弹出页状态（两个 .sheet(isPresented:) 先后打开时第二个打不开）
    @State private var progressSheet: ProgressSheet?
    private enum ProgressSheet: Identifiable { case join, past; var id: Self { self } }
    private var joining: Binding<Bool> {
        Binding(get: { progressSheet == .join }, set: { progressSheet = $0 ? .join : nil })
    }
    private var editPast: Binding<Bool> {
        Binding(get: { progressSheet == .past }, set: { progressSheet = $0 ? .past : nil })
    }
    @Environment(\.modelContext) private var context

    var body: some View {
        let today = Weekday.index(of: .now)
        let weekStart = Date.now.adding(days: -today)
        ScrollViewReader { proxy in
        List {
            if !plan.isActive {
                Section {
                    Button {
                        guard !TutorialCenter.isActive else { return }
                        PlanLibrary.activate(plan, in: context)
                        if plan.isRolling, !plan.cycleDays.isEmpty { progressSheet = .join }
                    } label: {
                        Label("设为使用中", systemImage: "checkmark.circle.fill")
                            .font(.headline).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                } footer: {
                    Text("这个计划没在使用。设为使用中后，首页、手表和排程改用它。")
                }
            }
            Section {
                Button { editInfo = true } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(plan.title).font(.headline).foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "square.and.pencil").foregroundStyle(Color.brand)
                        }
                        if !plan.summary.isEmpty {
                            Text(plan.summary).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                .buttonStyle(.plain)
                // 计划说明下面：智能建议（训练计划）
                ForEach(CoachAdvice.lines(for: .plan)) { CoachLineView(line: $0, font: .footnote) }
            }
            if plan.isRolling {
                RollingPlanSections(plan: plan, profile: profile, editDay: $editDay, editPast: editPast, joining: joining)
            } else {
            Section("本周") {
                ForEach(plan.days.sorted { $0.weekdayIndex < $1.weekdayIndex }) { day in
                    let date = weekStart.adding(days: day.weekdayIndex)
                    NavigationLink {
                        PlanDayDetailView(plan: plan, day: day, date: date, profile: profile)
                    } label: {
                        HStack(spacing: 12) {
                            Text(Weekday.names[day.weekdayIndex])
                                .font(.subheadline.bold())
                                .foregroundStyle(day.weekdayIndex == today ? Color.white : .primary)
                                .frame(width: 44, height: 44)
                                .background(day.weekdayIndex == today ? Color.brand : Color(.tertiarySystemFill), in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(day.title).foregroundStyle(day.isRest ? .secondary : .primary)
                                    DayKindTag(kind: day.kind)
                                }
                                if !day.isRest {
                                    Text("\(day.exercises.count) 个动作 · 约 \(Int(day.exercises.reduce(0) { $0 + $1.durationMinutes })) 分钟 · \(Int(PlanGenerator.estimatedCalories(for: day, body: profile.body))) 千卡")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if plan.isCompleted(date) {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.brand)
                            }
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button("编辑") { editDay = day }.tint(Color.brand)
                    }
                }
            }
            Section {
                NavigationLink { RollingSettingsView(plan: plan) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("安排：\(SchedulingMode.weekday.title)")
                        Text("可改为滚动：按循环依次练，错过不跳过内容").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            }
        }
        .onChange(of: plan.days.map(\.id)) { old, new in
            // 「添加训练日」保存后滚到新的一天
            if new.count == old.count + 1, let added = new.first(where: { !old.contains($0) }) {
                proxy.scrollAfterAppend(to: added, anchor: .center)
            }
        }
        .onTourRequest("plan.scroll.preview") { tourScroll(proxy, "plan.preview", .top) }
        .onTourRequest("plan.scroll.cycle") { tourScroll(proxy, "plan.addDay", .bottom) }
        .onTourRequest("plan.scroll.addOns") { tourScroll(proxy, "plan.addOns", .center) }
        .onTourRequest("plan.scroll.travel") { tourScroll(proxy, "plan.travel", .center) }
        .onTourRequest("plan.scroll.settings") { tourScroll(proxy, "plan.settings", .center) }
        }
        .keyboardDoneButton()
        .sheet(isPresented: $editInfo) { PlanInfoEditView(plan: plan) }
        .sheet(item: $progressSheet) { s in
            switch s {
            case .join: JoinProgressView(plan: plan)
            case .past: PastDaysEditorView(plan: plan)
            }
        }
        .sheet(item: $editDay) { d in PlanDayEditView(plan: plan, profile: profile, draft: d) }
        // 滚动计划的计划页：第一次打开时提示「滚动计划」一章
        .tourScreen(plan.isRolling ? "rollingPlanPage" : "weeklyPlanPage")
    }

    /// 引导滚到某一行：等弹出页收起动画结束再滚（收起时滚动列表会让页面卡住）
    private func tourScroll(_ proxy: ScrollViewProxy, _ id: String, _ anchor: UnitPoint) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { proxy.scrollTo(id, anchor: anchor) }
    }
}

struct PlanDayDetailView: View {
    @Query(sort: \WorkoutSession.startedAt) private var sessions: [WorkoutSession]
    let plan: WorkoutPlan
    /// 进入时的这一天；编辑保存后从计划里取最新内容
    let initialDay: PlanDay
    let date: Date
    @Bindable var profile: UserProfile
    @Environment(\.modelContext) private var context
    @Environment(HealthKitManager.self) private var health
    @Environment(\.dismiss) private var dismiss
    @State private var done: Set<UUID> = []
    @State private var session: WorkoutSession?
    @State private var editing = false
    /// 直接从动作库加动作（不用先进编辑页）
    @State private var showPicker = false
    @State private var showGroupPicker = false
    @State private var groupDraft: ExerciseGroup?
    /// 有氧 / HIIT 没预设项目：开始 / 记录前先选这次做什么
    @State private var picking: PickAction?
    @State private var picked: Exercise?
    @State private var lastPick: PickAction?

    enum PickAction: String, Identifiable { case start, complete; var id: String { rawValue } }

    /// 滚动计划今天附加的项目（如力量后的有氧）
    let extras: [PlanExercise]
    /// 滚动计划的减量周
    let planDeload: Bool
    /// 从首页「今日训练」进来：直接开始训练（有氧先选项目），练完回到首页
    let autoStart: Bool
    @State private var didAutoStart = false

    init(plan: WorkoutPlan, day: PlanDay, date: Date, profile: UserProfile, extras: [PlanExercise] = [], deload: Bool = false,
         autoStart: Bool = false) {
        self.autoStart = autoStart
        self.plan = plan
        self.initialDay = day
        self.date = date
        self.profile = profile
        self.extras = extras
        self.planDeload = deload
    }

    private var day: PlanDay {
        var d = plan.days.first { $0.id == initialDay.id } ?? initialDay
        d.exercises += extras
        return d
    }
    private var deload: Bool { DeloadPlanner.isActive || planDeload }
    /// 滚动计划：这一天在这个日期完成过没有；按星期的计划看日期
    private var isDone: Bool {
        guard plan.isRolling else { return plan.isCompleted(date) }
        return plan.cycleEvents.contains { $0.kind == .completed && $0.dayID == initialDay.id && Calendar.current.isDate($0.date, inSameDayAs: date) }
    }

    var body: some View {
        ScrollViewReader { proxy in
        List {
            if !day.focus.isEmpty {
                Section {
                    Text(day.focus).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if day.isRest {
                Section {
                    Text("休息日").font(.subheadline).foregroundStyle(.secondary)
                    Button { showPicker = true } label: { Label("添加动作，改为训练日", systemImage: "plus.circle.fill") }
                    Button { showGroupPicker = true } label: { Label("添加动作组", systemImage: "square.stack.3d.up.fill") }
                }
            }
            if !day.isRest {
            if day.exercises.isEmpty {
                Section("动作") {
                    Button { showPicker = true } label: { Label("添加动作", systemImage: "plus.circle.fill") }
                    Button { showGroupPicker = true } label: { Label("添加动作组", systemImage: "square.stack.3d.up.fill") }
                }
            }
            // 普通动作一段、动作组一块一段（块的标题写组名，可以取消关联）
            ForEach(Array(day.segments.enumerated()), id: \.element.id) { i, seg in
                Section {
                    ForEach(seg.exercises) { e in exerciseRow(e) }
                } header: {
                    if let name = seg.groupName, let block = seg.groupBlock {
                        GroupBlockHeader(name: name) { unlink(block) }
                    } else if i == 0 {
                        Text("动作")
                    }
                }
            }
            }
            if !day.isRest && !day.exercises.isEmpty {
                Section {
                    if isDone {
                        Label("这天的训练已完成", systemImage: "checkmark.seal.fill").foregroundStyle(Color.brand)
                    } else {
                        Button { begin(.start) } label: {
                            Label("开始训练（逐组记录）", systemImage: "play.fill")
                        }
                        .disabled(!Calendar.current.isDateInToday(date))
                        Button {
                            begin(.complete)
                        } label: {
                            Label(done.isEmpty ? "已练完，直接全部记录" : "记录已勾选的 \(done.count) 个动作",
                                  systemImage: "checkmark.seal")
                        }
                        .disabled(date > .now)
                    }
                } footer: {
                    Text("「开始训练」会带出今天的动作和组数，逐组填写重量和次数；完成后生成运动记录、同步\"健康\"并计入热量预算。"
                         + (CardioPick.pendingKind(day.exercises) != nil ? "有氧没有预设项目，开始前选这次做什么。" : ""))
                }
            }
        }
        .sheet(isPresented: $showPicker) {
            NavigationStack {
                ExerciseLibraryView(profile: profile, initialPart: day.kind == .cardio ? .cardio : nil, onPick: { e in
                    let id = addExercise(e)
                    showPicker = false
                    proxy.scrollAfterAppend(to: id, anchor: .center)
                })
            }
        }
        .sheet(isPresented: $showGroupPicker) {
            ExerciseGroupPickerView { g in
                let id = addGroup(g)
                showGroupPicker = false
                if let id { proxy.scrollAfterAppend(to: id, anchor: .center) }
            }
        }
        }
        .navigationTitle(day.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { showPicker = true } label: { Label("添加动作", systemImage: "plus.circle") }
                    Button { showGroupPicker = true } label: { Label("添加动作组", systemImage: "square.stack.3d.up") }
                    if !baseDay.exercises.isEmpty {
                        Button { groupDraft = ExerciseGroupStore.draft(from: baseDay) } label: {
                            Label("从这一天存为动作组", systemImage: "square.and.arrow.down.on.square")
                        }
                    }
                } label: {
                    Label("更多", systemImage: "ellipsis.circle")
                }
            }
            ToolbarItem(placement: .primaryAction) { Button("编辑") { editing = true } }
        }
        .sheet(item: $groupDraft) { g in ExerciseGroupEditorView(profile: profile, newDraft: g) }
        .sheet(isPresented: $editing) { PlanDayEditView(plan: plan, profile: profile, draft: day) }
        .fullScreenCover(item: $session, onDismiss: { if autoStart && didAutoStart { dismiss() } }) { s in
            SessionView(session: s, profile: profile)
        }
        .task {
            guard autoStart, !didAutoStart, !TutorialCenter.isActive, Calendar.current.isDateInToday(date),
                  !isDone, !day.isRest, !day.exercises.isEmpty else { return }
            didAutoStart = true
            begin(.start)
        }
        .sheet(item: $picking, onDismiss: {
            // 选好之后（弹出页收起后）再开始，避免和训练页的全屏弹出冲突
            guard let action = lastPick, let e = picked else { return }
            picked = nil
            switch action {
            case .start: startSession(with: e)
            case .complete: complete(with: e)
            }
        }) { a in
            CardioPickerSheet(kind: CardioPick.pendingKind(day.exercises) ?? .cardio, profile: profile) { e in
                lastPick = a
                picked = e
            }
        }
    }

    /// 有待选的有氧项目时先选，否则直接开始 / 记录
    private func begin(_ action: PickAction) {
        picked = nil
        // 只记录勾选的动作时，没勾有氧就不用选
        let involved = action == .complete && !done.isEmpty ? day.exercises.filter { done.contains($0.id) } : day.exercises
        if CardioPick.pendingKind(involved) != nil {
            picking = action
            return
        }
        switch action {
        case .start: startSession(with: nil)
        case .complete: complete(with: nil)
        }
    }

    /// 今天的动作：待选的有氧换成这次选的项目
    private func exercises(with chosen: Exercise?) -> [PlanExercise] {
        chosen.map { CardioPick.resolve(day.exercises, with: $0) } ?? day.exercises
    }

    /// 计划里的这一天（不含滚动计划附加的项目）
    private var baseDay: PlanDay { plan.days.first { $0.id == initialDay.id } ?? initialDay }

    private func exerciseRow(_ e: PlanExercise) -> some View {
        Button {
            if done.contains(e.id) { done.remove(e.id) } else { done.insert(e.id) }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: done.contains(e.id) ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(done.contains(e.id) ? Color.brand : .secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(e.displayName).font(.headline).foregroundStyle(.primary)
                    Text(e.prescription).font(.subheadline).foregroundStyle(.primary)
                    if !e.tip.isEmpty { Text(e.tip).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Text("\(Int(CalorieCalculator.exerciseCalories(met: e.met, minutes: e.durationMinutes, body: profile.body))) 千卡")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .id(e.id)
    }

    /// 把动作组整组加到这一天（休息日改为训练日），立即保存
    private func addGroup(_ g: ExerciseGroup) -> UUID? {
        var d = baseDay
        let id = d.appendGroup(g)
        if plan.isRolling, d.kind == .rest { d.kind = .strength }
        plan.update(d, context: context)
        return id
    }

    /// 取消关联：这一块变成普通动作，立即保存
    private func unlink(_ block: UUID) {
        var d = baseDay
        d.unlinkGroupBlock(block)
        plan.update(d, context: context)
    }

    /// 从详情页直接加动作到这一天（休息日加第一个动作时改为训练日），立即保存
    private func addExercise(_ e: Exercise) -> UUID {
        // 计划里的这一天（不含滚动计划附加的项目）
        var d = plan.days.first { $0.id == initialDay.id } ?? initialDay
        let id = d.appendExercise(e, lastWeight: PlanWeightPrefill.lastWeight(for: e, sessions: sessions))
        if plan.isRolling, d.kind == .rest { d.kind = .strength }
        plan.update(d, context: context)
        return id
    }

    private func startSession(with chosen: Exercise?) {
        let planned = exercises(with: chosen)
        // 计划里单独设置了单侧模式时按计划（在 PlanSessionBuilder 里处理）
        var list = PlanSessionBuilder.exercises(from: planned, sessions: sessions)
        // 自建的有氧项目不在内置动作库里：直接按选中的动作加上
        if let c = chosen, c.isCustom, let pe = planned.first(where: { $0.name == c.name }) {
            list.append(SessionExercise(exercise: c, sets: [WorkoutSet(seconds: pe.durationMinutes * 60)]))
        }
        if deload {
            for i in list.indices where list[i].recordType == .weightReps || list[i].recordType == .reps {
                let ex = ExerciseLibrary.named(list[i].name)
                list[i].sets = DeloadPlanner.apply(list[i].sets,
                                                        group: ex.flatMap { WeightEquipmentGroup.of($0.equipment.rawValue) },
                                                        unit: list[i].weightUnit)
            }
        }
        // 「力量日」「有氧」是这一天的性质，不当训练名称存：留空，显示时按实际做的项目（WorkoutTitles）
        let s = WorkoutSession(title: WorkoutTitles.storedTitle(day.title, deload: deload), exercises: list)
        // 记下计划里的这一天：结束时比较，和计划不同就问要不要更新计划（PlanReview）
        s.planDayID = initialDay.id.uuidString
        context.insert(s)
        // 先存一次：新插入的记录 id 是临时的，第一次保存时会变，按 id 弹出的训练页会被重建（状态丢失、甚至被收起）
        try? context.save()
        plan.recordCompletion(dayID: initialDay.id, date: date)
        WatchSync.shared.pushPlan(context: context)
        session = s
    }

    private func complete(with picked: Exercise?) {
        let all = exercises(with: picked)
        let chosen = done.isEmpty ? all : all.filter { done.contains($0.id) }
        let minutes = chosen.reduce(0) { $0 + $1.durationMinutes }
        let kcal = chosen.reduce(0) {
            $0 + CalorieCalculator.exerciseCalories(met: $1.met, minutes: $1.durationMinutes, body: profile.body)
        }
        guard minutes > 0 else { return }
        let start = Calendar.current.isDateInToday(date)
            ? Date.now.addingTimeInterval(-minutes * 60)
            : date.withCurrentTime()
        // 整堂课记为一次体能训练，"健康"中的类型取用时最长的动作
        let main = chosen.max { $0.durationMinutes < $1.durationMinutes }
        let exercise = main.flatMap { ExerciseLibrary.named($0.name) }
        let strength = chosen.contains { $0.sets > 0 } && exercise?.category != .cardio
        let name = WorkoutTitles.display(day.title) { WorkoutTitles.auto(names: chosen.map(\.displayName)) }
        let record = WorkoutRecord(date: start, exerciseName: name,
                                   category: strength ? .strength : (exercise?.category ?? .cardio),
                                   durationMinutes: minutes, met: kcal / max(minutes, 1) * 60 / (CalorieCalculator.bmr(profile.body) / 24),
                                   calories: kcal,
                                   note: chosen.map { "\($0.displayName)（\($0.prescription)）" }.joined(separator: "\n"))
        let hkExercise = strength ? ExerciseLibrary.named("力量训练（综合）") : exercise
        // 跑步、骑行等：按这段时间从「健康」取距离（标「来自健康」）。只有一种距离类有氧时才取；
        // 和力量混在一起、或补登以前的日子（时间是推的）时只认同时段的体能训练，不按时间段汇总样本
        let kinds = Set(chosen.compactMap { HealthDistance.kind(forName: $0.name) })
        let distanceRequest = kinds.count == 1 ? kinds.first.map {
            HealthDistance.Request(kind: $0, start: start, end: start.addingTimeInterval(minutes * 60),
                                   allowSamples: Calendar.current.isDateInToday(date)
                                       && chosen.allSatisfy { HealthDistance.kind(forName: $0.name) != nil })
        } : nil
        RecordStore.addWorkout(record, exercise: hkExercise, context: context, health: health, healthDistance: distanceRequest)
        plan.recordCompletion(dayID: initialDay.id, date: date)
        WatchSync.shared.pushPlan(context: context)
        dismiss()
    }
}


/// 训练日类型的小标签：力量（主色）、有氧（橙色）、休息（灰色）
struct DayKindTag: View {
    let kind: DayKind
    var body: some View {
        let color: Color = kind == .strength ? .brand : (kind == .cardio ? .orange : .secondary)
        Label(kind.shortTitle, systemImage: kind.symbol)
            .labelStyle(.titleAndIcon)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .foregroundStyle(color)
            .background(color.opacity(0.14), in: Capsule())
    }
}
