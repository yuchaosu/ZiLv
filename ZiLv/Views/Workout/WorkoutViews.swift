import SwiftUI
import SwiftData

struct WorkoutListView: View {
    @Bindable var profile: UserProfile
    /// 在「训练」标签里时，顶部显示记录 / 计划切换
    var segment: Binding<Int>? = nil
    @Environment(\.modelContext) private var context
    @Environment(HealthKitManager.self) private var health
    @Query(sort: \WorkoutRecord.date, order: .reverse) private var records: [WorkoutRecord]
    @Query(sort: \WorkoutSession.startedAt, order: .reverse) private var sessions: [WorkoutSession]
    @State private var showPicker = false
    @State private var openSession: WorkoutSession?
    @State private var showQuick = false
    @State private var pendingQuick: WorkoutSession?
    /// 使用指南的示例训练（不在数据库里，它的 persistentModelID 不稳定，不能用 fullScreenCover(item:)）
    @State private var demoSession: WorkoutSession?

    private var activeSession: WorkoutSession? { sessions.first { $0.isActive } }
    /// 使用指南「训练记录与统计」进行中：统计显示示例数据，列表顶上多一条示例记录
    private var tourStats: Bool { TutorialCenter.shared.progress?.chapter == TourChapter.trainingStatsID }
    private var statsSessions: [WorkoutSession] { tourStats ? TourDemo.liftHistory : sessions }

    private var grouped: [(Date, [WorkoutRecord])] {
        Dictionary(grouping: records) { $0.date.startOfDay }
            .sorted { $0.key > $1.key }
            .map { ($0.key, $0.value) }
    }

    /// 快速记录有氧 / 运动（在「训练」标签里放在切换条右边，单独打开时在标题栏上）
    private var addCardioButton: some View {
        Button { showPicker = true } label: { Label("快速记录有氧/运动", systemImage: "plus.circle.fill") }
            .labelStyle(.iconOnly)
            .tourAnchor("training.addCardio")
    }

