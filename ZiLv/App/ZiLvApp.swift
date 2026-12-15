import SwiftUI
import SwiftData

@main
struct ZiLvApp: App {
    @State private var health = HealthKitManager.shared
    @Environment(\.scenePhase) private var scenePhase

    // 旧版本只有一个「重量单位」：体重 / 训练单位都从它初始化（只执行一次）
    init() {
        WeightUnit.migrateIfNeeded()
        HealthStandard.migrateIfNeeded()
        // 有氧时长提示可以换成智能建议
        CoachAdvice.installPlanHints()
        // 数字输入框获得焦点时全选已有的数
        NumberFieldSelectAll.install()
    }

    // 所有数据保存在本机 App 沙盒中的 SwiftData 数据库，不上云
    // （显式创建容器，以便手表同步在后台收到训练时也能写入）
    private let container: ModelContainer = {
        // 模型清单见 AppSchema（「初始化」按同一份清单删除）
        let schema = AppSchema.schema
        // 上次在「备份与导出」里选择了恢复：打开数据库之前替换
        BackupService.applyPendingRestoreIfNeeded()
        #if DEBUG
        // 界面测试：`-resetData YES` 每次从空数据开始（再配合 -seedDemo），避免测试之间互相影响
        if UserDefaults.standard.bool(forKey: "resetData") {
            for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: BackupService.defaultStore.path + suffix) }
        }
        #endif
        do { return try ModelContainer(for: schema) } catch { fatalError("无法打开数据库：\(error)") }
    }()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(health)
                // 日期、星期等统一按简体中文格式显示
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .task {
                    // 自制菜谱旧数据按份 → 按克（只执行一次）
                    RecipeBatch.migrateToGrams(container.mainContext)
                    // 动作库归类调整后，旧训练 / 计划里的（动作, 变体）改成新写法（只执行一次）
                    ExerciseRenames.migrateIfNeeded(container.mainContext)
                    // 旧版训练记录名是「力量日」「有氧」这类日子性质的：改成按实际项目的名称（只执行一次）
                    WorkoutTitles.migrateRecordNamesIfNeeded(container.mainContext)
                    WatchSync.shared.activate(container: container)
                    // 食物图片：记录 / 食材行按名称查找用户设的图片
                    FoodPhotoIndex.shared.attach(container)
                    PhoneSessionBridge.shared.container = container
                    // 内置食物库（含成分表导入的上千条）的搜索索引在后台建好，第一次打开选择食材不卡
                    Task.detached(priority: .utility) { await FoodSearch.prewarmBuiltIn() }
                    #if DEBUG
                    if UserDefaults.standard.bool(forKey: "watchLiveDemo") { WatchSync.shared.injectLiveDemo() }
                    #endif
                    #if DEBUG
                    await KimiSelfTest.runIfRequested()
                    #endif
                    // 智能建议：开启了「每周自动更新一次」且上次结果超过 7 天时发送一次
                    await CoachService.runIfDue(container.mainContext)
                }
        }
        .modelContainer(container)
        .onChange(of: scenePhase) { _, phase in
            // 回到前台时把最新计划和上次成绩推送到手表
            if phase == .active {
                // 上次训练结束时 App 被关掉等情况留下的锁屏实时活动
                let training = ((try? container.mainContext.fetchCount(
                    FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.endedAt == nil }))) ?? 0) > 0
                LiveActivityManager.endOrphans(trainingInProgress: training)
                WatchSync.shared.pushPlan(context: container.mainContext)
                // 预测会随时间和记录变化：每次回到前台重新排定经期提醒
                Task {
                    await CycleReminders.reschedule(container.mainContext)
                    await ProteinPlan.reschedule(container.mainContext)
                    // 饮食模式：液断到期自动退出、重排进食窗口提醒
                    await DietMaintenance.run(container.mainContext)
                    WatchSync.shared.pushToday()
                    // 设置里打开了「每周自动检查条码更新」：每周一次、只在 Wi‑Fi 下
                    await BarcodeUpdateChecker.runIfDue(container.mainContext)
                }
            }
        }
    }
}

struct RootView: View {
    @Query private var profiles: [UserProfile]
    @Environment(\.modelContext) private var context
    @State private var reset = AppResetCenter.shared

    var body: some View {
        Group {
            // 初始化：先换成进度页（收起所有引用旧记录的页面）再删除，完成后提示手动关闭权限，然后回到首次使用
            if reset.phase == .resetting {
                AppResetProgressView().task { await reset.run(context: context) }
            } else if reset.phase == .done {
                AppResetPermissionsView { reset.finish() }
            } else if let profile = profiles.first {
                MainTabView(profile: profile)
            } else {
                OnboardingView()
            }
        }
        #if DEBUG
        .onAppear {
            DemoData.seedIfRequested(context)
            if let p = profiles.first ?? (try? context.fetch(FetchDescriptor<UserProfile>()))?.first { DietDebug.apply(p) }
        }
        #endif
    }
}

