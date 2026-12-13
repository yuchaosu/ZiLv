import SwiftUI
import SwiftData

/// 液断 / 极低热量：开启前的完整警示（必须滚动到底、勾选并确认在医生指导下进行）
struct VLCDWarningView: View {
    @Bindable var profile: UserProfile
    var onConfirm: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var reachedBottom = false
    @State private var checked: Set<Contraindication> = []
    @State private var noneApply = false
    @State private var doctorAware = false
    @State private var supervised = false
    @State private var weeks = 8
    @State private var kcal = 800.0

    private var canConfirm: Bool {
        reachedBottom && supervised && (checked.isEmpty ? noneApply : doctorAware)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                // LazyVStack：底部内容真正出现在屏幕上时才算「读完」
                LazyVStack(alignment: .leading, spacing: 18) {
                    Label("请先完整阅读", systemImage: "exclamationmark.triangle.fill")
                        .font(.title3.bold()).foregroundStyle(.red)
                        .tourAnchor("vlcd.title")
                    Text("液断 / 极低热量饮食（VLCD）指每天摄入不超过 800 千卡。它能在短期内明显减重，但风险也明显高于普通的限能量饮食。")

                    block("可能的风险", [
                        "心律失常，电解质紊乱（低钾、低钠、低镁）",
                        "胆结石（体重快速下降时较常见）",
                        "肌肉流失、乏力、怕冷、脱发",
                        "低血糖、头晕，尤其在用降糖药时",
                        "停止后体重反弹",
                        "在没有医疗监督、营养不完整的情况下，曾有罕见的心源性猝死报告",
                    ])
                    block("指南怎么说", [
                        "美国 NIH 和英国 NICE 建议：只在医疗监督下使用",
                        "一般用于 BMI ≥ 30 的成人，持续时间不超过 12 周",
                        "需使用营养完整的配方产品，并定期复查",
                    ])

                    VStack(alignment: .leading, spacing: 8) {
                        Text("禁忌情况自查").font(.headline)
                        ForEach(Contraindication.allCases) { c in
                            Toggle(c.title, isOn: Binding(get: { checked.contains(c) }, set: { on in
                                if on { checked.insert(c); noneApply = false } else { checked.remove(c) }
                            }))
                            .font(.subheadline)
                        }
                        if checked.isEmpty {
                            Toggle("以上情况我都没有", isOn: $noneApply).font(.subheadline.bold())
                        } else {
                            Text("存在上述情况时，液断的风险更高，请勿自行进行。").font(.subheadline).foregroundStyle(.red)
                            Toggle("医生已了解以上情况，并同意我进行", isOn: $doctorAware).font(.subheadline.bold())
                        }
                    }
                    .padding()
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))

                    VStack(alignment: .leading, spacing: 8) {
                        Text("计划").font(.headline)
                        Stepper("计划时长：\(weeks) 周", value: $weeks, in: 1...VLCDPlan.maxWeeks)
                        Stepper("每日热量：\(Int(kcal)) 千卡", value: $kcal, in: VLCDPlan.minKcal...VLCDPlan.maxKcal, step: 50)
                        Text("最长 12 周。到期后自动切回「普通限能量」，并显示 1–2 周的复食指导。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding()
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))

                    block("出现这些症状立即停止并就医", VLCDSymptoms.list)

                    Toggle("我在医生指导下进行", isOn: $supervised).font(.headline)

                    Button {
                        guard !TutorialCenter.isActive else { return }
                        profile.vlcdPlannedWeeks = weeks
                        profile.vlcdKcal = kcal
                        profile.vlcdStartDate = Date.now.startOfDay
                        profile.vlcdRefeedUntil = nil
                        profile.fastingPrecheckDone = true
                        profile.dietMode = .vlcd
                        onConfirm()
                        dismiss()
                    } label: {
                        Text(reachedBottom ? "确认开启液断" : "请滚动阅读全部内容").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).tint(.red)
                    .disabled(!canConfirm)
                    .tourAnchor("vlcd.confirm")
                    .id("vlcd.confirm")
                    Text("本页内容为一般信息，仅供参考，不构成医疗建议。").font(.caption2).foregroundStyle(.secondary)
                        .onAppear { reachedBottom = true }
                }
                .padding()
            }
            .onTourRequest("vlcd.scroll.confirm") { withAnimation { proxy.scrollTo("vlcd.confirm", anchor: .center) } }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("液断 / 极低热量")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.tourAnchor("vlcd.cancel") } }
        }
        .tourScreen("vlcd")
    }

    private func block(_ title: String, _ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            ForEach(items, id: \.self) { Label($0, systemImage: "circle.fill").labelStyle(BulletLabel()).font(.subheadline) }
        }
    }
}

private struct BulletLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•").foregroundStyle(.secondary)
            configuration.title
        }
    }
}

enum VLCDSymptoms {
    static let list = ["心慌、心悸或心跳不规律", "头晕、眼前发黑或晕厥", "胸痛、胸闷", "严重乏力、肌肉无力或抽筋", "意识模糊、反应迟钝"]
}

