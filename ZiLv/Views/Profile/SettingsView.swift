import SwiftUI
import SwiftData
import UserNotifications

/// 设置：各类设置的二级菜单
struct SettingsView: View {
    @Bindable var profile: UserProfile
    @AppStorage(CycleSettings.enabledKey) private var cycleEnabled = true
    @Environment(\.modelContext) private var context

    var body: some View {
        List {
            Section {
                NavigationLink { NotificationSettingsView(profile: profile) } label: {
                    Label("通知提醒", systemImage: "bell.badge")
                }
                .tourAnchor("settings.notify")
                NavigationLink { HealthSettingsView(profile: profile) } label: {
                    Label("Apple 健康", systemImage: "heart")
                }
                .tourAnchor("settings.health")
                NavigationLink { UnitsSettingsView() } label: {
                    Label("单位与营养标准", systemImage: "ruler")
                }
                .tourAnchor("settings.units")
                NavigationLink { TrainingSettingsView() } label: {
                    Label("训练", systemImage: "dumbbell")
                }
                NavigationLink { RingPaletteView() } label: {
                    LabeledContent {
                        Text(RingPalette.current.title)
                    } label: {
                        Label("日历圆环配色", systemImage: "circle.circle")
                    }
                }
                NavigationLink { AISettingsView() } label: {
                    Label("AI 设置", systemImage: "sparkles")
                }
                .tourAnchor("settings.ai")
            }

            if profile.sex == .female {
                Section {
                    Toggle(isOn: $cycleEnabled) {
                        Label("经期功能", systemImage: "drop")
                    }
                    .onChange(of: cycleEnabled) { Task { await CycleReminders.reschedule(context) } }
                } footer: {
                    Text("关闭后隐藏首页经期卡片和日历中的周期标签，停止经期提醒与「健康」经期同步；已记录的数据保留，重新开启即恢复。")
                }
            }

            Section {
                NavigationLink { StorageManagementView() } label: {
                    Label("存储管理", systemImage: "internaldrive")
                }
                .tourAnchor("settings.storage")
                NavigationLink { BackupView() } label: {
                    Label("备份与导出", systemImage: "externaldrive.badge.timemachine")
                }
                .tourAnchor("settings.backup")
            } footer: {
                Text("数据只保存在本机。")
            }

            Section {
                TutorialSettingsRows()
                NavigationLink { AboutView() } label: {
                    LabeledContent {
                        Text(AboutView.version)
                    } label: {
                        Label("关于紫律", systemImage: "info.circle")
                    }
                }
                .tourAnchor("settings.about")
            }
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .tourScreen("settings")
    }
}

// MARK: - Apple 健康

struct HealthSettingsView: View {
    @Bindable var profile: UserProfile
    @Environment(\.modelContext) private var context
    @Environment(HealthKitManager.self) private var health
    @AppStorage(ActivityEnergy.enabledKey) private var countsEveryday = true
    @AppStorage(WeightTrend.adaptiveKey) private var adaptiveTDEE = false
    @AppStorage(WatchWorkoutCoordinator.settingKey) private var watchFirst = true
    @State private var syncing = false
    @State private var syncResult: String?
    @State private var lastSync = UserDefaults.standard.object(forKey: HealthAutoSync.lastSyncKey) as? Date

