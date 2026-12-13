import SwiftUI
import SwiftData

// MARK: - 调整过去的日子 / 接入现在的进度
// 只写计划里的标记（休息、练了第 N 天、有氧、出差、从第 N 天继续），不生成运动记录。

/// 过去一天：选状态；有真实运动记录时列出来（只读）
struct PastDayRow: View {
    let date: Date
    let cycle: [PlanDay]
    @Binding var mark: PastDayMark
    /// 这天的运动记录（只读）
    var workouts: [String] = []
    /// 未标记时系统怎么判断的
    var hint: String? = nil
    var showsCardioToggle = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker(selection: $mark.state) {
                Text("未标记（让系统自动判断）").tag(PastDayMark.State.auto)
                Text("休息").tag(PastDayMark.State.rest)
                Section("练了循环里的") {
                    ForEach(cycle) { d in
                        Text("第 \(d.weekdayIndex + 1) 天 · \(d.title)").tag(PastDayMark.State.trained(d.id))
                    }
                }
                Text("只做了有氧").tag(PastDayMark.State.cardio)
                Text("练了别的（不算进循环）").tag(PastDayMark.State.extra)
                Text("出差").tag(PastDayMark.State.travel)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Weekday.names[Weekday.index(of: date)] + " · " + date.formatted(.dateTime.month(.defaultDigits).day()))
                        .font(.subheadline.weight(.semibold))
                    if mark.state == .auto, let hint {
                        Text(hint).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .pickerStyle(.menu)
            if !workouts.isEmpty {
                Label("记录：" + workouts.joined(separator: "、"), systemImage: "list.bullet.clipboard")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if showsCardioToggle, mark.state != .cardio, mark.state != .travel {
                Toggle("也做了有氧", isOn: $mark.cardio).font(.subheadline)
            }
        }
    }
}

/// 编辑草稿共用：从计划 + 记录算出预览
@MainActor
private struct ProgressDraft {
    static func workouts(on day: Date, records: [WorkoutRecord], sessions: [WorkoutSession]) -> [String] {
        let cal = Calendar.mondayFirst
        let r = records.filter { $0.category != .daily && cal.isDate($0.date, inSameDayAs: day) }.map(\.exerciseName)
        let s = sessions.filter { !$0.isActive && $0.doneSetCount > 0 && cal.isDate($0.startedAt, inSameDayAs: day) }.map(\.title)
        var seen = Set<String>()
        return (s + r).filter { seen.insert($0).inserted }
    }

    static func hint(_ d: ScheduledDay?, plan: WorkoutPlan) -> String? {
        guard let d else { return nil }
        switch d.status {
        case .rest(.explicit): return "系统判断：休息"
        case .rest: return "系统判断：自动算休息（占本周预算）"
        case .deferred: return "系统判断：顺延（预算已用完，循环不动）"
        case .extra: return "系统判断：有运动记录，不算进循环"
        case .travel: return "系统判断：出差"
        case .done: return "系统判断：" + RollingPlanner.label(d, plan: plan)
        default: return "系统判断：" + RollingPlanner.label(d, plan: plan)
        }
    }

    static func result(plan: WorkoutPlan, events: [CycleEvent], records: [WorkoutRecord], sessions: [WorkoutSession]) -> RollingResult {
        var input = RollingPlanner.input(plan: plan, records: records, sessions: sessions, today: .now)
        input.events = events
        return RollingScheduler.compute(input)
    }
}

/// 调整过去的日子：本周一到昨天（可加上周），每天标成休息 / 练了第 N 天 / 有氧 / 出差 / 未标记
struct PastDaysEditorView: View {
    let plan: WorkoutPlan
    @Query(sort: \WorkoutRecord.date) private var records: [WorkoutRecord]
    @Query(sort: \WorkoutSession.startedAt) private var sessions: [WorkoutSession]
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var includeLastWeek = false
    @State private var marks: [Date: PastDayMark] = [:]
    @State private var loaded = false

    private var days: [Date] {
        RollingEdits.pastDays(today: .now, includeLastWeek: includeLastWeek || Weekday.index(of: .now) == 0)
    }

