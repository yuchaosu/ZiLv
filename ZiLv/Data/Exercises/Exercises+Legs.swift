// 动作库补充数据：由分类脚本按其他 App 动作清单的分类结果批量生成，之后可直接在本文件维护。指导内容为本 App 自己编写。
import Foundation

// MARK: - 腿：补充动作

extension ExerciseLibrary {
    static let addedLegs: [Exercise] = [
        make("泽奇深蹲", .legs, .barbell, 5.5, [.quads, .glutes, .abs]),
        make("杠铃哈克深蹲", .legs, .barbell, 5.0, [.quads, .glutes]),
        make("杰弗森深蹲", .legs, .barbell, 5.0, [.quads, .glutes, .obliques]),
        make("哑铃深蹲弯举", .legs, .dumbbell, 5.0, [.quads, .glutes, .biceps]),
        make("登阶", .legs, .dumbbell, 5.0, [.quads, .glutes, .hamstrings]),
        make("侧弓步", .legs, .dumbbell, 4.5, [.quads, .glutes, .hamstrings]),
        make("手枪深蹲", .legs, .bodyweight, 5.0, [.quads, .glutes, .hamstrings]),
        make("哥萨克深蹲", .legs, .bodyweight, 4.0, [.quads, .glutes, .hamstrings]),
        make("过头深蹲", .legs, .barbell, 5.5, [.quads, .glutes, .shoulders, .abs]),
        make("北欧腿弯举", .legs, .bodyweight, 4.0, [.hamstrings, .glutes]),
        make("站姿髋内收", .legs, .cable, 3.0, [.quads]),
        make("侧卧髋内收", .legs, .bodyweight, 2.5, [.quads]),
        make("悍马机深蹲", .legs, .plateLoaded, 5.0, [.quads, .glutes]),
        make("钟摆深蹲", .legs, .plateLoaded, 5.0, [.quads, .glutes]),
        make("腰带深蹲", .legs, .machine, 5.0, [.quads, .glutes]),
        make("站姿提膝", .core, .bodyweight, 3.0, [.abs, .quads]),   // 主要练腹肌
        make("自重深蹲", .legs, .bodyweight, 5.0, [.quads, .glutes, .hamstrings]),
        make("毛巾腿弯举", .legs, .bodyweight, 3.5, [.hamstrings, .glutes]),
        make("自重弓步", .legs, .bodyweight, 4.0, [.quads, .glutes, .hamstrings]),
        make("箭步跳", .legs, .bodyweight, 8.0, [.quads, .glutes, .calves]),
        make("滑冰跳", .legs, .bodyweight, 7.0, [.glutes, .quads, .calves]),
        make("单腿罗马尼亚硬拉", .legs, .dumbbell, 4.0, [.hamstrings, .glutes, .lowerBack]),
        make("反向提踵", .legs, .bodyweight, 2.5, [.calves], .reps),
        make("末端伸膝", .legs, .band, 2.5, [.quads]),
        make("靠墙静蹲", .legs, .bodyweight, 3.5, [.quads, .glutes], .time),
        make("前蹲接提踵", .legs, .kettlebell, 5.5, [.quads, .glutes, .calves]),
        make("弓步踢腿", .legs, .bodyweight, 5.0, [.quads, .glutes, .hamstrings, .abs]),
        make("深蹲提膝", .legs, .bodyweight, 5.0, [.quads, .glutes, .abs]),
        make("站姿前踢腿", .legs, .band, 3.0, [.quads, .abs], .reps),
        make("站姿腿弯举", .legs, .machine, 3.5, [.hamstrings]),
        make("跳跃登阶", .legs, .bodyweight, 7.0, [.quads, .glutes, .calves]),
    ]
}

