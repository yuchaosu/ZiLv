import SwiftUI

/// 饮食模式推荐：几个问题 → 前 3 个推荐 + 其余全部列出（含不推荐的原因）
struct DietRecommendView: View {
    @Bindable var profile: UserProfile
    var onChoose: (DietMode) -> Void
    @State private var quiz = DietQuiz()
    @State private var showResults = false

    var body: some View {
        Group {
            if showResults { results } else { questions }
        }
        // 使用指南：「查看推荐」由引导拦下，直接显示结果（不保存答案）
        .onTourRequest("recommend.showResults") { withAnimation { showResults = true } }
        .navigationTitle(showResults ? "推荐的饮食模式" : "帮我推荐")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // 使用指南：从问卷开始，填一个偏快的示例目标（答案不保存）
            if TourDemo.dietModeActive {
                quiz.kgToLose = TourDemo.quizKgToLose
                quiz.weeks = TourDemo.quizWeeks
                return
            }
            if let q = DietQuiz.decode(profile.dietQuizData) {
                quiz = q
                showResults = true
            } else {
                // 默认按当前体重和目标体重估计
                quiz.kgToLose = max(0, ((profile.weightKg - profile.targetWeightKg) * 10).rounded() / 10)
                let rate = max(profile.goal.clampedRate(profile.weeklyRateKg), 0.25)
                quiz.weeks = max(4, Int((quiz.kgToLose / rate).rounded(.up)))
            }
        }
    }

    // MARK: 问题

    private var questions: some View {
        ScrollViewReader { proxy in
        Form {
            Section {
                LabeledContent("年龄 / 性别", value: "\(profile.age) 岁 · \(profile.sex.title)")
                LabeledContent("BMI", value: String(format: "%.1f（%@）", profile.body.bmi, profile.body.bmiCategory))
            } header: {
                Text("基本情况（来自个人资料）")
            }
            Section {
                NumberField(title: "想减", value: $quiz.kgToLose.inWeightUnit(WeightUnit.body), unit: WeightUnit.body.symbol, fractionDigits: 1,
                            range: WeightUnit.body.range(kg: 0...100))
                Stepper("计划 \(quiz.weeks) 周", value: $quiz.weeks, in: 2...104)
                let pct = DietRecommender.requiredPercent(quiz, weightKg: profile.weightKg)
                VStack(alignment: .leading, spacing: 6) {
                    Text("相当于每周 \(WeightUnit.body.text(DietRecommender.requiredRate(quiz)))，约体重的 \(String(format: "%.1f", pct))%")
                        .font(.caption).foregroundStyle(pct > 1 ? Color.orange : .secondary)
                    if pct > 1 {
                        Text("每周超过体重的 1% 较难做到，也更容易掉肌肉。建议放宽到每周 0.5–1%。")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
                .tourAnchor("recommend.goal")
            } header: {
                Text("目标")
            }
            Section {
                Toggle("糖尿病，且用胰岛素或磺脲类药", isOn: $quiz.diabetesMeds)
                Toggle("心脏、心律或血压问题", isOn: $quiz.heartOrBP)
                Toggle("有过进食障碍", isOn: $quiz.eatingDisorder)
                if profile.sex == .female { Toggle("怀孕或哺乳中", isOn: $quiz.pregnantOrNursing) }
                Toggle("肾病", isOn: $quiz.kidney)
                Toggle("痛风", isOn: $quiz.gout)
                Toggle("有医生在指导我减重", isOn: $quiz.clinicianSupervised)
            } header: {
                Text("健康情况（可选）")
            } footer: {
                Text("只用于排除不合适的方式，保存在本机。")
            }
            Section {
                choice("能忍受饥饿吗", $quiz.hungerTolerance, ["很怕饿", "一般", "不太怕饿"])
                choice("作息规律、能固定开饭时间吗", $quiz.scheduleRegularity, ["不规律", "一般", "很规律"])
                choice("外食或聚餐多吗", $quiz.socialEating, ["很少", "有时", "经常"])
                choice("喜欢主食 / 甜食吗", $quiz.carbLove, ["不太喜欢", "一般", "很喜欢"])
                Stepper("每周力量训练 \(quiz.strengthPerWeek) 次", value: $quiz.strengthPerWeek, in: 0...7)
            } header: {
                Text("坚持难度")
            }
            Section {
                Button {
                    if !TutorialCenter.isActive { profile.dietQuizData = quiz.encoded() }
                    withAnimation { showResults = true }
                } label: {
                    Text("查看推荐").frame(maxWidth: .infinity).bold()
                }
                .tourAnchor("recommend.show")
                .id("recommend.show")
            }
        }
        .onTourRequest("recommend.scroll.show") { withAnimation { proxy.scrollTo("recommend.show", anchor: .center) } }
        }
        .keyboardDoneButton()
    }

    private func choice(_ title: String, _ value: Binding<Int>, _ options: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline)
            Picker(title, selection: value) {
                ForEach(options.indices, id: \.self) { Text(options[$0]).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }

    // MARK: 结果

    private var results: some View {
        let person = DietRecommender.person(profile)
        let all = DietRecommender.rank(person, quiz)
        let top = Array(all.filter { !$0.excluded }.prefix(3))
        let rest = all.filter { r in !top.contains { $0.mode == r.mode } }
        return List {
            if DietRecommender.unrealistic(quiz, weightKg: profile.weightKg) {
                Section {
                    Label("目标速度约每周 \(String(format: "%.1f", DietRecommender.requiredPercent(quiz, weightKg: profile.weightKg)))% 体重，偏快。推荐按每周 0.5–1% 计算。",
                          systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
                }
            }
            Section {
                ForEach(CoachAdvice.lines(for: .dietMode)) { CoachLineView(line: $0, font: .subheadline) }
                ForEach(Array(top.enumerated()), id: \.element.id) { i, r in
                    Button { onChoose(r.mode) } label: { card(r, rank: i + 1) }
                        .buttonStyle(.plain)
                        .tourAnchor(i == 0 ? "recommend.top" : nil)
                }
            } header: {
                Text("最适合你的前 3 种")
            } footer: {
                Text("点一下即可开启。推荐只是建议，不构成医疗建议；有基础疾病请先咨询医生。")
            }
            Section("其他方式") {
                ForEach(rest) { r in
                    Button { onChoose(r.mode) } label: { row(r) }
                        .buttonStyle(.plain)
                }
            }
            Section {
                Button("重新回答问题") { withAnimation { showResults = false } }
            }
        }
    }

    private func card(_ r: DietRecommender.Result, rank: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("推荐 \(rank)").font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Color.brand.opacity(0.15), in: Capsule()).foregroundStyle(Color.brand)
                Label(r.mode.title, systemImage: r.mode.symbol).font(.headline)
                Spacer()
                Text("\(Int(r.score)) 分").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Text(r.reason).font(.subheadline)
            HStack(spacing: 12) {
                PainMeter(pain: r.pain)
                Text("每周约 \(lossText(r.weeklyLoss))").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(r.cautions, id: \.self) { Label($0, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.orange) }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func row(_ r: DietRecommender.Result) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(r.mode.title, systemImage: r.mode.symbol).font(.subheadline.bold())
                    .foregroundStyle(r.excluded ? .secondary : .primary)
                Spacer()
                if r.excluded {
                    Text("不推荐").font(.caption).foregroundStyle(.red)
                } else {
                    Text("\(Int(r.score)) 分").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            if let why = r.excludedReason {
                Text(why).font(.caption).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 12) {
                    PainMeter(pain: r.pain)
                    Text("每周约 \(lossText(r.weeklyLoss))").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(r.cautions, id: \.self) { Text("注意：" + $0).font(.caption).foregroundStyle(.orange) }
            }
        }
        .contentShape(Rectangle())
    }

    private func lossText(_ r: ClosedRange<Double>) -> String {
        let u = WeightUnit.body
        return String(format: "%.1f–%.1f %@", u.fromKg(r.lowerBound), u.fromKg(r.upperBound), u.symbol)
    }
}

/// 痛苦程度：低 / 中 / 高
struct PainMeter: View {
    let pain: DietRecommender.Pain
    var body: some View {
        HStack(spacing: 4) {
            Text("痛苦程度").font(.caption).foregroundStyle(.secondary)
            ForEach(0..<3, id: \.self) { i in
                Capsule().fill(i <= pain.rawValue ? color : Color(.tertiarySystemFill)).frame(width: 14, height: 6)
            }
            Text(pain.title).font(.caption.bold()).foregroundStyle(color)
        }
    }
    private var color: Color { [Color.green, .orange, .red][pain.rawValue] }
}