    var body: some View {
        List {
        Section {
            Toggle("与\"健康\"自动同步", isOn: Binding(get: { health.autoSync }, set: { on in
                guard !TutorialCenter.isActive else { return }
                health.autoSync = on
                if on { Task { await HealthAutoSync.run(context: context, profile: profile, health: health) } }
            }))
            .tourAnchor("health.autoSync")
            Button {
                guard !TutorialCenter.isActive else { return }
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
            .tourAnchor("health.syncNow")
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
            Button("授权 / 检查\"健康\"权限") {
                guard !TutorialCenter.isActive else { return }
                Task { await health.requestAuthorization() }
            }
        } header: {
            Text("Apple 健康")
        } footer: {
            Text("写入：体能训练、活动能量、饮食热量与三大营养素、体重。读取：步数、活动能量、心率、身高体重、体脂率、其他设备的体能训练。如需修改权限，请到「设置 → 健康 → 数据访问与设备」。")
        }
        Section {
            Toggle(isOn: $watchFirst) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("在 iPhone 开始训练时同时启动手表")
                    Text("在 iPhone 上开始训练或户外记录时，自动打开 Apple Watch 上的紫律测量心率和活动能量。结束时优先采用手表的数据，「健康」里只保存手表记录的那一条。没有手表时照常按 iPhone 实时记录或估算。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .disabled(TutorialCenter.isActive)
        } header: {
            Text("Apple Watch")
        } footer: {
            Text("手表上的「有氧 / 户外」：室内 / 户外是项目的变体（跑步 · 室内 / 户外 / 越野，快走、骑行 · 室内 / 户外；徒步只有户外；游泳 · 泳池 / 开放水域），开始前选，默认上次选的，开始后一分钟内还能改。户外变体用 GPS 记录距离和轨迹，手表上有地图页；室内跑步 / 快走的距离由手表估算（标「估算」），结束时可改为跑步机上的实际里程，填了以你填的为准。椭圆机、划船机、动感单车等以计时为主，距离、阻力等在结束时选填。游泳和「体能训练」App 一样：泳池开始前填泳池长度（记住上次的），手表计趟数、距离、划水和泳姿，开防水锁；开放水域用 GPS。结束后显示趟数、泳姿、配速、SWOLF 并写入「健康」。计时类（有氧、平板支撑等）不打对钩，用正计时 / 倒计时完成：倒计时剩 1 分钟提示加时，加减时间随时可用；到点震动，超出的时间继续记，点「完成」才记入。计时在 iPhone 和手表之间同步（含加减时间）。")
        }
        }
        .navigationTitle("Apple 健康")
        .navigationBarTitleDisplayMode(.inline)
        .tourScreen("healthSettings")
    }
}

// MARK: - 单位与营养标准

struct UnitsSettingsView: View {
    @State private var stepTick = 0
    @Environment(\.modelContext) private var context
    @AppStorage(VolumeUnit.defaultsKey) private var volumeUnitRaw = VolumeUnit.ml.rawValue
    @AppStorage(HealthStandard.storageKey) private var standardRaw = HealthStandard.china.rawValue
    @AppStorage(AnalysisDisplay.showAllKey) private var showAllStandards = true
    @AppStorage(BarcodeUpdateChecker.autoKey) private var barcodeAutoCheck = false
    @Query private var profiles: [UserProfile]
    @State private var picking = false

    var body: some View {
        ScrollViewReader { proxy in
        List {
            Section {
                Picker("体重单位", selection: Binding(get: { WeightUnit.body }, set: { WeightUnit.setBody($0); pushWatch() })) {
                    ForEach(WeightUnit.allCases) { Text($0.title).tag($0) }
                }
                .tourAnchor("units.body")
                .id("units.body")
                Picker("训练重量单位", selection: Binding(get: { WeightUnit.training }, set: { WeightUnit.setTraining($0); pushWatch() })) {
                    ForEach(WeightUnit.allCases) { Text($0.title).tag($0) }
                }
                Picker("液体单位", selection: $volumeUnitRaw) {
                    ForEach(VolumeUnit.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .tourAnchor("units.volume")
                .id("units.volume")
            } footer: {
                Text("体重单位用于体重、目标体重、围度（磅对应英寸）和体重图表；训练重量单位用于所有动作，以及一次训练、每周的总容量。数据内部按公斤保存，切换不影响已有记录，手表同步。液体按所选单位录入和显示（1 fl oz = 29.57 mL），内部按毫升保存。")
            }
            Section {
                ForEach(WeightEquipmentGroup.allCases) { g in
                    Picker(g.title, selection: Binding(get: { WeightUnit.equipmentOverride(g) },
                                                       set: { WeightUnit.setEquipmentOverride($0, for: g); pushWatch() })) {
                        Text("跟随（\(WeightUnit.training.symbol)）").tag(WeightUnit?.none)
                        ForEach(WeightUnit.allCases) { Text($0.symbol).tag(WeightUnit?.some($0)) }
                    }
                    .tourAnchor(g == WeightEquipmentGroup.allCases.first ? "units.equipment" : nil)
                }
            } header: {
                Text("按器械")
            } footer: {
                Text("有的健身房哑铃是磅、杠铃片是公斤，可以按器械分别设置。自重动作的附加重量、弹力带等跟随训练单位。")
            }
            Section {
                let _ = stepTick
                ForEach(WeightEquipmentGroup.allCases.map(Optional.some) + [WeightEquipmentGroup?.none], id: \.self) { g in
                    let unit = g.flatMap(WeightUnit.equipmentOverride) ?? WeightUnit.training
                    Picker(g?.title ?? "其他（附加重量 / 弹力带）",
                           selection: Binding(get: { WeightStep.custom(g, unit) ?? 0 },
                                              set: { WeightStep.setCustom($0, g, unit); stepTick += 1; pushWatch() })) {
                        Text("自动（\(WeightStep.autoText(g, unit)) \(unit.symbol)）").tag(0.0)
                        ForEach(WeightStep.options.filter { $0 > 0 }, id: \.self) { v in
                            Text("\(v.formatted()) \(unit.symbol)").tag(v)
                        }
                    }
                    .tourAnchor(g == WeightEquipmentGroup.allCases.first ? "units.step" : nil)
                }
            } header: {
                Text("加减步长")
            } footer: {
                Text("训练中「＋ / −」每次加减的重量，按器械分开。自动：轻重量档位细、重重量档位粗；也可以按你健身房的实际档位改成固定值。按这类器械当前使用的单位设置。")
            }
            Section {
                let overrides = WeightUnit.exerciseOverrides.sorted { $0.key < $1.key }
                ForEach(overrides, id: \.key) { name, _ in
                    Picker(name, selection: Binding(get: { WeightUnit.exerciseOverride(name) ?? WeightUnit.forExercise(name) },
                                                    set: { WeightUnit.setExerciseOverride($0, for: name); pushWatch() })) {
                        ForEach(WeightUnit.allCases) { Text($0.symbol).tag($0) }
                    }
                    .swipeActions {
                        Button("恢复") { WeightUnit.setExerciseOverride(nil, for: name); pushWatch() }.tint(.orange)
                    }
                }
                if profiles.first != nil {
                    Button { picking = true } label: { Label("添加动作", systemImage: "plus") }
                        .id(AppendAnchor.add)
                        .tourAnchor("units.exercise")
                }
                if overrides.count > 1 {
                    Button("全部恢复默认", role: .destructive) {
                        guard !TutorialCenter.isActive else { return }
                        for (name, _) in overrides { WeightUnit.setExerciseOverride(nil, for: name) }
                        pushWatch()
                    }
                }
            } header: {
                Text("按动作")
            } footer: {
                Text("某台器械的配重片是磅等情况：训练时点动作表头的单位（或「⋯」菜单），或在计划 / 动作组的重量行切换 kg / lb，都会按动作记住并列在这里。优先级：动作 → 器械 → 训练单位。左滑恢复默认。")
            }
            Section {
                Picker("主标准", selection: $standardRaw) {
                    ForEach(HealthStandard.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .accessibilityIdentifier("settings.standard")
                Toggle("分析时显示全部标准", isOn: $showAllStandards)
                    .accessibilityIdentifier("settings.showAllStandards")
                NavigationLink { NutritionStandardsInfoView() } label: { Text("标准说明") }
            } header: {
                Text("营养标准")
            } footer: {
                Text("主标准用于每日营养目标、首页圆环、日历里的结论、教练摘要和“占目标的百分比”。打开「分析时显示全部标准」后，成分健康度、营养分析等卡片最上面按中国、美国、欧盟各一行列出结论（主标准排第一），点一行展开详情；营养素表同时列出三种参考值，占比仍按主标准算。")
            }
            Section {
                Toggle("每周自动检查条码更新", isOn: $barcodeAutoCheck)
                    .accessibilityIdentifier("settings.barcodeAutoCheck")
            } header: {
                Text("条码数据")
            } footer: {
                Text("打开后每周一次、只在 Wi‑Fi 下，把有条码的食物到 Open Food Facts 再查一遍（只发送条码号）。数值和你保存的不同时，食物库里标「来源数值待选」，进去逐项选择；你的数值不会被自动改掉。也可以在「管理食物库」右上角随时手动检查。")
            }
        }
        // 使用指南「数据与设置」：滚到要讲的那一行
        .onTourRequest("units.scroll.body") { proxy.scrollTo("units.body", anchor: .center) }
        .onTourRequest("units.scroll.volume") { proxy.scrollTo("units.volume", anchor: .center) }
        .onTourRequest("units.scroll.equipment") {
            proxy.scrollTo(WeightEquipmentGroup.allCases[0].id, anchor: .center)
        }
        .onTourRequest("units.scroll.step") {
            proxy.scrollTo(Optional(WeightEquipmentGroup.allCases[0]), anchor: .center)
        }
        .onTourRequest("units.scroll.exercise") { proxy.scrollTo(AppendAnchor.add, anchor: .center) }
        .sheet(isPresented: $picking) {
            if let profile = profiles.first {
                NavigationStack {
                    ExerciseLibraryView(profile: profile, onPick: { e in
                        // 新加的动作默认切到与当前相反的单位（加到这里通常就是为了改单位）
                        WeightUnit.setExerciseOverride(WeightUnit.forExercise(e.name).toggled, for: e.name)
                        pushWatch()
                        picking = false
                        // 按名称排序插在中间：滚到新加的这一行
                        proxy.scrollAfterAppend(to: e.name, anchor: .center)
                    })
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { picking = false } } }
                }
            }
        }
        }
        .navigationTitle("单位与营养标准")
        .navigationBarTitleDisplayMode(.inline)
        .tourScreen("units")
    }

    private func pushWatch() { WatchSync.shared.pushPlan(context: context) }
}

// MARK: - 通知提醒

/// 默认开启的提醒开关（UserDefaults 里没有值时视为开启）
enum NotifyPrefs {
    static let restKey = "notify_rest_timer"
    static let outdoorEventsKey = "notify_outdoor_events"
    static let outdoorOverdueKey = "notify_outdoor_overdue"

    static func isOn(_ key: String) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}

struct NotificationSettingsView: View {
    @Bindable var profile: UserProfile
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @AppStorage(ProteinPlan.reminderKey) private var proteinReminder = false
    @AppStorage(CycleSettings.enabledKey) private var cycleEnabled = true
    @AppStorage(NotifyPrefs.restKey) private var restOn = true
    @AppStorage(NotifyPrefs.outdoorEventsKey) private var outdoorEventsOn = true
    @AppStorage(NotifyPrefs.outdoorOverdueKey) private var outdoorOverdueOn = true
    @State private var status: UNAuthorizationStatus?
    @State private var refresh = 0

    var body: some View {
        ScrollViewReader { proxy in
        List {
            Section {
                LabeledContent("系统通知权限") {
                    Text(statusText).foregroundStyle(status == .denied ? .red : .secondary)
                }
                .tourAnchor("notify.permission")
                if status == .denied || status == .notDetermined {
                    Button(status == .denied ? "到系统设置里允许通知" : "允许通知") {
                        guard !TutorialCenter.isActive else { return }
                        if status == .denied {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                        } else {
                            Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]); refresh += 1 }
                        }
                    }
                }
            } footer: {
                Text("所有提醒都在本机排定，不经过服务器。")
            }

            Section {
                Toggle("蛋白质提醒", isOn: $proteinReminder)
                    .tourAnchor("notify.protein")
                    .onChange(of: proteinReminder) { _, on in
                        guard !TutorialCenter.isActive else { return }
                        Task {
                            if on { await requestPermission() }
                            await ProteinPlan.reschedule(context)
                        }
                    }
                if profile.effectiveDietMode == .timeRestricted {
                    Toggle("进食窗口开始 / 结束", isOn: Binding(get: { profile.fastingNotify }, set: { on in
                        guard !TutorialCenter.isActive else { return }
                        profile.fastingNotify = on
                        Task {
                            if on { await requestPermission() }
                            await FastingReminders.reschedule(context)
                        }
                    }))
                }
            } header: {
                Text("饮食")
            } footer: {
                Text("蛋白质：每餐建议约 \(Int(ProteinPlan.perMeal(weightKg: profile.weightKg))) g，当天到晚上 7:30 还差 15 g 以上时提醒。" + (profile.effectiveDietMode == .timeRestricted ? "进食窗口：\(profile.dietSettings.window.startText) 开始、\(profile.dietSettings.window.endText) 结束时各提醒一次。" : "选择限时进食（16:8 等）模式后，可以开启进食窗口提醒。"))
            }

            Section {
                Toggle("组间休息结束", isOn: $restOn)
                    .tourAnchor("notify.rest")
                    .id("notify.rest")
                    .onChange(of: restOn) { _, on in if !on { RestNotifier.schedule(at: nil) } }
            } header: {
                Text("训练")
            } footer: {
                Text("锁屏或切到其他 App 时，休息计时到点提醒开始下一组。")
            }

            Section {
                Toggle("路线提醒", isOn: $outdoorEventsOn)
                    .tourAnchor("notify.outdoor")
                    .id("notify.outdoor")
                Toggle("超时未结束提醒", isOn: $outdoorOverdueOn)
                    .onChange(of: outdoorOverdueOn) { _, on in if !on { SafetyCheckIn.cancelOverdue() } }
            } header: {
                Text("户外")
            } footer: {
                Text("路线提醒：锁屏时偏离路线、到达折返点和终点时通知。超时未结束：出发报备里设了预计结束时间，超过 30 分钟还没结束记录时提醒自己。")
            }

            if profile.sex == .female && cycleEnabled {
                CycleReminderSections()
            }
        }
        // 使用指南「Apple 健康与通知」：滚到要讲的那一行
        .onTourRequest("notify.scroll.rest") { proxy.scrollTo("notify.rest", anchor: .center) }
        .onTourRequest("notify.scroll.outdoor") { proxy.scrollTo("notify.outdoor", anchor: .center) }
        }
        .navigationTitle("通知提醒")
        .navigationBarTitleDisplayMode(.inline)
        .tourScreen("notifySettings")
        .task(id: refresh) {
            status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in refresh += 1 }
    }

    private var statusText: String {
        switch status {
        case .authorized, .ephemeral: "已允许"
        case .provisional: "静默推送"
        case .denied: "未允许"
        case .notDetermined: "未请求"
        default: "—"
        }
    }

    private func requestPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        refresh += 1
    }
}

/// 设置 → 单位与营养标准 → 标准说明：三种标准的完整名称与方法
struct NutritionStandardsInfoView: View {
    var body: some View {
        List {
            ForEach(HealthStandard.allCases) { s in
                Section {
                    Text(s.fullTitle)
                    Text(Self.scope(s)).font(.footnote).foregroundStyle(.secondary)
                    Text(s.method).font(.footnote).foregroundStyle(.secondary)
                    if s == .china { Text(ChinaLabelRules.settingsNote).font(.footnote).foregroundStyle(.secondary) }
                    Text(Self.additiveSource(s)).font(.footnote).foregroundStyle(.secondary)
                } header: {
                    Text(s.title)
                }
            }
            Section {
                Text("拍营养成分表时，只印了百分比的维生素、矿物质按标签本身的格式换算含量（中国营养素参考值 NRV、美国每日参考值 DV、欧盟参考摄入量 RI），与这里选的标准无关；换算后的分析按这里选的标准。")
                Text("超加工估计参考 NOVA 分类（Monteiro 等，2019）；添加糖参考 WHO 2015 游离糖指南；非糖甜味剂参考 WHO 2023 指南；致癌性分类参考国际癌症研究机构（IARC）专著。")
            } header: {
                Text("通用参考")
            }
        }
        .navigationTitle("标准说明")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// 每日参考摄入量、标签参考值、声称的出处（完整名称）
    static func scope(_ s: HealthStandard) -> String {
        switch s {
        case .china: return "每日参考摄入量：《中国居民膳食营养素参考摄入量（2023 版）》；标签参考值：\(ChinaNRV.fullName)营养素参考值（NRV）；营养声称：同一标准附录 C；供能比、餐次分配：《中国居民膳食指南（2022）》。"
        case .fda: return "每日参考摄入量：美国国家科学院膳食营养素参考摄入量（Dietary Reference Intakes, DRI）；标签参考值：每日参考值（Daily Value，21 CFR 101.9）；营养声称：21 CFR 101.54–101.62；供能比：美国膳食指南（Dietary Guidelines for Americans）。"
        case .eu: return "每日参考摄入量：欧洲食品安全局膳食参考值（EFSA Dietary Reference Values）；标签参考值：欧盟食品信息法规（Regulation (EU) No 1169/2011）附录 XIII 参考摄入量（Reference Intakes）；营养声称：欧盟食品营养与健康声称法规（Regulation (EC) No 1924/2006 on nutrition and health claims made on foods）附录；供能比：欧洲食品安全局膳食参考值。"
        }
    }

    static func additiveSource(_ s: HealthStandard) -> String {
        switch s {
        case .china: return "添加剂：GB 2760-2024《食品添加剂使用标准》；过敏原：GB 7718-2025《预包装食品标签通则》强制标示的 8 类致敏物质。"
        case .fda: return "添加剂：美国食品药品监督管理局（FDA）批准的食品添加剂、色素添加剂与公认安全物质（GRAS）；过敏原：美国规定的 9 类主要食物过敏原（含芝麻）。"
        case .eu: return "添加剂：欧盟食品添加剂法规（Regulation (EC) No 1333/2008 on food additives）的 E 编号许可清单；过敏原：欧盟食品信息法规（Regulation (EU) No 1169/2011 on the provision of food information to consumers）附录 II 的 14 类过敏原。"
        }
    }
}
