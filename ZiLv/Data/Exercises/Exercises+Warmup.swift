// 动作库补充数据：由分类脚本按其他 App 动作清单的分类结果批量生成，之后可直接在本文件维护。指导内容为本 App 自己编写。
import Foundation

// MARK: - 热身：补充动作

extension ExerciseLibrary {
    static let addedWarmup: [Exercise] = [
        make("手臂画圈", .warmup, .bodyweight, 2.5, [.shoulders], .time),
        make("髋关节灵活性", .warmup, .bodyweight, 2.5, [.glutes, .quads], .time),
        make("肩胛灵活性", .warmup, .cable, 2.5, [.traps, .shoulders]),
        make("胸椎旋转", .warmup, .bodyweight, 2.5, [.obliques, .traps], .time),
        make("短足训练", .warmup, .bodyweight, 2.0, [.calves], .time),
        make("扩胸运动", .warmup, .bodyweight, 2.5, [.chest, .shoulders, .traps], .time),
        make("墙天使", .warmup, .bodyweight, 2.5, [.traps, .shoulders], .reps),
        make("踝关节环绕", .warmup, .bodyweight, 2.0, [.calves], .time),
        make("膝关节环绕", .warmup, .bodyweight, 2.0, [.quads], .time),
        make("手腕环绕", .warmup, .bodyweight, 2.0, [.forearms], .time),
        make("站姿抱膝", .warmup, .bodyweight, 2.5, [.glutes, .hamstrings], .reps),
        make("徒手旋腕侧平举", .warmup, .bodyweight, 2.5, [.shoulders]),
        make("甩臂", .warmup, .bodyweight, 3.0, [.shoulders, .chest]),
        make("动态体前屈", .warmup, .bodyweight, 2.5, [.hamstrings, .lowerBack], .reps),
        make("动态侧弓步", .warmup, .bodyweight, 3.5, [.quads, .glutes], .reps),
        make("绳索肩胛上回旋", .warmup, .cable, 2.5, [.traps, .shoulders], .reps),
        make("绳索肩胛下回旋", .warmup, .cable, 2.5, [.traps, .lats], .reps),
        make("绳索肩胛后缩", .warmup, .cable, 2.5, [.traps], .reps),
        make("肩关节内外旋", .warmup, .bodyweight, 2.5, [.shoulders]),
        make("颈部环绕", .warmup, .bodyweight, 2.0, [.traps]),
    ]
}

