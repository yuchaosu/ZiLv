import SwiftUI
import SwiftData

// MARK: - 首页：滚动计划的今日卡片

/// 今天练什么（或休息 / 出行），以及今天休息 / 跳过 / 换成… / 只做有氧，和本周预览
struct RollingTodayCard: View {
    let plan: WorkoutPlan
    @Bindable var profile: UserProfile
    let records: [WorkoutRecord]
    var showsPreview = true
    @Query(sort: \WorkoutSession.startedAt) private var sessions: [WorkoutSession]
    @Environment(\.modelContext) private var context
    @State private var swapDay: PlanDay?
    @State private var quick: QuickWorkoutSheet.Mode?
    @State private var editPast = false

    var body: some View {
        let r = RollingPlanner.result(plan: plan, records: records, sessions: sessions)
        let cycle = plan.cycleDays
        let today = r.today
        ScrollViewReader { proxy in
        VStack(spacing: 12) {
            Card {
                header(r)
                if r.needsMatchPrompt, let id = today.dayID ?? r.nextDayID, let d = cycle.first(where: { $0.id == id }),
                   RollingPlanner.autoCompletion(r, plan: plan, records: records, sessions: sessions) == nil {
                    matchPrompt(d)
                }
                content(r, cycle: cycle)
                // 提示行：智能建议（训练计划）在前，排程说明在后
                ForEach(CoachAdvice.lines(for: .plan)) { CoachLineView(line: $0) }
                if let note = today.note {
                    Label(note, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
                }
                actions(r, cycle: cycle)
                Button { editPast = true } label: {
                    Label("调整过去的日子", systemImage: "calendar.badge.clock").font(.caption)
                }
                .buttonStyle(.borderless)
                .tourAnchor("todayPlan.editPast")
            }
            .id("todayPlan.card")
            .tourAnchor("todayPlan.card")
            if showsPreview {
                Card {
                    Text("本周预览").font(.headline)
                    WeekPreviewRows(plan: plan, days: Array(r.projection.dropFirst()))
                    Text("本周休息预算：已用 \(r.restUsedThisWeek) / \(r.restBudget) 天" + (plan.rollingSettings.mode == .fixedDays ? "（固定训练日模式不按预算）" : ""))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .onTourRequest("today.scroll.plan") { proxy.scrollTo("todayPlan.card", anchor: .center) }
        // 今天已经练了同类型的（力量 / 有氧…）：自动标记今天的计划完成
        .task(id: "\(records.count)-\(sessions.count)") {
            guard !TutorialCenter.isActive, !TourDemo.touringRollingPlans,
                  let d = RollingPlanner.autoCompletion(RollingPlanner.result(plan: plan, records: records, sessions: sessions),
                                                         plan: plan, records: records, sessions: sessions) else { return }
            plan.recordCompletion(dayID: d.id, date: .now)
        }
        }
        .navigationDestination(item: $swapDay) { d in
            PlanDayDetailView(plan: plan, day: d, date: .now, profile: profile)
        }
        .sheet(item: $quick) { m in QuickWorkoutSheet(plan: plan, profile: profile, mode: m) }
        .sheet(isPresented: $editPast) { PastDaysEditorView(plan: plan) }
    }

    private func header(_ r: RollingResult) -> some View {
        HStack(spacing: 6) {
            Text("今日训练").font(.caption).foregroundStyle(.secondary)
            if r.today.deload {
                Text("减量周 60%").font(.caption2.weight(.semibold)).foregroundStyle(.orange)
                    .padding(.horizontal, 6).padding(.vertical, 2).background(Color.orange.opacity(0.14), in: Capsule())
            }
            Spacer()
            Text(plan.rollingSettings.mode.title).font(.caption2).foregroundStyle(.tertiary)
        }
    }

    @ViewBuilder
    private func content(_ r: RollingResult, cycle: [PlanDay]) -> some View {
        let today = r.today
        let label = RollingPlanner.label(today, plan: plan)
        switch today.status {
        case .train:
            if let id = today.dayID, let d = cycle.first(where: { $0.id == id }) {
                let extras = today.addOns.compactMap { RollingPlanner.addOnExercise($0, settings: plan.rollingSettings) }
                NavigationLink {
                    PlanDayDetailView(plan: plan, day: d, date: .now, profile: profile, extras: extras, deload: today.deload, autoStart: true)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(label).font(.headline).foregroundStyle(.primary)
                            Text("\(d.exercises.count + extras.count) 个动作 · 约 \(Int(PlanGenerator.estimatedCalories(for: d, body: profile.body))) 千卡"
                                 + (today.doneAddOns.isEmpty ? "" : " · " + today.doneAddOns.map { $0.title + "已做" }.joined(separator: "、")))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        // 点了直接开始训练
                        Image(systemName: "play.circle.fill").font(.title).foregroundStyle(Color.brand)
                            .accessibilityLabel("开始训练")
                    }
                }
                .buttonStyle(.plain)
            } else {
                Text("循环里还没有训练日，到「训练 → 计划」添加").font(.subheadline).foregroundStyle(.secondary)
            }
        case .done:
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(label).font(.headline)
                    nextLine(r, cycle: cycle)
                }
                Spacer()
                Image(systemName: "checkmark.seal.fill").font(.title).foregroundStyle(Color.brand)
            }
        case .travel:
            VStack(alignment: .leading, spacing: 6) {
                Label("出行中", systemImage: "airplane").font(.headline)
                Text("循环暂停，不占休息预算。可以记录一次出行训练；练了循环里的日子照常推进。")
                    .font(.caption).foregroundStyle(.secondary)
                if let id = today.dayID, let d = cycle.first(where: { $0.id == id }) {
                    NavigationLink {
                        PlanDayDetailView(plan: plan, day: d, date: .now, profile: profile, autoStart: true)
                    } label: {
                        Label("照常练「第 \(d.weekdayIndex + 1) 天 · \(d.title)」", systemImage: "dumbbell")
                            .font(.subheadline)
                    }
                }
                Button(role: .destructive) { endTravelToday() } label: {
                    Label("结束出行（从今天起恢复安排）", systemImage: "airplane.arrival").font(.subheadline)
                }
                .buttonStyle(.borderless)
            }
        case .addOnDay where today.isAddOnDayDone:
            // 有氧日等已经做过（今天有跑步等记录）：显示已完成，不再让去做
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(label).font(.headline)
                    nextLine(r, cycle: cycle)
                }
                Spacer()
                Image(systemName: "checkmark.seal.fill").font(.title).foregroundStyle(Color.brand)
            }
        case .addOnDay(let k):
            if let pe = RollingPlanner.addOnExercise(k, settings: plan.rollingSettings) {
                let d = PlanDay(weekdayIndex: 0, title: k.title, focus: PlanHints.text(.addOn(k, low: false)), isRest: false, exercises: [pe])
                NavigationLink {
                    PlanDayDetailView(plan: plan, day: d, date: .now, profile: profile, autoStart: true)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(label).font(.headline)
                            Text("循环顺延一天，" + (pe.durationMinutes > 0 ? "\(pe.displayName) \(Int(pe.durationMinutes)) 分钟" : pe.displayName)
                                 + (pe.addOnPick != nil ? "，开始时选这次做什么" : ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
            }
        default:
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(today.status == .rest(.planned) ? "今天休息" : label).font(.headline)
                    if !today.addOns.isEmpty {
                        Text(today.addOns.map { "低强度" + $0.title }.joined(separator: "、") + "（可选）· " + PlanHints.text(.addOn(today.addOns[0], low: true)))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if today.status == .recovery {
                        Text("避免连续练同一部位 / 高强度：低强度有氧或拉伸").font(.caption).foregroundStyle(.secondary)
                    }
                    nextLine(r, cycle: cycle)
                }
                Spacer()
                Image(systemName: today.status == .cardioOnly ? "figure.run" : "bed.double.fill")
                    .font(.title2).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func nextLine(_ r: RollingResult, cycle: [PlanDay]) -> some View {
        if let id = r.nextDayID, let d = cycle.first(where: { $0.id == id }) {
            Text("下一次：第 \(d.weekdayIndex + 1) 天 · \(d.title)").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func matchPrompt(_ d: PlanDay) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("今天已有运动记录，算作完成「\(d.title)」吗？").font(.subheadline.weight(.semibold))
            HStack {
                Button("算作完成") { act { plan.recordCompletion(dayID: d.id, date: .now) } }
                    .buttonStyle(.borderedProminent)
                Button("不算，记为额外") { act { plan.logEvent(.extra) } }
                    .buttonStyle(.bordered)
            }
            .font(.subheadline)
        }
        .padding(10)
        .background(Color.brand.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private func actions(_ r: RollingResult, cycle: [PlanDay]) -> some View {
        let today = r.today
        let marks: Set<CycleEvent.Kind> = [.rest, .skipped, .cardioOnly, .extra]
        let markedToday = plan.cycleEvents.contains { marks.contains($0.kind) && Calendar.current.isDateInToday($0.date) }
        // 有氧日已经做过：按已完成处理（不再显示「今天休息」等操作）
        switch today.isAddOnDayDone ? DayStatus.done : today.status {
        case .train, .rest(.planned), .recovery, .addOnDay:
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                Group {
                    if today.status != .rest(.planned) {
                        chip("今天休息", "bed.double", anchor: "todayPlan.rest") { act { plan.logEvent(.rest) } }
                    }
                    if today.status == .train, let id = today.dayID {
                        chip("跳过这一天", "forward.end", anchor: "todayPlan.skip") { act { plan.logEvent(.skipped, dayID: id) } }
                    }
                    Menu {
                        ForEach(cycle) { d in
                            Button("第 \(d.weekdayIndex + 1) 天 · \(d.title)") { swapDay = d }
                        }
                    } label: {
                        chipLabel(today.status == .rest(.planned) ? "今天也练…" : "换成…", "arrow.triangle.swap")
                    }
                    .tourAnchor("todayPlan.swap")
                    chip("今天只做有氧", "figure.run", anchor: "todayPlan.cardio") { quick = .cardioOnly }
                }
            }
            if markedToday { undo }
        case .travel:
            HStack {
                chip("记录出行训练", "plus.circle") { quick = .travel }
                if markedToday { undo }
            }
        case .rest(.explicit), .cardioOnly:
            undo
        default:
            if markedToday { undo }
        }
    }

    private var undo: some View {
        Button {
            act { plan.removeEvents(on: .now, kinds: [.rest, .skipped, .cardioOnly, .extra]) }
        } label: {
            Label("撤销今天的标记", systemImage: "arrow.uturn.backward").font(.caption)
        }
    }

    private func chip(_ title: String, _ icon: String, anchor: TourAnchor? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) { chipLabel(title, icon) }.buttonStyle(.plain).tourAnchor(anchor)
    }

    private func chipLabel(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.caption.weight(.medium))
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .foregroundStyle(Color.brand)
            .background(Color.brand.opacity(0.12), in: Capsule())
    }

    private func act(_ f: () -> Void) {
        guard !TutorialCenter.isActive else { return }
        f()
        try? context.save()
        WatchSync.shared.pushPlan(context: context)
    }

    /// 结束出行：今天在某段出行里时，把它截到昨天；今天才开始的那段直接删除
    private func endTravelToday() {
        guard !TutorialCenter.isActive else { return }
        let cal = Calendar.mondayFirst
        let today = cal.startOfDay(for: .now)
        var st = plan.rollingSettings
        st.travel = st.travel.compactMap { t in
            guard cal.startOfDay(for: t.start) <= today, cal.startOfDay(for: t.end) >= today else { return t }
            if cal.startOfDay(for: t.start) == today { return nil }
            var t = t
            t.end = today.adding(days: -1)
            return t
        }
        plan.rollingSettings = st
        try? context.save()
        WatchSync.shared.pushPlan(context: context)
    }
}

/// 预测的几天：周几 + 日期 + 安排
struct WeekPreviewRows: View {
    let plan: WorkoutPlan
    let days: [ScheduledDay]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(days) { d in
                HStack(spacing: 10) {
                    VStack(spacing: 0) {
                        Text(Weekday.names[Weekday.index(of: d.date)]).font(.caption.bold())
                        Text(d.date, format: .dateTime.month(.defaultDigits).day()).font(.caption2).foregroundStyle(.secondary)
                    }
                    .frame(width: 44)
                    Image(systemName: symbol(d)).frame(width: 20).foregroundStyle(color(d))
                    Text(RollingPlanner.label(d, plan: plan)).font(.subheadline)
                        .foregroundStyle(d.isRest || d.status == .travel ? .secondary : .primary)
                    Spacer()
                    if d.deload { Text("减量").font(.caption2).foregroundStyle(.orange) }
                }
            }
        }
    }

    private func symbol(_ d: ScheduledDay) -> String {
        switch d.status {
        case .rest: return "bed.double.fill"
        case .travel: return "airplane"
        case .recovery: return "leaf"
        case .addOnDay(let k): return k.symbol
        case .done: return "checkmark.circle.fill"
        default: return "dumbbell.fill"
        }
    }

    private func color(_ d: ScheduledDay) -> Color {
        switch d.status {
        case .rest, .travel: return .secondary
        case .recovery, .addOnDay: return .orange
        default: return .brand
        }
    }
}

// MARK: - 快速记录：出行训练 / 今天只做有氧

struct QuickWorkoutSheet: View {
    enum Mode: String, Identifiable { case travel, cardioOnly; var id: String { rawValue } }