struct MainTabView: View {
    @Bindable var profile: UserProfile
    @Environment(HealthKitManager.self) private var health
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var context
    // 调试时可用启动参数 `-startTab N` 直接打开某个标签
    @State private var tab = UserDefaults.standard.integer(forKey: "startTab")
    /// 点「首页」「饮食」标签的次数：每次点（切过来或再点一次）这两页都回到今天
    @State private var todayTaps = 0
    @State private var dietTaps = 0
    @State private var openedRoutes: [OutdoorRoute] = []
    /// 从其他 App 打开的路线文件：先预览、确认运动类型后再保存
    @State private var pendingImport: [ImportedRoute] = []
    @State private var openError: String?
    /// 手表开始训练时自动打开实时页（每场只自动打开一次）
    @State private var showWatchLive = false
    @State private var autoOpenedLiveUID: String?

    var body: some View {
        TabView(selection: Binding(get: { tab }, set: { new in
            if new == 0 { todayTaps += 1 }
            if new == 2 { dietTaps += 1 }
            tab = new
        })) {
            Tab("首页", systemImage: "house", value: 0) { TodayView(profile: profile, resetToToday: todayTaps) }
            Tab("日历", systemImage: "calendar", value: 1) { CalendarView(profile: profile) }
            Tab("饮食", systemImage: "fork.knife", value: 2) { DietView(profile: profile, resetToToday: dietTaps) }
            Tab("训练", systemImage: "figure.run", value: 3) { TrainingTabView(profile: profile) }
            Tab("我的", systemImage: "person.crop.circle", value: 4) { ProfileView(profile: profile) }
        }
        .watchSyncPrompt()
        // 「训练中」悬浮气泡：盖在所有页面（包括 sheet / 全屏页）上面的透明窗口
        .onAppear { TrainingBubbleWindow.install(container: context.container) }
        // 限时进食：窗口外记录饮食时的温和提醒
        .modifier(DietNoticeOverlay())
        // 第一次使用：建好资料后问要不要走引导气泡（盖住标签栏和导航栏）；指南内容有新版本时只走新步骤
        .modifier(TourHost(tab: $tab))
        // 在其他 App（AllTrails、两步路、Strava…）里分享 / 用「紫律」打开路线文件
        .onOpenURL { url in
            Task {
                do {
                    let parsed = try RouteImporter.load(url: url)
                    // 同一个文件 / 同一条轨迹导入过：跳过
                    let existing = ((try? context.fetch(FetchDescriptor<OutdoorRoute>())) ?? []).map(\.path)
                    let fresh = RouteDedupe.filterNew(parsed, existing: existing)
                    pendingImport = fresh.kept
                    if fresh.kept.isEmpty, fresh.skipped > 0 { openError = "已存在相同路线，已跳过。" }
                    tab = 3
                } catch {
                    openError = error.localizedDescription
                }
            }
        }
        .sheet(isPresented: Binding(get: { !openedRoutes.isEmpty || !pendingImport.isEmpty },
                                    set: { if !$0 { openedRoutes = []; pendingImport = [] } })) {
            NavigationStack {
                Group {
                    if openedRoutes.isEmpty {
                        RouteImportPreviewView(imported: pendingImport) { saved in
                            openedRoutes = saved
                            pendingImport = []
                        }
                    } else if openedRoutes.count == 1, let r = openedRoutes.first {
                        RouteDetailView(route: r, profile: profile)
                    } else {
                        OutdoorHomeView(profile: profile)
                    }
                }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(openedRoutes.isEmpty ? "取消" : "关闭") { openedRoutes = []; pendingImport = [] } } }
            }
        }
        .alert("无法导入路线", isPresented: Binding(get: { openError != nil }, set: { if !$0 { openError = nil } })) {
            Button("好") {}
        } message: { Text(openError ?? "") }
        .onChange(of: WatchSync.shared.liveFromWatch?.uid) { _, uid in
            guard let uid, uid != autoOpenedLiveUID, scenePhase == .active else { return }
            #if DEBUG
            if UserDefaults.standard.string(forKey: "debugScreen") != nil { return }   // 调试截图时不自动弹出
            #endif
            autoOpenedLiveUID = uid
            showWatchLive = true
        }
        .sheet(isPresented: $showWatchLive) { NavigationStack { WatchLiveSessionView() } }
        .task {
            #if DEBUG
            // 调试截图：`-skipHealthAuth YES` 跳过「健康」授权弹窗
            if UserDefaults.standard.bool(forKey: "skipHealthAuth") { return }
            #endif
            if !health.hasRequestedAuthorization { await health.requestAuthorization() }
            await health.refreshToday()
            await HealthAutoSync.run(context: context, profile: profile, health: health)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await health.refreshToday()
                    await HealthAutoSync.run(context: context, profile: profile, health: health)
                }
            }
        }
        #if DEBUG
        .modifier(DebugScreen(profile: profile))
        #endif
    }
}

#if DEBUG
#Preview("整个 App") {
    MainTabView(profile: PreviewData.profile)
        .modelContainer(PreviewData.container)
        .environment(HealthKitManager.shared)
}
#endif

