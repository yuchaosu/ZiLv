import SwiftUI
import SwiftData

struct OnboardingView: View {
    @Environment(\.modelContext) private var context
    @Environment(HealthKitManager.self) private var health
    @State private var draft = ProfileDraft()
    @State private var reading = false
    @State private var readResult: String?
    @State private var readOK = false
    @State private var pending: [ProfileDraft.Confirm] = []

    private func create() {
        let p = UserProfile()
        draft.apply(to: p)
        context.insert(p)
        context.insert(WeightRecord(weightKg: p.weightKg))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("欢迎使用紫律").font(.title2.bold())
                        Text("填写基础信息，用于计算基础代谢、运动消耗和每日饮食目标。所有数据仅保存在本机。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    Button {
                        Task {
                            reading = true
                            await health.requestAuthorization()
                            var got: [String] = []
                            if let h = await health.latestHeightCm() {
                                draft.heightCm = h.rounded()
                                got.append("身高 \(Int(draft.heightCm)) cm")
                            }
                            if let w = await health.latestWeightKg() {
                                draft.weightKg = (w * 10).rounded() / 10
                                got.append("体重 " + draft.weightKg.bodyWeightText)
                            }
                            reading = false
                            readResult = got.isEmpty
                                ? "没有读到身高体重：「健康」里还没有这些数据，或者没有允许本 App 读取（设置 → 健康 → 数据访问与设备 → 紫律）。"
                                : "已从\"健康\"读取：" + got.joined(separator: "、")
                            readOK = !got.isEmpty
                        }
                    } label: {
                        HStack {
                            Label("从\"健康\"读取身高体重", systemImage: "heart.text.square")
                            if reading { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(reading)
                    if let readResult {
                        Label(readResult, systemImage: readOK ? "checkmark.circle.fill" : "exclamationmark.circle")
                            .font(.footnote)
                            .foregroundStyle(readOK ? Color.brand : .secondary)
                    }
                }
                ProfileFormSections(draft: $draft)
            }
            .keyboardDoneButton()
            .modifier(ProfileSaveGate(draft: $draft, pending: $pending) { create() })
            .navigationTitle("开始")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        pending = draft.pendingConfirmations
                        if pending.isEmpty { create() }
                    }
                }
            }
        }
    }
}

/// 表单编辑用的值类型副本，避免编辑过程中频繁写库
struct ProfileDraft {
    var name = "我"
    var sex: Sex = .male
    var birthDate = Calendar.current.date(byAdding: .year, value: -28, to: .now)!
    var heightCm: Double = 170
    var weightKg: Double = 65
    var targetWeightKg: Double = 62
    var goal: FitnessGoal = .loseFat
    var activity: ActivityLevel = .sedentary
    var experience: ExperienceLevel = .beginner
    var trainingDays = 3
    var minutes = 45
    var hasGym = true
    var customCalories: Double = 0
    var weeklyRate: Double = 0.5
    /// 确认过低于建议下限 / 确认过的最快速度
    var floorOverride = false
    var rateConfirmedKg: Double = 0
    /// 液断进行中（建议下限不适用）
    var vlcdActive = false

    init() {}
    init(_ p: UserProfile) {
        name = p.name; sex = p.sex; birthDate = p.birthDate; heightCm = p.heightCm; weightKg = p.weightKg
        targetWeightKg = p.targetWeightKg; goal = p.goal; activity = p.activity; experience = p.experience
        trainingDays = p.trainingDaysPerWeek; minutes = p.minutesPerSession; hasGym = p.hasGymAccess
        customCalories = p.customCalorieTarget
        weeklyRate = p.weeklyRateKg
        floorOverride = p.floorOverrideConfirmed
        rateConfirmedKg = p.rateConfirmedKg
        vlcdActive = p.effectiveDietMode == .vlcd
    }

    func apply(to p: UserProfile) {
        p.name = name; p.sex = sex; p.birthDate = birthDate; p.heightCm = heightCm; p.weightKg = weightKg
        p.targetWeightKg = targetWeightKg; p.goal = goal; p.activity = activity; p.experience = experience
        p.trainingDaysPerWeek = trainingDays; p.minutesPerSession = minutes; p.hasGymAccess = hasGym
        p.customCalorieTarget = customCalories
        p.weeklyRateKg = goal.clampedRate(weeklyRate)
        p.floorOverrideConfirmed = floorOverride
        p.rateConfirmedKg = rateConfirmedKg
    }

