import SwiftUI

/// 本周计划：今天高亮，休息日不可选
struct PlanListView: View {
    let store: WatchStore
    @State private var syncHint: String?

    private var today: Int { (Calendar.current.component(.weekday, from: .now) + 5) % 7 }
    private static let weekdayNames = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]

    var body: some View {
        Group {
            if let plan = store.plan {
                ScrollViewReader { proxy in
                    List {
                        if store.pendingSyncCount > 0 { Section { pendingBanner } }
                        if plan.cycle == true { Section { todaySection(plan) } header: { Text("今天") } }
                        Section {
                            if let quick = plan.quick, !quick.isEmpty {
                                NavigationLink { WatchQuickStartView(store: store, exercises: quick) } label: {
                                    Label(QuickTraining.prefix, systemImage: "bolt.fill").foregroundStyle(Color.brand)
                                }
                            }
                            outdoorLink
                        }
                        Section {
                            ForEach(plan.sortedDays) { day in
                                NavigationLink(value: day) { row(day, cycle: plan.cycle == true) }
                                    .disabled(day.isRest || day.exercises.isEmpty)
                                    .id(day.weekdayIndex)
                            }
                        } header: {
                            Text(plan.cycle == true ? plan.planTitle + " · 循环" : plan.planTitle).lineLimit(2)
                        }
                    }
                    .onAppear { if plan.cycle != true { proxy.scrollTo(today, anchor: .center) } }
                }
                .navigationDestination(for: WatchPlanDay.self) { day in
                    DayDetailView(store: store, day: day,
                                  isToday: plan.cycle == true ? day == plan.today : day.weekdayIndex == today)
                }
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        if store.pendingSyncCount > 0 { pendingBanner }
                        outdoorLink.buttonStyle(.bordered)
                        Image(systemName: "iphone.and.arrow.forward")
                            .font(.system(size: 34))
                            .foregroundStyle(Color.brand)
                        Text("请先在 iPhone 上生成训练计划并打开 App")
                            .font(.headline)
                            .multilineTextAlignment(.center)
                        Text("计划会自动同步到手表")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)
                }
            }
        }
        .navigationTitle("训练")
    }

    private var outdoorLink: some View {
        NavigationLink { WatchOutdoorStartView(store: store) } label: {
            Label(store.routes.isEmpty ? "户外" : "户外 · \(store.routes.count) 条路线", systemImage: "mountain.2.fill")
                .foregroundStyle(Color.brand)
        }
    }

    /// 有训练还没送达 iPhone 时的提示与"立即同步"按钮
    private var pendingBanner: some View {
        Button {
            let reachable = PhoneConnector.shared.syncNow()
            syncHint = reachable ? "正在同步…" : "请打开 iPhone 上的紫律，并让手表靠近 iPhone"
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Label("\(store.pendingSyncCount) 条训练待同步到 iPhone", systemImage: "arrow.triangle.2.circlepath")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.orange)
                Text(syncHint ?? "点按立即同步")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// 滚动计划：今天练什么（可直接开始），或休息 / 出行
    @ViewBuilder private func todaySection(_ plan: WatchPlanPayload) -> some View {
        if let t = plan.today, !t.exercises.isEmpty {
            NavigationLink(value: t) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(plan.todayLabel ?? t.title).font(.headline).lineLimit(2)
                    Text("\(t.exercises.count) 个动作 · 点按开始").font(.footnote).foregroundStyle(Color.brand)
                }
            }
        } else {
            Label(plan.todayLabel ?? "今天休息", systemImage: plan.todayLabel == "出行中" ? "airplane" : "bed.double.fill")
                .font(.headline)
                .foregroundStyle(.secondary)
        }
    }

    private func row(_ day: WatchPlanDay, cycle: Bool = false) -> some View {
        let isToday = !cycle && day.weekdayIndex == today
        return HStack(spacing: 8) {
            Text(cycle ? "D\(day.weekdayIndex + 1)" : Self.weekdayNames[min(6, max(0, day.weekdayIndex))])
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(isToday ? Color.black : (day.isRest ? Color.secondary : Color.primary))
                .frame(width: 36, height: 36)
                .background(isToday ? Color.brand : Color.white.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(day.isRest ? "休息日" : day.title)
                    .font(.headline)
                    .lineLimit(1)
                    .foregroundStyle(day.isRest ? .secondary : .primary)
                if !day.isRest {
                    Text(isToday ? "今天 · \(day.exercises.count) 个动作" : "\(day.exercises.count) 个动作")
                        .font(.footnote)
                        .foregroundStyle(isToday ? Color.brand : .secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// 某天的动作，开始训练
struct DayDetailView: View {
    let store: WatchStore
    let day: WatchPlanDay
    let isToday: Bool

    var body: some View {
        List {
            Section {
                Group {
                    if day.needsCardioPick {
                        // 有氧没预设项目：先选这次做什么
                        NavigationLink { WatchCardioPickView(store: store, day: day) } label: { startLabel }
                    } else {
                        Button { store.start(day: day) } label: { startLabel }
                    }
                }
                .listRowBackground(Color.brand.opacity(0.85).clipShape(RoundedRectangle(cornerRadius: 12)))
                .foregroundStyle(.black)
            } footer: {
                if !day.focus.isEmpty { Text(day.focus) }
            }
            Section("动作") {
                ForEach(day.exercises) { e in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.displayName).font(.headline)
                        Text(e.prescription).font(.footnote).foregroundStyle(.secondary)
                        if let last = lastText(e) {
                            Text("上次 " + last).font(.footnote).foregroundStyle(Color.brand)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .navigationTitle(isToday ? "今天" : day.title)
    }

    private var startLabel: some View {
        Label("开始训练", systemImage: "play.fill")
            .font(.headline)
            .frame(maxWidth: .infinity)
    }

    private func lastText(_ e: WatchPlanExercise) -> String? {
        guard let sets = store.plan?.previousSets[e.name], !sets.isEmpty else { return nil }
        let working = sets.filter { $0.kind != .warmup }
        return (working.isEmpty ? sets : working).prefix(3).map { $0.summary(e.recordType, unit: e.unit) }.joined(separator: " ")
    }
}

/// 这次做什么有氧：最近做过的在前（iPhone 按记录同步过来），选了就开始；运动类型按选中的项目
struct WatchCardioPickView: View {
    let store: WatchStore
    let day: WatchPlanDay

    var body: some View {
        let recent = store.plan?.cardioRecent ?? []
        let others = store.plan?.cardioOthers ?? []
        List {
            if !recent.isEmpty {
                Section("最近做过") { ForEach(recent) { row($0) } }
            }
            if !others.isEmpty {
                Section(recent.isEmpty ? "有氧" : "其他有氧") { ForEach(others) { row($0) } }
            }
            Section {
                Button { store.start(day: day) } label: {
                    Label("不指定，记为有氧", systemImage: "figure.mixed.cardio")
                }
            } footer: {
                Text("每次可以不一样。其他项目在 iPhone 上选。")
            }
        }
        .navigationTitle("做什么有氧")
    }

    private func row(_ e: WatchPlanExercise) -> some View {
        Button { store.start(day: day.choosing(e)) } label: {
            Text(e.displayName).font(.headline)
        }
    }
}