    let plan: WorkoutPlan
    @Bindable var profile: UserProfile
    let mode: Mode
    @Environment(\.modelContext) private var context
    @Environment(HealthKitManager.self) private var health
    @Environment(\.dismiss) private var dismiss
    @State private var type: QuickWorkoutType = .cardio
    @State private var customName = ""
    /// 有氧不预设项目：这次做的什么（必须选，按实际项目记名称和「健康」类型）
    @State private var activity: Exercise?
    @State private var pickingActivity = false
    /// 不预填建议值：只带上次填的，没有就空着
    @State private var minutes: Int?
    @State private var intensity: QuickIntensity?
    /// 跑步、骑行等的距离：按「现在往前 时长」从「健康」取（可改；取不到保持空）
    @State private var distanceFill = HealthDistanceAutoFill()

    /// 距离类有氧项目（跑步、步行、骑行、游泳…）的距离种类；其他 = nil
    private var distanceKind: HealthDistance.Kind? {
        guard type == .cardio, let a = activity else { return nil }
        return HealthDistance.kind(forName: a.name)
    }

    var body: some View {
        NavigationStack {
            Form {
                if mode == .travel {
                    Section {
                        Picker("类型", selection: $type) {
                            ForEach(QuickWorkoutType.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        if type == .custom {
                            TextField("名称，如：游泳", text: $customName)
                        }
                    }
                }
                if type == .cardio {
                    Section {
                        Button { pickingActivity = true } label: {
                            LabeledContent("项目") {
                                Text(activity?.name ?? "请选择").foregroundStyle(activity == nil ? Color.orange : .primary)
                            }
                        }
                        .foregroundStyle(.primary)
                        .accessibilityIdentifier("quick-cardio-activity")
                    } footer: {
                        Text("每次可以不一样，必须选一个项目：名称和「健康」里的类型按实际项目记，消耗也按它估算。")
                    }
                }
                Section {
                    LabeledContent("时长") {
                        HStack {
                            TextField("分钟", value: $minutes, format: .number)
                                .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                            Text("分钟").foregroundStyle(.secondary)
                        }
                    }
                    if let coach = PlanHints.overridden(.duration(type)) {
                        CoachLineView(line: CoachLine(source: .surface(.cardio), text: coach,
                                                      feedback: CoachStore.shared.state.surfaces[.cardio]?.feedback))
                    }
                    Text(PlanHints.builtIn(.duration(type))).font(.caption).foregroundStyle(.secondary)
                    Picker("强度", selection: $intensity) {
                        Text("未选").tag(QuickIntensity?.none)
                        ForEach(QuickIntensity.allCases) { Text($0.title).tag(QuickIntensity?.some($0)) }
                    }
                    .pickerStyle(.segmented)
                    Text(PlanHints.text(.intensity(intensity ?? .moderate))).font(.caption).foregroundStyle(.secondary)
                    if distanceKind != nil {
                        HealthDistanceField(fill: $distanceFill)
                    }
                } footer: {
                    Text(mode == .travel ? "出行期间循环暂停、不占休息预算；这次训练只记录消耗，不推进循环。"
                                         : "今天只做有氧：循环顺延，不占休息预算。")
                }
            }
            .navigationTitle(mode == .travel ? "出行训练" : "今天只做有氧")
            .keyboardDoneButton()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }.bold().disabled((minutes ?? 0) <= 0 || intensity == nil || (type == .cardio && activity == nil))
                }
            }
            .onAppear { loadPrevious() }
            .onChange(of: type) { loadPrevious() }
            .task(id: "\(activity?.name ?? "")|\(minutes ?? 0)|\(type.rawValue)") { await lookupDistance() }
            .navigationDestination(isPresented: $pickingActivity) {
                CardioPickerList(profile: profile) { e in
                    activity = e
                    pickingActivity = false
                }
            }
        }
    }