#if DEBUG
/// 调试：启动参数 `-debugDietMode tre|52|keto|vlcd|carbcycle|plate211|replace` 直接设置饮食模式，便于截图
enum DietDebug {
    static func apply(_ p: UserProfile) {
        // `-debugQuiz YES`：预先填好推荐问卷（作息规律、每周练 3 次），直接看推荐结果
        if UserDefaults.standard.bool(forKey: "debugQuiz") {
            var q = DietQuiz()
            q.scheduleRegularity = 2; q.strengthPerWeek = 3; q.kgToLose = 6; q.weeks = 12
            p.dietQuizData = q.encoded()
        }
        guard let m = UserDefaults.standard.string(forKey: "debugDietMode") else { return }
        p.goal = .loseFat
        if p.weightKg <= p.targetWeightKg { p.targetWeightKg = p.weightKg - 6 }
        p.fastingPrecheckDone = true
        let now = Date.now
        switch m {
        case "tre":
            p.dietMode = .timeRestricted
            p.fastingSchedule = .h16
            // 让现在处于断食中：窗口在约 5 小时 40 分钟后开始
            let start = Calendar.current.dateComponents([.hour, .minute], from: now.addingTimeInterval(5 * 3600 + 40 * 60))
            p.eatingWindowStartMin = (start.hour ?? 12) * 60 + (start.minute ?? 0)
        case "52":
            p.dietMode = .fiveTwo
            let today = Weekday.index(of: now)
            p.lowDayWeekdays = [today, (today + 3) % 7].sorted()
        case "keto":
            p.dietMode = .keto
            p.ketoCarbLimitG = 30
        case "lowcarb": p.dietMode = .lowCarb
        case "carbcycle": p.dietMode = .carbCycling
        case "plate211": p.dietMode = .plate211
        case "replace":
            p.dietMode = .mealReplacement
            p.mealReplacement = MealReplacement(name: "代餐奶昔", grams: 50, calories: 210, protein: 22, carbs: 18, fat: 5)
        case "vlcd":
            p.dietMode = .vlcd
            p.vlcdStartDate = now.startOfDay.adding(days: -9)
            p.vlcdPlannedWeeks = 8
        default:
            p.dietMode = .standard
        }
        if UserDefaults.standard.bool(forKey: "debugHighProtein") { p.dietHighProtein = true }
    }
}