    var body: some View {
        NavigationStack {
            List {
                if WatchSync.shared.liveFromWatch != nil {
                    Section { WatchLiveBanner() }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
                if tourStats {
                    Section("示例") {
                        Button { demoSession = TourDemo.liftRecordSession() } label: { WorkoutRow(record: TourDemo.liftRecord) }
                            .foregroundStyle(.primary)
                            .tourAnchor("training.demoRecord")
                    }
                }
                Section { DeloadBanner(sessions: sessions, goal: profile.goal) }
                Section {
                    NavigationLink { BodyPartStatsView(sessions: statsSessions) } label: {
                        WeeklyVolumeCard(sessions: statsSessions, goal: profile.goal)
                    }
                    .tourAnchor("training.weekly")
                }
                Section {
                    if let active = activeSession {
                        Button { openSession = active } label: {
                            HStack {
                                Image(systemName: "timer").font(.title2)
                                VStack(alignment: .leading) {
                                    Text("继续训练：\(active.displayTitle)").font(.headline)
                                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                                        Text("已进行 \(SessionView.clock(active.duration)) · \(active.doneSetCount) 组")
                                            .font(.caption.monospacedDigit())
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                            }
                            .foregroundStyle(.white)
                        }
                        .listRowBackground(Color.brand)
                        .tourAnchor("training.start")
                    } else {
                        Button { startSession() } label: {
                            Label("开始训练", systemImage: "play.fill").font(.headline)
                                .frame(maxWidth: .infinity)
                        }
                        .foregroundStyle(.white)
                        .listRowBackground(Color.brand)
                        .tourAnchor("training.start")
                        Button { showQuick = true } label: {
                            HStack {
                                Label(QuickTraining.prefix, systemImage: "bolt.fill").font(.headline)
                                Spacer()
                                Text("单个动作 · 练几组就走").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .foregroundStyle(Color.brand)
                        .tourAnchor("training.quick")
                    }
                    NavigationLink { TrainingToolsView(profile: profile, sessions: sessions) } label: {
                        HStack {
                            Label("训练工具", systemImage: "wrench.and.screwdriver")
                            Spacer()
                            Text("动作库 · 户外 · 轨迹…").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("training-tools")
                    .tourAnchor("training.tools")
                }
                weekSummary
                ForEach(grouped, id: \.0) { day, items in
                    Section {
                        ForEach(items) { r in
                            if let uid = r.sessionUID, let s = sessions.first(where: { $0.uid == uid }) {
                                Button { openSession = s } label: { WorkoutRow(record: r) }
                                    .foregroundStyle(.primary)
                            } else {
                                NavigationLink { WorkoutEditView(record: r, profile: profile) } label: { WorkoutRow(record: r) }
                            }
                        }
                        .onDelete { idx in
                            for i in idx {
                                let r = items[i]
                                if let uid = r.sessionUID, let s = sessions.first(where: { $0.uid == uid }) { context.delete(s) }
                                RecordStore.deleteWorkout(r, context: context, health: health)
                            }
                        }
                    } header: {
                        HStack {
                            Text(day, format: .dateTime.month().day().weekday())
                            Spacer()
                            Text("\(Int(items.reduce(0) { $0 + $1.calories })) 千卡")
                        }
                    }
                }
            }
            .overlay {
                if records.isEmpty {
                    ContentUnavailableView("还没有运动记录", systemImage: "figure.run",
                                           description: Text("点右上角 + 记录；其他设备的训练会自动从\"健康\"同步"))
                }
            }
            .fullScreenCover(isPresented: Binding(get: { demoSession != nil }, set: { if !$0 { demoSession = nil } })) {
                if let s = demoSession { SessionView(session: s, profile: profile) }
            }
            // 分组列表默认在第一个分区上方留一大段空白；收窄，让内容紧贴标题（与首页、日历一致）
            .contentMargins(.top, 4, for: .scrollContent)
            .safeAreaInset(edge: .top) {
                if let segment {
                    TrainingSegmentPicker(segment: segment) { addCardioButton.font(.title2) }
                        .background(Color(.systemGroupedBackground))
                }
            }
            .navigationTitle(segment == nil ? "运动" : "训练")
            .navigationBarTitleDisplayMode(.inline)
            // 在「训练」标签里（有切换条）照首页不显示标题栏，＋在切换条右边；单独打开时＋还在标题栏上
            .tabRootChrome(segment != nil)
            .toolbar {
                if segment == nil {
                    ToolbarItem(placement: .topBarTrailing) { addCardioButton }
                }
            }
            .sheet(isPresented: $showPicker) {
                ExercisePickerView(profile: profile)
            }
            .sheet(isPresented: $showQuick, onDismiss: {
                if let s = pendingQuick { pendingQuick = nil; openSession = s }
            }) {
                QuickStartSheet(profile: profile) { s in pendingQuick = s; showQuick = false }
            }
            .fullScreenCover(item: $openSession) { s in SessionView(session: s, profile: profile) }
            // 使用指南：示例训练 / 示例记录只在内存里，不插入数据库
            .onTourRequest("training.openDemoSession") { demoSession = TourDemo.liftSession() }
            .onTourRequest("training.openDemoRecord") { demoSession = TourDemo.liftRecordSession() }
        }
    }

    private func startSession() {
        guard !TutorialCenter.isActive else { return }
        let s = WorkoutSession()
        context.insert(s)
        // 先存一次：新插入的记录 id 是临时的，第一次保存时会变，按 id 弹出的训练页会被重建（状态丢失、甚至被收起）
        try? context.save()
        openSession = s
    }

    @ViewBuilder
    private var weekSummary: some View {
        let weekStart = Date.now.adding(days: -Weekday.index(of: .now)).startOfDay
        let week = records.filter { $0.date >= weekStart }
        Section("本周") {
            HStack {
                summaryItem("\(Set(week.map { $0.date.startOfDay }).count)", "运动天数")
                summaryItem("\(Int(week.reduce(0) { $0 + $1.durationMinutes }))", "分钟")
                summaryItem("\(Int(week.reduce(0) { $0 + $1.calories }))", "千卡")
            }
        }
    }

    private func summaryItem(_ value: String, _ title: String) -> some View {
        VStack {
            Text(value).font(.title3.bold().monospacedDigit())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

}

struct WorkoutRow: View {
    let record: WorkoutRecord
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(record.displayName)
                    if record.importedFromHealth {
                        Image(systemName: "heart.fill").font(.caption2).foregroundStyle(.pink)
                    }
                }
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(Int(record.calories)) 千卡").monospacedDigit()
        }
    }

    private var detail: String {
        var parts = ["\(Int(record.durationMinutes.rounded())) 分钟"]
        if let d = record.distanceText { parts.append(d) }
        if record.ascentM > 0 { parts.append("爬升 \(Int(record.ascentM)) m") }
        if record.sets > 0 {
            parts.append("\(record.sets)×\(record.reps)" + (record.weightKg > 0 ? " @" + WeightUnit.forExercise(record.exerciseName).text(record.weightKg, entry: record.weightEntry, space: false) : ""))
        }
        parts.append(record.date.formatted(date: .omitted, time: .shortened))
        return parts.joined(separator: " · ")
    }
}

/// 快速记录有氧、球类、柔韧等（力量训练请用「开始训练」逐组记录）
struct ExercisePickerView: View {
    @Bindable var profile: UserProfile
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \CustomExercise.createdAt, order: .reverse) private var customs: [CustomExercise]
    @State private var query = ""
    @State private var createDraft: ExerciseSearch.Prefill?
    @State private var created: Exercise?
    @State private var pendingLog: Exercise?

    var body: some View {
        NavigationStack {
            List {
                let search = ExerciseSearch.run(query, index: ExerciseSearch.index(
                    customs.map(\.asExercise).filter { !$0.isStrength } + ExerciseLibrary.all.filter { !$0.isStrength }))
                let order = Dictionary(search.hits.enumerated().map { ((($0.element.element.isCustom ? "c:" : "b:") + $0.element.element.name), $0.offset) },
                                       uniquingKeysWith: min)
                let matched = { (e: Exercise) -> Bool in order[(e.isCustom ? "c:" : "b:") + e.name] != nil }
                let sortKey = { (e: Exercise) -> Int in order[(e.isCustom ? "c:" : "b:") + e.name] ?? 0 }
                let mine = customs.map(\.asExercise).filter { !$0.isStrength && matched($0) }.sorted { sortKey($0) < sortKey($1) }
                // 使用指南指向第一行
                let first = search.showsSimilarHeader ? search.hits.first?.element.name : mine.first?.name ?? ExerciseCategory.allCases.filter { $0 != .strength }.lazy
                    .compactMap { ExerciseLibrary.byCategory($0).filter(matched).min { sortKey($0) < sortKey($1) } }.first?.name
                IntentChipsRow(chips: search.chips, query: $query)
                if search.showsSimilarHeader {
                    Section(search.headerText) {
                        ForEach(Array(search.hits.enumerated()), id: \.offset) { _, h in
                            NavigationLink { WorkoutLogView(exercise: h.element, profile: profile) { dismiss() } } label: {
                                HStack { Text(h.element.name); Spacer(); SearchReasonTag(text: h.reason) }
                            }
                            .tourAnchor(h.element.name == first ? "cardio.first" : nil)
                        }
                    }
                } else {
                if !mine.isEmpty {
                    Section("我的动作") {
                        ForEach(mine) { ex in
                            NavigationLink(ex.name) { WorkoutLogView(exercise: ex, profile: profile) { dismiss() } }
                                .tourAnchor(ex.name == first ? "cardio.first" : nil)
                        }
                    }
                }
                ForEach(ExerciseCategory.allCases.filter { $0 != .strength }) { cat in
                    let items = ExerciseLibrary.byCategory(cat).filter(matched).sorted { sortKey($0) < sortKey($1) }
                    if !items.isEmpty {
                        Section(cat.title) {
                            ForEach(items) { ex in
                                NavigationLink {
                                    WorkoutLogView(exercise: ex, profile: profile) { dismiss() }
                                } label: {
                                    HStack {
                                        Text(ex.name)
                                        Spacer()
                                        Text("MET \(ex.met.cleanString)").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .tourAnchor(mine.isEmpty && ex.name == first ? "cardio.first" : nil)
                            }
                        }
                    }
                }
                }
                if !query.isEmpty && search.hits.isEmpty {
                    SearchSuggestionsRow(suggestions: search.suggestions.map(\.name), query: $query)
                }
                if search.offersCreate {
                    SearchCreateRow(query: query, subtitle: search.hits.first.map { "参照「\($0.element.name)」带出类别和记录方式，可修改" }) {
                        createDraft = ExerciseSearch.prefill(name: query, similar: search.hits.first?.element, intent: ExerciseIntent.parse(query))
                    }
                }
            }
            .searchable(text: $query, prompt: "搜索运动")
            .navigationDestination(item: $created) { ex in WorkoutLogView(exercise: ex, profile: profile) { dismiss() } }
            .sheet(isPresented: Binding(get: { createDraft != nil }, set: { if !$0 { createDraft = nil } }), onDismiss: {
                if let e = pendingLog { pendingLog = nil; created = e }
            }) {
                CustomExerciseFormView(existing: nil, draft: createDraft) { c in pendingLog = c.asExercise }
            }
            .navigationTitle("选择运动")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.tourAnchor("cardioPicker.cancel") } }
        }
        .tourScreen("cardioPicker")
    }
}

struct WorkoutLogView: View {
    let exercise: Exercise
    @Bindable var profile: UserProfile
    var onSaved: () -> Void
    @Environment(\.modelContext) private var context
    @Environment(HealthKitManager.self) private var health
    @State private var date = Date.now
    @State private var minutes: Double = 30
    @State private var distanceFill = HealthDistanceAutoFill()
    private var distance: Double { distanceFill.km ?? 0 }
    @State private var sets = 3
    @State private var reps = 12
    @State private var weight: Double = 0
    @State private var weightEntry: WeightAmount?
    @State private var restSeconds = 60
    @State private var note = ""

    private var effectiveMinutes: Double {
        exercise.isStrength ? CalorieCalculator.strengthMinutes(sets: sets, restSeconds: restSeconds) : minutes
    }
    private var met: Double {
        CalorieCalculator.adjustedMET(for: exercise, minutes: effectiveMinutes, distanceKm: distance)
    }
    private var calories: Double {
        CalorieCalculator.exerciseCalories(met: met, minutes: effectiveMinutes, body: profile.body)
    }

    var body: some View {
        Form {
            if OutdoorActivities.supports(exercise.name) {
                Section {
                    NavigationLink { OutdoorHomeView(profile: profile, activity: exercise.name) } label: {
                        Label("开启户外模式", systemImage: "mountain.2.fill").font(.headline).foregroundStyle(Color.brand)
                    }
                } footer: {
                    Text("实时地图和轨迹、预设路线导航（进度、偏离提醒、往返折返）、海拔与爬升、天气和日落提醒。只想补记一次就直接填下面。")
                }
            }
            Section {
                DatePicker("开始时间", selection: $date, in: ...Date.now)
                if exercise.isStrength {
                    Stepper("组数：\(sets)", value: $sets, in: 1...20)
                    Stepper("每组次数：\(reps)", value: $reps, in: 1...100)
                    let unit = WeightUnit.forExercise(name: exercise.name, equipment: exercise.equipment.rawValue)
                    Stepper(value: $weight.inWeightUnit(unit, entry: $weightEntry), in: unit.range(kg: 0...300),
                            step: unit.coarseStep(group: WeightEquipmentGroup.of(exercise.equipment.rawValue), weightKg: weight)) {
                        LabeledContent("重量", value: weight > 0 ? unit.text(weight, entry: weightEntry) : "自重")
                    }
                    Stepper("组间休息：\(restSeconds) 秒", value: $restSeconds, in: 0...300, step: 15)
                } else {
                    Stepper(value: $minutes, in: 1...600, step: 5) {
                        LabeledContent("时长", value: "\(Int(minutes)) 分钟")
                    }
                    .tourAnchor("workoutLog.duration")
                    if exercise.usesDistance {
                        // 跑步、骑行等：按开始时间 + 时长从「健康」取距离填上（可改）
                        HealthDistanceField(fill: $distanceFill)
                    }
                }
                TextField("备注", text: $note)
            }

            Section {
                LabeledContent("预计消耗", value: "\(Int(calories)) 千卡")
                if exercise.isStrength {
                    LabeledContent("估计用时", value: "\(Int(effectiveMinutes.rounded())) 分钟")
                }
                if distance > 0, effectiveMinutes > 0 {
                    let pace = effectiveMinutes / distance
                    LabeledContent("配速", value: String(format: "%d'%02d\" /km", Int(pace), Int((pace - floor(pace)) * 60)))
                }
            } footer: {
                Text("按你的基础代谢（\(Int(CalorieCalculator.bmr(profile.body))) 千卡/天，由身高 \(Int(profile.heightCm)) cm、体重 \(profile.weightKg.cleanString) kg、年龄、性别推算）× MET \(met.cleanString) × 时长计算。\(distance > 0 && exercise.speedModel != .none ? "已根据配速修正 MET。" : "")")
            }
        }
        .navigationTitle(exercise.name)
        .keyboardDoneButton()
        .tourScreen("workoutLog")
        .task(id: "\(date.timeIntervalSince1970)|\(minutes)") { await lookupDistance() }
        .toolbar {
            Button("保存") {
                // 使用指南进行中只演示，不保存
                guard !TutorialCenter.isActive else { return }
                let r = WorkoutRecord(date: date, exerciseName: exercise.name, category: exercise.category,
                                      durationMinutes: effectiveMinutes, met: met, calories: calories,
                                      sets: exercise.isStrength ? sets : 0, reps: exercise.isStrength ? reps : 0,
                                      weightKg: weight, distanceKm: distance, note: note)
                if !exercise.isStrength { r.distanceSource = distanceFill.source }
                if exercise.isStrength { r.weightEntry = weightEntry }
                if let c = exercise.custom { r.musclesRaw = c.musclesRaw }
                RecordStore.addWorkout(r, exercise: exercise, context: context, health: health)
                onSaved()
            }
            .tourAnchor("workoutLog.save")
        }
    }
}

extension WorkoutLogView {
    /// 这段时间（开始时间 + 时长）「健康」里的距离；用户改过不动，取不到保持空
    fileprivate func lookupDistance() async {
        guard exercise.usesDistance, !exercise.isStrength, distanceFill.wantsLookup, !TutorialCenter.isActive,
              let k = HealthDistance.kind(forName: exercise.name) else { return }
        try? await Task.sleep(for: .milliseconds(400))   // 连续调时间时只查最后一次
        guard !Task.isCancelled else { return }
        let req = HealthDistance.Request(kind: k, start: date, end: date.addingTimeInterval(minutes * 60))
        let f = await HealthDistance.lookup(req, provider: health)
        guard !Task.isCancelled else { return }
        distanceFill.apply(f)
    }
}

/// 训练页顶部的「记录 | 计划」切换
struct TrainingSegmentPicker<Trailing: View>: View {
    @Binding var segment: Int
    /// 切换条右边的按钮（这一页原来在标题栏上的＋）
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            Picker("训练", selection: $segment) {
                Text("记录").tag(0)
                Text("计划").tag(1)
            }
            .pickerStyle(.segmented)
            .tourAnchor("training.segment")
            .onTourRequest("training.showPlans") { segment = 1 }
            trailing
        }
        .padding(.horizontal)
        .padding(.bottom, 6)
    }
}

/// 「训练」标签：运动记录与训练计划合在一起，顶部分段切换
struct TrainingTabView: View {
    @Bindable var profile: UserProfile
    @AppStorage("training_segment") private var segment = 0

    var body: some View {
        Group {
            if segment == 1 {
                PlanView(profile: profile, segment: $segment)
            } else {
                WorkoutListView(profile: profile, segment: $segment)
            }
        }
        // 使用指南：训练类章节从「记录」开始
        .onTourRequest("training.showRecords") { segment = 0 }
        // 引导「动作组」：入口在「记录」页
        .onTourRequest("training.showGroupsLink") { segment = 0 }
        #if DEBUG
        .background { if UserDefaults.standard.bool(forKey: "tourDataProbe") { GroupDataProbe() } }
        #endif
    }
}

/// 训练工具：动作库、户外、轨迹分析、动作组、个人纪录、部位统计（训练首页只留开始训练、随时练、周汇总和记录）
struct TrainingToolsView: View {
    @Bindable var profile: UserProfile
    let sessions: [WorkoutSession]

    /// 使用指南「训练记录与统计」进行中：统计显示示例数据
    private var tourStats: Bool { TutorialCenter.shared.progress?.chapter == TourChapter.trainingStatsID }
    private var statsSessions: [WorkoutSession] { tourStats ? TourDemo.liftHistory : sessions }

    var body: some View {
        List {
            Section {
                NavigationLink { ExerciseLibraryView(profile: profile) } label: {
                    Label("动作库", systemImage: "books.vertical")
                }
                .tourAnchor("training.library")
                NavigationLink { ExerciseGroupListView(profile: profile) } label: {
                    Label("动作组", systemImage: "square.stack.3d.up")
                }
                .tourAnchor("training.groups")
            }
            Section {
                NavigationLink { PersonalRecordsView(demo: tourStats ? TourDemo.liftHistory : nil) } label: {
                    Label("个人纪录", systemImage: "trophy")
                }
                .tourAnchor("training.prs")
                NavigationLink { BodyPartStatsView(sessions: statsSessions) } label: {
                    Label("部位训练统计", systemImage: "chart.bar.xaxis")
                }
            }
            Section {
                NavigationLink { OutdoorHomeView(profile: profile) } label: {
                    Label("户外（地图 · 路线 · 海拔 · 天气）", systemImage: "mountain.2")
                }
                .tourAnchor("training.outdoor")
                NavigationLink { BarPathHomeView() } label: {
                    Label("轨迹分析", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                }
                .tourAnchor("training.barPath")
            } footer: {
                Text("训练中，能分析轨迹的动作下有「录制轨迹」开关。")
            }
        }
        .contentMargins(.top, 4, for: .scrollContent)
        .navigationTitle("训练工具")
        .navigationBarTitleDisplayMode(.inline)
        .tourScreen(TourChapter.toolsScreen)
    }
}
