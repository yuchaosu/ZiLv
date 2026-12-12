// 动作库补充数据：由分类脚本按其他 App 动作清单的分类结果批量生成，之后可直接在本文件维护。指导内容为本 App 自己编写。
import Foundation

// MARK: - 拉伸：补充动作

extension ExerciseLibrary {
    static let addedFlexibility: [Exercise] = [
        make("腘绳肌拉伸", .flexibility, .bodyweight, 2.3, [.hamstrings], .time),
        make("股四头肌拉伸", .flexibility, .bodyweight, 2.3, [.quads], .time),
        make("髋屈肌拉伸", .flexibility, .bodyweight, 2.3, [.quads, .glutes], .time),
        make("小腿拉伸", .flexibility, .bodyweight, 2.3, [.calves], .time),
        make("臀部拉伸", .flexibility, .bodyweight, 2.3, [.glutes], .time),
        make("内收肌拉伸", .flexibility, .bodyweight, 2.3, [.quads], .time),
        make("腹部拉伸", .flexibility, .bodyweight, 2.3, [.abs, .obliques], .time),
        make("胸部拉伸", .flexibility, .bodyweight, 2.3, [.chest, .shoulders], .time),
        make("肩臂拉伸", .flexibility, .bodyweight, 2.3, [.shoulders, .triceps], .time),
        make("前臂拉伸", .flexibility, .bodyweight, 2.0, [.forearms], .time),
        make("体侧拉伸", .flexibility, .bodyweight, 2.3, [.obliques, .lats], .time),
        make("颈部拉伸", .flexibility, .bodyweight, 2.0, [.traps], .time),
        make("下犬式", .flexibility, .bodyweight, 2.5, [.hamstrings, .calves, .shoulders], .time),
        make("最伟大拉伸", .flexibility, .bodyweight, 3.0, [.quads, .hamstrings, .glutes], .time),
    ]
}

extension ExerciseGuides {
    static let guidesFlexibility: [String: ExerciseGuide] = [
        :
    ]

    static let variantsFlexibility: [String: GuideVariant] = [
        "腘绳肌拉伸": GuideVariant(base: "拉伸", summary: "拉伸大腿后侧，改善屈髋活动度，缓解下背紧张",
            keyPoints: [
                "一腿伸直，脚跟着地或抬高，脚尖勾起",
                "背部保持平直，从髋部向前俯身，直到大腿后侧有拉伸感",
            ]),
        "股四头肌拉伸": GuideVariant(base: "拉伸", summary: "拉伸大腿前侧",
            keyPoints: [
                "站立扶墙或跪姿，一手抓住同侧脚背把脚跟拉向臀部",
                "膝盖朝下、骨盆略后倾，大腿前侧有拉伸感",
            ]),
        "髋屈肌拉伸": GuideVariant(base: "拉伸", summary: "拉伸髋部前侧（髂腰肌），久坐人群尤其需要",
            keyPoints: [
                "弓步或单膝跪地，后腿膝盖着地",
                "收紧臀部、骨盆后倾，身体略向前移，直到后腿髋前侧有拉伸感",
            ]),
        "小腿拉伸": GuideVariant(base: "拉伸", summary: "拉伸小腿腓肠肌和比目鱼肌",
            keyPoints: [
                "面墙弓步，后腿伸直、脚跟踩地，身体前倾",
                "后腿稍屈膝可拉到更深的比目鱼肌",
            ]),
        "臀部拉伸": GuideVariant(base: "拉伸", summary: "拉伸臀大肌、梨状肌等髋外旋肌群",
            keyPoints: [
                "仰卧把一侧脚踝搭在另一侧膝盖上（4 字形）",
                "双手抱住下方大腿拉向胸口，直到上方臀部有拉伸感",
            ]),
        "内收肌拉伸": GuideVariant(base: "拉伸", summary: "拉伸大腿内侧，改善髋部外展活动度",
            keyPoints: [
                "坐姿脚掌相对（蝴蝶式）或宽距站立侧弓步",
                "背部挺直，膝盖向下沉或身体向一侧下蹲，大腿内侧有拉伸感",
            ]),
        "腹部拉伸": GuideVariant(base: "拉伸", summary: "拉伸腹部和身体前侧，适合腹部训练后",
            keyPoints: [
                "俯卧双手撑在肩下，慢慢撑起上身、髋部贴地（眼镜蛇式）",
                "或站立双手上举向后、向两侧伸展，腹部有拉伸感",
            ]),
        "胸部拉伸": GuideVariant(base: "拉伸", summary: "拉伸胸大肌和肩前侧，改善含胸圆肩",
            keyPoints: [
                "手臂屈肘 90° 或伸直扶住门框、墙面或杆子",
                "身体向前或向反方向转开，直到胸前有拉伸感",
            ]),
        "肩臂拉伸": GuideVariant(base: "拉伸", summary: "拉伸肩后侧、三头肌和上臂",
            keyPoints: [
                "一臂横过胸前，另一手把它压向身体（后束）",
                "或一臂屈肘举过头，另一手把手肘向后下方拉（三头）",
            ]),
        "前臂拉伸": GuideVariant(base: "拉伸", summary: "拉伸前臂屈肌和伸肌，缓解握力训练和打字后的紧张",
            keyPoints: [
                "一臂向前伸直，另一手把手指向身体方向轻拉（掌心朝前、再掌心朝下各一次）",
                "也可跪姿双手撑地、手指朝膝盖方向，重心后移",
            ]),
        "体侧拉伸": GuideVariant(base: "拉伸", summary: "拉伸身体侧面（腹斜肌、背阔肌）",
            keyPoints: [
                "站立或坐姿，一手举过头或抱头",
                "身体向对侧侧屈，保持骨盆不动，体侧有拉伸感",
            ]),
        "颈部拉伸": GuideVariant(base: "拉伸", summary: "拉伸颈部前后左右，缓解伏案后的紧张",
            keyPoints: [
                "坐直，肩膀放松下沉",
                "慢慢低头、侧屈或转头，可用手轻扶增加一点幅度，不要用力拉",
            ]),
        "下犬式": GuideVariant(base: "拉伸", summary: "瑜伽体式：手脚撑地臀部向上成倒 V，同时拉伸大腿后侧、小腿和肩背",
            keyPoints: [
                "从四点跪姿开始，脚尖踩地把臀部向上推高，身体成倒 V 字",
                "双手推地、肩远离耳朵，脚跟尽量向地面下压，膝盖可微屈",
            ]),
        "最伟大拉伸": GuideVariant(base: "拉伸", summary: "一个动作依次拉伸髋屈肌、腘绳肌、胸椎和内收肌，热身效率很高",
            keyPoints: [
                "大弓步，同侧手肘向前脚内侧下沉",
                "再把该手向上打开转体指向天花板",
                "最后双手撑地，前腿伸直拉大腿后侧，换另一侧",
            ]),
    ]
}
