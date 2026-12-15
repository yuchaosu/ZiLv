import SwiftUI
import SwiftData

/// 「本次和计划不同，要更新计划吗？」：每处差异一行、一个勾选框（默认全选），按动作分组；
/// 比计划多的绿色、少的红色，只突出变了的部分。「更新计划（N 项）」只写回勾选的；「不更新」只对这一次
struct PlanDiffSheet: View {
    let dayTitle: String
    let items: [PlanDiffItem]
    var onDone: (Set<String>) -> Void
    @State private var selected: Set<String>

    init(dayTitle: String, items: [PlanDiffItem], onDone: @escaping (Set<String>) -> Void) {
        self.dayTitle = dayTitle
        self.items = items
        self.onDone = onDone
        _selected = State(initialValue: Set(items.map(\.id)))
    }

    /// 按动作分组（保持出现顺序）
    private var groups: [(key: String, title: String, items: [PlanDiffItem])] {
        var out: [(key: String, title: String, items: [PlanDiffItem])] = []
        for item in items {
            if let i = out.firstIndex(where: { $0.key == item.groupKey }) { out[i].items.append(item) }
            else { out.append((item.groupKey, item.groupTitle, [item])) }
        }
        return out
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("这次训练和计划「\(dayTitle)」不同。勾选的改动会写进计划，下次按新的安排；不更新只对这一次。")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(groups, id: \.key) { g in
                    Section(g.title) {
                        ForEach(g.items) { row($0) }
                    }
                }
            }
            .navigationTitle("要更新计划吗？")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    Button { onDone(selected) } label: {
                        Text("更新计划（\(selected.count) 项）").bold().frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(selected.isEmpty)
                    .accessibilityIdentifier("plan-diff-update")
                    Button { onDone([]) } label: { Text("不更新").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("plan-diff-skip")
                }
                .controlSize(.large)
                .padding()
                .background(.bar)
            }
        }
        .interactiveDismissDisabled()
    }

    private func row(_ item: PlanDiffItem) -> some View {
        let on = selected.contains(item.id)
        return Button {
            if on { selected.remove(item.id) } else { selected.insert(item.id) }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(on ? Color.brand : .secondary)
                Text(Self.attributed(item.segments)).font(.subheadline).foregroundStyle(.primary)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.text)
        .accessibilityValue(on ? "已勾选" : "未勾选")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("plan-diff-row")
    }

    static func color(_ t: PlanDiffTone) -> Color? {
        switch t {
        case .plain: return nil
        case .more: return .green
        case .less: return .red
        case .changed: return .orange
        }
    }

    static func attributed(_ segs: [PlanDiffSegment]) -> AttributedString {
        var out = AttributedString()
        for s in segs {
            var a = AttributedString(s.text)
            if let c = color(s.tone) {
                a.foregroundColor = c
                a.inlinePresentationIntent = .stronglyEmphasized
            }
            out += a
        }
        return out
    }
}

/// 首页：手表结束的（或没来得及处理的）按计划训练和计划不同 → 「上次训练和计划不同，要更新吗」，点开同一个弹窗
struct PlanDiffHomeCard: View {
    let plan: WorkoutPlan?
    @Query(filter: #Predicate<WorkoutSession> { $0.planDayID != nil && $0.endedAt != nil }, sort: \WorkoutSession.startedAt)
    private var sessions: [WorkoutSession]
    @Environment(\.modelContext) private var context
    @State private var open: PlanReview.Pending?

    var body: some View {
        if let p = PlanReview.latestPending(sessions: sessions, plan: plan) {
            Button { open = p } label: {
                Card {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.triangle.2.circlepath").font(.title3).foregroundStyle(Color.brand)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("上次训练和计划不同，要更新吗").font(.subheadline.weight(.semibold))
                            Text("\(p.day.title) · \(p.items.count) 处不同").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("plan-diff-card")
            .sheet(item: $open) { p in
                PlanDiffSheet(dayTitle: p.day.title, items: p.items) { sel in
                    open = nil
                    PlanReview.resolve(p, selected: sel, context: context)
                }
            }
        }
    }
}

/// 调试 / 界面测试（-debugScreen plandiff）：今天有一天固定内容的计划
enum PlanDiffDemo {
    static let planTitle = "对比计划示例"

    @MainActor
    static func install(_ context: ModelContext) {
        func ex(_ name: String, _ sets: [PlannedSet]) -> PlanExercise {
            var pe = PlanExercise(from: ExerciseLibrary.named(name)!)
            pe.setPlannedSets(sets)
            return pe
        }
        let today = Weekday.index(of: .now)
        let days = (0..<7).map { i in
            i == today
                ? PlanDay(weekdayIndex: i, title: "推拉", focus: "", isRest: false, exercises: [
                    ex("卧推", Array(repeating: PlannedSet(weightKg: 60, reps: 10), count: 2)),
                    ex("杠铃划船", [PlannedSet(weightKg: 50, reps: 10)]),
                ])
                : PlanDay(weekdayIndex: i, title: "休息日", focus: "", isRest: true, exercises: [])
        }
        let plan = WorkoutPlan(goal: .keepFit, title: planTitle, summary: "", days: days)
        context.insert(plan)
        PlanLibrary.activate(plan, in: context)
        try? context.save()
    }
}
