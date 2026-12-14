import SwiftUI

extension CyclePhase {
    var color: Color {
        switch self {
        case .menstrual: return .cycleMenstrual
        case .follicular: return .cycleFollicular
        case .fertile: return .cycleFertile
        case .luteal: return .cycleLuteal
        }
    }
}

extension Color {
    static let cycleMenstrual = Color(red: 0.92, green: 0.27, blue: 0.40)
    static let cycleFollicular = Color(red: 0.30, green: 0.70, blue: 0.48)
    static let cycleFertile = Color(red: 0.10, green: 0.62, blue: 0.72)
    static let cycleOvulation = Color(red: 0.12, green: 0.42, blue: 0.88)
    static let cycleLuteal = Color(red: 0.58, green: 0.44, blue: 0.86)
}

/// 按阶段给出的一般性训练与饮食参考（固定文案，个体差异较大；不是医疗建议）
enum CycleTips {
    struct Tip {
        var training: [String]
        var diet: [String]
    }

    static func tip(for phase: CyclePhase) -> Tip {
        switch phase {
        case .menstrual:
            return Tip(
                training: [
                    "按身体感觉调整，无需刻意停训；状态好时可正常训练",
                    "轻中度有氧（快走、骑车）、瑜伽和拉伸可能让经期不适感觉轻一些",
                    "痛经明显或经量多时降低强度，避免憋气类大重量动作",
                ],
                diet: [
                    "补铁：红肉、动物肝脏/血、深绿叶菜，同餐搭配维生素 C（柑橘、彩椒）促进吸收",
                    "浓茶、咖啡与补铁餐间隔 1 小时以上",
                    "多喝温水；饮食中适量吃深海鱼等富含 Omega-3 的食物",
                ])
        case .follicular:
            return Tip(
                training: [
                    "雌激素回升、恢复较快，适合高强度间歇和大重量力量训练",
                    "力量进步窗口：可尝试加重量、冲击个人纪录、学习新动作",
                ],
                diet: [
                    "按常规目标饮食，保证蛋白质（每公斤体重 1.4–1.8 克）",
                    "碳水集中安排在训练前后，支持高强度训练",
                ])
        case .fertile:
            return Tip(
                training: [
                    "体能通常处于较好状态，可继续高强度训练",
                    "部分研究提示此时韧带松弛度略增，注意充分热身和落地、变向动作的技术",
                ],
                diet: [
                    "正常饮食，注意蛋白质与蔬果摄入",
                    "此阶段为易孕期：备孕可重点关注；避孕请勿依赖本预测",
                ])
        case .luteal:
            return Tip(
                training: [
                    "孕酮使体温升高约 0.3–0.5 ℃，耐热能力下降，热环境训练注意补水和电解质",
                    "疲劳感明显时可适当降低强度，改为中等强度有氧或技术练习",
                    "经前几天睡眠可能变差，优先保证恢复",
                ],
                diet: [
                    "静息代谢略升约 100–300 千卡/天，食欲增加属正常，注意控制总量",
                    "多选高蛋白、高纤维食物增加饱腹感，零食提前准备健康选项",
                    "经前可以少盐、少咖啡因和酒精，部分人会觉得浮肿感和情绪波动轻一些；奶制品、坚果含钙镁",
                ])
        }
    }

    static let disclaimer = "预测基于你的历史记录推算，仅供参考，不构成医疗建议，不能用于避孕，也不能替代医疗诊断。若周期持续短于 21 天或长于 45 天、经期超过 7 天、经量异常或痛经严重，请咨询医生。"

    static let irregularNote = "你的周期长度波动较大（标准差超过 7 天），预测的可靠性较低，仅供参考。"
}
