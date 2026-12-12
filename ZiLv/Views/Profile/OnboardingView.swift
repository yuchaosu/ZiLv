import SwiftUI
import SwiftData

struct OnboardingView: View {
    @Environment(\.modelContext) private var context
    @Environment(HealthKitManager.self) private var health
    @State private var draft = ProfileDraft()
    @State private var reading = false
    @State private var readResult: String?
    @State private var readOK = false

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
                                got.append("体重 " + draft.weightKg.weightText)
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
            .navigationTitle("开始")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        let p = UserProfile()
                        draft.apply(to: p)
                        context.insert(p)
                        context.insert(WeightRecord(weightKg: p.weightKg))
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

    init() {}
    init(_ p: UserProfile) {
        name = p.name; sex = p.sex; birthDate = p.birthDate; heightCm = p.heightCm; weightKg = p.weightKg
        targetWeightKg = p.targetWeightKg; goal = p.goal; activity = p.activity; experience = p.experience
        trainingDays = p.trainingDaysPerWeek; minutes = p.minutesPerSession; hasGym = p.hasGymAccess
        customCalories = p.customCalorieTarget
        weeklyRate = p.weeklyRateKg
    }

    func apply(to p: UserProfile) {
        p.name = name; p.sex = sex; p.birthDate = birthDate; p.heightCm = heightCm; p.weightKg = weightKg
        p.targetWeightKg = targetWeightKg; p.goal = goal; p.activity = activity; p.experience = experience
        p.trainingDaysPerWeek = trainingDays; p.minutesPerSession = minutes; p.hasGymAccess = hasGym
        p.customCalorieTarget = customCalories
        p.weeklyRateKg = goal.rateOptions.contains(weeklyRate) ? weeklyRate : goal.defaultRate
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
            NumberField(title: "体重", value: $draft.weightKg.inWeightUnit(), unit: WeightUnit.current.symbol, fractionDigits: 1,
                        range: WeightUnit.current.range(kg: 30...200))
            NumberField(title: "目标体重", value: $draft.targetWeightKg.inWeightUnit(), unit: WeightUnit.current.symbol, fractionDigits: 1,
                        range: WeightUnit.current.range(kg: 30...200))
        }
        Section("目标与习惯") {
            Picker("健身目的", selection: $draft.goal) {
                ForEach(FitnessGoal.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            .onChange(of: draft.goal) { _, g in
                if !g.rateOptions.contains(draft.weeklyRate) { draft.weeklyRate = g.defaultRate }
            }
            if !draft.goal.rateOptions.isEmpty {
                Picker(draft.goal.rateTitle, selection: $draft.weeklyRate) {
                    ForEach(draft.goal.rateOptions, id: \.self) { Text(FitnessGoal.rateLabel($0)).tag($0) }
                }
                .pickerStyle(.segmented)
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