    private var name: String {
        switch type {
        case .custom: return customName.trimmingCharacters(in: .whitespaces).isEmpty ? "自定义训练" : customName
        case .cardio:
            let n = activity?.name ?? "有氧"
            return mode == .travel ? "出行 · " + n : n
        default: return "出行 · " + type.title
        }
    }

    private static func key(_ t: QuickWorkoutType) -> String { "quick_workout_prev_" + t.rawValue }

    private func loadPrevious() {
        let d = UserDefaults.standard.dictionary(forKey: Self.key(type))
        minutes = d?["minutes"] as? Int
        intensity = (d?["intensity"] as? String).flatMap(QuickIntensity.init(rawValue:))
    }

    private func save() {
        guard !TutorialCenter.isActive, let m = minutes, m > 0, let i = intensity else { return }
        if type == .cardio && activity == nil { return }
        UserDefaults.standard.set(["minutes": m, "intensity": i.rawValue], forKey: Self.key(type))
        let met = type == .cardio ? activity.map { CardioPick.met($0, intensity: i) } ?? type.met(i) : type.met(i)
        let kcal = CalorieCalculator.exerciseCalories(met: met, minutes: Double(m), body: profile.body)
        let record = WorkoutRecord(date: Date.now.addingTimeInterval(-Double(m) * 60), exerciseName: name,
                                   category: type.category, durationMinutes: Double(m), met: met, calories: kcal,
                                   note: "强度：\(i.title)")
        if distanceKind != nil, let km = distanceFill.km, km > 0 {
            record.distanceKm = km
            record.distanceSource = distanceFill.source
        }
        let hk: Exercise? = type == .cardio ? (activity ?? CardioPick.placeholder(.cardio)) : ExerciseLibrary.named("力量训练（综合）")
        RecordStore.addWorkout(record, exercise: hk, context: context, health: health)
        plan.logEvent(mode == .travel ? .extra : .cardioOnly, note: name)
        try? context.save()
        WatchSync.shared.pushPlan(context: context)
        dismiss()
    }