    var body: BodyMetrics {
        BodyMetrics(sex: sex, age: Calendar.current.dateComponents([.year], from: birthDate, to: .now).year ?? 30,
                    heightCm: heightCm, weightKg: weightKg)
    }
    /// 不运动时的日常消耗（公式）
    var baseline: Double { CalorieCalculator.dailyBaseline(body, activity: activity) }
    var isLoss: Bool { goal == .loseFat || goal == .recomp }
    var rate: Double { goal.clampedRate(weeklyRate) }
    /// 按速度算出的每日目标（未封顶）
    var rawTarget: Double { isLoss ? baseline - rate * CalorieCalculator.kcalPerKgPerDay : baseline + rate * CalorieCalculator.kcalPerKgPerDay }
    var floor: Double { CalorieCalculator.sexFloor(sex) }
    /// 目标（速度或手动）低于建议下限
    var belowFloor: Bool {
        guard !vlcdActive else { return false }
        if customCalories > 0 { return customCalories < floor }
        return isLoss && weightKg - targetWeightKg > 0.05 && rawTarget < floor
    }
    var rateLevel: DietSafety.RateLevel {
        isLoss ? DietSafety.rateLevel(rateKg: rate, weightKg: weightKg, belowFloor: customCalories > 0 ? false : belowFloor) : .ok
    }

    /// 速度提醒（按目的、方向、占体重比例，实时显示）
    var rateWarnings: [WeightRateAdvice.Warning] {
        WeightRateAdvice.warnings(goal: goal, rateKg: rate, weightKg: weightKg, targetWeightKg: targetWeightKg,
                                  belowFloor: customCalories > 0 ? false : belowFloor, floorKcal: floor)
    }

    /// 保存前需要的二次确认
    enum Confirm: Equatable { case rate(DietSafety.RateLevel), floor }
    var pendingConfirmations: [Confirm] {
        var out: [Confirm] = []
        let lvl = rateLevel
        if isLoss, DietSafety.needsRateConfirmation(level: lvl, rateKg: rate, confirmedKg: rateConfirmedKg) { out.append(.rate(lvl)) }
        if belowFloor && !floorOverride { out.append(.floor) }
        return out
    }
}

struct ProfileFormSections: View {
    @AppStorage(CycleSettings.enabledKey) private var cycleEnabled = true
    @Binding var draft: ProfileDraft

