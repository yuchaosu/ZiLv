import SwiftUI

/// 每种饮食模式的说明：是什么、怎么做、证据怎么说（简短、如实）
struct DietModeInfo {
    var what: String
    var how: [String]
    var evidence: String
    var sources: [String]

    static func of(_ m: DietMode) -> DietModeInfo {
        switch m {
        case .standard:
            return DietModeInfo(
                what: "每天吃得比消耗少一点（常见缺口 300–750 千卡），三大营养素均衡。",
                how: ["按首页的饮食目标吃，记录尽量完整", "每餐有蛋白质和蔬菜，主食适量", "每周称重 2–3 次，看趋势而不是单日数字"],
                evidence: "减脂效果主要取决于总热量缺口。多项随机试验和荟萃分析显示，在热量相同的情况下，不同饮食方式的减重效果相近，关键是能长期坚持。",
                sources: ["《成人肥胖食养指南（2024年版）》国家卫生健康委", "NIH / NHLBI 成人超重与肥胖指南", "DIETFITS 随机试验（JAMA 2018）"])
        case .timeRestricted:
            return DietModeInfo(
                what: "把一天的进食集中在固定时间段：16:8（8 小时内吃）、18:6、20:4，或一日一餐。断食时段可以喝水、无糖茶、黑咖啡。",
                how: ["选一个每天都能做到的开饭时间", "窗口内仍按饮食目标吃，不要报复性进食", "先从 12–14 小时开始，适应后再延长", "进食窗口内保证蛋白质，配合力量训练"],
                evidence: "限时进食主要通过让人少吃来减重。2022 年一项在中国进行的 12 个月随机试验发现，在同样限制热量的前提下，再加上限时进食并没有额外减重。2024 年美国心脏协会会议上关于「进食窗口少于 8 小时与心血管死亡相关」的摘要是观察性研究、当时未经同行评审，不能说明因果。",
                sources: ["Liu 等，NEJM 2022（限时进食 + 限能量 RCT）", "AHA EPI|Lifestyle 2024 会议摘要（观察性）", "《成人肥胖食养指南（2024年版）》"])
        case .fiveTwo:
            return DietModeInfo(
                what: "每周选 2 天（不相邻）吃约 500 千卡（女）/ 600 千卡（男），其余 5 天正常吃。本 App 会把正常日的目标调高一点，让一周平均热量与设定的缺口一致。",
                how: ["轻断食日安排在不太忙、没有聚餐的日子", "轻断食日以蛋白质和蔬菜为主，多喝水", "正常日按目标吃，不要补偿性大吃"],
                evidence: "随机试验显示 5:2 与每天限能量的减重效果相近，有些人觉得只需两天控制更容易坚持，也有人觉得轻断食日难熬。",
                sources: ["Harvie 等，Int J Obes 2011", "Headland 等，Nutrients 2016 综述"])
        case .alternateDay:
            return DietModeInfo(
                what: "从起始日开始，一天轻断食（约 500–600 千卡或维持量的 25%）、一天正常吃，交替进行。正常日的目标会相应调高，使平均热量与设定的缺口一致。",
                how: ["设定起始日（这一天是轻断食日）", "轻断食日吃够蛋白质，多喝水", "感觉头晕、乏力明显时改回普通限能量"],
                evidence: "一些短期试验中，隔日断食比每天限能量多减一点；但 1 年的随机试验没有显著差别，且中途退出的人更多。",
                sources: ["Trepanowski 等，JAMA Intern Med 2017", "Cochrane / 多项荟萃分析（间歇性断食）"])
        case .lowCarb:
            return DietModeInfo(
                what: "碳水每天 ≤ 约 100 g 或总热量的 26%，蛋白质保持较高，脂肪补足其余热量。",
                how: ["主食减量，优先全谷物、豆类", "多吃蔬菜、鱼禽蛋肉、豆制品", "首页和饮食页会显著显示「碳水还剩多少」"],
                evidence: "低碳水在前几个月减得稍快（一部分是水分），12 个月时与低脂饮食效果相近。",
                sources: ["DIETFITS 随机试验（JAMA 2018）", "《成人肥胖食养指南（2024年版）》"])
        case .keto:
            return DietModeInfo(
                what: "净碳水每天 20–50 g（默认 30 g，可调），蛋白质保持较高，其余热量主要来自脂肪。",
                how: ["主食、甜食、含糖饮料基本不吃", "选择橄榄油、坚果、鱼类等较好的脂肪", "初期可能出现乏力、头痛（俗称「酮流感」），注意补水和盐", "痛风、肾病、孕期、使用降糖药者需先咨询医生"],
                evidence: "与低脂饮食相比，生酮在 12 个月时平均多减约 1 kg，差别不大；部分人低密度脂蛋白胆固醇会升高。坚持难度较高。",
                sources: ["Bueno 等，Br J Nutr 2013 荟萃分析", "《成人肥胖食养指南（2024年版）》"])
        case .carbCycling:
            return DietModeInfo(
                what: "训练日（按当前训练计划或当天记录的力量训练）多吃碳水、热量略高；休息日少吃碳水、热量略低；一周总热量与设定的缺口一致。",
                how: ["训练日碳水安排在训练前后", "休息日碳水约 1 g/kg，用蔬菜和蛋白质填饱", "首页会显示今天是高碳日还是低碳日"],
                evidence: "目前缺少专门的高质量对照研究。它本质上仍是控制每周总热量，只是按训练分配碳水，适合力量训练较多的人。",
                sources: ["ISSN 关于饮食与体成分的立场声明（2017）"])
        case .highProtein:
            return DietModeInfo(
                what: "蛋白质每天 1.6–2.2 g/kg（默认 1.8），可以作为开关与任何模式组合。",
                how: ["每餐一掌心大小的蛋白质（鱼、禽、蛋、瘦肉、豆制品、奶）", "配合每周 2–3 次力量训练", "肾病患者需先咨询医生"],
                evidence: "在热量缺口下，较高的蛋白质（约 1.6 g/kg 以上）配合力量训练有助于保留肌肉，也更扛饿。",
                sources: ["Morton 等，Br J Sports Med 2018 荟萃分析", "ISSN 蛋白质立场声明（2017）"])
        case .plate211:
            return DietModeInfo(
                what: "每餐按餐盘比例：蔬菜 2 份、蛋白质 1 份、主食 1 份（水果算主食），不强调精确计算热量。",
                how: ["半盘蔬菜，四分之一盘蛋白质，四分之一盘主食", "记录饮食时可以看每餐的餐盘比例", "热量统计仍然保留，只是不作为重点"],
                evidence: "这是把平衡膳食落实到每一餐的简便方法，执行门槛低。专门针对它的随机试验较少，效果主要来自整体饮食质量和份量控制。",
                sources: ["《中国居民膳食指南（2022）》平衡膳食餐盘", "《成人肥胖食养指南（2024年版）》"])
        case .mealReplacement:
            return DietModeInfo(
                what: "每天用营养完整的代餐（奶昔、代餐粉等）替代 1–2 餐，其余正常吃。可以保存常用的代餐，一键记录。",
                how: ["选蛋白质 ≥ 15 g、营养标签完整的代餐", "其余餐吃够蔬菜和蛋白质", "全天总热量仍不低于建议下限"],
                evidence: "荟萃分析显示，包含代餐的方案 1 年内比常规饮食建议平均多减约 1–2.5 kg。",
                sources: ["Astbury 等，Obesity Reviews 2019 荟萃分析", "《成人肥胖食养指南（2024年版）》"])
        case .vlcd:
            return DietModeInfo(
                what: "每天 ≤ 800 千卡，通常用营养完整的配方代餐（液断）。只适合 BMI 较高、在医生监督下进行，最多 12 周。",
                how: ["开始前由医生评估，期间定期复查（电解质、心电图等）", "每天保证蛋白质、饮水和电解质", "结束后 1–2 周逐步复食", "出现心慌、头晕、胸痛等立即停止并就医"],
                evidence: "短期减重明显快于普通限能量，但 1 年以后的效果相近。风险包括胆结石、电解质紊乱、心律失常等，在没有监督、营养不完整时可能出现严重后果。美国 NIH 和英国 NICE 建议只在医疗监督下使用，且一般不超过 12 周。",
                sources: ["NIH / NHLBI 成人超重与肥胖指南", "NICE 肥胖管理指南（CG189 / NG246）", "DiRECT 研究（Lancet 2018，医疗团队支持下的全代餐）"])
        }
    }
}

