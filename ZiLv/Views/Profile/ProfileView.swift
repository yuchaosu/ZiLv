import SwiftUI
import SwiftData
import Charts
import UserNotifications

struct ProfileView: View {
    @Bindable var profile: UserProfile
    @AppStorage(CycleSettings.enabledKey) private var cycleEnabled = true
    @AppStorage(WeightUnit.defaultsKey) private var weightUnitRaw = WeightUnit.kg.rawValue
    @AppStorage(VolumeUnit.defaultsKey) private var volumeUnitRaw = VolumeUnit.ml.rawValue
    @AppStorage(WeightTrend.adaptiveKey) private var adaptiveTDEE = false
    @AppStorage(ProteinPlan.reminderKey) private var proteinReminder = false
    @AppStorage(ActivityEnergy.enabledKey) private var countsEveryday = true
    @Query(sort: \FoodEntry.date) private var allFoods: [FoodEntry]
    @Query(sort: \WorkoutRecord.date) private var allWorkouts: [WorkoutRecord]

    /// 最近 28 天实测的日常消耗（数据不够时为 nil）
    private var measured: WeightTrend.Expenditure? {
        let since = Date.now.addingTimeInterval(-60 * 86400)
        return WeightTrend.expenditure(foods: allFoods.filter { $0.date > since }.map { ($0.date, $0.calories) },
                                       workouts: allWorkouts.filter { $0.date > since }.map { ($0.date, $0.calories) },
                                       weights: weights.map { ($0.date, $0.weightKg) })
    }
    @Environment(\.modelContext) private var context
    @Environment(HealthKitManager.self) private var health
    @Query(sort: \WeightRecord.date) private var weights: [WeightRecord]
    @State private var syncing = false
    @State private var syncResult: String?
    @State private var lastSync = UserDefaults.standard.object(forKey: HealthAutoSync.lastSyncKey) as? Date
    @State private var showEdit = false
    @State private var showWeight = false
    @AppStorage("exercise_goal_kcal") private var exerciseGoal: Double = 300
    @AppStorage(NutritionStandard.storageKey) private var standardRaw = NutritionStandard.both.rawValue

    var body: some View {
        let body = profile.body
        let targets = CalorieCalculator.targets(for: profile)
        NavigationStack {
            List {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(profile.name).font(.title2.bold())
                            Text("\(profile.sex.title) · \(profile.age) 岁 · \(Int(profile.heightCm)) cm · \(profile.weightKg.weightText)")
                                .font(.subheadline).foregroundStyle(.secondary)
                            Label(profile.goal.title, systemImage: profile.goal.symbol)
                                .font(.caption).foregroundStyle(Color.brand)
                        }
                        Spacer()
                        Button("编辑") { showEdit = true }
                    }
                }