extension ExerciseGuides {
    static let guidesLegs: [String: ExerciseGuide] = [
        "北欧腿弯举": ExerciseGuide(
            summary: "跪姿固定脚踝，身体前倒做离心腿弯举，强化大腿后侧、预防拉伤",
            steps: [
                "跪在软垫上，让同伴或器械固定脚踝",
                "髋部伸直，身体从膝到头成一条直线",
                "用大腿后侧控制着尽量慢地向前倒",
                "撑不住时用手撑地缓冲，再用手推回起始位置",
            ],
            cautions: [
                "大腿后侧有旧伤者从小幅度开始",
                "每周次数循序渐进，离心负荷容易引起延迟酸痛",
            ],
            mistakes: [], breathing: nil, equipment: "软垫、固定脚踝的器械或同伴"),
        "侧卧髋内收": ExerciseGuide(
            summary: "侧卧抬起下方腿，徒手练大腿内侧",
            steps: [
                "侧卧，上方腿屈膝踩在下方腿前面的地上",
                "下方腿伸直，用大腿内侧发力向上抬起",
                "顶端停 1 秒，慢慢放下不完全着地",
            ],
            cautions: [
                "骨盆保持垂直，不要向后翻",
                "幅度不大是正常的",
            ],
            mistakes: [], breathing: nil, equipment: "瑜伽垫"),
        "站姿提膝": ExerciseGuide(
            summary: "站立交替把膝盖抬向胸口，练髋屈肌与核心，也常用于热身",
            steps: [
                "站直，双手放在腰间或前伸",
                "一侧膝盖向上提至髋部高度或更高",
                "支撑腿伸直、身体不后仰",
                "放下后换另一侧",
            ],
            cautions: [
                "节奏可快可慢，热身时由慢到快",
                "平衡不好可扶墙",
            ],
            mistakes: [], breathing: nil, equipment: "无"),
        "毛巾腿弯举": ExerciseGuide(
            summary: "仰卧脚踩毛巾或滑盘，臀桥姿势下滑动脚跟做腿弯举",
            steps: [
                "仰卧屈膝，脚跟踩在毛巾或滑盘上，抬起臀部成臀桥",
                "保持臀部抬起，脚跟向远处滑出至腿接近伸直",
                "用大腿后侧把脚跟拉回臀部下方",
                "全程臀部不落地",
            ],
            cautions: [
                "地面要光滑，毛巾不要打滑失控",
                "大腿后侧抽筋时停下拉伸",
            ],
            mistakes: [], breathing: nil, equipment: "毛巾或滑盘"),
        "滑冰跳": ExerciseGuide(
            summary: "像滑冰一样左右单脚跳跃，练臀部、侧向爆发力与平衡",
            steps: [
                "单脚站立，另一腿向后交叉",
                "向侧面大步跳出，用另一只脚落地",
                "落地时屈膝缓冲，后腿向后交叉，手臂自然摆动",
                "再跳回另一侧，连续进行",
            ],
            cautions: [
                "落地要轻，膝盖对准脚尖",
                "先练稳定落地再加快速度",
            ],
            mistakes: [], breathing: nil, equipment: "无"),
        "反向提踵": ExerciseGuide(
            summary: "脚跟着地勾起脚尖，练小腿前侧（胫骨前肌），有助预防胫骨疼痛",
            steps: [
                "背靠墙站立，脚跟离墙一小步",
                "脚跟着地，尽量把脚尖向上勾起",
                "顶端停 1 秒后慢慢放下",
                "熟练后可在器械或史密斯杠上负重",
            ],
            cautions: [
                "动作慢一点，感受小腿前侧发力",
                "小腿前侧疼痛加重时停止",
            ],
            mistakes: [], breathing: nil, equipment: "无或胫骨训练器"),
        "末端伸膝": ExerciseGuide(
            summary: "弹力带套在膝窝后方，小幅度伸直膝盖，激活股内侧肌，常用于膝关节康复",
            steps: [
                "弹力带一端固定在前方低处，另一端套在一侧膝窝后",
                "后退让带子有张力，膝盖微屈",
                "用大腿前侧发力把膝盖向后伸直，停 1-2 秒",
                "慢慢回到微屈",
            ],
            cautions: [
                "膝盖术后或疼痛时遵医嘱",
                "动作幅度小，重在控制",
            ],
            mistakes: [], breathing: nil, equipment: "弹力带"),
        "靠墙静蹲": ExerciseGuide(
            summary: "背靠墙保持半蹲姿势，静力练股四头",
            steps: [
                "背贴墙，双脚向前迈出约一步",
                "沿墙下滑至大腿接近与地面平行",
                "膝盖在脚踝正上方，保持不动",
                "计时结束后沿墙站起",
            ],
            cautions: [
                "膝盖不适时蹲高一些",
                "保持正常呼吸，不要憋气",
            ],
            mistakes: [], breathing: nil, equipment: "墙面"),
    ]