struct DietModeInfoView: View {
    let mode: DietMode

    var body: some View {
        let info = DietModeInfo.of(mode)
        List {
            Section("是什么") { Text(info.what) }
            Section("怎么做") {
                ForEach(info.how, id: \.self) { Label($0, systemImage: "checkmark.circle").font(.subheadline) }
            }
            Section("证据怎么说") { Text(info.evidence).font(.subheadline) }
            Section {
                ForEach(info.sources, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
            } header: {
                Text("参考来源")
            } footer: {
                Text("无论哪种方式，都要保证蛋白质并坚持力量训练，帮助减脂时保住肌肉。以上为一般信息，仅供参考，不构成医疗建议，不能代替医生的个体建议。")
            }
        }
        .navigationTitle(mode.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 断食类模式的禁忌情况
enum Contraindication: String, CaseIterable, Identifiable {
    case minor, pregnant, insulin, eatingDisorder, heart, kidney, gout, diuretics
    var id: String { rawValue }
    var title: String {
        switch self {
        case .minor: return "未满 18 岁"
        case .pregnant: return "怀孕或哺乳中"
        case .insulin: return "1 型糖尿病，或在用胰岛素 / 磺脲类降糖药"
        case .eatingDisorder: return "有进食障碍史（暴食、催吐、厌食等）"
        case .heart: return "心脏病或心律问题"
        case .kidney: return "肾病"
        case .gout: return "痛风"
        case .diuretics: return "正在服用利尿剂等影响电解质的药物"
        }
    }
}

/// 断食类模式（限时 / 5:2 / 隔日）开启前的一次性自查
struct FastingPrecheckView: View {
    let mode: DietMode
    var onConfirm: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var checked: Set<Contraindication> = []
    @State private var consulted = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("开启「\(mode.title)」前，请确认以下情况。有任何一项时，断食可能带来低血糖、电解质紊乱或诱发进食问题，建议先咨询医生。")
                        .font(.subheadline)
                }
                Section("我有以下情况") {
                    ForEach(Contraindication.allCases) { c in
                        Toggle(c.title, isOn: Binding(get: { checked.contains(c) }, set: { on in
                            if on { checked.insert(c) } else { checked.remove(c) }
                        }))
                    }
                }
                if !checked.isEmpty {
                    Section {
                        Label("存在上述情况时，不建议自行断食。可以选择「普通限能量」或「高蛋白」等方式。", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                        Toggle("我已咨询医生，医生同意", isOn: $consulted)
                    }
                }
                Section {
                    Button(checked.isEmpty ? "以上都没有，开启" : "仍然开启") {
                        onConfirm()
                        dismiss()
                    }
                    .disabled(!checked.isEmpty && !consulted)
                } footer: {
                    Text("这个自查只做一次；之后切换其他断食类模式不再询问（液断除外，需要单独确认）。")
                }
            }
            .navigationTitle("开始前确认")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
    }
}
