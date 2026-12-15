import SwiftUI
import SwiftData
import Charts
import UserNotifications

struct ProfileView: View {
    @Bindable var profile: UserProfile
    @AppStorage(WeightTrend.adaptiveKey) private var adaptiveTDEE = false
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
    @State private var showEdit = false
    @State private var showWeight = false
    /// 使用指南「体重与身体数据」：没有体重记录时显示的示例（不保存）
    @State private var tourWeights: [WeightRecord]?
    @AppStorage("exercise_goal_kcal") private var exerciseGoal: Double = 300
    /// 使用指南「饮食模式」：不是减脂目的也显示入口
    @State private var tour = TutorialCenter.shared

    var body: some View {
        let body = profile.body
        let targets = CalorieCalculator.targets(for: profile)
        NavigationStack {
            ScrollViewReader { proxy in
            List {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(profile.name).font(.title2.bold())
                            Text("\(profile.sex.title) · \(profile.age) 岁 · \(Int(profile.heightCm)) cm · \(profile.weightKg.bodyWeightText)")
                                .font(.subheadline).foregroundStyle(.secondary)
                            Label(profile.goal.title, systemImage: profile.goal.symbol)
                                .font(.caption).foregroundStyle(Color.brand)
                        }
                        Spacer()
                        Button("编辑") { showEdit = true }
                            .tourAnchor("profile.edit")
                    }
                    .id("profile.edit")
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
                    LabeledContent("蛋白 / 碳水 / 脂肪", value: "\(Int(targets.protein)) / \(Int(targets.carbs)) / \(Int(targets.fat)) 克")
                    if profile.goal == .loseFat || tour.progress?.chapter == TourChapter.dietModeChapterID {
                        NavigationLink { DietModeSettingsView(profile: profile) } label: {
                            LabeledContent("饮食模式", value: profile.dietMode.title + (profile.dietHighProtein ? " + 高蛋白" : ""))
                        }
                        .accessibilityIdentifier("dietmode-link")
                        .tourAnchor("profile.dietMode")
                        .id("profile.dietMode")
                    }
                    NumberField(title: "每日运动目标", value: $exerciseGoal, unit: "千卡", range: 50...3000)
                    if let e = measured {
                        LabeledContent("实测日常消耗", value: "\(Int(e.baseline)) 千卡/天")
                        Toggle("按实测校准每日目标", isOn: $adaptiveTDEE)
                            .onChange(of: adaptiveTDEE) { UserDefaults.standard.set(e.baseline, forKey: WeightTrend.adaptiveValueKey) }
                        Text("根据最近 \(e.loggedDays) 天的饮食记录和体重趋势（\(String(format: "%+.1f", WeightUnit.body.fromKg(e.trendChangeKg))) \(WeightUnit.body.symbol)）推算，已扣除运动消耗。记录越完整越准。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("身体指标")
                }

                Section {
                    let recent = (TourChapter.isRunning(TourChapter.bodyDataID) ? tourWeights : nil)
                        ?? weights.filter { $0.date >= Date.now.addingTimeInterval(-90 * 86400) }
                    if recent.count >= 2 {
                        WeightFatChart(weights: recent, target: profile.targetWeightKg, height: 180)
                            .tourAnchor("profile.weightChart")
                            .id("profile.weightChart")
                    }
                    if let last = weights.last {
                        LabeledContent("最近一次", value: last.text
                                       + (last.bodyFatPercent > 0 ? String(format: " · 体脂 %.1f%%", last.bodyFatPercent) : ""))
                    }
                    NavigationLink { WeightDataView(profile: profile) } label: {
                        Label("体重 / 体脂数据", systemImage: "chart.xyaxis.line")
                    }
                    .tourAnchor("profile.weightData")
                    Button { showWeight = true } label: { Label("记录体重", systemImage: "plus") }
                        .tourAnchor("profile.weightAdd")
                        .id("profile.weightAdd")
                    NavigationLink { MeasurementsView() } label: { Label("围度与体态照片", systemImage: "ruler") }
                        .tourAnchor("profile.measurements")
                } header: {
                    Text("体重")
                }

                // 智能分析：一个按钮，结果写进首页、训练、日历等原有的建议框（带星光标记）
                CoachRunSection(profile: profile)
                Section {
                    NavigationLink { SettingsView(profile: profile) } label: {
                        Label("设置", systemImage: "gearshape")
                    }
                    .accessibilityIdentifier("settings-link")
                    .tourAnchor("profile.settings")
                    .id("profile.settings")
                }
            }
            // 使用指南：滚到「设置」
            .onTourRequest("profile.scroll.settings") { proxy.scrollTo("profile.settings", anchor: .center) }
            // 使用指南「体重与身体数据」：滚到体重；没有体重记录时换成示例（不保存）
            .onTourRequest("profile.scroll.weight") { proxy.scrollTo("profile.weightAdd", anchor: .center) }
            .onTourRequest("profile.weightDemo") {
                let since = Date.now.addingTimeInterval(-90 * 86400)
                if weights.filter({ $0.date >= since }).count < 2 { tourWeights = TourDemo.weights() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    proxy.scrollTo("profile.weightChart", anchor: .center)
                }
            }
            .onTourRequest("profile.scroll.dietMode") { proxy.scrollTo("profile.dietMode", anchor: .center) }
            .onTourRequest("profile.openEdit") { showEdit = true }
            .onTourRequest("profile.scroll.edit") { proxy.scrollTo("profile.edit", anchor: .center) }
            }
            .navigationTitle("我的")
            .navigationBarTitleDisplayMode(.inline)
            .tabRootChrome()
            .keyboardDoneButton()
            .sheet(isPresented: $showEdit) { ProfileEditView(profile: profile) }
            .sheet(isPresented: $showWeight) {
                WeightEntryView(initial: profile.weightKg) { a, date in
                    guard !TutorialCenter.isActive else { return }
                    RecordStore.addWeight(a.kg, entry: a, date: date, profile: profile, context: context, health: health)
                }
                .presentationDetents([.medium])
            }
        }
    }
}