    var body: some View {
        Section("身体数据") {
            TextField("昵称", text: $draft.name)
            Picker("性别", selection: $draft.sex) {
                ForEach(Sex.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            if draft.sex == .female {
                Toggle("记录经期", isOn: $cycleEnabled)
            }
            DatePicker("出生日期", selection: $draft.birthDate, in: ...Date.now, displayedComponents: .date)
            NumberField(title: "身高", value: $draft.heightCm, unit: "cm", range: 120...220)
            NumberField(title: "体重", value: $draft.weightKg.inWeightUnit(WeightUnit.body), unit: WeightUnit.body.symbol, fractionDigits: 1,
                        range: WeightUnit.body.range(kg: 30...200))
            NumberField(title: "目标体重", value: $draft.targetWeightKg.inWeightUnit(WeightUnit.body), unit: WeightUnit.body.symbol, fractionDigits: 1,
                        range: WeightUnit.body.range(kg: 30...200))
        }
        Section("目标与习惯") {
            Picker("健身目的", selection: $draft.goal) {
                ForEach(FitnessGoal.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            .onChange(of: draft.goal) { _, g in
                if let r = g.rateRange, !r.contains(draft.weeklyRate) { draft.weeklyRate = g.defaultRate }
            }
            if draft.goal.rateRange != nil {
                WeeklyRateEditor(draft: $draft)
                    .tourAnchor("profile.rate")
                    .id("profile.rate")
            }
            Picker("日常活动量", selection: $draft.activity) {
                ForEach(ActivityLevel.allCases) { Text($0.title).tag($0) }
            }
            Picker("训练经验", selection: $draft.experience) {
                ForEach(ExperienceLevel.allCases) { Text($0.title).tag($0) }
            }
            Picker("每周训练天数", selection: $draft.trainingDays) {
                ForEach(2...6, id: \.self) { Text("\($0) 天").tag($0) }
            }
            .pickerStyle(.segmented)
            NumberField("每次训练", value: $draft.minutes, unit: "分钟", range: 15...180)
            Toggle("可以去健身房", isOn: $draft.hasGym)
        }
    }
}

/// 每周速度：自由输入（0.05 步长）+ 常用值快捷按钮，显示占体重比例、每日缺口和目标热量，以及风险提示
struct WeeklyRateEditor: View {
    @Binding var draft: ProfileDraft

    var body: some View {
        let goal = draft.goal
        let u = WeightUnit.body
        let range = goal.rateRange ?? 0...1
        VStack(alignment: .leading, spacing: 8) {
            Stepper(value: Binding(get: { draft.weeklyRate }, set: { draft.weeklyRate = (min(max($0, range.lowerBound), range.upperBound) * 100).rounded() / 100 }),
                    in: range, step: 0.05) {
                LabeledContent(goal.rateTitle) {
                    HStack(spacing: 4) {
                        TextField("0", value: Binding(get: { (u.fromKg(draft.weeklyRate) * 100).rounded() / 100 },
                                                      set: { draft.weeklyRate = min(max(u.toKg($0), range.lowerBound), range.upperBound) }),
                                  format: .number.precision(.fractionLength(0...2)))
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit().frame(maxWidth: 60)
                        Text("\(u.symbol)/周").foregroundStyle(.secondary)
                    }
                }
            }
            HStack(spacing: 6) {
                ForEach(goal.rateOptions, id: \.self) { r in
                    Button(FitnessGoal.rateLabel(r)) { draft.weeklyRate = r }
                        .font(.caption)
                        .buttonStyle(.bordered)
                        .tint(abs(draft.weeklyRate - r) < 0.001 ? Color.brand : .gray)
                }
            }
            let pct = draft.weightKg > 0 ? draft.rate / draft.weightKg * 100 : 0
            let perDay = draft.rate * CalorieCalculator.kcalPerKgPerDay
            let mismatch = WeightRateAdvice.directionMismatch(goal: goal, weightKg: draft.weightKg, targetWeightKg: draft.targetWeightKg)
            let shown = mismatch ? draft.baseline
                : draft.belowFloor && !draft.floorOverride ? draft.floor : max(draft.rawTarget, CalorieCalculator.absoluteMinimum)
            Text(String(format: "约体重的 %.1f%%/周 · 每天%@ %d 千卡 · 目标约 %d 千卡", pct, draft.isLoss ? "缺口" : "盈余", Int(perDay), Int(shown)))
                .font(.caption).foregroundStyle(.secondary)
            ForEach(draft.rateWarnings) { w in
                Label(w.text, systemImage: w.level == .danger ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(w.level == .danger ? .red : .orange)
            }
        }
    }
}

/// 保存资料前的二次确认（减重过快 / 低于建议下限）
struct ProfileSaveGate: ViewModifier {
    @Binding var draft: ProfileDraft
    @Binding var pending: [ProfileDraft.Confirm]
    var onSave: () -> Void

    func body(content: Content) -> some View {
        content.alert(title, isPresented: Binding(get: { !pending.isEmpty }, set: { _ in })) {
            switch pending.first {
            case .rate:
                Button("我了解风险，仍然使用", role: .destructive) {
                    draft.rateConfirmedKg = draft.rate
                    next()
                }
                Button("返回修改", role: .cancel) { pending = [] }
            case .floor:
                Button("按建议下限 \(Int(draft.floor)) 千卡计算") { draft.floorOverride = false; pending.removeFirst(); finishIfDone() }
                Button("我了解风险，低于下限", role: .destructive) { draft.floorOverride = true; next() }
                Button("返回修改", role: .cancel) { pending = [] }
            case nil:
                EmptyView()
            }
        } message: {
            Text(message)
        }
    }

    private var title: String {
        switch pending.first {
        case .rate(.danger): return "减重速度过快"
        case .rate: return "减重速度偏快"
        case .floor: return "低于建议下限"
        default: return ""
        }
    }
    private var message: String {
        let pct = draft.weightKg > 0 ? draft.rate / draft.weightKg * 100 : 0
        switch pending.first {
        case .rate:
            return String(format: "每周 %@，约体重的 %.1f%%。超过 1%%/周时肌肉流失、胆结石、乏力和反弹的风险增加，一般建议每周 0.5–1%%。", WeightUnit.body.text(draft.rate), pct)
        case .floor:
            return "每日目标低于 \(Int(draft.floor)) 千卡（\(draft.sex.title)性建议下限）。长期吃得过少可能营养不足、掉肌肉。确认后最低仍不低于 \(Int(CalorieCalculator.absoluteMinimum)) 千卡；更低属于极低热量饮食，需在「液断」模式下、医生指导下进行。"
        default: return ""
        }
    }

    private func next() {
        pending.removeFirst()
        finishIfDone()
    }
    private func finishIfDone() {
        if pending.isEmpty { onSave() }
    }
}
