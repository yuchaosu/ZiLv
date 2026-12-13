import SwiftUI
import SwiftData

struct PlanView: View {
    @Bindable var profile: UserProfile
    /// 在「训练」标签里时，顶部显示记录 / 计划切换
    var segment: Binding<Int>? = nil
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<WorkoutPlan> { $0.isActive }, sort: \WorkoutPlan.createdAt, order: .reverse)
    private var plans: [WorkoutPlan]
    @State private var showSetup = false

    var body: some View {
        NavigationStack {
            Group {
                if let plan = plans.first {
                    PlanOverview(plan: plan, profile: profile)
                } else {
                    ContentUnavailableView {
                        Label("还没有训练计划", systemImage: "calendar.badge.plus")
                    } description: {
                        Text("根据你的目标（\(profile.goal.title)）、训练经验和可用时间生成训练循环")
                    } actions: {
                        Button("生成计划") { showSetup = true }.buttonStyle(.borderedProminent)
                        Button("自定义") { createBlank() }
                    }
                }
            }
            // 分组列表默认在第一个分区上方留一大段空白；收窄，让内容紧贴标题（与首页、日历一致）
            .contentMargins(.top, 4, for: .scrollContent)
            .safeAreaInset(edge: .top) {
                if let segment { TrainingSegmentPicker(segment: segment).background(Color(.systemGroupedBackground)) }
            }
            .navigationTitle(segment == nil ? "训练计划" : "训练")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !plans.isEmpty {
                    Menu("新计划") {
                        Button { showSetup = true } label: { Label("按目标自动生成", systemImage: "wand.and.stars") }
                        Button { createBlank() } label: { Label("自定义", systemImage: "square.and.pencil") }
                    }
                }
            }
            .sheet(isPresented: $showSetup) {
                PlanSetupView(profile: profile) { newPlan in
                    for p in plans { p.isActive = false }
                    context.insert(newPlan)
                    WatchSync.shared.pushPlan(context: context)
                }
            }
        }
    }

    private func createBlank() {
        for p in plans { p.isActive = false }
        // 新计划默认滚动安排
        context.insert(RollingPlanner.blank(goal: profile.goal))
        try? context.save()
        WatchSync.shared.pushPlan(context: context)
    }
}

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
    @State private var cardio = AddOnRule(kind: .cardio, frequency: .everyNDays, n: 1, placement: .afterStrength)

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
                        Text("隔天有氧从实际最近一次有氧算起。HIIT、柔韧和出差可在生成后的「安排」里设置。")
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

    var body: some View {
        let today = Weekday.index(of: .now)
        let weekStart = Date.now.adding(days: -today)
        ScrollViewReader { proxy in
        List {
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
                RollingPlanSections(plan: plan, profile: profile, editDay: $editDay)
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
        }
        .keyboardDoneButton()
        .sheet(isPresented: $editInfo) { PlanInfoEditView(plan: plan) }
        .sheet(item: $editDay) { d in PlanDayEditView(plan: plan, profile: profile, draft: d) }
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

    /// 滚动计划今天附加的项目（如力量后的有氧）
    let extras: [PlanExercise]
    /// 滚动计划的减量周
    let planDeload: Bool

    init(plan: WorkoutPlan, day: PlanDay, date: Date, profile: UserProfile, extras: [PlanExercise] = [], deload: Bool = false) {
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
                }
            }
            if !day.isRest {
            Section("动作") {
                if day.exercises.isEmpty {
                    Button { showPicker = true } label: { Label("添加动作", systemImage: "plus.circle.fill") }
                }
                ForEach(day.exercises) { e in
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
                }
            }
            }
            if !day.isRest && !day.exercises.isEmpty {
                Section {
                    if isDone {
                        Label("这天的训练已完成", systemImage: "checkmark.seal.fill").foregroundStyle(Color.brand)
                    } else {
                        Button { startSession() } label: {
                            Label("开始训练（逐组记录）", systemImage: "play.fill")
                        }
                        .disabled(!Calendar.current.isDateInToday(date))
                        Button {
                            complete()
                        } label: {
                            Label(done.isEmpty ? "已练完，直接全部记录" : "记录已勾选的 \(done.count) 个动作",
                                  systemImage: "checkmark.seal")
                        }
                        .disabled(date > .now)
                    }
                } footer: {
                    Text("「开始训练」会带出今天的动作和组数，逐组填写重量和次数；完成后生成运动记录、同步\"健康\"并计入热量预算。")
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
        }
        .navigationTitle(day.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("编辑") { editing = true } }
        .sheet(isPresented: $editing) { PlanDayEditView(plan: plan, profile: profile, draft: day) }
        .fullScreenCover(item: $session) { s in SessionView(session: s, profile: profile) }
    }

    /// 从详情页直接加动作到这一天（休息日加第一个动作时改为训练日），立即保存
    private func addExercise(_ e: Exercise) -> UUID {
        // 计划里的这一天（不含滚动计划附加的项目）
        var d = plan.days.first { $0.id == initialDay.id } ?? initialDay
        let id = d.appendExercise(e)
        if plan.isRolling, d.kind == .rest { d.kind = .strength }
        plan.update(d, context: context)
        return id
    }

    private func startSession() {
        let built: [SessionExercise] = day.exercises.compactMap { (pe: PlanExercise) -> SessionExercise? in
            // 计划里选了变体：训练里带上（旧计划里的变体全名也解析出来）
            guard let ex = ExerciseLibrary.named(pe.name)?.withVariant(pe.effectiveVariant) else { return nil }
            if pe.sets > 0 {
                let reps = Int(pe.reps.prefix { $0.isNumber }) ?? 0
                if pe.scheme != .straight, ex.recordType == .weightReps {
                    var se = SessionExercise(exercise: ex, sets: SchemePlanner.sets(for: ex, scheme: pe.scheme, reps: max(reps, 1),
                                                                                     sets: pe.sets, sessions: sessions))
                    se.restSeconds = pe.restSeconds
                    se.scheme = pe.scheme
                    return se
                }
                // 有上次记录：按上次实际做的组（组数、热身 / 递减等类型、重量、次数），可以直接改
                if let last = (SessionStore.history(of: ex.name, in: sessions, variant: .only(ex.pickedVariant)).first
                                ?? SessionStore.history(of: ex.name, in: sessions).first)?.exercise {
                    var se = SessionExercise(exercise: ex, sets: last.doneSets.map { p in
                        WorkoutSet(kind: p.kind, weight: p.weight, reps: p.reps, seconds: p.seconds, distanceKm: p.distanceKm,
                                   rightWeight: p.rightWeight, rightReps: p.rightReps, rightSeconds: p.rightSeconds)
                    })
                    se.restSeconds = pe.restSeconds
                    return se
                }
                var se = SessionExercise(exercise: ex, sets: (0..<pe.sets).map { _ in WorkoutSet(reps: reps) })
                se.restSeconds = pe.restSeconds
                if ex.recordType == .time {
                    se.sets = se.sets.map { var s = $0; s.reps = 0; s.seconds = Double(reps); return s }
                }
                return se
            }
            // 有氧/拉伸：一组，按计划时长；计划没写时长（滚动计划的附加有氧）就带上次的，没有上次就留空
            if pe.durationMinutes <= 0 {
                let last = SessionStore.history(of: ex.name, in: sessions).first?.exercise.doneSets.first
                return SessionExercise(exercise: ex, sets: [WorkoutSet(seconds: last?.seconds ?? 0, distanceKm: last?.distanceKm ?? 0)])
            }
            return SessionExercise(exercise: ex, sets: [WorkoutSet(seconds: pe.durationMinutes * 60)])
        }
        // 计划里单独设置了单侧模式时按计划
        let planned = day.exercises.filter { ExerciseLibrary.named($0.name) != nil }
        var list = built
        for i in list.indices where planned.indices.contains(i) {
            if let u = planned[i].unilateralRaw { list[i].isUnilateral = u }
        }
        if deload {
            for i in list.indices where list[i].recordType == .weightReps || list[i].recordType == .reps {
                let ex = ExerciseLibrary.named(list[i].name)
                list[i].sets = DeloadPlanner.apply(list[i].sets,
                                                        group: ex.flatMap { WeightEquipmentGroup.of($0.equipment.rawValue) },
                                                        unit: list[i].weightUnit)
            }
        }
        let s = WorkoutSession(title: deload ? day.title + "（减量）" : day.title, exercises: list)
        context.insert(s)
        plan.recordCompletion(dayID: initialDay.id, date: date)
        WatchSync.shared.pushPlan(context: context)
        session = s
    }

    private func complete() {
        let chosen = done.isEmpty ? day.exercises : day.exercises.filter { done.contains($0.id) }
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
        let record = WorkoutRecord(date: start, exerciseName: day.title,
                                   category: strength ? .strength : (exercise?.category ?? .cardio),
                                   durationMinutes: minutes, met: kcal / max(minutes, 1) * 60 / (CalorieCalculator.bmr(profile.body) / 24),
                                   calories: kcal,
                                   note: chosen.map { "\($0.displayName)（\($0.prescription)）" }.joined(separator: "\n"))
        let hkExercise = strength ? ExerciseLibrary.named("力量训练（综合）") : exercise
        RecordStore.addWorkout(record, exercise: hkExercise, context: context, health: health)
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
