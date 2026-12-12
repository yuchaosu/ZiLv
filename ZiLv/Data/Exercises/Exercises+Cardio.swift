// 动作库补充数据：由分类脚本按其他 App 动作清单的分类结果批量生成，之后可直接在本文件维护。指导内容为本 App 自己编写。
import Foundation

// MARK: - 有氧：补充动作

extension ExerciseLibrary {
    static let addedCardio: [Exercise] = [
        make("卧式健身车", .cardio, .none, 5.5, [.quads, .glutes], .time, hk: .cycling),
        make("滑雪机", .cardio, .none, 8.0, [.lats, .triceps, .abs, .quads], .time, hk: .crossCountrySkiing),
        make("手摇车", .cardio, .none, 5.0, [.shoulders, .triceps, .biceps], .time, hk: .handCycling),
        make("后踢腿跑", .cardio, .bodyweight, 7.0, [.hamstrings, .calves], .time, hk: .highIntensityIntervalTraining),
        make("高抬腿", .cardio, .bodyweight, 8.0, [.quads, .abs, .calves], .time, hk: .highIntensityIntervalTraining),
        make("原地跑", .cardio, .bodyweight, 7.0, [.quads, .calves], .time, hk: .highIntensityIntervalTraining),
        make("滑雪跳", .cardio, .bodyweight, 8.0, [.quads, .glutes, .calves], .time, hk: .highIntensityIntervalTraining),
    ]
}

extension ExerciseGuides {
    static let guidesCardio: [String: ExerciseGuide] = [
        "滑雪机": ExerciseGuide(
            summary: "双手向下拉动滑雪机把手，模拟越野滑雪撑杖，上肢主导的全身有氧",
            steps: [
                "面对机器站立，双手握把手举在头前",
                "屈髋屈膝，用背阔肌、三头和核心把把手向下拉到大腿旁",
                "手臂回到头前时身体随之站直",
                "保持节奏连贯，按时间或距离进行",
            ],
            cautions: [
                "腰部不适时减小屈髋幅度",
                "开始强度低一些",
            ],
            mistakes: [], breathing: nil, equipment: "滑雪机"),
        "手摇车": ExerciseGuide(
            summary: "用手臂摇动的健身车，上肢有氧，适合下肢受伤时保持体能",
            steps: [
                "坐稳，把手高度与肩同高或略低",
                "双手握把手向前摇动，保持匀速",
                "可正摇和反摇交替",
                "按时间或心率进行",
            ],
            cautions: [
                "肩部疼痛时降低阻力",
                "坐姿挺直不要耸肩",
            ],
            mistakes: [], breathing: nil, equipment: "手摇车"),
        "后踢腿跑": ExerciseGuide(
            summary: "原地或行进中小跑，脚跟踢向臀部，热身大腿后侧",
            steps: [
                "上身直立，小步快速跑动",
                "每一步把脚跟向上踢向臀部",
                "手臂自然摆动",
                "持续 20-40 秒",
            ],
            cautions: [
                "前脚掌落地，轻快",
                "大腿后侧紧时先慢速",
            ],
            mistakes: [], breathing: nil, equipment: "无"),
    ]

    static let variantsCardio: [String: GuideVariant] = [
        "卧式健身车": GuideVariant(base: "动感单车", summary: "靠背式健身车，坐姿更舒适，对腰背和膝盖友好，适合入门和康复",
            keyPoints: [
                "调好座椅前后距离，腿蹬到最远时膝盖微屈",
                "背部靠稳，双手扶把手",
                "匀速踩踏，按目标心率调整阻力",
                "结束前降低阻力放松几分钟",
            ], replacesSteps: true),
        "高抬腿": GuideVariant(base: "开合跳", summary: "原地快速交替抬膝的跑动，快速提升心率",
            keyPoints: [
                "站直，双臂屈肘准备摆动",
                "原地快速交替把膝盖抬到髋部高度",
                "前脚掌快速着地，上身直立",
                "手臂配合摆动，保持节奏",
            ], replacesSteps: true),
        "原地跑": GuideVariant(base: "开合跳", summary: "原地小步跑，可接半蹲、单腿跳等，用于热身或间歇",
            keyPoints: [
                "站直，前脚掌着地原地小步跑",
                "小步快频，手臂自然摆动",
                "接组合动作（半蹲、开合跳等）时保持节奏不断",
                "按时间进行",
            ], replacesSteps: true),
        "滑雪跳": GuideVariant(base: "开合跳", summary: "双脚并拢左右连续跳跃，模拟滑雪，练下肢灵敏和心率",
            keyPoints: [
                "双脚并拢、微屈膝站立",
                "向左右两侧连续小跳",
                "上身稳定，手臂配合摆动",
                "落地要轻，膝盖微屈缓冲",
            ], replacesSteps: true),
    ]
}