struct ProfileEditView: View {
    @Bindable var profile: UserProfile
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ProfileDraft()
    @State private var pending: [ProfileDraft.Confirm] = []

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            Form {
                ProfileFormSections(draft: $draft)
                Section {
                    LabeledContent("自定义每日摄入") {
                        TextField("自动", value: $draft.customCalories.emptyWhenZero, format: .number)
                            .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                } footer: {
                    if draft.customCalories > 0 && draft.customCalories < draft.floor && !draft.vlcdActive {
                        Text("低于建议下限 \(Int(draft.floor)) 千卡，保存时需要确认，否则按下限计算。").foregroundStyle(.red)
                    } else {
                        Text("填 0 表示按目标自动计算。")
                    }
                }
            }
            .onAppear {
                draft = ProfileDraft(profile)
                // 使用指南「饮食模式」：示例填一个偏快的速度（只改这一页的草稿，取消就没了）
                if TourDemo.dietModeActive {
                    draft.goal = .loseFat
                    draft.weeklyRate = TourDemo.fastRateKg
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        proxy.scrollTo("profile.rate", anchor: .center)
                    }
                }
            }
            }
            .keyboardDoneButton()
            .modifier(ProfileSaveGate(draft: $draft, pending: $pending) { save() })
            .navigationTitle("编辑资料")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.tourAnchor("profileEdit.cancel") }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard !TutorialCenter.isActive else { return }
                        pending = draft.pendingConfirmations
                        if pending.isEmpty { save() }
                    }
                    .tourAnchor("profileEdit.save")
                }
            }
        }
        .tourScreen("profileEdit")
    }

    private func save() {
        guard !TutorialCenter.isActive else { return }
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
    /// 输入的数值 + 单位（原样保存，公斤精确换算）
    var onSave: (WeightAmount, Date) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now
    /// 按当前单位输入的新体重；空 = 还没填
    @State private var value: Double?
    @FocusState private var weightFocused: Bool

    private var unit: WeightUnit { .body }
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
                                .tourAnchor("weightEntry.field")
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
            // 引导中不弹键盘（会挡住气泡）
            .onAppear { if !TutorialCenter.isActive { weightFocused = true } }
            .navigationTitle("记录体重")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.tourAnchor("weightEntry.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard !TutorialCenter.isActive else { return }
                        guard let value, valid else { return }
                        onSave(unit.amount(value), date); dismiss()
                    }
                    .disabled(!valid)
                    .tourAnchor("weightEntry.save")
                }
            }
        }
        .tourScreen("weightEntry")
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
    /// 保存 / 删除 Key 后刷新「已配置」标记
    @State private var keyVersion = 0
    /// 使用指南：引导中选服务商、填 Key 都只在这一页里，不保存；同意页是示例
    @State private var tour = TutorialCenter.shared
    @State private var tourProvider = AIProvider.kimi.rawValue
    @State private var consentDemo: AIConsentRequest?
    @FocusState private var keyFocused: Bool

    private var inTour: Bool { tour.progress != nil }
    private var provider: AIProvider { AIProvider(rawValue: inTour ? tourProvider : providerRaw) ?? .kimi }
    private var selectedRegion: KimiRegion { KimiRegion(rawValue: region) ?? .global }
    private var trimmedKey: String { apiKey.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var modelChoices: [String] {
        var list = platformModels.isEmpty ? provider.presetModels : platformModels
        if !model.isEmpty, !list.contains(model) { list.insert(model, at: 0) }
        return list
    }

    var body: some View {
        ScrollViewReader { proxy in
        Form {
            Section {
                if inTour {
                    tourProviderRows
                } else {
                    Picker("服务商", selection: $providerRaw) {
                        ForEach(AIProvider.allCases) { p in
                            Text(p.title + (p.hasKey ? " ✓" : "")).tag(p.rawValue)
                        }
                    }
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
                VStack(alignment: .leading, spacing: 4) {
                    Text(provider == .kimi ? "Kimi 的 Key 只能用于创建它的平台；点「验证」会自动选择。" : provider.note)
                    let configured = AIProvider.configured.map(\.brandName)
                    Text(configured.isEmpty ? "还没有保存任何服务商的 Key。"
                         : "已配置（✓）：\(configured.joined(separator: "、"))。各服务商的 Key 分开保存，切换不会覆盖；这里选的服务商用于拍照识别等功能，智能建议可以单独选。")
                }
                .id(keyVersion)
            }
            Section {
                SecureField(provider == .claude ? "sk-ant-…" : "sk-…", text: $apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($keyFocused)
                    .tourAnchor("ai.key")
                Button("保存到钥匙串") {
                    guard !TutorialCenter.isActive else { return }
                    KeychainStore.set(trimmedKey, for: provider.keyAccount)
                    saved = true
                    keyVersion += 1
                }
                .tourAnchor("ai.saveKey")
                .id("ai.saveKey")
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
                        guard !TutorialCenter.isActive else { return }
                        KeychainStore.set(nil, for: provider.keyAccount)
                        keyVersion += 1
                    }
                }
                if let url = provider == .kimi ? selectedRegion.consoleURL : provider.consoleURL {
                    Link("去创建 API Key", destination: url)
                }
            } header: {
                Text("\(provider.shortName == "大模型" ? "" : provider.shortName + " ")API Key")
            } footer: {
                Text("第一次把照片、动作名称或统计数据发送给\(provider.shortName)前会先征求你的同意；每个服务商的 Key 分开保存在本机钥匙串。")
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
            AIConsentListSection()
            Section("本月用量") {
                let m = KimiUsage.thisMonth()
                LabeledContent("调用次数", value: "\(m.calls)")
                LabeledContent("输入 tokens", value: m.prompt.formatted())
                LabeledContent("输出 tokens", value: m.completion.formatted() + (m.reasoning > 0 ? "（思考 \(m.reasoning.formatted())）" : ""))
                NavigationLink("最近调用") { KimiUsageListView() }
            }
            // 智能建议（大模型教练）：自己选服务商（只列出已保存 Key 的），和拍照识别分开
            Section {
                CoachProviderPicker()
                NavigationLink { CoachView() } label: { Label("智能建议详情与教练记忆", systemImage: "wand.and.stars") }
            } header: {
                Text("智能建议")
            } footer: {
                Text("把训练、饮食、体重的统计摘要发给这里选的服务商，给出训练和饮食建议，并在本机记住长期规律。可选的是已保存 Key 的服务商。")
            }
            Section {
                Toggle("用大模型优化建议", isOn: $optimizeSuggestions)
            } footer: {
                Text("开启后，日历的饮食、训练建议下方出现「用大模型优化建议」，点按时发送该时段的统计数据。")
            }
        }
        .onTourRequest("ai.scroll.key") { proxy.scrollTo("ai.saveKey", anchor: .center) }
        .onTourRequest("ai.scroll.consents") {
            // 先收起键盘（会挡住下面的亮洞）
            keyFocused = false
            proxy.scrollTo("ai.consents", anchor: .center)
        }
        }
        .navigationTitle("AI 设置")
        .alert("已保存", isPresented: $saved) { Button("好") {} }
        .onAppear(perform: loadProvider)
        .onChange(of: providerRaw) { loadProvider() }
        .onChange(of: tourProvider) { loadProvider() }
        // 引导结束：换回真实的服务商和 Key
        .onChange(of: inTour) { loadProvider() }
        .onChange(of: model) { _, m in
            guard !TutorialCenter.isActive else { return }
            UserDefaults.standard.set(m.trimmingCharacters(in: .whitespaces), forKey: provider.modelKey)
        }
        .onChange(of: keyFocused) { _, f in if f { TourDemo.signal(TourDemo.aiKeyFocused) } }
        .onTourRequest("ai.openConsentDemo") { consentDemo = TourDemo.consentRequest }
        .sheet(item: $consentDemo) { r in
            AIConsentSheet(request: r) { _ in consentDemo = nil }
        }
        .tourScreen("aiSettings")
    }

    /// 引导中的服务商列表：直接列出来点（菜单弹出来会被引导的浮层挡住），只换这一页显示的服务商，不保存
    private var tourProviderRows: some View {
        VStack(spacing: 0) {
            ForEach(AIProvider.allCases) { p in
                Button {
                    tourProvider = p.rawValue
                    TourDemo.signal(TourDemo.aiProviderPicked)
                } label: {
                    HStack {
                        Text(p.title).foregroundStyle(.primary)
                        Spacer()
                        if p == provider { Image(systemName: "checkmark").foregroundStyle(Color.brand) }
                    }
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if p != AIProvider.allCases.last { Divider() }
            }
        }
        .tourAnchor("ai.provider")
    }

    /// 切换服务商：读出它自己的 Key、模型和模型列表
    private func loadProvider() {
        // 引导中不显示已存的 Key
        apiKey = inTour ? "" : KeychainStore.get(provider.keyAccount) ?? ""
        platformModels = provider.savedModelList
        model = provider.savedModel
        checkResult = nil
        modelsError = nil
    }

    private func fetchModels() async {
        guard !TutorialCenter.isActive else { return }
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
        guard !TutorialCenter.isActive else { return }
        let key = trimmedKey
        checking = true
        defer { checking = false; keyVersion += 1 }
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
                _ = try await AIClient.completeJSON(system: "只输出 JSON。", user: "回复 {\"ok\": true}", feature: "验证",
                                                category: .connectionCheck)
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
