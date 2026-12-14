import SwiftUI
import SwiftData

/// 经期记录与阶段预测主页（由首页 push 进入，自身不包含 NavigationStack）
struct CycleHomeView: View {
    @Query(sort: \PeriodDay.date) private var stored: [PeriodDay]
    /// 使用指南「经期」：没有记录时显示的示例（不保存）
    @State private var tourRecords: [PeriodDay]?
    private var records: [PeriodDay] { (TourChapter.isRunning(TourChapter.cycleID) ? tourRecords : nil) ?? stored }
    @Environment(\.modelContext) private var context

    // 观察设置变化以便重新计算预测
    @AppStorage(CycleSettings.defaultCycleKey) private var defaultCycle = 28
    @AppStorage(CycleSettings.defaultPeriodKey) private var defaultPeriod = 5
    @AppStorage(CycleSettings.endedPeriodKey) private var endedPeriodStamp: Double = 0
    @AppStorage(CycleSettings.fixedCycleKey) private var fixedCycle = false

    @State private var month = Date.now
    @State private var editing: CycleEditTarget?
    @State private var showSettings = false
    @State private var importing = false
    @State private var message: String?
    @State private var errorMessage: String?

    init() {}

    private var predictor: CyclePredictor {
        CyclePredictor(flowDays: records.map { ($0.date, $0.flow) },
                       today: .now,
                       defaultCycleLength: (21...45).contains(defaultCycle) ? defaultCycle : 28,
                       defaultPeriodLength: (2...10).contains(defaultPeriod) ? defaultPeriod : 5,
                       endedPeriodStart: endedPeriodStamp > 0 ? Date(timeIntervalSince1970: endedPeriodStamp) : nil,
                       fixedCycleLength: fixedCycle ? ((21...45).contains(defaultCycle) ? defaultCycle : 28) : nil)
    }

    var body: some View {
        let p = predictor
        ScrollView {
            VStack(spacing: 16) {
                if p.isIrregular {
                    Label(CycleTips.irregularNote, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                }

                CycleTodayCard(predictor: p)
                    .tourAnchor("cycle.today")
                quickAction(p)
                    .tourAnchor("cycle.record")

                Card {
                    CycleMonthCalendar(predictor: p, records: records, month: $month) { day in
                        editing = CycleEditTarget(date: day)
                    }
                    Text("点选日期记录经量和症状").font(.caption2).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
                .tourAnchor("cycle.calendar")

                if let phase = p.phase(on: p.today) {
                    CycleTipsCard(phase: phase)
                }

                CycleStatsCard(predictor: p)

                Text(CycleTips.disclaimer)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("经期")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        Task { await importFromHealth() }
                    } label: {
                        Label("从「健康」导入", systemImage: "heart.text.square")
                    }
                    .disabled(importing)
                    Button {
                        showSettings = true
                    } label: {
                        Label("设置", systemImage: "gearshape")
                    }
                } label: {
                    if importing { ProgressView() } else { Image(systemName: "ellipsis.circle") }
                }
                .accessibilityLabel("更多")
                .tourAnchor("cycle.more")
            }
        }
        .sheet(item: $editing) { target in
            CycleDayEditor(date: target.date, info: p.info(on: target.date))
        }
        .sheet(isPresented: $showSettings) {
            CycleSettingsView(onImport: { Task { await importFromHealth() } })
        }
        .alert("导入完成", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好") { message = nil }
        } message: {
            Text(message ?? "")
        }
        .errorAlert($errorMessage)
        // 使用指南「经期」：没有记录时换成示例；打开今天的记录页
        .onTourRequest("cycle.demo") { if stored.isEmpty { tourRecords = TourDemo.periodDays() } }
        .onTourRequest("cycle.openDay") { editing = CycleEditTarget(date: Date.now.startOfDay) }
        .tourScreen("cycleHome")
    }

    @ViewBuilder private func quickAction(_ p: CyclePredictor) -> some View {
        if p.isPeriodOngoing {
            Button {
                guard !TutorialCenter.isActive else { return }
                CycleStore.endPeriod(p)
                Task { await CycleReminders.reschedule(context) }
            } label: {
                Label("月经结束", systemImage: "checkmark.circle")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.bordered)
            .tint(Color.cycleMenstrual)
        } else {
            Button {
                guard !TutorialCenter.isActive else { return }
                CycleStore.startPeriod(context)
            } label: {
                Label("月经来了", systemImage: "drop.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.cycleMenstrual)
        }
    }

    private func importFromHealth() async {
        // 引导中不读「健康」、不弹授权
        guard !TutorialCenter.isActive else { return }
        guard CycleHealthSync.shared.isAvailable else {
            errorMessage = "此设备不支持「健康」"
            return
        }
        importing = true
        let n = await CycleStore.importFromHealth(context)
        importing = false
        message = n > 0 ? "已从「健康」导入 \(n) 天的经期记录。" : "没有找到需要导入的新记录（或未授权读取经期数据）。"
    }
}

/// 设置：无历史记录时的默认周期/经期长度
struct CycleSettingsView: View {
    var onImport: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage(CycleSettings.defaultCycleKey) private var defaultCycle = 28
    @AppStorage(CycleSettings.defaultPeriodKey) private var defaultPeriod = 5
    @AppStorage(CycleSettings.fixedCycleKey) private var fixedCycle = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("周期长度 \(defaultCycle) 天", value: $defaultCycle, in: 21...45)
                    Toggle("固定周期长度", isOn: $fixedCycle)
                        .accessibilityIdentifier("cycle.fixedLength")
                    Stepper("经期长度 \(defaultPeriod) 天", value: $defaultPeriod, in: 2...10)
                } header: {
                    Text("周期")
                } footer: {
                    Text(fixedCycle
                         ? "一直按 \(defaultCycle) 天的周期预测下次月经和排卵日，不按记录自动计算。"
                         : "记录不足时按这里的天数预测。记录 2 次以上经期后，自动改用你最近 6 个周期的平均值；周期很固定时可以打开「固定周期长度」。")
                }

                Section {
                    Button {
                        dismiss()
                        onImport?()
                    } label: {
                        Label("从「健康」导入最近 12 个月", systemImage: "heart.text.square")
                    }
                } header: {
                    Text("Apple 健康")
                } footer: {
                    Text("开启「我的」中的自动同步后，记录的经量会写入「健康」的「月经」数据，修改或删除时同步更新。")
                }

                CycleReminderSections()

                Section("说明") {
                    Text("排卵日按「下次月经前 14 天」推算，易孕期为排卵日前 5 天至后 1 天。")
                    Text(CycleTips.disclaimer).foregroundStyle(.secondary)
                }
                .font(.footnote)
            }
            .navigationTitle("经期设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
    }
}