/// 调试：启动参数 `-debugScreen productHealth|session|library|recipe|food|cycle|label|restaurant|credits|palette|planday|plandiff|profile|aisettings|coach|coachmemory|coachtoday|coachprofile|coachsession|exerciseedit|outdoor|route|routeimport|outdoorsession|planner|cache|settings|notifications|about|copyright|weightdata|watchlive|dietmodes|dietrecommend|vlcdwarning|dietinfo|barpath|barpathfront|barpathdumbbell|barpathnew|barpathlevel|units|unitsession|rollingtoday|rollingplan|rollingtravel|rollingsettings|quickpick|quicksetup|quicksession|quickdone|myfoods|myproducts|ingredientform|unitsform|productform|builtinfood|picker|copyfood|entryproduct|entrydish|foodinfo|sourcecompare|rollingpast|rollingjoin|customplan|groups|groupedit|groupday|groupdayedit|groupsync|groupmode|groupsaveas|tutorial|whatsnew|reset|resetconfirm|resetdone`；`-debugScreen tour`（配 `-debugTourStep N`）/ `touroffer` 不在这里打开，由引导气泡自己处理（见 TutorialCenter.onLaunch）（restaurant 可配 `-debugRestaurant mcdonalds|popeyes|fiveguys|canes`） 直接打开某个界面，便于截图检查
private struct DebugScreen: ViewModifier {
    let profile: UserProfile
    @State private var screen = UserDefaults.standard.string(forKey: "debugScreen").flatMap { TutorialCenter.debugTourScreens.contains($0) ? nil : $0 }
    @Query private var sessions: [WorkoutSession]
    @Query(sort: \OutdoorRoute.createdAt, order: .reverse) private var outdoorRoutes: [OutdoorRoute]
    @Query private var recipes: [Recipe]
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<WorkoutPlan> { $0.isActive }) private var plans: [WorkoutPlan]

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: Binding(get: { screen != nil }, set: { if !$0 { screen = nil } })) {
            screenView
                // 调试页是直接全屏打开的，没有导航返回，左上角提供关闭按钮
                .overlay(alignment: .topLeading) {
                    // 截图时（-screenshotMode YES）不显示关闭按钮
                    if !UserDefaults.standard.bool(forKey: "screenshotMode") {
                        Button { screen = nil } label: {
                            Image(systemName: "xmark").font(.body.weight(.semibold))
                                .frame(width: 36, height: 36)
                                .background(.regularMaterial, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .padding(.leading, 16)
                        .accessibilityLabel("关闭调试页")
                    }
                }
        }
    }

    static func sampleSession() -> WorkoutSession {
        func ex(_ name: String, _ sets: [(Double, Int, Bool)], kind first: SetKind = .working) -> SessionExercise? {
            guard let e = ExerciseLibrary.named(name) else { return nil }
            var se = SessionExercise(exercise: e, sets: sets.enumerated().map { i, s in
                WorkoutSet(kind: i == 0 ? first : .working, weight: s.0, reps: s.1, done: s.2)
            })
            se.restSeconds = 120
            return se
        }
        let list = [ex("卧推", [(40, 10, true), (60, 8, true), (60, 8, true), (62.5, 6, false)], kind: .warmup),
                    ex("哑铃推举", [(16, 10, false), (16, 10, false), (16, 10, false)]),
                    ex("绳索下压", [(25, 12, false), (25, 12, false), (25, 12, false)])].compactMap { $0 }
        return WorkoutSession(title: "上肢推", exercises: list, startedAt: .now.addingTimeInterval(-18 * 60))
    }

    /// 混合单位示例（-debugScreen unitsession）：杠铃卧推按公斤，哑铃（按器械设为磅）按磅
    static func sampleMixedUnitSession() -> WorkoutSession {
        let lb = { (v: Double, reps: Int, done: Bool) -> WorkoutSet in
            var s = WorkoutSet(reps: reps, done: done); s.setWeight(v, in: .lb); return s
        }
        let bench = SessionExercise(exercise: ExerciseLibrary.named("卧推")!, sets: [
            WorkoutSet(weight: 60, reps: 8, done: true), WorkoutSet(weight: 60, reps: 8, done: true), WorkoutSet(weight: 62.5, reps: 6),
        ])
        let db = SessionExercise(exercise: ExerciseLibrary.named("哑铃推举")!, sets: [
            lb(40, 10, true), lb(45, 8, false), lb(45, 8, false),
        ])
        return WorkoutSession(title: "混合单位", exercises: [db, bench], startedAt: .now.addingTimeInterval(-15 * 60))
    }

    /// 单侧动作示例（-debugScreen unilateral）：保加利亚分腿蹲左右分开记录，部分组已完成
    static func sampleUnilateralSession() -> WorkoutSession {
        var bss = SessionExercise(exercise: ExerciseLibrary.named("保加利亚分腿蹲")!, sets: [
            WorkoutSet(weight: 12, reps: 10, done: true, rightReps: 10),
            WorkoutSet(weight: 12, reps: 10, done: true, rightReps: 8),
            WorkoutSet(weight: 12, reps: 10),
        ])
        bss.restSeconds = 90
        var row = SessionExercise(exercise: ExerciseLibrary.named("哑铃划船")!, sets: [
            WorkoutSet(weight: 24, reps: 10, done: true, rightWeight: 22, rightReps: 10), WorkoutSet(weight: 24, reps: 10),
        ])
        row.restSeconds = 90
        let squat = SessionExercise(exercise: ExerciseLibrary.named("深蹲")!, sets: [WorkoutSet(weight: 60, reps: 8, done: true)])
        return WorkoutSession(title: "C腿", exercises: [bss, row, squat], startedAt: .now.addingTimeInterval(-25 * 60))
    }

    /// 四种左右记录方式示例（-debugScreen sidemode-both / -dual / -dualsplit / -alt / -side）：每种一个动作，部分组已完成
    static func sampleSideModeSession(_ which: String) -> WorkoutSession {
        func ex(_ name: String, _ mode: SideMode, _ sets: [WorkoutSet]) -> SessionExercise {
            var e = SessionExercise(exercise: ExerciseLibrary.named(name)!, sets: sets)
            e.sideMode = mode
            e.restSeconds = 90
            return e
        }
        let list: [SessionExercise]
        switch which {
        case "dual":
            list = [ex("哑铃推举", .dual, [WorkoutSet(weight: 12.5, reps: 10, done: true), WorkoutSet(weight: 12.5, reps: 9, done: true),
                                           WorkoutSet(weight: 12.5, reps: 10)])]
        case "dualsplit":
            list = [ex("哑铃卧推", .dual, [WorkoutSet(weight: 20, reps: 10, done: true, rightWeight: 17.5), WorkoutSet(weight: 20, reps: 10)])]
        case "alt":
            var e = ex("二头弯举", .alternating, [WorkoutSet(weight: 10, reps: 12, done: true, rightReps: 11), WorkoutSet(weight: 10, reps: 12),
                                                 WorkoutSet(weight: 10, reps: 12)])
            e.variant = "交替"
            list = [e]
        case "side":
            var half = WorkoutSet(weight: 7.5, reps: 12); half.leftDone = true
            list = [ex("绳索侧平举", .sideBySide, [WorkoutSet(weight: 7.5, reps: 12, done: true, rightReps: 11), half, WorkoutSet(weight: 7.5, reps: 12)])]
        default:
            list = [ex("卧推", .bilateral, [WorkoutSet(weight: 60, reps: 8, done: true), WorkoutSet(weight: 60, reps: 8)])]
        }
        return WorkoutSession(title: "左右记录 · \(which)", exercises: list, startedAt: .now.addingTimeInterval(-10 * 60))
    }

    /// 变体示例历史（-debugScreen variantdetail）：坐姿划船的标准、V把、宽握和旧数据里的「单臂绳索划船」
    static func sampleVariantHistory() -> [WorkoutSession] {
        let rows: [(Int, String, String?, Double, Int)] = [(2, "坐姿划船", "V把", 62.5, 10), (5, "坐姿划船", nil, 60, 10),
                                                           (9, "坐姿划船", "宽握", 55, 12), (12, "单臂绳索划船", nil, 25, 12),
                                                           (16, "坐姿划船", "V把", 57.5, 10)]
        return rows.map { d, name, v, w, r in
            var e = SessionExercise(exercise: ExerciseLibrary.named(name)!.withVariant(v),
                                    sets: (0..<3).map { _ in WorkoutSet(weight: w, reps: r, done: true) })
            e.name = name
            let start = Date.now.addingTimeInterval(Double(-d) * 86400)
            let s = WorkoutSession(title: "变体示例", exercises: [e], startedAt: start)
            s.endedAt = start.addingTimeInterval(3600)
            return s
        }
    }

    /// 变体训练示例（-debugScreen variantsession）：选了变体的动作 + 单侧变体（检查未完成行对齐）
    static func sampleVariantSession() -> WorkoutSession {
        let row = SessionExercise(exercise: ExerciseLibrary.named("坐姿划船")!.withVariant("V把"), sets: [
            WorkoutSet(weight: 55, reps: 10, done: true, rir: 2), WorkoutSet(weight: 60, reps: 8, done: true), WorkoutSet(weight: 60, reps: 8),
        ])
        let single = SessionExercise(exercise: ExerciseLibrary.named("高位下拉")!.withVariant("单臂"), sets: [
            WorkoutSet(weight: 25, reps: 10, done: true, rightReps: 9), WorkoutSet(weight: 25, reps: 10), WorkoutSet(weight: 25, reps: 10),
        ])
        var bench = SessionExercise(exercise: ExerciseLibrary.named("卧推")!, sets: [WorkoutSet(weight: 60, reps: 8, done: true), WorkoutSet(weight: 60, reps: 8)])
        bench.name = "宽距卧推"  // 旧数据：变体全名
        return WorkoutSession(title: "变体训练", exercises: [single, row, bench], startedAt: .now.addingTimeInterval(-20 * 60))
    }

    @ViewBuilder private var screenView: some View {
            switch screen {
            case let x? where x.hasPrefix("sidemode-"):
                let which = String(x.dropFirst("sidemode-".count))
                if let s = sessions.first(where: { $0.isActive && $0.title == "左右记录 · \(which)" }) {
                    SessionView(session: s, profile: profile)
                } else {
                    Color.clear.onAppear { context.insert(Self.sampleSideModeSession(which)) }
                }
            case "unilateral":
                if let s = sessions.first(where: { $0.isActive && $0.title == "C腿" }) {
                    SessionView(session: s, profile: profile)
                } else {
                    Color.clear.onAppear { context.insert(Self.sampleUnilateralSession()) }
                }
            case "unitsession":
                if let s = sessions.first(where: { $0.isActive && $0.title == "混合单位" }) {
                    SessionView(session: s, profile: profile)
                } else {
                    Color.clear.onAppear {
                        WeightUnit.setEquipmentOverride(.lb, for: .dumbbell)
                        context.insert(Self.sampleMixedUnitSession())
                    }
                }
            case let x? where x.hasPrefix("hrzone-"):
                // 心率区间示例：hrzone-strength|cardio|hiit|finish|settings|stats
                let which = String(x.dropFirst("hrzone-".count))
                let kind: HeartRateWorkoutKind = which == "cardio" ? .cardio : (which == "hiit" ? .hiit : .strength)
                let start = Date.now.addingTimeInterval(-3600)
                let z = TourDemo.heartRateZones(start: start, minutes: which == "hiit" ? 25 : (which == "cardio" ? 45 : 50), kind: kind)!
                switch which {
                case "finish":
                    FinishSummaryView(summary: FinishSummary(minutes: 50, sets: 15, volume: 4200, calories: 312, prs: [],
                                                             source: HeartRateEnergy.sourceText, averageHeartRate: z.averageHR,
                                                             maxHeartRate: z.maxObservedHR, zones: z, zoneKind: .strength)) {}
                case "settings":
                    NavigationStack { TrainingSettingsView() }
                case "stats":
                    NavigationStack {
                        List { HeartRateTotalsSection(records: [], demo: TourDemo.heartRateHistory) }.navigationTitle("心率区间统计")
                    }
                default:
                    NavigationStack {
                        ScrollView { HeartRateZoneCard(zones: z, kind: kind).padding() }
                            .background(Color(.systemGroupedBackground))
                            .navigationTitle(kind == .strength ? "力量训练" : (kind == .hiit ? "HIIT" : "跑步"))
                            .navigationBarTitleDisplayMode(.inline)
                    }
                }
            case "units":
                NavigationStack { UnitsSettingsView() }
            case "session":
                if let s = sessions.first(where: \.isActive) {
                    SessionView(session: s, profile: profile)
                } else {
                    // 没有进行中的训练时生成一场示例（部分组已完成），便于截图
                    Color.clear.onAppear { context.insert(Self.sampleSession()) }
                }
            case "outdoor":
                NavigationStack { OutdoorHomeView(profile: profile) }
            case "route":
                if let r = outdoorRoutes.first { NavigationStack { RouteDetailView(route: r, profile: profile) } }
            case "routeimport":
                // 一条带时间的骑行轨迹（平均约 20 公里/时）
                let pts = (0..<200).map { i in GeoPoint(lat: 39.90 + Double(i) * 0.0005, lon: 116.40 + sin(Double(i) / 20) * 0.002,
                                                        ele: 50 + 30 * sin(Double(i) / 30), time: Date(timeIntervalSince1970: 1_800_000_000 + Double(i) * 10)) }
                NavigationStack { RouteImportPreviewView(imported: [ImportedRoute(name: "环湖骑行", points: pts)]) { _ in } }
            case "outdoorsession":
                if let r = outdoorRoutes.first { OutdoorSessionView(route: r, activity: r.activityName, profile: profile) }
            case "waypoint":
                WaypointAddView(near: GeoPoint(lat: 39.9087, lon: 116.3975)) { _, _ in }
            case "planner":
                NavigationStack { RoutePlannerView() }
            case "watchlive":
                NavigationStack { WatchLiveSessionView() }
            case "cache":
                NavigationStack { StorageManagementView() }
            // 初始化的两步确认（截图用：确认按钮不执行初始化）；`-debugResetText 初始化` 预填第二步
            case "reset":
                NavigationStack { AppResetIntroView {} }
            case "resetconfirm":
                NavigationStack { AppResetConfirmView(onConfirm: {}, text: UserDefaults.standard.string(forKey: "debugResetText") ?? "") }
            case "resetdone":
                AppResetPermissionsView {}
            case "exerciseedit":
                CustomExerciseFormView(existing: nil, prefill: ExerciseLibrary.named("深蹲"))
            case "variantedit":
                // 编辑内置动作：变体、别名、单侧默认
                CustomExerciseFormView(existing: nil, prefill: ExerciseLibrary.named("坐姿划船"))
            case "librarybrowse":
                NavigationStack { ExerciseLibraryView(profile: profile, initialPart: .back) }
            case "librarysearch":
                NavigationStack { ExerciseLibraryView(profile: profile, initialQuery: "宽握") }
            case "variantdetail":
                if sessions.contains(where: { $0.title == "变体示例" }) {
                    NavigationStack { ExerciseDetailView(exercise: ExerciseLibrary.named("坐姿划船")!.withVariant("V把"), profile: profile) }
                } else {
                    Color.clear.onAppear { Self.sampleVariantHistory().forEach(context.insert) }
                }
            case "varianthistory":
                // 只看按变体筛选的历史部分
                if sessions.contains(where: { $0.title == "变体示例" }) {
                    NavigationStack { List { ExerciseHistoryView(name: "坐姿划船", recordType: .weightReps) }.navigationTitle("坐姿划船 · 历史") }
                } else {
                    Color.clear.onAppear { Self.sampleVariantHistory().forEach(context.insert) }
                }
            case "variantsession":
                if let s = sessions.first(where: { $0.isActive && $0.title == "变体训练" }) {
                    SessionView(session: s, profile: profile)
                } else {
                    Color.clear.onAppear { context.insert(Self.sampleVariantSession()) }
                }
            case "library":
                NavigationStack { ExerciseDetailView(exercise: ExerciseLibrary.named("深蹲")!, profile: profile) }
            case "recipe":
                if let r = recipes.first {
                    NavigationStack { BatchEditorView(mode: .newBatch(r), meal: .dinner, date: .now) {} }
                }
            case "eatbatch":
                if let b = recipes.first?.sortedBatches.first {
                    EatFromBatchView(batch: b, meal: .dinner, date: .now) {}
                }
            case "cycle":
                NavigationStack { CycleHomeView() }
            case "barpath":
                // 合成的 5 次深蹲（没有视频文件，只画轨迹），看结果页的总结和数据
                let c = try! ModelContainer(for: BarPathSession.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
                let pts = (0..<450).map { i -> BarPathPoint in
                    let t = Double(i) / 60
                    let phase = (t.truncatingRemainder(dividingBy: 1.5)) / 1.5
                    let depth = (1 - cos(phase * 2 * .pi)) / 2
                    return BarPathPoint(t: t, x: 0.5 + 0.012 * depth * (1 + t / 4), y: 0.35 + 0.25 * depth)
                }
                let s = BarPathSession(exerciseName: "深蹲", weightKg: 100, videoFilename: "missing.mov",
                                       fps: 60, videoWidth: 1080, videoHeight: 1920, plateDiameterCm: 45,
                                       pixelsPerMetre: 900, points: pts)
                let _ = c.mainContext.insert(s)
                NavigationStack { BarPathSessionDetailView(session: s) }.modelContainer(c)
            case "barpathfront":
                // 合成的正面杠铃深蹲：右肩低、髋向左移、右膝内扣（没有视频文件，叠加画中间一帧的姿态）
                let c = try! ModelContainer(for: BarPathSession.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
                let s = BarPathSamples.frontSession()
                let _ = c.mainContext.insert(s)
                NavigationStack { BarPathSessionDetailView(session: s) }.modelContainer(c)
            case "barpathdumbbell":
                // 合成的侧面哑铃深蹲：看水平位移曲线、哑铃文字
                let c = try! ModelContainer(for: BarPathSession.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
                let s = BarPathSamples.dumbbellSideSession()
                let _ = c.mainContext.insert(s)
                NavigationStack { BarPathSessionDetailView(session: s) }.modelContainer(c)
            case "barpathnew":
                BarPathNewView(exerciseName: "哑铃推举", weightKg: 16, workoutSessionUID: "")
            case "barpathlevel":
                // 录像界面的水平仪（模拟器没有陀螺仪，用固定数值）
                ZStack {
                    Color.black.ignoresSafeArea()
                    VStack(spacing: 24) {
                        BarPathLevelIndicator(roll: 0.6, pitch: -1.2, screenAngle: 0.6, hint: BarPathViewAngle.front.recordingHint)
                        BarPathLevelIndicator(roll: -4.3, pitch: 2.8, screenAngle: -4.3, hint: BarPathViewAngle.side.recordingHint)
                        BarPathLevelIndicator(roll: nil, pitch: nil, screenAngle: 0, hint: BarPathViewAngle.side.recordingHint)
                    }
                }
            case "weightdata":
                // 60 天体重，前 3 周和最近 2 周有体脂（中间断档画灰色虚线）
                let c = try! ModelContainer(for: WeightRecord.self, UserProfile.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
                let _ = (0..<30).forEach { i in
                    let day = 60 - i * 2
                    let r = WeightRecord(date: .now.addingTimeInterval(-Double(day) * 86400), weightKg: 78 - Double(i) * 0.1 + (i % 3 == 0 ? 0.4 : -0.2))
                    if i < 10 || i > 22 { r.bodyFatPercent = 24 - Double(i) * 0.12 }
                    c.mainContext.insert(r)
                }
                NavigationStack { WeightDataView(profile: profile) }.modelContainer(c)
            case "labelscan":
                NutritionLabelScanView(onSave: { _ in }, debugReading: {
                    var r = LabelReading(name: "", brand: "",
                                         per100: Per100(kcal: 433, protein: 9, carbs: 68, fat: 14), sugar: 6.5, sodiumMg: 720,
                                         servingGrams: 30, basis: "每份 30克")
                    r.found = ["energy", "protein", "fat", "carbs"]
                    r.energyKJ = 544
                    r.warnings = ["没识别到饱和脂肪，可以对照包装手动填写。"]
                    return r
                }())
            case "label":
                CustomFoodFormView(prefill: LabelReading(
                    name: "全麦苏打饼干", brand: "示例",
                    per100: Per100(kcal: 433, protein: 9, carbs: 68, fat: 14), sugar: 6.5, sodiumMg: 720,
                    servingGrams: 30, basis: "每份 30克")) { _ in }
            case "liquidfood":
                CustomFoodFormView(prefill: LabelReading(
                    name: "燕麦奶", brand: "示例",
                    per100: Per100(kcal: 46, protein: 1, carbs: 6.6, fat: 1.5), sugar: 3.2, sodiumMg: 40,
                    servingGrams: 250, basis: "每100毫升")) { _ in }
            case "restaurant":
                if let r = RestaurantMenus.all.first(where: { $0.id == (UserDefaults.standard.string(forKey: "debugRestaurant") ?? "popeyes") }) {
                    NavigationStack { RestaurantMenuView(restaurant: r, meal: .lunch, date: .now) {} }
                }
            case "settings":
                NavigationStack { SettingsView(profile: profile) }
            case "notifications":
                NavigationStack { NotificationSettingsView(profile: profile) }
            case "copyright":
                NavigationStack { CopyrightView() }
            case "about":
                NavigationStack { AboutView() }
            case "credits":
                NavigationStack { ImageCreditsView() }
            case "palette":
                NavigationStack { RingPaletteView() }
            case "profile":
                ProfileView(profile: profile)
            case "aisettings":
                NavigationStack { AISettingsView() }
            // 智能建议（假的模型回答，不联网）
            case "coach":
                CoachStub.Screen()
            case "coachmemory":
                CoachStub.Screen(memory: true)
            // 智能建议写进原有建议框（内存里的假分析结果，不读写真实的智能建议数据、不联网）
            case "coachtoday":
                TodayView(profile: profile)
            case "coachprofile":
                // 「我的」页里的「智能分析」一节（-coachAutoRun YES 时自动点一次，看分析后的结果行）
                NavigationStack {
                    List { CoachRunSection(profile: profile) }.navigationTitle("我的").navigationBarTitleDisplayMode(.inline)
                }
            case "coachsession":
                // 内存数据库里的一场进行中的训练（深蹲 + 卧推），不写入真实数据
                let c = try! ModelContainer(for: UserProfile.self, FoodEntry.self, WorkoutRecord.self, WeightRecord.self, WorkoutPlan.self,
                                            CustomFood.self, Recipe.self, RecipeBatch.self, CustomExercise.self, WorkoutSession.self,
                                            BarPathSession.self, PeriodDay.self, OutdoorRoute.self, BodyMeasurement.self, ExerciseGroup.self,
                                            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
                let ex = ["深蹲", "卧推"].compactMap(ExerciseLibrary.named).map {
                    SessionExercise(exercise: $0, sets: [WorkoutSet(weight: 80, reps: 8, done: true), WorkoutSet(), WorkoutSet()])
                }
                let s = WorkoutSession(title: "智能建议示例", exercises: ex, startedAt: .now.addingTimeInterval(-10 * 60))
                let _ = c.mainContext.insert(s)
                SessionView(session: s, profile: profile).modelContainer(c)
            case "plandiff":
                // 「本次和计划不同，要更新计划吗？」：装一个今天有训练的计划（卧推 2 × 60kg×10、杠铃划船 1 × 50kg×10）后关掉，
                // 从首页「今日训练」开始（界面测试用）
                Color.clear.onAppear { PlanDiffDemo.install(context); screen = nil }
            case "planday":
                if let plan = plans.first, let day = plan.days.sorted(by: { $0.weekdayIndex < $1.weekdayIndex }).first(where: { !$0.isRest }) {
                    PlanDayEditView(plan: plan, profile: profile, draft: day)
                }
            case "quickpick", "quicksetup", "quicksession", "quickdone":
                // 随时练示例（内存数据库）
                QuickDemoScreen(screen: screen ?? "", profile: profile)
            case "groups", "groupedit", "groupday", "groupdayedit", "groupsync", "groupmode", "groupsaveas":
                // 动作组示例（内存数据库）
                ExerciseGroupDemoScreen(screen: screen ?? "")
            case "rollingtoday", "rollingplan", "rollingtravel", "rollingsettings", "rollingpast", "rollingjoin", "customplan":
                // 滚动计划示例（内存数据库）
                RollingDemoScreen(screen: screen ?? "", profile: profile)
            case "dietmodes":
                NavigationStack { DietModeSettingsView(profile: profile) }
            case "dietrecommend":
                NavigationStack { DietRecommendView(profile: profile) { _ in } }
            case "vlcdwarning":
                VLCDWarningView(profile: profile)
            case "dietinfo":
                NavigationStack { DietModeInfoView(mode: DietMode(rawValue: UserDefaults.standard.string(forKey: "debugDietInfo") ?? "") ?? .timeRestricted) }
            case "myfoods", "myproducts", "ingredientform", "unitsform", "productform", "builtinfood", "picker":
                // 管理食物库（内存数据库里的示例，不写入真实数据）
                MyFoodsDebugScreen(screen: screen ?? "")
            case "copyfood":
                // 从内置「米饭·熟」复制的自定义食材（带全部营养素与 GI），记一餐 150 g
                FoodAmountView(ingredient: {
                    let rice = FoodDatabase.named("米饭")!
                    var i = LabelEdit(builtIn: rice, variant: rice.variant("熟")!).makeFood(kind: .ingredient, source: .custom).ingredient(for: .recipe)
                    i.amount = 150
                    return i
                }(), meal: .lunch, date: .now)
            case "productHealth", "producthealth":
                // 成分健康度示例（配料表 + 营养，不保存）
                ProductHealthDebugScreen()
            case "daymicros":
                // 今天的营养素（示例：鸡蛋、牛奶、菠菜、米饭，不保存）
                NavigationStack {
                    DayMicroDetailView(micros: ["鸡蛋", "牛奶", "菠菜", "米饭", "三文鱼"].compactMap { FoodDatabase.named($0) }
                                        .map { $0.ingredient(amount: 200, inGrams: true).micros }.reduce(Micros(), +),
                                       gl: 62, profile: profile)
                }
            case "sourcecompare":
                // 多来源对比示例（不保存）
                SourceCompareDebugScreen()
            case "entryproduct", "entrydish":
                // 饮食记录详情页：成品 / 菜（内存数据库，不写入真实数据）
                EntryDetailDebugScreen(dish: screen == "entrydish")
            case "foodinfo":
                // 食物详情（只读）：内置食物或快餐菜品（-debugFoodInfo 名称）
                FoodInfoDebugScreen()
            case "food":
                FoodAmountView(ingredient: FoodDatabase.named("鸡腿")!.ingredient(), meal: .lunch, date: .now)
            default:
                EmptyView()
            }
    }
}
#endif