    var body: some View {
        let cycle = plan.cycleDays
        let draft = RollingEdits.applying(marks, to: plan.cycleEvents)
        let r = ProgressDraft.result(plan: plan, events: draft, records: records, sessions: sessions)
        let cal = Calendar.mondayFirst
        let thisWeek = RollingEdits.weekStart(.now)
        NavigationStack {
            ScrollViewReader { proxy in
            Form {
                Section {
                    Toggle("也调整上周", isOn: $includeLastWeek)
                        .disabled(Weekday.index(of: .now) == 0)
                } footer: {
                    Text("标成「休息」会占用那一周的休息预算，默认休息日就会变成训练日；标成「练了第 N 天」会推进循环。只改计划里的标记，不会生成运动记录。")
                }
                ForEach([true, false], id: \.self) { current in
                    let list = days.filter { ($0 >= thisWeek) == current }
                    if !list.isEmpty {
                        Section(current ? "本周" : "上周") {
                            ForEach(list, id: \.self) { d in
                                PastDayRow(date: d, cycle: cycle, mark: binding(d),
                                           workouts: ProgressDraft.workouts(on: d, records: records, sessions: sessions),
                                           hint: ProgressDraft.hint(r.history.first { cal.isDate($0.date, inSameDayAs: d) }, plan: plan),
                                           showsCardioToggle: plan.rollingSettings.cardio.isOn)
                                .tourAnchor(current && Weekday.index(of: d) == TourDemo.rollingMarkWeekday() ? "past.mark" : nil)
                            }
                        }
                    }
                }
                Section {
                    LabeledContent("今天", value: RollingPlanner.label(r.today, plan: plan))
                    WeekPreviewRows(plan: plan, days: Array(r.projection.dropFirst().prefix(6)))
                        .id("past.preview")
                        .tourAnchor("past.preview")
                } header: { Text("调整后") } footer: {
                    Text(plan.rollingSettings.mode == .fixedDays
                         ? "固定训练日模式不按休息预算。"
                         : "本周休息：已用 \(r.restUsedThisWeek) / \(r.restBudget) 天")
                }
            }
            .onTourRequest("past.demoRest") {
                if let d = days.first(where: { $0 >= thisWeek && Weekday.index(of: $0) == TourDemo.rollingMarkWeekday() }) {
                    marks[d] = PastDayMark(state: .rest)
                }
                // 下一步看「调整后」：顺带滚过去（紧跟 .tap 的步骤不能再发请求）
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    proxy.scrollTo("past.preview", anchor: .bottom)
                }
            }
            }
            .navigationTitle("调整过去的日子")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.tourAnchor("past.cancel") }
                ToolbarItem(placement: .confirmationAction) { Button("保存") { save() }.bold().tourAnchor("past.save") }
            }
            .onAppear { load() }
            .onChange(of: includeLastWeek) { load() }
        }
        .tourScreen("pastDays")
    }

    private func binding(_ d: Date) -> Binding<PastDayMark> {
        Binding(get: { marks[d] ?? RollingEdits.mark(on: d, events: plan.cycleEvents) }, set: { marks[d] = $0 })
    }

    private func load() {
        for d in days where marks[d] == nil { marks[d] = RollingEdits.mark(on: d, events: plan.cycleEvents) }
        loaded = true
    }

    private func save() {
        guard !TutorialCenter.isActive else { return }
        plan.cycleEvents = RollingEdits.applying(marks, to: plan.cycleEvents)
        try? context.save()
        WatchSync.shared.pushPlan(context: context)
        dismiss()
    }
}

/// 接入现在的进度：新建 / 改为滚动后，告诉计划现在练到哪了（可跳过）
struct JoinProgressView: View {
    let plan: WorkoutPlan
    @Query(sort: \WorkoutRecord.date) private var records: [WorkoutRecord]
    @Query(sort: \WorkoutSession.startedAt) private var sessions: [WorkoutSession]
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    /// nil = 按下面的记录推算
    @State private var nextDay: UUID?
    @State private var marks: [Date: PastDayMark] = [:]
    /// 有氧上次哪天做的（nil = 不记得 / 按记录）
    @State private var lastCardio: Date?

    private var days: [Date] { RollingEdits.pastDays(today: .now, includeLastWeek: false) }