    /// 事后补记：这段时间（现在往前「时长」分钟）「健康」里的距离；和某个跑步训练明显重叠时用那个训练的距离
    private func lookupDistance() async {
        guard let k = distanceKind, let m = minutes, m > 0, distanceFill.wantsLookup, !TutorialCenter.isActive else { return }
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        let end = Date.now
        let f = await HealthDistance.lookup(HealthDistance.Request(kind: k, start: end.addingTimeInterval(-Double(m) * 60), end: end),
                                            provider: health)
        guard !Task.isCancelled else { return }
        distanceFill.apply(f)
    }
}

// MARK: - 计划页：滚动计划

struct RollingPlanSections: View {
    let plan: WorkoutPlan
    @Bindable var profile: UserProfile
    @Query(sort: \WorkoutRecord.date) private var records: [WorkoutRecord]
    @Query(sort: \WorkoutSession.startedAt) private var sessions: [WorkoutSession]
    @Environment(\.modelContext) private var context
    @Binding var editDay: PlanDay?
    /// 弹出页挂在计划页上（不挂在列表行上：行刷新时会被关掉）
    @Binding var editPast: Bool
    @Binding var joining: Bool

    var body: some View {
        let r = RollingPlanner.result(plan: plan, records: records, sessions: sessions)
        let cycle = plan.cycleDays
        let pending = Set(r.queue)
        Section {
            WeekPreviewRows(plan: plan, days: r.projection)
                .id("plan.preview")
                .tourAnchor("plan.preview")
            Button { editPast = true } label: { Label("调整过去的日子", systemImage: "calendar.badge.clock").fullRowLabel() }
                .tourAnchor("plan.editPast")
            Button { joining = true } label: { Label("调整进度", systemImage: "arrow.triangle.branch").fullRowLabel() }
                .tourAnchor("plan.join")
        } header: {
            Text("本周预览")
        } footer: {
            Text(plan.rollingSettings.mode == .rolling
                 ? "每周休息 \(r.restBudget) 天，本周已用 \(r.restUsedThisWeek) 天。没练也没标记的日子自动算休息，预算用完则顺延。"
                 : "固定在 \(plan.rollingSettings.trainingWeekdays.sorted().map { Weekday.names[$0] }.joined(separator: "、")) 训练，错过顺延。")
        }
        Section {
            ForEach(cycle) { day in
                NavigationLink {
                    PlanDayDetailView(plan: plan, day: day, date: .now, profile: profile)
                } label: {
                    HStack(spacing: 12) {
                        Text("\(day.weekdayIndex + 1)")
                            .font(.subheadline.bold())
                            .foregroundStyle(day.id == r.nextDayID ? Color.white : .primary)
                            .frame(width: 36, height: 36)
                            .background(day.id == r.nextDayID ? Color.brand : Color(.tertiarySystemFill), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(day.title)
                                DayKindTag(kind: day.kind)
                            }
                            Text(day.id == r.nextDayID ? "下一次" : "\(day.exercises.count) 个动作 · 约 \(Int(day.exercises.reduce(0) { $0 + $1.durationMinutes })) 分钟")
                                .font(.caption).foregroundStyle(day.id == r.nextDayID ? Color.brand : .secondary)
                        }
                        Spacer()
                        if !pending.contains(day.id) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.brand)
                        }
                    }
                }
                .tourAnchor(day.id == r.nextDayID ? "plan.next" : nil)
                .tourAnchor(day.id == cycle.first(where: { !pending.contains($0.id) })?.id ? "plan.done" : nil)
                .tourAnchor(day.id == cycle.last(where: { $0.id != r.nextDayID })?.id ? "plan.continue" : nil)
                .swipeActions(edge: .trailing) {
                    Button("编辑") { editDay = day }.tint(Color.brand)
                    Button("删除", role: .destructive) { remove(day) }
                }
                .swipeActions(edge: .leading) {
                    if day.id != r.nextDayID {
                        Button("从这天继续") { continueFrom(day) }.tint(.orange)
                    }
                }
                .contextMenu {
                    Button { continueFrom(day) } label: {
                        Label("从第 \(day.weekdayIndex + 1) 天继续", systemImage: "arrow.uturn.forward")
                    }
                    .disabled(day.id == r.nextDayID)
                    Button { editDay = day } label: { Label("编辑", systemImage: "pencil") }
                }
            }
            .onMove { from, to in
                guard !TutorialCenter.isActive else { return }
                var list = cycle
                list.move(fromOffsets: from, toOffset: to)
                plan.days = RollingPlanner.renumber(list)
                save()
            }
            Button { addDay() } label: { Label("添加训练日", systemImage: "plus.circle.fill") }
                .id("plan.addDay")
        } header: {
            HStack {
                Text("循环（\(cycle.count) 天）")
                Spacer()
                if cycle.count > 1 { EditButton().font(.caption) }
            }
        } footer: {
            Text("勾 = 本轮已练。练完一天才往下走；可在首页「换成…」先练别的日子。向右滑或长按某天可「从这天继续」，只改循环位置，不记训练。")
        }
        if plan.rollingSettings.mode != .weekday {
            PlanAddOnItemsSection(plan: plan)
            PlanTravelSection(plan: plan)
        }
        Section {
            NavigationLink {
                RollingSettingsView(plan: plan)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("安排：\(plan.rollingSettings.mode.title)")
                    Text(settingsSummary).font(.caption).foregroundStyle(.secondary)
                }
            }
            .id("plan.settings")
            .tourAnchor("plan.settings")
        }
    }

    private var settingsSummary: String {
        let s = plan.rollingSettings
        var parts: [String] = []
        if s.mode == .rolling {
            parts.append("每周休 \(s.restBudget) 天" + (s.restWeekdays.isEmpty ? "" : "（默认 " + s.restWeekdays.sorted().map { Weekday.names[$0] }.joined(separator: "、") + "）"))
        }
        for r in s.addOns where r.isOn { parts.append(r.kind.title + " " + r.summary) }
        if s.deloadEveryWeeks > 0 { parts.append("每 \(s.deloadEveryWeeks) 周减量") }
        return parts.joined(separator: " · ")
    }

    private func addDay() {
        var d = PlanDay(weekdayIndex: plan.cycleDays.count, title: "训练日 \(plan.cycleDays.count + 1)", focus: "", isRest: false, exercises: [])
        d.kind = .strength
        // 先只打开编辑：点「保存」才加进循环（plan.update 找不到就追加），点「取消」不留下空的训练日
        editDay = d
    }

    /// 从这天继续：只改循环位置，不虚构训练
    private func continueFrom(_ day: PlanDay) {
        guard !TutorialCenter.isActive else { return }
        plan.continueFrom(dayID: day.id)
        save()
    }

    private func remove(_ day: PlanDay) {
        guard !TutorialCenter.isActive else { return }
        plan.days = RollingPlanner.renumber(plan.cycleDays.filter { $0.id != day.id })
        save()
    }

    private func save() {
        try? context.save()
        WatchSync.shared.pushPlan(context: context)
    }
}