struct VLCDSymptomsView: View {
    var body: some View {
        List {
            Section {
                ForEach(VLCDSymptoms.list, id: \.self) { Label($0, systemImage: "exclamationmark.circle").foregroundStyle(.red) }
            } header: {
                Text("出现以下症状，立即停止并就医")
            } footer: {
                Text("情况紧急时请拨打当地急救电话（中国大陆 120，美国 911）。就医时告诉医生你正在进行极低热量饮食、每天大约吃多少、持续了多久。")
            }
        }
        .navigationTitle("停止信号")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 复食指导：液断结束后 1–2 周逐步恢复
struct RefeedGuideView: View {
    var body: some View {
        List {
            Section {
                Text("液断结束后，消化系统和代谢需要时间适应。逐步增加食物种类和热量，可以减少腹胀、腹泻、水肿和反弹。")
                    .font(.subheadline)
            }
            Section("第 1–3 天") {
                Text("每天约 1000–1200 千卡：继续 1–2 餐配方代餐，另 1 餐吃清淡的蛋白质 + 煮软的蔬菜，少量多餐。")
            }
            Section("第 4–7 天") {
                Text("每天约 1200–1500 千卡：恢复 2 顿正常饭，加入少量主食（粥、软米饭、全麦面包），观察肠胃反应。")
            }
            Section("第 2 周") {
                Text("逐步回到「普通限能量」的目标，三餐正常，保证蛋白质和力量训练。体重回升 1–2 kg 多为水分和糖原，属于正常。")
            }
            Section {
                Text("以上为一般参考，具体安排请遵从医生的指导。如果有糖尿病、高血压等，恢复饮食期间可能需要医生调整用药。仅供参考，不构成医疗建议。").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("复食指导")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 首页：液断进行中横幅（第 N / 共 M 天、每日检查、停止信号、一键停止）
struct VLCDBanner: View {
    @Bindable var profile: UserProfile
    let proteinToday: Double
    @Environment(\.modelContext) private var context
    @State private var confirmStop = false
    @State private var checks = VLCDChecks.today()

    var body: some View {
        if case .active(let day, let total) = VLCDPlan.status(start: profile.vlcdStartDate, plannedWeeks: profile.vlcdPlannedWeeks) {
            let pMin = VLCDPlan.proteinMinimum(weightKg: profile.weightKg, kcal: min(profile.vlcdKcal, VLCDPlan.maxKcal))
            Card {
                HStack {
                    Label("液断 第 \(day) / \(total) 天", systemImage: "exclamationmark.triangle.fill")
                        .font(.headline).foregroundStyle(.red)
                    Spacer()
                    Text("医生指导下进行").font(.caption2).foregroundStyle(.secondary)
                }
                ProgressView(value: Double(day), total: Double(total)).tint(.red)
                VStack(alignment: .leading, spacing: 6) {
                    checkRow("蛋白质 \(Int(proteinToday)) / 至少 \(Int(pMin)) g", done: proteinToday >= pMin, key: nil)
                    checkRow("饮水 ≥ 2 升", done: checks.contains("fluids"), key: "fluids")
                    checkRow("按配方 / 医嘱补充电解质（钠、钾、镁）", done: checks.contains("electrolytes"), key: "electrolytes")
                }
                HStack {
                    NavigationLink { VLCDSymptomsView() } label: {
                        Label("出现这些症状立即停止", systemImage: "cross.case").font(.caption)
                    }
                    Spacer()
                    Button("停止液断", role: .destructive) { confirmStop = true }
                        .font(.caption.bold()).buttonStyle(.bordered).tint(.red)
                }
            }
            .alert("停止液断？", isPresented: $confirmStop) {
                Button("停止", role: .destructive) {
                    VLCDPlan.stop(profile)
                    WatchSync.shared.pushToday()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("切回「普通限能量」，首页会显示 1–2 周的复食指导。")
            }
        }
    }

    private func checkRow(_ title: String, done: Bool, key: String?) -> some View {
        Button {
            guard let key else { return }
            checks = VLCDChecks.toggle(key)
        } label: {
            Label(title, systemImage: done ? "checkmark.circle.fill" : "circle")
                .font(.subheadline)
                .foregroundStyle(done ? Color.green : .primary)
        }
        .buttonStyle(.plain)
        .disabled(key == nil)
    }
}

/// 液断每日检查（饮水、电解质），按天存在 UserDefaults
enum VLCDChecks {
    static let key = "vlcd_daily_checks"
    static func today(_ now: Date = .now) -> Set<String> {
        let prefix = DayKey.string(from: now) + "|"
        let all = UserDefaults.standard.stringArray(forKey: key) ?? []
        return Set(all.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) })
    }
    static func toggle(_ item: String, now: Date = .now) -> Set<String> {
        let prefix = DayKey.string(from: now) + "|"
        // 只保留今天的记录
        var mine = (UserDefaults.standard.stringArray(forKey: key) ?? []).filter { $0.hasPrefix(prefix) }
        if let i = mine.firstIndex(of: prefix + item) { mine.remove(at: i) } else { mine.append(prefix + item) }
        UserDefaults.standard.set(mine, forKey: key)
        return today(now)
    }
}

/// 首页：液断结束后的复食提醒
struct RefeedBanner: View {
    let until: Date
    var body: some View {
        NavigationLink { RefeedGuideView() } label: {
            Card {
                HStack {
                    Label("复食期：逐步恢复正常饮食", systemImage: "leaf.arrow.triangle.circlepath").font(.subheadline.bold())
                    Spacer()
                    Text("到 \(until.formatted(.dateTime.month().day().locale(.zhCN)))").font(.caption).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }
}