extension ExerciseGuides {
    static let guidesWarmup: [String: ExerciseGuide] = [
        "手臂画圈": ExerciseGuide(
            summary: "站立让手臂、肩或肘做画圈运动，热身肩关节",
            steps: [
                "站直，双臂侧平举或自然下垂",
                "由小到大向前画圈 10-15 次",
                "再向后画圈同样次数",
                "也可单臂、交替或做肘、肩的小圈",
            ],
            cautions: [
                "动作平稳，不要甩得太猛",
                "肩部有夹痛时减小幅度",
            ],
            mistakes: [], breathing: nil, equipment: "无"),
        "髋关节灵活性": ExerciseGuide(
            summary: "各种髋部转动、跨越和画圈动作，训练前打开髋关节",
            steps: [
                "选择一种动作（如 90/90 转髋、跨栏步、骨盆环绕）",
                "动作缓慢、幅度由小到大",
                "每个方向重复 8-10 次或做 30-60 秒",
                "左右两侧都要做",
            ],
            cautions: [
                "以不痛为度，不要硬压",
                "保持躯干直立、呼吸自然",
            ],
            mistakes: [], breathing: nil, equipment: "瑜伽垫"),
        "肩胛灵活性": ExerciseGuide(
            summary: "用轻绳索或弹力带做肩胛后缩、上回旋、下回旋，热身肩胛和上背",
            steps: [
                "手臂基本伸直，只让肩胛骨移动",
                "后缩：把肩胛向脊柱方向夹紧再放松",
                "上回旋：手臂向前上举时肩胛向上外转",
                "下回旋：从高处向下拉时肩胛下沉内收",
            ],
            cautions: [
                "阻力很轻即可",
                "不要耸肩",
            ],
            mistakes: [], breathing: nil, equipment: "绳索器械或弹力带"),
        "胸椎旋转": ExerciseGuide(
            summary: "跪姿、侧卧或站姿让上背左右转开，改善胸椎活动度",
            steps: [
                "四点跪姿，一手放在脑后",
                "手肘先向下转向对侧手臂，再向上打开指向天花板，眼睛跟随",
                "骨盆保持不动，只转上背",
                "每侧 8-10 次",
            ],
            cautions: [
                "动作慢，不要用腰代偿",
                "有疼痛减小幅度",
            ],
            mistakes: [], breathing: nil, equipment: "瑜伽垫"),
        "短足训练": ExerciseGuide(
            summary: "脚趾放松不抓地，收缩足底把足弓向上拉起，强化足底小肌群",
            steps: [
                "坐姿或站姿，赤脚平放在地上",
                "脚趾保持伸直放松，把脚掌前部向脚跟方向收短，足弓抬高",
                "保持 5-10 秒后放松",
                "熟练后改为站立或单腿站立",
            ],
            cautions: [
                "不要卷曲脚趾",
                "足底抽筋时休息",
            ],
            mistakes: [], breathing: nil, equipment: "无"),
        "扩胸运动": ExerciseGuide(
            summary: "双臂前后开合扩胸，热身胸肩和上背",
            steps: [
                "站立，双臂在胸前平举",
                "向两侧后方打开扩胸，肩胛夹紧",
                "再合拢回到胸前",
                "可在斜凳上俯卧或站立进行，节奏由慢到快",
            ],
            cautions: [
                "不要耸肩或过度挺腰",
                "肩部不适减小幅度",
            ],
            mistakes: [], breathing: nil, equipment: "无"),
        "墙天使": ExerciseGuide(
            summary: "背靠墙让手臂贴墙上下滑动，改善肩部活动度和姿势",
            steps: [
                "背、臀、头贴墙，脚离墙一小步",
                "手臂屈肘成 W 形，手背和手肘贴墙",
                "沿墙向上滑到手臂接近伸直，再滑回 W 形",
                "全程尽量保持手背、手肘和下背贴墙",
            ],
            cautions: [
                "做不到全程贴墙时减小幅度",
                "不要拱腰",
            ],
            mistakes: [], breathing: nil, equipment: "墙面"),
        "踝关节环绕": ExerciseGuide(
            summary: "让脚踝顺时针、逆时针画圈，热身踝关节",
            steps: [
                "站立扶墙或坐姿，一脚脚尖点地或抬起",
                "脚踝缓慢画大圈",
                "每个方向 10 次",
                "换另一只脚",
            ],
            cautions: [
                "动作缓慢",
                "扭伤恢复期以不痛为度",
            ],
            mistakes: [], breathing: nil, equipment: "无"),
        "膝关节环绕": ExerciseGuide(
            summary: "双膝并拢微屈，手扶膝盖画圈，热身膝关节",
            steps: [
                "双脚并拢，屈膝半蹲，双手扶在膝盖上",
                "膝盖一起顺时针画圈",
                "再逆时针画圈",
                "每个方向 10 次",
            ],
            cautions: [
                "幅度小一些，不要用力按压膝盖",
                "膝盖疼痛时停止",
            ],
            mistakes: [], breathing: nil, equipment: "无"),
        "手腕环绕": ExerciseGuide(
            summary: "手腕画圈、屈伸，训练前热身腕关节",
            steps: [
                "双手十指交叉或握拳",
                "手腕顺时针、逆时针画圈各 10 次",
                "再做掌心向下、向上的屈伸",
                "支撑类训练前可跪姿撑地前后移动重心",
            ],
            cautions: [
                "动作轻柔",
                "腕部有伤减小幅度",
            ],
            mistakes: [], breathing: nil, equipment: "无"),
    ]