    static let variantsLegs: [String: GuideVariant] = [
        "泽奇深蹲": GuideVariant(base: "深蹲", summary: "杠铃抱在肘窝里下蹲，躯干更直立，股四头和核心负担更大",
            keyPoints: [
                "杠铃放在深蹲架较低位置，双臂屈肘把杠铃托在肘窝，贴近腹部",
                "双脚略宽于肩，挺胸收紧核心",
                "下蹲至大腿至少与地面平行，肘部不要下垂",
                "全脚掌发力站起",
            ], replacesSteps: true),
        "杠铃哈克深蹲": GuideVariant(base: "深蹲", summary: "杠铃放在身后、双手反手握杠的深蹲，重心更靠后，侧重股四头",
            keyPoints: [
                "杠铃放在脚跟后方，下蹲后双手在身后握杠",
                "挺胸、背部平直，像硬拉一样把杠铃沿腿后侧拉起站直",
                "主要靠伸膝发力，膝盖与脚尖同向",
                "控制着下蹲把杠铃放回地面或停在小腿后方",
            ], replacesSteps: true),
        "杰弗森深蹲": GuideVariant(base: "深蹲", summary: "骑跨杠铃、一手在前一手在后握杠的非对称深蹲，练腿和抗旋转",
            keyPoints: [
                "两脚分开骑跨在杠铃两侧，一脚稍前",
                "下蹲一手在两腿间正握、另一手在身后反握",
                "挺胸收腹，伸髋伸膝站起，杠铃贴近身体",
                "做完一组换脚和握法",
            ], replacesSteps: true),
        "哑铃深蹲弯举": GuideVariant(base: "高脚杯深蹲", summary: "双手持哑铃深蹲，站起后加一次二头弯举，省时间的复合动作",
            keyPoints: [
                "双手各持一只哑铃垂于体侧，掌心相对",
                "屈髋屈膝下蹲，躯干直立",
                "站直后屈肘做一次弯举再放下",
                "再进入下一次深蹲",
            ], replacesSteps: true),
        "登阶": GuideVariant(base: "弓步蹲", summary: "单腿踏上箱子或长凳站起，练股四头和臀部，也能改善左右平衡",
            keyPoints: [
                "面对稳固的箱子或长凳，双手持哑铃垂于体侧",
                "一只脚整个踩上台面，重心前移",
                "前腿发力站上去，后腿尽量不蹬地借力",
                "控制着下来，做完一侧换另一侧",
            ], replacesSteps: true),
        "侧弓步": GuideVariant(base: "弓步蹲", summary: "向侧面跨步下蹲，练大腿内收肌、臀部和股四头",
            keyPoints: [
                "双脚并拢站立，胸前或体侧持哑铃",
                "一脚向侧面跨一大步，屈膝下蹲，另一腿伸直",
                "臀部向后坐，膝盖与脚尖同向",
                "蹬地回到起始位置，左右分别完成",
            ], replacesSteps: true),
        "手枪深蹲": GuideVariant(base: "深蹲", summary: "单腿深蹲，另一腿前伸离地，对力量、平衡和灵活性要求高",
            keyPoints: [
                "单腿站立，另一腿向前伸直抬离地面，双臂前伸保持平衡",
                "屈髋屈膝慢慢下蹲，膝盖对准脚尖",
                "蹲到能控制的最低点后站起",
                "做不到全程可扶物、坐低箱或减小幅度",
            ], replacesSteps: true),
        "哥萨克深蹲": GuideVariant(base: "侧弓步", summary: "宽站距左右移动重心的深侧蹲，练髋部灵活性和内收肌",
            keyPoints: [
                "双脚大幅分开，脚尖略外展",
                "重心移向一侧，屈膝深蹲，另一腿伸直、脚尖翘起",
                "臀部尽量低，胸口抬起",
                "推回中间，换另一侧",
            ], replacesSteps: true),
        "过头深蹲": GuideVariant(base: "深蹲", summary: "杠铃举过头顶做深蹲，考验肩胸椎灵活性与核心稳定",
            keyPoints: [
                "宽握把杠铃锁定在头顶正上方，手臂伸直、肩胛上提",
                "双脚略宽于肩，脚尖微外展",
                "下蹲时杠铃始终在脚中部上方，躯干尽量直立",
                "蹲到能控制的深度后站起，先用空杆练熟",
            ], replacesSteps: true),
        "站姿髋内收": GuideVariant(base: "髋内收机", summary: "站姿用绳索或弹力带把腿向内拉，练大腿内侧",
            keyPoints: [
                "侧对滑轮，脚踝套环套在靠近滑轮的一侧",
                "扶住器械，单腿向身体内侧、略前方拉过支撑腿",
                "骨盆保持端正，身体不倾斜",
                "控制着还原，做完一侧换另一侧",
            ], replacesSteps: true),
        "悍马机深蹲": GuideVariant(base: "哈克深蹲", summary: "挂片式深蹲机，轨迹固定，可以放心加大重量",
            keyPoints: [
                "背靠或肩扛垫子，双脚踩在踏板中部",
                "解锁后控制下蹲，起身时脚跟发力",
            ]),
        "钟摆深蹲": GuideVariant(base: "哈克深蹲", summary: "钟摆式深蹲机，弧形轨迹让膝盖可以更多前移，强刺激股四头",
            keyPoints: [
                "肩顶住垫子，双脚踩在踏板靠前位置",
                "下蹲到大腿低于平行，膝盖朝脚尖方向前移",
            ]),
        "腰带深蹲": GuideVariant(base: "深蹲", summary: "重量挂在腰带上的深蹲，脊柱不受压，适合腰背不适或想多练腿的人",
            keyPoints: [
                "站在平台上系好腰带，双手扶把手",
                "双脚略宽于肩，解锁重量",
                "屈髋屈膝下蹲，躯干可以更直立",
                "全脚掌发力站起，重量全部由腿承担",
            ], replacesSteps: true),
        "自重深蹲": GuideVariant(base: "深蹲", summary: "不负重的深蹲，学动作、热身或高次数训练都适合",
            keyPoints: [
                "双脚略宽于肩，脚尖微外展，双手前伸或抱在胸前",
                "髋膝同时屈曲下蹲，膝盖与脚尖同向",
                "蹲到大腿与地面平行或能控制的深度",
                "全脚掌发力站起，能稳定完成 20 次以上后再考虑负重",
            ], replacesSteps: true),
        "自重弓步": GuideVariant(base: "弓步蹲", summary: "不负重的弓步蹲，前进、后撤都可以，热身和入门首选",
            keyPoints: [
                "（自重）双手叉腰或自然摆臂",
                "左右交替进行，每侧次数相同",
            ]),
        "箭步跳": GuideVariant(base: "弓步蹲", summary: "弓步姿势下跳起并在空中换腿，练下肢爆发力和心肺",
            keyPoints: [
                "成弓步姿势，前后脚分开",
                "双臂摆动发力向上跳起",
                "空中前后腿交换，落地时屈膝缓冲成另一侧弓步",
                "连续进行，保持节奏",
            ], replacesSteps: true),
        "单腿罗马尼亚硬拉": GuideVariant(base: "罗马尼亚硬拉", summary: "单腿站立屈髋下放，练大腿后侧、臀部和平衡",
            keyPoints: [
                "（单腿）支撑腿微屈，另一腿随身体前倾向后抬起，身体成一条直线",
                "髋部保持水平，不要向抬腿一侧翻开",
            ]),
        "前蹲接提踵": GuideVariant(base: "前蹲", summary: "前架持铃深蹲，站起后接一次提踵，在深蹲之外加练小腿",
            keyPoints: [
                "把壶铃握在胸前架位，双脚与肩同宽",
                "下蹲到大腿接近水平，膝盖朝脚尖方向",
                "站起后顺势踮脚，脚跟抬到最高",
                "脚跟慢慢落地，再开始下一次",
            ], equipment: "壶铃", replacesSteps: true),
        "弓步踢腿": GuideVariant(base: "自重弓步", summary: "弓步蹲起后接一次前踢腿，弓步和屈髋踢腿的组合动作",
            keyPoints: [
                "站立，一条腿迈步下蹲成弓步",
                "蹬地站起，后侧腿顺势向前踢出",
                "踢腿时上身挺直，核心收紧",
                "收回腿，换另一侧重复",
            ], equipment: "无", replacesSteps: true),
        "深蹲提膝": GuideVariant(base: "自重深蹲", summary: "深蹲站起后接一次提膝，提高心率的组合动作",
            keyPoints: [
                "双脚与肩同宽，下蹲到大腿接近水平",
                "站起时把一侧膝盖提到腰部高度",
                "放下后再蹲，下一次换另一侧提膝",
                "保持节奏，上身不后仰",
            ], equipment: "无", replacesSteps: true),
        "站姿前踢腿": GuideVariant(base: "站姿提膝", summary: "弹力带从身后提供阻力，站姿向前踢腿，练屈髋和股四头肌",
            keyPoints: [
                "弹力带一端固定在身后低处，另一端套在脚踝",
                "面朝前站稳，可以扶墙保持平衡",
                "膝盖伸直向前上方踢腿，对抗弹力带",
                "控制着慢慢收回，做完一侧换腿",
            ], equipment: "弹力带", replacesSteps: true),
        "站姿腿弯举": GuideVariant(base: "俯卧腿弯举", summary: "站姿或跪姿在腿弯举器械上单腿屈膝，练腘绳肌",
            keyPoints: [
                "站上器械，脚踝后侧贴住滚垫，膝盖对准转轴",
                "双手扶稳把手，上身保持稳定",
                "屈膝把脚跟拉向臀部",
                "控制着慢放，做完一侧换腿",
            ], equipment: "站姿腿弯举器械", replacesSteps: true),
        "跳跃登阶": GuideVariant(base: "登阶", summary: "踩台阶的腿爆发蹬起跳离地面，增强型的登阶训练",
            keyPoints: [
                "一只脚踩在台阶或跳箱上",
                "踩台上的腿用力蹬起，身体跳离地面",
                "落地时轻柔，膝盖微屈缓冲",
                "一侧做完再换另一侧，或在空中换脚",
            ], equipment: "台阶或跳箱", cautions: ["跳箱要稳，不打滑"], replacesSteps: true),
    ]
}