    var body: some View {
        let cycle = plan.cycleDays
        let draft = draftEvents()
        let r = ProgressDraft.result(plan: plan, events: draft, records: records, sessions: sessions)
        let computed = ProgressDraft.result(plan: plan, events: RollingEdits.join(base: plan.cycleEvents, marks: marks,
                                                                                  lastCardio: lastCardio, nextDay: nil),
                                            records: records, sessions: sessions)
        let cal = Calendar.mondayFirst
        let settings = plan.rollingSettings
        NavigationStack {
            ScrollViewReader { proxy in
            Form {
                Section {
                    Text("告诉紫律你现在练到哪了，计划从这里接上，不用从第 1 天重新开始。都可以跳过，之后在计划页「调整进度」里改。")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Section("下一次该练哪一天？") {
                    Picker("下一次", selection: $nextDay) {
                        Text("按下面的记录推算" + (computed.nextDayID.flatMap { id in cycle.first { $0.id == id } }.map { "（第 \($0.weekdayIndex + 1) 天 · \($0.title)）" } ?? ""))
                            .tag(UUID?.none)
                        ForEach(cycle) { d in Text("第 \(d.weekdayIndex + 1) 天 · \(d.title)").tag(UUID?.some(d.id)) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    .tourAnchor("join.next")
                }
                if settings.mode == .rolling {
                    Section {
                        if days.isEmpty {
                            Text("今天是周一，本周还没开始。").font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            restChips
                                .id("join.rest")
                                .tourAnchor("join.rest")
                        }
                    } header: { Text("本周已经休息过吗？哪天？") } footer: {
                        Text("每周休 \(settings.restBudget) 天。本周已经休过的话，默认休息日（\(settings.restWeekdays.sorted().map { Weekday.names[$0] }.joined(separator: "、")))就改为训练日。")
                    }
                }
                if !days.isEmpty {
                    Section {
                        ForEach(days, id: \.self) { d in
                            PastDayRow(date: d, cycle: cycle, mark: binding(d),
                                       workouts: ProgressDraft.workouts(on: d, records: records, sessions: sessions),
                                       hint: ProgressDraft.hint(r.history.first { cal.isDate($0.date, inSameDayAs: d) }, plan: plan))
                        }
                    } header: { Text("本周已经练了哪几天、练的是什么（可选）") } footer: {
                        Text("只记在计划里，不会生成运动记录。")
                    }
                }
                if settings.cardio.isOn && settings.cardio.frequency != .daily {
                    Section {
                        cardioChips
                    } header: { Text("有氧上次哪天做的？") } footer: {
                        Text(lastCardioFooter(computed))
                    }
                }
                Section {
                    WeekPreviewRows(plan: plan, days: r.projection)
                        .id("join.preview")
                        .tourAnchor("join.preview")
                } header: { Text("接上之后") } footer: {
                    if settings.mode == .rolling {
                        Text("本周休息：已用 \(r.restUsedThisWeek) / \(r.restBudget) 天")
                    }
                }
            }
            .onTourRequest("join.scroll.rest") { proxy.scrollTo("join.rest", anchor: .center) }
            .onTourRequest("join.scroll.preview") { proxy.scrollTo("join.preview", anchor: .bottom) }
            }
            .navigationTitle("接入现在的进度")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("跳过") { dismiss() }.tourAnchor("join.skip") }
                ToolbarItem(placement: .confirmationAction) { Button("完成") { save() }.bold().tourAnchor("join.save") }
            }
            .onAppear {
                for d in days where marks[d] == nil { marks[d] = RollingEdits.mark(on: d, events: plan.cycleEvents) }
                nextDay = plan.cycleEvents.last { $0.kind == .anchor && Calendar.current.isDateInToday($0.date) }?.dayID
            }
        }
        .tourScreen("joinProgress")
    }

    private var restChips: some View {
        HStack(spacing: 6) {
            ForEach(days, id: \.self) { d in
                let on = (marks[d]?.state ?? .auto) == .rest
                Button {
                    var m = marks[d] ?? PastDayMark()
                    m.state = on ? .auto : .rest
                    marks[d] = m
                } label: {
                    Text(String(Weekday.names[Weekday.index(of: d)].suffix(1)))
                        .font(.subheadline.bold())
                        .frame(maxWidth: 44, minHeight: 34)
                        .foregroundStyle(on ? Color.white : .primary)
                        .background(on ? Color.brand : Color(.tertiarySystemFill), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Weekday.names[Weekday.index(of: d)] + (on ? "，已休息" : ""))
            }
            Spacer(minLength: 0)
        }
    }

    /// 今天、昨天……6 天前
    private var cardioChips: some View {
        let today = Calendar.mondayFirst.startOfDay(for: .now)
        let options = (0..<7).map { today.adding(days: -$0) }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip("不记得", on: lastCardio == nil) { lastCardio = nil }
                ForEach(options, id: \.self) { d in
                    let i = options.firstIndex(of: d) ?? 0
                    chip(i == 0 ? "今天" : i == 1 ? "昨天" : Weekday.names[Weekday.index(of: d)], on: lastCardio == d) { lastCardio = d }
                }
            }
        }
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.caption.weight(.medium))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .foregroundStyle(on ? Color.white : Color.brand)
                .background(on ? Color.brand : Color.brand.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func lastCardioFooter(_ r: RollingResult) -> String {
        let base = "「\(plan.rollingSettings.cardio.summary)」从最近一次有氧算起。"
        if lastCardio == nil, let d = r.lastAddOn[.cardio] {
            return base + "记录里最近一次是 " + d.formatted(.dateTime.month(.defaultDigits).day()) + "。"
        }
        return base
    }

    private func binding(_ d: Date) -> Binding<PastDayMark> {
        Binding(get: { marks[d] ?? RollingEdits.mark(on: d, events: plan.cycleEvents) }, set: { marks[d] = $0 })
    }

    private func draftEvents() -> [CycleEvent] {
        RollingEdits.join(base: plan.cycleEvents, marks: marks, lastCardio: lastCardio, nextDay: nextDay)
    }

    private func save() {
        guard !TutorialCenter.isActive else { return }
        plan.cycleEvents = draftEvents()
        try? context.save()
        WatchSync.shared.pushPlan(context: context)
        dismiss()
    }
}