// MARK: - 安排设置：只管怎么排（方式、休息、训练日、附加项目的频率和位置、减量）

struct RollingSettingsView: View {
    let plan: WorkoutPlan
    @Environment(\.modelContext) private var context
    @State private var s = RollingSettings()
    @State private var loaded = false
    @State private var joining = false

    var body: some View {
        ScrollViewReader { proxy in
        Form {
            Section {
                Picker("安排方式", selection: Binding(get: { s.mode }, set: { m in
                    guard !TutorialCenter.isActive else { return }
                    let wasWeekday = s.mode == .weekday
                    RollingPlanner.convert(plan, to: m)
                    s = plan.rollingSettings
                    save()
                    // 改为滚动：接上现在的进度
                    if wasWeekday, m != .weekday, !plan.cycleDays.isEmpty { joining = true }
                })) {
                    ForEach(SchedulingMode.allCases) { Text($0.title).tag($0) }
                }
                .tourAnchor("settings.mode")
            } footer: { Text(s.mode.detail) }

            if s.mode == .rolling {
                Section {
                    Stepper("每周休息 \(s.restBudget) 天", value: Binding(get: { s.restBudget }, set: { n in
                        s.restBudget = n
                        s.restWeekdays = RollingSettings.defaultRestWeekdays(n)
                    }), in: 0...3)
                    weekdayToggles(selection: $s.restWeekdays, limit: s.restBudget)
                        .tourAnchor("settings.rest")
                } header: { Text("休息") } footer: {
                    Text("默认休息日可改。哪天点了「今天休息」或没练也没标记，都会占用本周预算，默认休息日就变成训练日；预算用完还没练则顺延。")
                }
            }
            if s.mode == .fixedDays {
                Section("训练日") { weekdayToggles(selection: $s.trainingWeekdays, limit: 7) }
            }
            if s.mode != .weekday {
                addOnSection($s.cardio)
                addOnSection($s.hiit)
                addOnSection($s.mobility)
                Section {
                    Picker("减量周", selection: $s.deloadEveryWeeks) {
                        Text("关").tag(0)
                        ForEach(4...6, id: \.self) { Text("每 \($0) 周一次").tag($0) }
                    }
                    .id("settings.deload")
                    .tourAnchor("settings.deload")
                } footer: { Text("减量周训练量约 60%，帮助恢复。") }
            }
        }
        .onTourRequest("settings.scroll.deload") { proxy.scrollTo("settings.deload", anchor: .center) }
        }
        .navigationTitle("安排")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if !loaded { s = plan.rollingSettings; loaded = true } }
        .onChange(of: s) { save() }
        .sheet(isPresented: $joining) { JoinProgressView(plan: plan) }
        .tourScreen("planSettings")
    }

    private func weekdayToggles(selection: Binding<[Int]>, limit: Int) -> some View {
        HStack(spacing: 6) {
            ForEach(0..<7, id: \.self) { i in
                let on = selection.wrappedValue.contains(i)
                Button {
                    var v = selection.wrappedValue
                    if on { v.removeAll { $0 == i } } else {
                        v.append(i)
                        if v.count > limit { v.removeFirst(v.count - limit) }
                    }
                    selection.wrappedValue = v.sorted()
                } label: {
                    Text(String(Weekday.names[i].suffix(1)))
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .foregroundStyle(on ? Color.white : .primary)
                        .background(on ? Color.brand : Color(.tertiarySystemFill), in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func addOnSection(_ rule: Binding<AddOnRule>) -> some View {
        Section {
            Picker("频率", selection: rule.frequency) {
                ForEach(AddOnFrequency.allCases) { Text($0.title).tag($0) }
            }
            if rule.wrappedValue.frequency == .everyNDays {
                Stepper("隔 \(rule.wrappedValue.n) 天", value: rule.n, in: 1...6)
            }
            if rule.wrappedValue.frequency == .perWeek {
                Stepper("每周 \(rule.wrappedValue.n) 次", value: rule.n, in: 1...7)
            }
            if rule.wrappedValue.isOn {
                Picker("安排在", selection: rule.placement) {
                    ForEach(AddOnPlacement.allCases.filter { rule.wrappedValue.kind != .hiit || $0 != .restDayLow }) { Text($0.title).tag($0) }
                }
            }
        } header: {
            Label(rule.wrappedValue.kind.title, systemImage: rule.wrappedValue.kind.symbol)
        } footer: {
            if rule.wrappedValue.isOn {
                Text((rule.wrappedValue.frequency == .everyNDays ? "从实际最近一次做的日期算起。" : "") + PlanHints.text(.addOn(rule.wrappedValue.kind, low: rule.wrappedValue.placement == .restDayLow)))
            }
        }
    }

    private func save() {
        guard loaded, !TutorialCenter.isActive else { return }
        if s.mode == plan.rollingSettings.mode { plan.rollingSettings = s }
        try? context.save()
        WatchSync.shared.pushPlan(context: context)
    }
}


// MARK: - 计划页：附加项目的具体内容（动作、时长）

/// 有氧 / HIIT / 柔韧附加项目具体做什么、做多久；频率和安排在哪天在「安排」里设
/// 直接读写计划里的设置（不缓存副本）：在「安排」里开关项目、首页结束出行后回到这里立即是最新的，
/// 也不会用旧副本把别处的修改覆盖回去
struct PlanAddOnItemsSection: View {
    let plan: WorkoutPlan
    @Environment(\.modelContext) private var context

    var body: some View {
        Section {
            let current = plan.rollingSettings
            let on = [\RollingSettings.cardio, \RollingSettings.hiit, \RollingSettings.mobility].filter { current[keyPath: $0].isOn }
            if on.isEmpty {
                Text("没有附加项目。可在「安排」里打开有氧、HIIT 或柔韧。").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(on, id: \.self) { kp in
                let rule = Binding(get: { plan.rollingSettings[keyPath: kp] },
                                   set: { r in plan.updateRollingSettings(context: context) { $0[keyPath: kp] = r } })
                VStack(alignment: .leading, spacing: 6) {
                    Label("\(rule.wrappedValue.kind.title) · \(rule.wrappedValue.summary)", systemImage: rule.wrappedValue.kind.symbol)
                        .font(.subheadline.weight(.medium))
                    if CardioPick.applies(rule.wrappedValue.kind) {
                        LabeledContent("项目", value: "每次开始时选")
                    } else {
                        LabeledContent("动作") {
                            TextField(AddOnRule(kind: rule.wrappedValue.kind).effectiveExerciseName, text: rule.exerciseName)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    LabeledContent("时长") {
                        HStack {
                            TextField("自己定", value: rule.minutes, format: .number)
                                .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                            Text("分钟").foregroundStyle(.secondary)
                        }
                    }
                    Text(PlanHints.text(.addOn(rule.wrappedValue.kind, low: rule.wrappedValue.placement == .restDayLow)))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .id(kp == on.first ? "plan.addOns" : "addOn.\(kp.hashValue)")
                .tourAnchor(kp == on.first ? "plan.addOns" : nil)
            }
        } header: {
            Text("附加项目")
        } footer: {
            Text("有氧、HIIT 不预设项目，开始时从最近做过的里选，每次可以不一样；柔韧动作不填就是拉伸。时长不填就每次自己填。多久做一次、放在哪天在「安排」里设。")
        }
    }
}

// MARK: - 计划页：出行

struct PlanTravelSection: View {
    let plan: WorkoutPlan
    @Environment(\.modelContext) private var context

    /// 直接读写计划里的出行（首页「结束出行」后这里立即更新）
    private var travel: Binding<[TravelRange]> {
        Binding(get: { plan.rollingSettings.travel },
                set: { list in plan.updateRollingSettings(context: context) { $0.travel = list.map(\.normalized) } })
    }

    var body: some View {
        Section {
            ForEach(travel) { $t in
                VStack(alignment: .leading) {
                    DatePicker("开始", selection: $t.start, displayedComponents: .date)
                    DatePicker("结束", selection: $t.end, in: t.start..., displayedComponents: .date)
                    HStack {
                        TextField("备注（可选）", text: $t.note)
                        Button(role: .destructive) {
                            let id = t.id
                            withAnimation { travel.wrappedValue.removeAll { $0.id == id } }
                        } label: {
                            Label("删除", systemImage: "trash").labelStyle(.iconOnly)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("删除这段出行")
                    }
                }
            }
            .onDelete { travel.wrappedValue.remove(atOffsets: $0) }
            Button {
                let start = Calendar.current.startOfDay(for: .now)
                travel.wrappedValue.append(TravelRange(start: start, end: start.adding(days: 2)))
            } label: { Label("添加出行", systemImage: "airplane").fullRowLabel() }
            .id("plan.travel")
            .tourAnchor("plan.travel")
        } header: { Text("出行") } footer: {
            Text("出行期间循环暂停、不占休息预算，首页显示「出行中」；可以记录出行训练，练了循环里的日子照常推进。点垃圾桶或左滑删除，删除后那几天按正常安排重新计算。")
        }
    }
}

extension WorkoutPlan {
    /// 改滚动计划设置的一部分并保存、同步手表（在最新的设置上改，不覆盖别处的修改）
    @MainActor
    func updateRollingSettings(context: ModelContext, _ change: (inout RollingSettings) -> Void) {
        guard !TutorialCenter.isActive else { return }
        var cur = rollingSettings
        change(&cur)
        guard cur != rollingSettings else { return }
        rollingSettings = cur
        try? context.save()
        WatchSync.shared.pushPlan(context: context)
    }
}

private extension View {
    /// 列表行里的按钮文字占满整行：引导的亮洞包住整行（不只是文字），点行里任何地方都算点到
    func fullRowLabel() -> some View {
        frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }
}
