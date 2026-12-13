// 动作库补充数据：由分类脚本按其他 App 动作清单的分类结果批量生成，之后可直接在本文件维护。指导内容为本 App 自己编写。
import Foundation

// MARK: - 全身：补充动作

extension ExerciseLibrary {
    static let addedFullBody: [Exercise] = [
        make("火箭推", .fullBody, .barbell, 8.0, [.quads, .glutes, .shoulders, .triceps]),
        make("雪橇推", .fullBody, .other, 8.0, [.quads, .glutes, .calves, .shoulders], .time),
        make("雪橇拖拽", .fullBody, .other, 7.0, [.quads, .glutes, .hamstrings], .time),
        make("尺蠖爬", .fullBody, .bodyweight, 4.0, [.abs, .shoulders, .hamstrings], .reps),
        make("坐姿雪橇蹬推", .fullBody, .other, 6.0, [.quads, .glutes], .time),
        make("翻举", .fullBody, .dumbbell, 6.0, [.shoulders, .glutes, .quads, .hamstrings, .traps, .triceps]),
        make("相扑高拉", .fullBody, .kettlebell, 6.0, [.glutes, .traps, .shoulders, .quads, .hamstrings]),
        make("过头负重行走", .fullBody, .kettlebell, 5.0, [.shoulders, .abs, .traps], .time),
        make("高翻推举", .fullBody, .kettlebell, 6.0, [.shoulders, .glutes, .hamstrings, .triceps, .traps]),
    ]
}

extension ExerciseGuides {
    static let guidesFullBody: [String: ExerciseGuide] = [
        "雪橇推": ExerciseGuide(
            summary: "双手推着负重雪橇向前冲，练腿部力量和体能",
            steps: [
                "双手握住雪橇立柱，身体前倾约 45°",
                "手臂伸直或微屈，核心收紧",
                "小步快速蹬地推着雪橇前进",
                "一趟推完休息，再推下一趟",
            ],
            cautions: [
                "场地要平整防滑",
                "重量以能保持速度为准",
            ],
            mistakes: [], breathing: nil, equipment: "雪橇"),
        "雪橇拖拽": ExerciseGuide(
            summary: "用拉绳或背带拖着雪橇前进或后退，练腿部和体能",
            steps: [
                "握住拉绳或系好背带，让绳子绷紧",
                "前拖时身体前倾大步向前走",
                "后拖时面对雪橇，屈膝小步后退，主要练股四头",
                "保持背部平直、持续发力",
            ],
            cautions: [
                "后退时注意身后障碍",
                "握力不足时可用背带",
            ],
            mistakes: [], breathing: nil, equipment: "雪橇、拉绳或背带"),
        "尺蠖爬": ExerciseGuide(
            summary: "站立前屈后用手向前爬到平板支撑，再走回来，热身全身与大腿后侧",
            steps: [
                "站立，屈髋把手放到脚前地面（膝可微屈）",
                "双手交替向前爬到俯卧撑姿势",
                "可加一次俯卧撑，再用手爬回脚边",
                "站起，重复",
            ],
            cautions: [
                "腰背保持收紧，不要塌腰",
                "大腿后侧紧可屈膝",
            ],
            mistakes: [], breathing: nil, equipment: "无"),
    ]

    static let variantsFullBody: [String: GuideVariant] = [
        "火箭推": GuideVariant(base: "前蹲", summary: "前蹲接过头推举一气呵成，练全身力量和心肺",
            keyPoints: [
                "杠铃放在锁骨前侧，按前蹲方式下蹲到底",
                "用力站起，借着伸髋的力量把杠铃直接推过头顶",
                "手臂伸直、头略前探，杠铃在脚中部上方",
                "控制回落到肩前，接下一次下蹲",
            ], replacesSteps: true),
        "坐姿雪橇蹬推": GuideVariant(base: "雪橇推", summary: "坐在地上用双腿蹬推雪橇，以腿部发力为主的雪橇训练",
            keyPoints: [
                "坐在雪橇前方地面，双脚踩住雪橇，双手撑地或抓住雪橇",
                "双腿用力把雪橇蹬出去",
                "身体跟上后再蹬下一次，背部保持挺直",
                "按设定时间或距离持续进行",
            ], equipment: "雪橇", replacesSteps: true),
        "翻举": GuideVariant(base: "高翻", summary: "把哑铃翻到肩上后再推过头顶，翻和推的全身组合动作",
            keyPoints: [
                "双手持哑铃垂于身前，屈髋屈膝",
                "快速伸髋伸膝，把哑铃翻到肩上",
                "站稳后把哑铃推过头顶，手臂伸直",
                "放回肩上，再放下到起始位置",
            ], equipment: "哑铃", replacesSteps: true),
        "相扑高拉": GuideVariant(base: "相扑硬拉", summary: "宽站距硬拉起身后顺势把壶铃高拉到下巴下方，练臀腿和斜方肌",
            keyPoints: [
                "宽站距，脚尖外展，双手握壶铃放在两脚之间",
                "屈髋屈膝，背部挺直",
                "伸髋站起，顺势用手肘领先把壶铃提到下巴下方",
                "控制着放回",
            ], equipment: "壶铃", replacesSteps: true),
        "过头负重行走": GuideVariant(base: "农夫行走", summary: "把重量举过头顶锁住后行走，练肩部稳定和核心",
            keyPoints: [
                "把壶铃或哑铃推过头顶，手臂伸直锁住",
                "肋骨下收、核心收紧，不要塌腰",
                "小步平稳地向前走",
                "肩膀累了先放下，不要让手臂弯着走",
            ], equipment: "壶铃或哑铃", replacesSteps: true),
        "高翻推举": GuideVariant(base: "高翻", summary: "把壶铃翻到肩前架位，再推过头顶，翻和推的组合动作",
            keyPoints: [
                "双手各握一只壶铃放在两腿之间，屈髋",
                "伸髋把壶铃翻到肩前架位",
                "站稳后把壶铃推过头顶",
                "放回架位，再放下到两腿之间",
            ], equipment: "壶铃", replacesSteps: true),
    ]
}
