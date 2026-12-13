import SwiftUI
import SwiftData
import UserNotifications

/// 「饮食模式」：推荐、选择模式、每种模式的设置
struct DietModeSettingsView: View {
    @Bindable var profile: UserProfile
    @Environment(\.modelContext) private var context
    @State private var precheckFor: DietMode?
    @State private var showVLCD = false
    @State private var showRecommend = false

    var body: some View {
        let mode = profile.dietMode
        let today = DietPlanner.day(for: profile, on: .now)
        ScrollViewReader { proxy in
        List {
            if profile.goal != .loseFat {
                Section {
                    Label("饮食模式在健身目的为「减脂」时生效。当前目的：\(profile.goal.title)。", systemImage: "info.circle")
                        .font(.subheadline)
                }
            }
            Section {
                // 智能建议（饮食模式）放在推荐里
                ForEach(CoachAdvice.lines(for: .dietMode)) { CoachLineView(line: $0, font: .subheadline) }
                Button { showRecommend = true } label: {
                    Label(profile.dietQuizData == nil ? "回答几个问题，帮我推荐" : "查看推荐 / 重新回答", systemImage: "sparkles")
                }
                .tourAnchor("dietMode.recommend")
                .id("dietMode.recommend")
            } footer: {
                Text("按年龄、风险、减重目标和坚持难度排序，仅供参考，不构成医疗建议。")
            }

            Section {
                ForEach(DietMode.allCases) { m in
                    HStack {
                        Button { choose(m) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: m.symbol).frame(width: 24).foregroundStyle(m == .vlcd ? .red : Color.brand)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.title).foregroundStyle(.primary)
                                    Text(m.summary).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if m == mode { Image(systemName: "checkmark").foregroundStyle(Color.brand) }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        NavigationLink { DietModeInfoView(mode: m) } label: { EmptyView() }
                            .frame(width: 20)
                    }
                    .accessibilityIdentifier("dietmode-\(m.rawValue)")
                    .tourAnchor(m == DietMode.allCases.first ? "dietMode.list" : m == .vlcd ? "dietMode.vlcd" : nil)
                }
            } header: {
                Text("饮食模式")
            } footer: {
                Text("点右侧箭头查看说明和证据。各种方式在热量相同的情况下减脂效果相近，选能坚持的。")
            }

            modeSettings(mode)

            Section {
                Toggle("高蛋白", isOn: $profile.dietHighProtein)
                    // 使用指南：滚到这里时上面最后一行就是液断
                    .id("dietMode.protein")
                if profile.dietHighProtein || mode == .highProtein {
                    Stepper(value: $profile.dietProteinPerKg, in: 1.6...2.2, step: 0.1) {
                        LabeledContent("蛋白质", value: String(format: "%.1f g/kg · %d g", profile.dietProteinPerKg,
                                                                Int(profile.dietProteinPerKg * profile.weightKg)))
                    }
                }
            } footer: {
                Text("可以与任何模式组合。肾病患者请先咨询医生。")
            }

            Section {
                LabeledContent("今天", value: today.kind.title)
                LabeledContent("热量", value: "\(Int(today.targets.calories)) 千卡")
                LabeledContent("蛋白 / 碳水 / 脂肪", value: "\(Int(today.targets.protein)) / \(Int(today.targets.carbs)) / \(Int(today.targets.fat)) g")
            } header: {
                Text("今天的目标")
            } footer: {
                Text("无论哪种模式：蛋白质吃够、每周 2–3 次力量训练，才能在减脂时保住肌肉。")
            }
        }
        .onTourRequest("dietMode.scroll.top") { withAnimation { proxy.scrollTo("dietMode.recommend", anchor: .center) } }
        .onTourRequest("dietMode.scroll.vlcd") {
            // 等推荐页收起再滚
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                withAnimation { proxy.scrollTo("dietMode.protein", anchor: .center) }
            }
        }
        // 只看液断警示：确认按钮在引导中不生效
        .onTourRequest("dietMode.openVLCD") { showVLCD = true }
        }
        .navigationTitle("饮食模式")
        .navigationBarTitleDisplayMode(.inline)
        .tourScreen("dietMode")
        .sheet(item: $precheckFor) { m in
            FastingPrecheckView(mode: m) {
                profile.fastingPrecheckDone = true
                apply(m)
            }
        }
        .fullScreenCover(isPresented: $showVLCD) {
            VLCDWarningView(profile: profile) { changed() }
        }
        .sheet(isPresented: $showRecommend) {
            NavigationStack {
                DietRecommendView(profile: profile) { m in
                    showRecommend = false
                    // 等推荐页关闭后再走开启流程（断食自查 / 液断警示）
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { choose(m) }
                }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { showRecommend = false }.tourAnchor("recommend.close") } }
            }
            .tourScreen("dietRecommend")
        }
        .onChange(of: profile.dietHighProtein) { changed() }
        .onChange(of: profile.dietProteinPerKg) { changed() }
    }

    /// 选择模式：液断走完整警示；断食类先做一次禁忌自查
    private func choose(_ m: DietMode) {
        guard !TutorialCenter.isActive, m != profile.dietMode else { return }
        if m == .vlcd { showVLCD = true; return }
        if m.isFasting && !profile.fastingPrecheckDone { precheckFor = m; return }
        apply(m)
    }

    private func apply(_ m: DietMode) {
        guard !TutorialCenter.isActive else { return }
        if profile.dietMode == .vlcd { VLCDPlan.stop(profile) }
        profile.dietMode = m
        if m == .alternateDay, profile.adfStartDate == nil { profile.adfStartDate = Date.now.startOfDay }
        changed()
    }

    private func changed() {
        Task {
            await FastingReminders.reschedule(context)
            WatchSync.shared.pushToday()
        }
    }

    @ViewBuilder
    private func modeSettings(_ mode: DietMode) -> some View {
        let inputs = DietPlanner.inputs(for: profile)
        switch mode {
        case .timeRestricted:
            Section {
                Picker("方案", selection: Binding(get: { profile.fastingSchedule }, set: { profile.fastingSchedule = $0; changed() })) {
                    ForEach(FastingSchedule.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                DatePicker("开饭时间", selection: Binding(get: {
                    Calendar.current.date(bySettingHour: profile.eatingWindowStartMin / 60, minute: profile.eatingWindowStartMin % 60, second: 0, of: .now)!
                }, set: { d in
                    let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                    profile.eatingWindowStartMin = (c.hour ?? 12) * 60 + (c.minute ?? 0)
                    changed()
                }), displayedComponents: .hourAndMinute)
                LabeledContent("进食窗口", value: "\(profile.dietSettings.window.startText) – \(profile.dietSettings.window.endText)")
                Toggle("窗口开始 / 结束时提醒", isOn: Binding(get: { profile.fastingNotify }, set: { on in
                    profile.fastingNotify = on
                    Task {
                        if on { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
                        await FastingReminders.reschedule(context)
                    }
                }))
            } header: {
                Text("限时进食")
            } footer: {
                Text("热量目标不变。窗口外记录饮食仍会照常保存，只给一个温和提示。")
            }
        case .fiveTwo:
            let low = DietPlanner.lowDayKcal(sex: profile.sex, maintenance: inputs.maintenance, byMaintenance: profile.lowDayByMaintenance)
            Section {
                HStack(spacing: 6) {
                    ForEach(0..<7, id: \.self) { i in
                        let on = profile.lowDayWeekdays.contains(i)
                        Button(Weekday.names[i].suffix(1)) { toggleLowDay(i) }
                            .font(.subheadline.bold())
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(on ? Color.brand : Color(.tertiarySystemFill), in: Circle())
                            .foregroundStyle(on ? .white : .primary)
                            .buttonStyle(.plain)
                    }
                }
                if !DietPlanner.validFiveTwoDays(profile.lowDayWeekdays) {
                    Text("请选 2 天，且不要相邻（周日和周一也算相邻）。").font(.caption).foregroundStyle(.orange)
                }
                lowDayBasisPicker
                daysSummary(low: low, normal: DietPlanner.day(profile.dietSettings, inputs, date: nextNormalDay()).targets.calories)
            } header: {
                Text("轻断食日")
            }
        case .alternateDay:
            let low = DietPlanner.lowDayKcal(sex: profile.sex, maintenance: inputs.maintenance, byMaintenance: profile.lowDayByMaintenance)
            Section {
                DatePicker("起始日（轻断食日）", selection: Binding(get: { profile.adfStartDate ?? .now }, set: { profile.adfStartDate = $0.startOfDay; changed() }),
                           displayedComponents: .date)
                lowDayBasisPicker
                daysSummary(low: low, normal: 2 * inputs.base.calories - low)
            } header: {
                Text("隔日断食")
            }
        case .lowCarb:
            Section {
                Stepper(value: $profile.lowCarbLimitG, in: 50...150, step: 10) {
                    LabeledContent("碳水上限", value: "\(Int(profile.lowCarbLimitG)) g")
                }
            } footer: {
                Text("实际目标取「上限」与「26% 热量」中较小的一个；蛋白质保持较高，脂肪补足。")
            }
        case .keto:
            Section {
                Stepper(value: $profile.ketoCarbLimitG, in: 20...50, step: 5) {
                    LabeledContent("每日净碳水", value: "\(Int(profile.ketoCarbLimitG)) g")
                }
            } footer: {
                Text("净碳水 = 碳水 − 膳食纤维。食物库里的碳水多为总碳水，记录时可适当放宽。痛风、肾病、孕期或使用降糖药者请先咨询医生。")
            }
        case .carbCycling:
            let tw = inputs.trainingWeekdays
            let k = DietPlanner.carbCycleKcal(T: inputs.base.calories, trainingDays: tw.count, floor: inputs.floor)
            Section {
                LabeledContent("训练日", value: tw.isEmpty ? "无" : tw.sorted().map { Weekday.names[$0] }.joined(separator: "、"))
                LabeledContent("高碳日（训练）", value: "\(Int(k.high)) 千卡")
                LabeledContent("低碳日（休息）", value: "\(Int(k.rest)) 千卡")
            } header: {
                Text("碳循环")
            } footer: {
                Text("训练日来自当前训练计划；没有计划时按「每周训练天数」估计。当天记录了力量训练也算训练日。每周总热量不变。")
            }
        case .mealReplacement:
            MealReplacementEditor(profile: profile)
        case .vlcd:
            Section {
                switch VLCDPlan.status(start: profile.vlcdStartDate, plannedWeeks: profile.vlcdPlannedWeeks) {
                case .active(let day, let total):
                    LabeledContent("进度", value: "第 \(day) / \(total) 天")
                default:
                    Text("未开始")
                }
                LabeledContent("每日热量", value: "\(Int(profile.vlcdKcal)) 千卡")
                NavigationLink("停止信号") { VLCDSymptomsView() }
                NavigationLink("复食指导") { RefeedGuideView() }
                Button("停止液断", role: .destructive) { VLCDPlan.stop(profile); changed() }
            } header: {
                Text("液断 / 极低热量")
            }
        case .plate211:
            Section {
                Text("在饮食页每餐下方会显示餐盘比例（蔬菜 : 蛋白质 : 主食），按食材自动估算。热量仍会统计，但不作为重点。")
                    .font(.footnote)
            }
        default:
            EmptyView()
        }
    }

    private var lowDayBasisPicker: some View {
        Picker("轻断食日热量", selection: $profile.lowDayByMaintenance) {
            Text(profile.sex == .female ? "固定 500 千卡" : "固定 600 千卡").tag(false)
            Text("维持量的 25%").tag(true)
        }
    }

    private func daysSummary(low: Double, normal: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent("轻断食日", value: "\(Int(low)) 千卡")
            LabeledContent("正常日", value: "\(Int(normal.rounded())) 千卡")
            Text("正常日目标已调高，让一周平均热量与设定的缺口一致。").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func nextNormalDay() -> Date {
        (0..<7).map { Date.now.adding(days: $0) }.first { !profile.lowDayWeekdays.contains(Weekday.index(of: $0)) } ?? .now
    }

    private func toggleLowDay(_ i: Int) {
        var d = profile.lowDayWeekdays
        if let k = d.firstIndex(of: i) { d.remove(at: k) } else {
            d.append(i)
            if d.count > 2 { d.removeFirst() }
        }
        profile.lowDayWeekdays = d.sorted()
        changed()
    }
}

/// 代餐：保存一种常用代餐，每天替代几餐
struct MealReplacementEditor: View {
    @Bindable var profile: UserProfile
    @State private var item = MealReplacement()

    var body: some View {
        Section {
            TextField("名称", text: $item.name)
            NumberField(title: "每份重量", value: $item.grams, unit: "g", range: 1...1000)
            NumberField(title: "热量", value: $item.calories, unit: "千卡", range: 1...1500)
            NumberField(title: "蛋白质", value: $item.protein, unit: "g", fractionDigits: 1, range: 0...200)
            NumberField(title: "碳水", value: $item.carbs, unit: "g", fractionDigits: 1, range: 0...300)
            NumberField(title: "脂肪", value: $item.fat, unit: "g", fractionDigits: 1, range: 0...150)
            Picker("每天替代", selection: $profile.mealReplacementCount) {
                Text("1 餐").tag(1)
                Text("2 餐").tag(2)
            }
            .pickerStyle(.segmented)
        } header: {
            Text("我的代餐")
        } footer: {
            Text("饮食页会出现「记一份代餐」按钮。建议选择蛋白质 ≥ 15 g、营养标签完整的产品；全天总热量不低于建议下限。")
        }
        .onAppear { item = profile.mealReplacement ?? MealReplacement() }
        .onChange(of: item) { _, v in profile.mealReplacement = v }
    }
}
