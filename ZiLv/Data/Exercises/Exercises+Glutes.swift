// 动作库补充数据：由分类脚本按其他 App 动作清单的分类结果批量生成，之后可直接在本文件维护。指导内容为本 App 自己编写。
import Foundation

// MARK: - 臀：补充动作

extension ExerciseLibrary {
    static let addedGlutes: [Exercise] = [
        make("弹力带侧向走", .glutes, .band, 3.5, [.glutes]),
        make("跪姿臀推", .glutes, .bodyweight, 3.5, [.glutes, .hamstrings]),
        make("器械后踢", .glutes, .machine, 3.5, [.glutes, .hamstrings]),
        make("站姿髋外展", .glutes, .machine, 3.0, [.glutes]),
        make("侧卧抬腿", .glutes, .bodyweight, 2.5, [.glutes]),
        make("跪姿侧抬腿", .glutes, .bodyweight, 2.8, [.glutes]),
        make("绳索屈髋前拉", .glutes, .cable, 4.0, [.glutes, .hamstrings]),
    ]
}

extension ExerciseGuides {
    static let guidesGlutes: [String: ExerciseGuide] = [
        "弹力带侧向走": ExerciseGuide(
            summary: "弹力带套在膝上或脚踝，半蹲姿势横向走，激活臀中肌",
            steps: [
                "弹力带套在膝盖上方或脚踝",
                "屈髋屈膝成半蹲，膝盖向外撑住带子",
                "一脚向侧面迈出，另一脚跟上但不并拢",
                "走完一个方向再走回来",
            ],
            cautions: [
                "全程保持带子张力，膝盖不内扣",
                "身体不要左右摇晃",
            ],
            mistakes: [], breathing: nil, equipment: "弹力带"),
        "跪姿臀推": ExerciseGuide(
            summary: "跪姿下坐再伸髋挺起，孤立练臀大肌",
            steps: [
                "双膝跪地，上身直立",
                "臀部向后坐向脚跟，上身略前倾",
                "臀部发力把髋向前推直，顶端夹紧臀部",
                "负重时可在髋部加弹力带或在肩上扛杠铃",
            ],
            cautions: [
                "膝下垫软垫",
                "顶端不要挺腰代替伸髋",
            ],
            mistakes: [], breathing: nil, equipment: "软垫，可加弹力带或杠铃"),
        "侧卧抬腿": ExerciseGuide(
            summary: "侧卧把上方腿向上抬起，练臀中肌",
            steps: [
                "侧卧，下方腿屈膝支撑，上方腿伸直",
                "脚尖朝前或略向下，上方腿向上抬到约 45°",
                "顶端停 1 秒后慢慢放下",
                "做完一侧换另一侧",
            ],
            cautions: [
                "骨盆保持垂直，不要向后翻",
                "想加难度可在膝上或脚踝套弹力带",
            ],
            mistakes: [], breathing: nil, equipment: "瑜伽垫，可加弹力带"),
    ]

    static let variantsGlutes: [String: GuideVariant] = [
        "器械后踢": GuideVariant(base: "绳索后踢腿", summary: "用后踢腿器械或挂片器械单腿向后蹬，孤立练臀大肌",
            keyPoints: [
                "胸口或前臂靠稳在垫子上，一只脚踩住踏板或腿挂在滚垫后",
                "支撑腿微屈，核心收紧",
                "向后上方蹬到髋部伸直，夹紧臀部",
                "控制还原，不要甩腰",
            ], replacesSteps: true),
        "站姿髋外展": GuideVariant(base: "髋外展机", summary: "站姿单腿向侧面抬起，练臀中肌，改善骨盆和膝关节稳定",
            keyPoints: [
                "扶住器械或墙站稳，支撑腿微屈",
                "外侧腿向侧面抬起约 30-45°，脚尖朝前",
                "身体不要向反方向倾斜",
                "控制着放回，做完一侧换另一侧",
            ], replacesSteps: true),
        "跪姿侧抬腿": GuideVariant(base: "驴踢腿", summary: "四点跪姿把屈膝的腿向侧面打开（消防栓式），练臀中肌",
            keyPoints: [
                "四点跪姿，手在肩下，膝在髋下",
                "保持屈膝 90°，一侧大腿向侧面抬起至接近水平",
                "骨盆和躯干不跟着转",
                "控制还原，做完一侧换另一侧",
            ], replacesSteps: true),
        "绳索屈髋前拉": GuideVariant(base: "罗马尼亚硬拉", summary: "背对低位滑轮，从两腿间把绳索向前拉起（拉穿），练臀部与大腿后侧",
            keyPoints: [
                "背对低位滑轮，双手从两腿间握住绳子，向前走两步",
                "双脚略宽于肩，膝盖微屈",
                "屈髋让手臂被拉向后方，背部保持平直",
                "用臀部发力把髋向前推直，顶端夹臀",
            ], replacesSteps: true),
    ]
}
