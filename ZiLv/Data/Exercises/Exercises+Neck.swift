// 动作库补充数据：由分类脚本按其他 App 动作清单的分类结果批量生成，之后可直接在本文件维护。指导内容为本 App 自己编写。
import Foundation

// MARK: - 颈部：补充动作

extension ExerciseLibrary {
    static let addedNeck: [Exercise] = [
        make("颈部后伸", .neck, .other, 2.5, [.traps]),
        make("颈部前屈", .neck, .other, 2.5, [.traps]),
        make("颈部侧屈", .neck, .other, 2.5, [.traps]),
        make("下巴回收", .neck, .bodyweight, 2.0, [.traps]),
    ]
}

extension ExerciseGuides {
    static let guidesNeck: [String: ExerciseGuide] = [
        "颈部后伸": ExerciseGuide(
            summary: "头部向后仰抬起，练颈后侧肌群，可用颈部器械、负重头带或徒手",
            steps: [
                "俯卧在凳上或坐姿、站姿上身前倾，头部超出支撑面",
                "下巴微收，从略低头位置开始",
                "慢慢把头向后抬到与身体成一直线或略后",
                "顶端停 1 秒后慢慢回到起始位置",
            ],
            cautions: [
                "从极轻负重或徒手开始，循序渐进",
                "动作缓慢，绝不甩头",
                "颈椎有病史者先咨询医生",
            ],
            mistakes: [], breathing: nil, equipment: "颈部器械、头带或杠铃片"),
        "颈部前屈": ExerciseGuide(
            summary: "仰卧或坐姿把头向前屈（颈弯举），练颈前侧肌群",
            steps: [
                "仰卧在凳上，头部超出凳沿，可在额头放垫毛巾的杠铃片并用手扶稳",
                "先轻收下巴，再把头向胸口方向屈起",
                "顶端停 1 秒，慢慢回到与身体平齐",
                "也可用绳索或颈部器械完成",
            ],
            cautions: [
                "从徒手或极轻重量开始",
                "全程慢速，不要后仰过度",
                "颈椎有病史者先咨询医生",
            ],
            mistakes: [], breathing: nil, equipment: "杠铃片、绳索或颈部器械"),
        "颈部侧屈": ExerciseGuide(
            summary: "头部向一侧肩膀方向侧屈，练颈部两侧肌群",
            steps: [
                "坐姿或侧卧，肩膀放松下沉",
                "用器械、头带负重或用手轻推提供阻力",
                "头部向一侧肩膀慢慢侧屈，不转头",
                "回到中立位，做完一侧换另一侧",
            ],
            cautions: [
                "阻力从小开始",
                "不要耸肩代偿",
                "出现头晕、手麻立即停止",
            ],
            mistakes: [], breathing: nil, equipment: "颈部器械或头带"),
        "下巴回收": ExerciseGuide(
            summary: "下巴水平向后收（双下巴动作），激活颈深屈肌，改善头前伸姿势",
            steps: [
                "坐直或靠墙站立，目视前方",
                "下巴水平向后推，像做出双下巴，后脑勺向上延伸",
                "保持 3-5 秒后放松",
                "重复 10-15 次",
            ],
            cautions: [
                "不要低头或仰头，是水平后移",
                "动作轻柔，不痛为度",
            ],
            mistakes: [], breathing: nil, equipment: "无"),
    ]

    static let variantsNeck: [String: GuideVariant] = [
        :
    ]
}