/// 经期 / 易孕期提醒设置（经期设置和「通知提醒」共用）
struct CycleReminderSections: View {
    @Environment(\.modelContext) private var context
    @AppStorage(CycleReminders.Kind.periodSoon.defaultsKey) private var remindSoon = true
    @AppStorage(CycleReminders.Kind.periodEnd.defaultsKey) private var remindEnd = true
    @AppStorage(CycleReminders.Kind.fertileStart.defaultsKey) private var remindFertileStart = false
    @AppStorage(CycleReminders.Kind.fertileEnd.defaultsKey) private var remindFertileEnd = false
    @AppStorage(CycleReminders.hourKey) private var remindHour = 8
    @AppStorage(CycleReminders.minuteKey) private var remindMinute = 0
    @State private var permissionDenied = false

    private var remindTime: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: remindHour, minute: remindMinute, second: 0, of: .now) ?? .now
        } set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            remindHour = c.hour ?? 8
            remindMinute = c.minute ?? 0
        }
    }

    private var reminderState: [Bool] { [remindSoon, remindEnd, remindFertileStart, remindFertileEnd] }

    private func remindersChanged() {
        Task {
            if reminderState.contains(true) { permissionDenied = !(await CycleReminders.requestPermission()) }
            await CycleReminders.reschedule(context)
        }
    }

    var body: some View {
        Group {
            Section {
                Toggle("经期前两天提醒带用品", isOn: $remindSoon)
                Toggle("经期结束日提醒", isOn: $remindEnd)
            } header: {
                Text("经期提醒")
            } footer: {
                Text("预测经期开始前两天提醒带卫生巾、棉条等；预测结束当天提醒不需要再带。")
            }
            Section {
                Toggle("易孕期开始提醒", isOn: $remindFertileStart)
                Toggle("易孕期结束提醒", isOn: $remindFertileEnd)
            } header: {
                Text("易孕期提醒")
            }
            Section {
                DatePicker("提醒时间", selection: remindTime, displayedComponents: .hourAndMinute)
                if permissionDenied {
                    Text("通知权限未开启，请在系统「设置 → 紫律 → 通知」中允许。")
                        .font(.footnote).foregroundStyle(.red)
                }
            } footer: {
                Text("按预测在本机排定通知，记录变化后自动更新。预测会有误差，仅作提醒。")
            }
        }
        .onChange(of: reminderState) { remindersChanged() }
        .onChange(of: remindHour) { remindersChanged() }
        .onChange(of: remindMinute) { remindersChanged() }
    }
}

#if DEBUG
enum CyclePreviewData {
    /// 内存数据库，含最近 4 次经期（周期约 28–31 天）
    @MainActor static func container() -> ModelContainer {
        let c = try! ModelContainer(for: PeriodDay.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        seed(c.mainContext)
        return c
    }

    @MainActor static func seed(_ context: ModelContext, today: Date = .now) {
        // 调试：`-cycleDemoShift N` 整体平移经期，查看首页经期提示的不同状态
        let shift = UserDefaults.standard.integer(forKey: "cycleDemoShift")
        let offsets = [-100, -71, -41, -12].map { $0 + shift }
        for (n, start) in offsets.enumerated() {
            for i in 0..<5 {
                let flow: FlowLevel = i == 0 ? .medium : i == 1 ? .heavy : i == 4 ? .light : .medium
                let d = PeriodDay(date: today.startOfDay.adding(days: start + i), flow: flow,
                                  symptoms: i == 0 ? ["痛经", "腰酸"] : [])
                context.insert(d)
            }
            if n == 2 { context.insert(PeriodDay(date: today.startOfDay.adding(days: start + 14), flow: .spotting)) }
        }
        try? context.save()
    }
}

#Preview("经期") {
    NavigationStack { CycleHomeView() }
        .modelContainer(CyclePreviewData.container())
}

#Preview("经期 深色") {
    NavigationStack { CycleHomeView() }
        .modelContainer(CyclePreviewData.container())
        .preferredColorScheme(.dark)
}
#endif
