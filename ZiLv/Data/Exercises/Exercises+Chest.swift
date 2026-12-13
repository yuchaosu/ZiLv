// 动作库补充数据：由分类脚本按其他 App 动作清单的分类结果批量生成，之后可直接在本文件维护。指导内容为本 App 自己编写。
import Foundation

// MARK: - 胸：补充动作

extension ExerciseLibrary {
    static let addedChest: [Exercise] = [
        make("前锯肌上推", .chest, .dumbbell, 3.0, [.chest, .shoulders]),
        make("T字俯卧撑", .chest, .bodyweight, 4.5, [.chest, .triceps, .shoulders, .obliques]),
    ]
}

extension ExerciseGuides {
    static let guidesChest: [String: ExerciseGuide] = [
        "前锯肌上推": ExerciseGuide(
            summary: "仰卧把哑铃向天花板方向再推高一点（肩胛前伸），练前锯肌",
            steps: [
                "仰卧，手臂伸直举哑铃在肩上方",
                "手肘保持伸直，只让肩胛骨向前把哑铃推高几厘米",
                "停 1 秒后让肩胛慢慢回落",
                "动作幅度小，感受腋下肋骨处发力",
            ],
            cautions: [
                "重量适中即可",
                "不要屈肘变成卧推",
            ],
            mistakes: [], breathing: nil, equipment: "哑铃"),
    ]

    static let variantsChest: [String: GuideVariant] = [
        "T字俯卧撑": GuideVariant(base: "俯卧撑", summary: "推起后转体成侧平板、手臂指向上方，俯卧撑加躯干旋转",
            keyPoints: [
                "做一次俯卧撑（可以跪姿）",
                "推起后身体转向一侧，一只手向上伸直，身体成 T 字",
                "转回撑地，再做下一次",
                "两侧交替，转体时髋部和肩膀一起转",
            ], equipment: "无", replacesSteps: true),
    ]
}
