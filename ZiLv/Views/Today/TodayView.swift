import SwiftUI
import SwiftData

struct TodayView: View {
    @Bindable var profile: UserProfile
    @AppStorage(CycleSettings.enabledKey) private var cycleEnabled = true
    /// 每次点底部这个标签时加 1（MainTabView 给）：回到今天
    var resetToToday: Int = 0
    @Environment(HealthKitManager.self) private var health
    @Query(sort: \FoodEntry.date) private var foods: [FoodEntry]
    @Query(sort: \WorkoutRecord.date) private var workouts: [WorkoutRecord]
    @Query(filter: #Predicate<WorkoutPlan> { $0.isActive }, sort: \WorkoutPlan.createdAt, order: .reverse)
    private var plans: [WorkoutPlan]
    @Query(sort: \WeightRecord.date) private var weights: [WeightRecord]
    @Query(filter: #Predicate<WorkoutSession> { $0.endedAt == nil }, sort: \WorkoutSession.startedAt, order: .reverse)
    private var activeSessions: [WorkoutSession]
    @State private var openSession: WorkoutSession?
    @State private var showQuick = false
    @State private var pendingQuick: WorkoutSession?
    @State private var date = Date.now
    /// 首页圆环是否把运动消耗加回饮食预算（记住用户选择）
    @AppStorage("ring_counts_exercise") private var countsExercise = true
    @AppStorage(ActivityEnergy.enabledKey) private var countsEveryday = true

    private var dayFoods: [FoodEntry] { foods.filter { Calendar.current.isDate($0.date, inSameDayAs: date) } }
    private var dayWorkouts: [WorkoutRecord] { workouts.filter { Calendar.current.isDate($0.date, inSameDayAs: date) } }

    var body: some View {
        // 按饮食模式计算当天目标（普通限能量时与原来相同）
        let dietDay = DietPlanner.day(for: profile, on: date)
        let targets = dietDay.targets
        let showsMode = profile.goal == .loseFat && (dietDay.mode != .standard || profile.dietHighProtein)
        let intake = dayFoods.reduce(Nutrition()) {
            $0 + Nutrition(calories: $1.calories, protein: $1.protein, carbs: $1.carbs, fat: $1.fat)
        }
        let workoutBurn = dayWorkouts.reduce(0) { $0 + $1.calories }
        let isToday = Calendar.current.isDateInToday(date)
        let activity = ActivityEnergy.split(isToday ? health.todayEnergySamples : [],
                                            workouts: dayWorkouts.map(ActivityEnergy.interval(of:)))
        // countsEveryday 只为让开关变化时刷新；实际判断在 todayBonus 里
        let everydayBonus = countsEveryday && isToday
            ? ActivityEnergy.todayBonus(profile: profile, workouts: dayWorkouts, samples: health.todayEnergySamples) : 0
        let burned = workoutBurn + everydayBonus
        let budget = targets.calories + (countsExercise ? burned : 0)
        let remaining = budget - intake.calories

        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 16) {
                    DaySwitcher(date: $date)
                    WatchLiveBanner()

                    if dietDay.mode == .vlcd {
                        VLCDBanner(profile: profile, proteinToday: intake.protein)
                    }
                    if let until = profile.vlcdRefeedUntil, until > .now, dietDay.mode != .vlcd {
                        RefeedBanner(until: until)
                    }
                    if isToday {
                        // 今日提醒：智能建议（今日）在前，减脂安全提醒在后
                        DietSafetyCard(warnings: profile.goal == .loseFat
                                       ? DietSafety.warnings(mode: dietDay.mode, sex: profile.sex,
                                                             weights: weights.map { ($0.date, $0.weightKg) },
                                                             foods: foods.map { ($0.date, $0.calories) })
                                       : [],
                                       coach: CoachAdvice.lines(for: .today))
                    }

                    Card {
                        if showsMode {
                            DietModeStatusRow(profile: profile, date: date, day: dietDay, intake: intake)
                            Divider()
                        }
                        Picker("预算方式", selection: $countsExercise) {
                            Text("计入运动").tag(true)
                            Text("不计运动").tag(false)
                        }
                        .pickerStyle(.segmented)
                        HStack(spacing: 20) {
                            ZStack {
                                BudgetRing(target: targets.calories, exercise: countsExercise ? burned : 0, intake: intake.calories)
                                    .tourAnchor("today.ring")
                                VStack(spacing: 2) {
                                    Text(remaining >= 0 ? "还可以吃" : "已超出").font(.caption).foregroundStyle(.secondary)
                                    Text("\(Int(abs(remaining)))").font(.title.bold().monospacedDigit())
                                        .foregroundStyle(remaining >= 0 ? Color.primary : BudgetRing.overColor)
                                    Text("千卡").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .frame(width: 140, height: 140)

                            VStack(alignment: .leading, spacing: 10) {
                                stat("饮食目标", targets.calories, "target", .secondary)
                                stat("已摄入", intake.calories, "fork.knife", .brand)
                                stat(countsExercise ? "运动消耗" : "运动消耗（未计入）", workoutBurn, "flame", BudgetRing.exerciseColor)
                                if everydayBonus >= 1 {
                                    stat(countsExercise ? "日常活动加成" : "日常活动（未计入）", everydayBonus, "figure.walk", BudgetRing.exerciseColor)
                                }
                            }
                        }
                        Text(countsExercise
                             ? (everydayBonus >= 1 ? "预算 = 饮食目标 + 运动消耗 + 日常活动加成，多动的可以多吃。" : "预算 = 饮食目标 + 运动消耗，运动多消耗的可以多吃。")
                             : "预算只按饮食目标，运动消耗不加回来，直接变成额外的热量缺口。")
                            .font(.caption2).foregroundStyle(.secondary)
                        Divider()
                        HStack(spacing: 12) {
                            MacroBar(title: "蛋白质", value: intake.protein, target: targets.protein, color: .proteinColor)
                            MacroBar(title: "碳水", value: intake.carbs, target: targets.carbs, color: .carbsColor)
                            MacroBar(title: "脂肪", value: intake.fat, target: targets.fat, color: .fatColor)
                        }
                    }

                    if Calendar.current.isDateInToday(date), health.isAvailable {
                        Card {
                            Label("来自\"健康\"", systemImage: "heart.fill").font(.headline).foregroundStyle(.pink)
                            HStack {
                                VStack(alignment: .leading) {
                                    Text("\(Int(health.steps))").font(.title2.bold().monospacedDigit())
                                    Text("步数").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                VStack(alignment: .leading) {
                                    Text("\(Int(max(health.activeEnergy, activity.total)))").font(.title2.bold().monospacedDigit())
                                    Text("活动能量（千卡）").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            ActivityBreakdownRows(breakdown: activity, bonus: everydayBonus, counted: countsExercise,
                                                  allowance: max(0, profile.activity.factor - 1) * CalorieCalculator.bmr(profile.body))
                                .padding(.top, 2)
                        }
                    }

                    if profile.sex == .female && cycleEnabled {
                        CycleNudgeCard()
                        NavigationLink { CycleHomeView() } label: {
                            Card {
                                HStack {
                                    Label("经期", systemImage: "drop.fill").font(.headline).foregroundStyle(.pink)
                                    Spacer()
                                    CyclePhaseBadge(date: date)
                                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .tourAnchor("today.cycle")
                        .id("today.cycle")
                    }

                    if let plan = TourDemo.touringRollingPlans ? TourDemo.rollingPlan : plans.first, plan.isRolling {
                        // 滚动计划：今天看排程（今天休息 / 跳过 / 换成… / 只做有氧 + 本周预览）
                        if isToday { RollingTodayCard(plan: plan, profile: profile, records: workouts) }
                    } else if let plan = plans.first, let day = plan.day(for: date) {
                        NavigationLink {
                            PlanDayDetailView(plan: plan, day: day, date: date, profile: profile, autoStart: isToday)
                        } label: {
                            Card {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(Calendar.current.isDateInToday(date) ? "今日训练" : "当日训练")
                                            .font(.caption).foregroundStyle(.secondary)
                                        Text(day.title).font(.headline)
                                        Text(day.isRest ? day.focus : "\(day.exercises.count) 个动作 · 约 \(Int(PlanGenerator.estimatedCalories(for: day, body: profile.body))) 千卡")
                                            .font(.caption).foregroundStyle(.secondary)
                                        if isToday {
                                            ForEach(CoachAdvice.lines(for: .plan)) { CoachLineView(line: $0) }
                                        }
                                    }
                                    Spacer()
                                    if plan.isCompleted(date) {
                                        Image(systemName: "checkmark.seal.fill").font(.title).foregroundStyle(Color.brand)
                                    } else if isToday && !day.isRest {
                                        Image(systemName: "play.circle.fill").font(.title).foregroundStyle(Color.brand)
                                            .accessibilityLabel("开始训练")
                                    } else {
                                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                                    }
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    if isToday {
                        // 上次按计划的训练（手表结束的等）和计划不同：问要不要更新计划
                        PlanDiffHomeCard(plan: plans.first)
                        QuickTrainCard(active: activeSessions.first, onQuick: { showQuick = true }, onResume: { openSession = $0 })
                    }

                    Card {
                        Text("饮食").font(.headline)
                        ForEach(MealType.allCases) { meal in
                            let items = dayFoods.filter { $0.meal == meal }
                            HStack {
                                Label(meal.title, systemImage: meal.symbol)
                                Spacer()
                                Text(items.isEmpty ? "未记录" : "\(Int(items.reduce(0) { $0 + $1.calories })) 千卡")
                                    .foregroundStyle(items.isEmpty ? .tertiary : .secondary)
                            }
                            .font(.subheadline)
                        }
                    }

                    if !dayWorkouts.isEmpty {
                        Card {
                            Text("运动").font(.headline)
                            ForEach(dayWorkouts) { w in
                                HStack {
                                    Text(w.displayName)
                                    Spacer()
                                    Text("\(Int(w.durationMinutes)) 分钟 · \(Int(w.calories)) 千卡").foregroundStyle(.secondary)
                                }
                                .font(.subheadline)
                            }
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
            // 使用指南「经期」：滚到经期卡片
            .onTourRequest("today.scroll.cycle") { proxy.scrollTo("today.cycle", anchor: .center) }
            }
            .background(Color(.systemGroupedBackground))
            // 首页不显示标题（返回按钮里仍叫「首页」）
            .navigationTitle("首页")
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await health.refreshToday() }
            .task { VLCDPlan.autoExitIfNeeded(profile) }
            .sheet(isPresented: $showQuick, onDismiss: {
                if let s = pendingQuick { pendingQuick = nil; openSession = s }
            }) {
                QuickStartSheet(profile: profile) { s in pendingQuick = s; showQuick = false }
            }
            .fullScreenCover(item: $openSession) { s in SessionView(session: s, profile: profile) }
        }
        // 跨天回到今天；每次点这个标签也回到今天
        .followsToday($date)
        .onChange(of: resetToToday) { date = .now }
    }

    private func stat(_ title: String, _ value: Double, _ icon: String, _ color: Color) -> some View {
        HStack {
            Image(systemName: icon).frame(width: 20).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text("\(Int(value)) 千卡").font(.subheadline.monospacedDigit())
            }
        }
    }
}

/// 「健康」活动能量的来源拆分：本 App 的训练、其他设备的训练（都已作为运动计入）和日常活动
struct ActivityBreakdownRows: View {
    let breakdown: ActivityEnergy.Breakdown
    let bonus: Double
    let counted: Bool
    /// 活动系数已包含的日常活动量（千卡）
    let allowance: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            row("本 App 记录的训练", breakdown.thisApp, "已在运动消耗中")
            row("其他设备记录的训练", breakdown.duringWorkouts, "已作为运动计入")
            row("日常活动（步行等）", breakdown.everyday, nil)
            Text(note).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var note: String {
        if !ActivityEnergy.enabled { return "日常活动不计入预算，可在「我的 → Apple 健康」中打开。" }
        if ActivityEnergy.suppressedByCalibration { return "已按实测体重变化校准每日消耗，日常活动已经包含在内，不再额外计入。" }
        if bonus >= 1 {
            return counted
                ? "你设定的活动量已包含约 \(Int(allowance)) 千卡日常活动，超出的 \(Int(bonus)) 千卡已计入预算。训练的部分不重复计算。"
                : "超出设定活动量的 \(Int(bonus)) 千卡日常活动，在「计入运动」时会加进预算。"
        }
        return "你设定的活动量已包含约 \(Int(allowance)) 千卡日常活动，超出的部分会计入预算。训练的部分不重复计算。"
    }

    private func row(_ title: String, _ kcal: Double, _ tag: String?) -> some View {
        HStack {
            Text(title).font(.caption)
            if let tag { Text(tag).font(.caption2).foregroundStyle(.tertiary) }
            Spacer()
            Text("\(Int(kcal.rounded())) 千卡").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
}
