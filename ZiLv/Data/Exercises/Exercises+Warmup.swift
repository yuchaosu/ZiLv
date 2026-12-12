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
        :
    ]
}