    static let variantsWarmup: [String: GuideVariant] = [
        "站姿抱膝": GuideVariant(base: "站姿提膝", summary: "站立抱住一侧膝盖拉向胸口，动态拉伸臀部和大腿后侧",
            keyPoints: [
                "站直，一侧膝盖向上抬起",
                "双手抱住小腿把膝盖拉向胸口，支撑腿伸直",
                "保持 1-2 秒，感受臀部拉伸",
                "放下换另一侧，也可以边走边做",
            ], equipment: "无", replacesSteps: true),
        "徒手旋腕侧平举": GuideVariant(base: "手臂画圈", summary: "手臂侧平举到肩高，手腕连同前臂来回旋转，热身肩和手腕",
            keyPoints: [
                "站立，双手握拳，手臂向两侧平举到肩高",
                "保持手臂高度，前臂和手腕向前、向后来回旋转",
                "肩膀放松下沉，不耸肩",
                "按设定时间持续",
            ], equipment: "无", replacesSteps: true),
        "甩臂": GuideVariant(base: "手臂画圈", summary: "双臂在身前交叉、向后打开来回甩动，热身肩和胸",
            keyPoints: [
                "站立，双臂向两侧打开到肩高",
                "双臂向身前甩动，在胸前交叉",
                "再向后打开，感受胸部被拉开",
                "上下手交替交叉，节奏轻快",
            ], equipment: "无", replacesSteps: true),
        "动态体前屈": GuideVariant(base: "腘绳肌拉伸", summary: "站立反复屈髋向下够脚尖，动态热身大腿后侧和下背",
            keyPoints: [
                "站立，双脚与髋同宽，膝盖微屈",
                "屈髋向下，双手伸向脚尖",
                "起身回到站立",
                "有节奏地重复，幅度逐渐加大，不要猛弹",
            ], equipment: "无", replacesSteps: true),
        "动态侧弓步": GuideVariant(base: "侧弓步", summary: "宽站距左右交替侧弓步，热身髋部、大腿内侧和臀部",
            keyPoints: [
                "双脚分开比肩宽很多",
                "重心移到一侧屈膝下蹲，另一条腿伸直",
                "蹬地把重心推到另一侧",
                "左右连续转换，节奏由慢到快",
            ], equipment: "无", replacesSteps: true),
        "绳索肩胛上回旋": GuideVariant(base: "肩胛灵活性", summary: "绳索低位单臂斜上举，到顶端让肩胛骨向上转动，练前锯肌和斜方肌",
            keyPoints: [
                "绳索调到低位，单手握把手，侧对器械站",
                "手臂伸直，沿身体前侧向斜上方举起",
                "举到头顶时让肩胛骨向上向外转动",
                "慢慢放回，用轻重量",
            ], equipment: "绳索器械", replacesSteps: true),
        "绳索肩胛下回旋": GuideVariant(base: "肩胛灵活性", summary: "绳索高位单臂直臂下拉到体侧，肩胛骨向下向内收，练菱形肌等",
            keyPoints: [
                "绳索调到高位，单手握把手，手臂伸直向上",
                "手臂保持伸直，向下向后拉到身体侧面",
                "拉到底时肩胛骨向下向内收",
                "慢慢回到起点，用轻重量",
            ], equipment: "绳索器械", replacesSteps: true),
        "绳索肩胛后缩": GuideVariant(base: "肩胛灵活性", summary: "直臂拉住绳索，只做肩胛骨向后夹紧，练菱形肌和中斜方",
            keyPoints: [
                "绳索调到胸口高度，双手握把手，手臂伸直",
                "手臂不弯，只把肩胛骨向后夹紧",
                "停顿 1-2 秒",
                "放松让肩胛向前回到原位",
            ], equipment: "绳索器械", replacesSteps: true),
        "肩关节内外旋": GuideVariant(base: "手臂画圈", summary: "上臂抬到肩高、屈肘 90°，前臂上下转动，活动肩关节旋转",
            keyPoints: [
                "站立，上臂向两侧抬到肩高，屈肘 90°，前臂朝上",
                "上臂保持不动，把前臂向前向下转到与地面平行",
                "再转回朝上，重复",
                "动作缓慢，在不痛的范围内活动",
            ], equipment: "无", replacesSteps: true),
        "颈部环绕": GuideVariant(base: "颈部拉伸", summary: "头部缓慢画圈，热身颈部关节",
            keyPoints: [
                "站或坐直，肩膀放松",
                "低头，下巴靠近胸口",
                "头慢慢转向一侧、后方、另一侧画圈",
                "动作放慢，头晕或疼痛就停止",
            ], equipment: "无", replacesSteps: true),
    ]
}