                Section {
                    LabeledContent("BMI", value: String(format: "%.1f（%@）", body.bmi, body.bmiCategory))
                    LabeledContent("基础代谢 BMR", value: "\(Int(CalorieCalculator.bmr(body))) 千卡/天")
                    if let katch = CalorieCalculator.bmrKatchMcArdle(weightKg: profile.weightKg, bodyFatPercent: profile.bodyFatPercent) {
                        LabeledContent("按体脂率（Katch-McArdle）", value: "\(Int(katch)) 千卡/天")
                        LabeledContent("体脂率", value: String(format: "%.1f%%", profile.bodyFatPercent))
                    }
                    LabeledContent("日常消耗（不含运动）", value: "\(Int(CalorieCalculator.dailyBaseline(body, activity: profile.activity))) 千卡/天")
                    VStack(alignment: .leading, spacing: 4) {
                        LabeledContent("每日摄入目标", value: "\(Int(targets.calories)) 千卡")
                        Text(CalorieCalculator.explanation(for: profile))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    LabeledContent("蛋白 / 碳水 / 脂肪", value: "\(Int(targets.protein)) / \(Int(targets.carbs)) / \(Int(targets.fat)) g")
                    if profile.goal == .loseFat {
                        NavigationLink { DietModeSettingsView(profile: profile) } label: {
                            LabeledContent("饮食模式", value: profile.dietMode.title + (profile.dietHighProtein ? " + 高蛋白" : ""))
                        }
                        .accessibilityIdentifier("dietmode-link")
                    }
                    NumberField(title: "每日运动目标", value: $exerciseGoal, unit: "千卡", range: 50...3000)
                    if let e = measured {
                        LabeledContent("实测日常消耗", value: "\(Int(e.baseline)) 千卡/天")
                        Toggle("按实测校准每日目标", isOn: $adaptiveTDEE)
                            .onChange(of: adaptiveTDEE) { UserDefaults.standard.set(e.baseline, forKey: WeightTrend.adaptiveValueKey) }
                        Text("根据最近 \(e.loggedDays) 天的饮食记录和体重趋势（\(String(format: "%+.1f", WeightUnit.current.fromKg(e.trendChangeKg))) \(WeightUnit.current.symbol)）推算，已扣除运动消耗。记录越完整越准。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("身体指标")
                }

                Section {
                    if weights.count >= 2 {
                        let trend = WeightTrend.smoothed(weights.map { ($0.date, $0.weightKg) })
                        Chart {
                            ForEach(weights) { w in
                                PointMark(x: .value("日期", w.date), y: .value("体重", WeightUnit.current.fromKg(w.weightKg)))
                                    .symbolSize(18).foregroundStyle(Color.brand.opacity(0.45))
                            }
                            ForEach(trend, id: \.date) { p in
                                LineMark(x: .value("日期", p.date), y: .value("趋势", WeightUnit.current.fromKg(p.trend)))
                                    .interpolationMethod(.catmullRom).foregroundStyle(Color.brand).lineStyle(StrokeStyle(lineWidth: 2.5))
                            }
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(height: 180)
                        if let last = trend.last {
                            Text("趋势体重 \(last.trend.weightText)（平滑掉每天的水分波动，点是每次实际称重）")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        RuleMarkLegend(target: profile.targetWeightKg)
                    }
                    let fats = weights.filter { $0.bodyFatPercent > 0 }
                    if fats.count >= 2 {
                        Text("体脂率（%）").font(.caption).foregroundStyle(.secondary)
                        Chart(fats) { w in
                            LineMark(x: .value("日期", w.date), y: .value("体脂率", w.bodyFatPercent))
                                .interpolationMethod(.catmullRom)
                            PointMark(x: .value("日期", w.date), y: .value("体脂率", w.bodyFatPercent))
                                .symbolSize(20)
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .foregroundStyle(Color.orange)
                        .frame(height: 140)
                    }
                    ForEach(weights.reversed().prefix(10)) { w in
                        LabeledContent {
                            Text(w.weightKg.weightText + (w.bodyFatPercent > 0 ? String(format: " · 体脂 %.1f%%", w.bodyFatPercent) : ""))
                        } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(w.date.formatted(date: .abbreviated, time: .omitted))
                                if !w.sourceName.isEmpty { Text(w.sourceName).font(.caption2).foregroundStyle(.secondary) }
                            }
                        }
                    }
                    .onDelete { idx in
                        let recent = Array(weights.reversed().prefix(10))
                        for i in idx { RecordStore.deleteWeight(recent[i], context: context, health: health) }
                    }
                    Button { showWeight = true } label: { Label("记录体重", systemImage: "plus") }
                    NavigationLink { MeasurementsView() } label: { Label("围度与体态照片", systemImage: "ruler") }
                } header: {
                    Text("体重")
                }

                Section {
                    Toggle("与\"健康\"自动同步", isOn: Binding(get: { health.autoSync }, set: { on in
                        health.autoSync = on
                        if on { Task { await HealthAutoSync.run(context: context, profile: profile, health: health) } }
                    }))
                    Button {
                        Task {
                            syncing = true
                            await health.requestAuthorization()
                            let r = await HealthAutoSync.run(context: context, profile: profile, health: health, manual: true)
                            syncing = false
                            syncResult = r?.summary ?? "同步没有完成，请检查「健康」权限"
                            lastSync = UserDefaults.standard.object(forKey: HealthAutoSync.lastSyncKey) as? Date
                        }
                    } label: {
                        HStack {
                            Text("立即同步")
                            Spacer()
                            if syncing { ProgressView() }
                            else if let lastSync {
                                Text(lastSync.formatted(.relative(presentation: .named))).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .disabled(syncing)
                    if let syncResult { Text(syncResult).font(.footnote).foregroundStyle(.secondary) }
                    Toggle(isOn: $countsEveryday) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("日常活动计入预算")
                            Text(adaptiveTDEE
                                 ? "已按实测体重变化校准每日消耗，日常活动已包含在内，这个开关暂不起作用。"
                                 : "「健康」活动能量里，本 App 和其他设备记录的训练不重复计算；步行等日常活动超出「日常活动量」所含部分的，计入首页预算。")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .onChange(of: countsEveryday) { WatchSync.shared.pushToday() }
                    Button("授权 / 检查\"健康\"权限") { Task { await health.requestAuthorization() } }
                } header: {
                    Text("Apple 健康")
                } footer: {
                    Text("写入：体能训练、活动能量、饮食热量与三大营养素、体重。读取：步数、活动能量、心率、身高体重、体脂率、其他设备的体能训练。如需修改权限，请到「设置 → 健康 → 数据访问与设备」。")
                }

                Section {
                    Picker("饮食分析标准", selection: $standardRaw) {
                        ForEach(NutritionStandard.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                } footer: {
                    Text("中国：GB 28050 营养标签、中国居民膳食指南；美国：FDA 营养标签 %DV 与营养声称、美国膳食指南（DGA）。影响成品成分分析和日历中的饮食建议。")
                }

                if profile.sex == .female {
                    Section {
                        Toggle("经期功能", isOn: $cycleEnabled)
                            .onChange(of: cycleEnabled) { Task { await CycleReminders.reschedule(context) } }
                    } footer: {
                        Text("关闭后隐藏首页经期卡片和日历中的周期标签，停止经期提醒与「健康」经期同步；已记录的数据保留，重新开启即恢复。")
                    }
                }

                Section {
                    Toggle("蛋白质提醒", isOn: $proteinReminder)
                        .onChange(of: proteinReminder) { _, on in
                            Task {
                                if on { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
                                await ProteinPlan.reschedule(context)
                            }
                        }
                } footer: {
                    Text("每餐建议约 \(Int(ProteinPlan.perMeal(weightKg: profile.weightKg))) g 蛋白质（0.4 g/kg，饮食页各餐显示）。开启后，当天到晚上 7:30 还差 15 g 以上时提醒。")
                }

                Section {
                    Picker("重量单位", selection: $weightUnitRaw) {
                        ForEach(WeightUnit.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .onChange(of: weightUnitRaw) { WatchSync.shared.pushPlan(context: context) }
                    Picker("液体单位", selection: $volumeUnitRaw) {
                        ForEach(VolumeUnit.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                } footer: {
                    Text("训练重量和体重都按所选单位显示和输入，手表同步。数据内部按公斤保存，切换不影响已有记录。饮料、牛奶、油等液体按所选液体单位录入和显示（1 fl oz = 29.57 mL），内部按毫升保存。")
                }

                BarPathVideoSettingsSection()

                Section {
                    NavigationLink { RingPaletteView() } label: {
                        LabeledContent("日历圆环配色", value: RingPalette.current.title)
                    }
                }

                Section {
                    NavigationLink("AI 设置") { AISettingsView() }
                    NavigationLink("备份与导出") { BackupView() }
                    NavigationLink("缓存管理") { CacheSettingsView() }
                    NavigationLink("数据与图片来源") { ImageCreditsView() }
                } footer: {
                    Text("数据只保存在本机。")
                }
            }
            .navigationTitle("我的")
            .navigationBarTitleDisplayMode(.inline)
            .keyboardDoneButton()
            .sheet(isPresented: $showEdit) { ProfileEditView(profile: profile) }
            .sheet(isPresented: $showWeight) {
                WeightEntryView(initial: profile.weightKg) { kg, date in
                    RecordStore.addWeight(kg, date: date, profile: profile, context: context, health: health)
                }
                .presentationDetents([.medium])
            }
        }
    }
}

private struct RuleMarkLegend: View {
    let target: Double
    var body: some View {
        Text("目标体重 " + target.weightText).font(.caption).foregroundStyle(.secondary)
    }
}

struct ProfileEditView: View {
    @Bindable var profile: UserProfile
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ProfileDraft()
    @State private var pending: [ProfileDraft.Confirm] = []

    var body: some View {
        NavigationStack {
            Form {
                ProfileFormSections(draft: $draft)
                Section {
                    LabeledContent("自定义每日摄入") {
                        TextField("自动", value: $draft.customCalories.emptyWhenZero, format: .number)
                            .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                } footer: {
                    if draft.customCalories > 0 && draft.customCalories < draft.floor && !draft.vlcdActive {
                        Text("低于安全下限 \(Int(draft.floor)) 千卡，保存时需要确认，否则按下限计算。").foregroundStyle(.red)
                    } else {
                        Text("填 0 表示按目标自动计算。")
                    }
                }
            }
            .keyboardDoneButton()
            .modifier(ProfileSaveGate(draft: $draft, pending: $pending) { save() })
            .navigationTitle("编辑资料")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        pending = draft.pendingConfirmations
                        if pending.isEmpty { save() }
                    }
                }
            }
            .onAppear { draft = ProfileDraft(profile) }
        }
    }

    private func save() {
        // 速度降回安全范围、目标不再低于下限时，清除之前的确认，之后再提高会重新询问
        if draft.rateLevel == .ok { draft.rateConfirmedKg = 0 }
        if !draft.belowFloor { draft.floorOverride = false }
        draft.apply(to: profile)
        dismiss()
    }
}

struct WeightEntryView: View {
    /// 上一次的体重（公斤），只作为输入框的提示，不预填
    var initial: Double
    var onSave: (Double, Date) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now
    /// 按当前单位输入的新体重；空 = 还没填
    @State private var value: Double?
    @FocusState private var weightFocused: Bool

    private var unit: WeightUnit { .current }
    private var kg: Double? { value.map { unit.toKg($0) } }
    private var valid: Bool { kg.map { (30...200).contains($0) } ?? false }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("时间", selection: $date, in: ...Date.now)
                    LabeledContent("体重") {
                        HStack(spacing: 4) {
                            TextField(initial > 0 ? String(format: "%.1f", unit.fromKg(initial)) : unit.symbol,
                                      value: $value, format: .number.precision(.fractionLength(0...1)))
                                .keyboardType(.decimalPad).font(.title2.monospacedDigit())
                                .multilineTextAlignment(.trailing)
                                .focused($weightFocused)
                                .frame(maxWidth: 120)
                            Text(unit.symbol).foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    if let kg, !valid {
                        Text("\(String(format: "%.1f", unit.fromKg(kg))) \(unit.symbol) 不在合理范围内，请检查。")
                            .foregroundStyle(.red)
                    } else if initial > 0 {
                        Text("上次记录：\(String(format: "%.1f", unit.fromKg(initial))) \(unit.symbol)")
                    }
                }
            }
            .keyboardDoneButton()
            .onAppear { weightFocused = true }
            .navigationTitle("记录体重")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard let kg, valid else { return }
                        onSave(kg, date); dismiss()
                    }
                    .disabled(!valid)
                }
            }
        }
    }
}

struct AISettingsView: View {
    @AppStorage(AIProvider.defaultsKey) private var providerRaw = AIProvider.kimi.rawValue
    @AppStorage(FoodAIAnalyzer.regionDefaultsKey) private var region = KimiRegion.global.rawValue
    @AppStorage(FoodAIAnalyzer.effortKey) private var effort = ReasoningEffort.low.rawValue
    @AppStorage(AIProvider.customBaseKey) private var customBase = ""
    @AppStorage(AIProvider.customVisionKey) private var customVision = true
    @AppStorage(SuggestionOptimizer.enabledKey) private var optimizeSuggestions = false
    @State private var apiKey = ""
    @State private var model = ""
    @State private var platformModels: [String] = []
    @State private var saved = false
    @State private var checking = false
    @State private var checkResult: String?
    @State private var fetchingModels = false
    @State private var modelsError: String?

    private var provider: AIProvider { AIProvider(rawValue: providerRaw) ?? .kimi }
    private var selectedRegion: KimiRegion { KimiRegion(rawValue: region) ?? .global }
    private var trimmedKey: String { apiKey.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var modelChoices: [String] {
        var list = platformModels.isEmpty ? provider.presetModels : platformModels
        if !model.isEmpty, !list.contains(model) { list.insert(model, at: 0) }
        return list
    }

    var body: some View {
        Form {
            Section {
                Picker("服务商", selection: $providerRaw) {
                    ForEach(AIProvider.allCases) { Text($0.title).tag($0.rawValue) }
                }
                if provider == .kimi {
                    Picker("平台", selection: $region) {
                        ForEach(KimiRegion.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                }
                if provider == .custom {
                    TextField("接口地址，如 https://example.com/v1", text: $customBase)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Toggle("模型能看图（拍照识别）", isOn: $customVision)
                }
            } header: {
                Text("大模型服务")
            } footer: {
                Text(provider == .kimi ? "Kimi 的 Key 只能用于创建它的平台；点「验证」会自动选择。" : provider.note)
            }
            Section {
                SecureField(provider == .claude ? "sk-ant-…" : "sk-…", text: $apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("保存到钥匙串") {
                    KeychainStore.set(trimmedKey, for: provider.keyAccount)
                    saved = true
                }
                Button {
                    Task { await verify() }
                } label: {
                    HStack {
                        Text(provider == .kimi ? "验证 Key 并自动选择平台" : "验证 Key")
                        if checking { Spacer(); ProgressView() }
                    }
                }
                .disabled(trimmedKey.isEmpty || checking || (provider == .custom && customBase.isEmpty))
                if let checkResult {
                    Text(checkResult).font(.footnote).foregroundStyle(.secondary)
                }
                if !apiKey.isEmpty {
                    Button("删除 Key", role: .destructive) {
                        apiKey = ""
                        KeychainStore.set(nil, for: provider.keyAccount)
                    }
                }
                if let url = provider == .kimi ? selectedRegion.consoleURL : provider.consoleURL {
                    Link("去创建 API Key", destination: url)
                }
            } header: {
                Text("\(provider.shortName == "大模型" ? "" : provider.shortName + " ")API Key")
            } footer: {
                Text("照片、动作名称或统计数据会发送给\(provider.shortName)；每个服务商的 Key 分开保存在本机钥匙串。")
            }
            Section {
                if provider.allowsManualModel {
                    TextField(provider == .doubao ? "模型名或接入点 ID" : "模型名称", text: $model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                if !modelChoices.isEmpty {
                    Picker(provider.allowsManualModel ? "从列表选择" : "模型", selection: $model) {
                        ForEach(modelChoices, id: \.self) { Text($0).tag($0) }
                    }
                }
                Button {
                    Task { await fetchModels() }
                } label: {
                    HStack {
                        Text(platformModels.isEmpty ? "从平台获取模型列表" : "刷新模型列表")
                        if fetchingModels { Spacer(); ProgressView() }
                    }
                }
                .disabled(trimmedKey.isEmpty || fetchingModels)
                if let modelsError { Text(modelsError).font(.footnote).foregroundStyle(.red) }
            } header: {
                Text("模型")
            } footer: {
                if !provider.supportsVision {
                    Text("当前设置下拍照识别菜品不可用（模型不能看图）。")
                }
            }
            if provider == .kimi {
                Section {
                    Picker("思考强度", selection: $effort) {
                        ForEach(ReasoningEffort.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                } footer: {
                    Text("仅 Kimi K3 系列支持。")
                }
            }
            Section("本月用量") {
                let m = KimiUsage.thisMonth()
                LabeledContent("调用次数", value: "\(m.calls)")
                LabeledContent("输入 tokens", value: m.prompt.formatted())
                LabeledContent("输出 tokens", value: m.completion.formatted() + (m.reasoning > 0 ? "（思考 \(m.reasoning.formatted())）" : ""))
                NavigationLink("最近调用") { KimiUsageListView() }
            }
            Section {
                Toggle("用大模型优化建议", isOn: $optimizeSuggestions)
            } footer: {
                Text("开启后，日历的饮食、训练建议下方出现「用大模型优化建议」，点按时发送该时段的统计数据。")
            }
        }
        .navigationTitle("AI 设置")
        .alert("已保存", isPresented: $saved) { Button("好") {} }
        .onAppear(perform: loadProvider)
        .onChange(of: providerRaw) { loadProvider() }
        .onChange(of: model) { _, m in
            UserDefaults.standard.set(m.trimmingCharacters(in: .whitespaces), forKey: provider.modelKey)
        }
    }

    /// 切换服务商：读出它自己的 Key、模型和模型列表
    private func loadProvider() {
        apiKey = KeychainStore.get(provider.keyAccount) ?? ""
        platformModels = provider.savedModelList
        model = provider.savedModel
        checkResult = nil
        modelsError = nil
    }

    private func fetchModels() async {
        fetchingModels = true
        modelsError = nil
        defer { fetchingModels = false }
        do {
            platformModels = try await AIClient.listModels(provider: provider, apiKey: trimmedKey, region: selectedRegion, customBase: customBase)
            UserDefaults.standard.set(platformModels, forKey: provider.modelListKey)
            if platformModels.isEmpty { modelsError = "平台没有返回可用模型，可以使用备选列表。" }
            else if !platformModels.contains(model), !provider.allowsManualModel {
                model = platformModels.contains(provider.defaultModel) ? provider.defaultModel : platformModels[0]
            }
        } catch {
            modelsError = "获取失败：\(error.localizedDescription)" + (provider.presetModels.isEmpty ? "" : "（可以使用备选列表）")
        }
    }

    /// 验证 Key：Kimi 自动判断平台；其他服务商先请求模型列表，不支持列表时发一个最小的请求
    private func verify() async {
        let key = trimmedKey
        checking = true
        defer { checking = false }
        if provider == .kimi {
            if let r = await FoodAIAnalyzer.detectRegion(apiKey: key) {
                region = r.rawValue
                KeychainStore.set(key, for: provider.keyAccount)
                checkResult = "Key 有效（\(r.title)），已保存。"
                platformModels = provider.savedModelList
            } else {
                checkResult = "验证没有通过，请检查 Key 和网络。"
            }
            return
        }
        do {
            let models = try await AIClient.listModels(provider: provider, apiKey: key, customBase: customBase)
            KeychainStore.set(key, for: provider.keyAccount)
            platformModels = models
            UserDefaults.standard.set(models, forKey: provider.modelListKey)
            checkResult = "Key 有效，已保存；平台可用模型 \(models.count) 个。"
        } catch FoodAIError.http(let code, let msg) where code == 401 || code == 403 {
            checkResult = "Key 无效（HTTP \(code)）：\(msg)"
        } catch {
            // 部分平台没有模型列表接口：用当前模型发一个最小请求
            KeychainStore.set(key, for: provider.keyAccount)
            do {
                _ = try await AIClient.completeJSON(system: "只输出 JSON。", user: "回复 {\"ok\": true}", feature: "验证")
                checkResult = "Key 和模型 \(model) 可用，已保存。"
            } catch {
                checkResult = "验证没有通过：\(error.localizedDescription)"
            }
        }
    }
}

/// 最近的大模型调用明细
struct KimiUsageListView: View {
    @State private var records = KimiUsage.records

    var body: some View {
        List {
            if records.isEmpty {
                Text("还没有调用记录").foregroundStyle(.secondary)
            }
            ForEach(records) { r in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(r.feature).font(.subheadline.bold())
                        Spacer()
                        Text(r.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                    }
                    Text("\(r.providerName) · \(r.model)\(r.effort.map { " · 思考 \($0)" } ?? "") · \(String(format: "%.1f", r.seconds)) 秒")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("输入 \(r.promptTokens) · 输出 \(r.completionTokens)（思考 \(r.reasoningTokens)）· 合计 \(r.totalTokens)")
                        .font(.caption.monospacedDigit())
                }
            }
        }
        .navigationTitle("最近调用")
        .toolbar {
            if !records.isEmpty {
                Button("清空", role: .destructive) { KimiUsage.clear(); records = [] }
            }
        }
    }
}
