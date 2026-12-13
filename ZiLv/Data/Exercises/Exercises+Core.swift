// 动作库补充数据：由分类脚本按其他 App 动作清单的分类结果批量生成，之后可直接在本文件维护。指导内容为本 App 自己编写。
import Foundation

// MARK: - 核心：补充动作

extension ExerciseLibrary {
    static let addedCore: [Exercise] = [
        make("超人式", .core, .bodyweight, 3.0, [.lowerBack, .glutes]),
        make("熊爬", .core, .bodyweight, 5.0, [.abs, .shoulders, .quads]),
        make("地雷杆旋转", .core, .barbell, 5.0, [.obliques, .abs, .shoulders]),
        make("哑铃体侧屈", .core, .dumbbell, 3.0, [.obliques]),
        make("壶铃风车", .core, .kettlebell, 4.0, [.obliques, .shoulders, .hamstrings]),
        make("器械卷腹", .core, .machine, 3.5, [.abs]),
        make("器械转体", .core, .machine, 3.0, [.obliques]),
        make("绳索转体", .core, .cable, 3.5, [.obliques, .abs]),
        make("仰卧起坐", .core, .bodyweight, 3.8, [.abs]),
        make("反向平板支撑", .core, .bodyweight, 3.5, [.glutes, .hamstrings, .shoulders], .time),
        make("普拉提单腿伸展", .core, .bodyweight, 3.0, [.abs]),
        make("剪刀腿", .core, .bodyweight, 3.5, [.abs]),
        make("侧卷腹", .core, .bodyweight, 3.5, [.obliques, .abs]),
        make("雨刷器", .core, .bodyweight, 3.5, [.obliques, .abs]),
        make("仰卧触脚跟", .core, .bodyweight, 3.0, [.obliques]),
        make("哥本哈根侧平板", .core, .bodyweight, 3.5, [.obliques, .quads], .time),
        make("空中蹬车", .core, .bodyweight, 4.0, [.obliques, .abs]),
        make("V字起身", .core, .bodyweight, 4.5, [.abs]),
        make("反向卷腹", .core, .bodyweight, 3.5, [.abs]),
        make("仰卧开合", .core, .bodyweight, 3.0, [.abs, .glutes]),
        make("站姿过头转体", .core, .dumbbell, 3.5, [.obliques, .abs, .shoulders]),
        make("坐姿收腹举腿", .core, .bodyweight, 3.5, [.abs]),
        make("船式", .core, .bodyweight, 3.5, [.abs], .time),
        make("平板上下撑", .core, .bodyweight, 4.0, [.abs, .triceps, .shoulders]),
        make("仰卧蝴蝶开合", .core, .bodyweight, 3.0, [.abs, .obliques]),
        make("侧平板抬腿", .core, .bodyweight, 3.5, [.glutes, .obliques]),
        make("平板触脚尖", .core, .bodyweight, 4.0, [.abs, .shoulders]),
        make("侧平板卷腹", .core, .bodyweight, 3.5, [.obliques, .abs]),
        make("吊环屈体", .core, .trx, 4.5, [.abs, .shoulders]),
        make("平板开合跳", .core, .bodyweight, 6.0, [.abs, .shoulders, .glutes], .time),
        make("罗马椅侧屈", .core, .bodyweight, 3.5, [.obliques, .lowerBack]),
        make("肘撑俯卧撑", .core, .bodyweight, 3.8, [.abs, .shoulders, .triceps]),
        make("腹肌过山车", .core, .machine, 3.5, [.abs]),
        make("蟹式触足", .core, .bodyweight, 4.0, [.obliques, .abs, .shoulders]),
        make("转体平板支撑", .core, .bodyweight, 4.0, [.obliques, .abs, .shoulders]),
    ]
}

extension ExerciseGuides {
    static let guidesCore: [String: ExerciseGuide] = [
        "超人式": ExerciseGuide(
            summary: "俯卧同时抬起手臂和腿，练下背和臀部",
            steps: [
                "俯卧，手臂前伸",
                "收紧臀部，同时把手臂、胸口和腿抬离地面",
                "顶端停 1-2 秒，颈部保持中立",
                "慢慢放下",
            ],
            cautions: [
                "下背不适时减小幅度或只抬手或只抬腿",
                "不要猛甩",
            ],
            mistakes: [], breathing: nil, equipment: "瑜伽垫"),
        "熊爬": ExerciseGuide(
            summary: "四点跪姿膝盖离地几厘米，原地保持或手脚对侧同时爬行，练核心和肩部稳定",
            steps: [
                "四点跪姿，手在肩下、膝在髋下",
                "脚尖踩地把膝盖抬离地面 2-5 厘米",
                "背部平直，原地保持或对侧手脚同时向前小步移动",
                "全程膝盖不着地",
            ],
            cautions: [
                "不要撅臀或塌腰",
                "肩部不适时缩短时间",
            ],
            mistakes: [], breathing: nil, equipment: "无"),
        "地雷杆旋转": ExerciseGuide(
            summary: "双手握地雷杆一端在身前左右画弧，练抗旋转与旋转爆发力",
            steps: [
                "杠铃一端固定，双手叠握另一端举在胸前，手臂伸直",
                "收紧核心，以髋和躯干带动把杠端摆向一侧髋部",
                "再经过头前上方摆到另一侧",
                "双脚可随转动轻微转脚跟",
            ],
            cautions: [
                "从轻重量开始，动作受控",
                "腰部不适时缩小幅度",
            ],
            mistakes: [], breathing: nil, equipment: "杠铃、地雷杆座"),
        "哑铃体侧屈": ExerciseGuide(
            summary: "单手持哑铃向同侧侧屈再直起，练腹斜肌和腰方肌",
            steps: [
                "站立，一手持哑铃垂于体侧，另一手放在腰间或耳侧",
                "躯干向持铃一侧慢慢侧屈",
                "用另一侧腹斜肌把身体拉回直立",
                "做完一侧换手",
            ],
            cautions: [
                "只做侧屈，不要前倾或扭转",
                "重量适中，不追求大重量",
            ],
            mistakes: [], breathing: nil, equipment: "哑铃"),
        "壶铃风车": ExerciseGuide(
            summary: "一手把壶铃举过头顶，屈髋向侧下方俯身触地，练肩部稳定、腹斜肌和髋部灵活",
            steps: [
                "一手把壶铃锁定在头顶，眼睛看壶铃",
                "双脚略宽于肩，脚尖朝向举铃手的另一侧",
                "推髋向举铃侧，身体向另一侧下方俯身，另一手沿腿滑向地面",
                "举铃手臂始终垂直于地面，再慢慢回到站立",
            ],
            cautions: [
                "先徒手或轻重量练熟",
                "肩部不稳者谨慎",
            ],
            mistakes: [], breathing: nil, equipment: "壶铃"),
        "器械转体": ExerciseGuide(
            summary: "坐姿或跪姿转体器械，练腹斜肌",
            steps: [
                "坐好或跪好，固定下半身",
                "双手握把手，用腹斜肌带动上身向一侧转动",
                "控制着回到中间",
                "做完一侧换另一侧",
            ],
            cautions: [
                "重量宜轻，动作缓慢",
                "腰椎不适者谨慎",
            ],
            mistakes: [], breathing: nil, equipment: "转体器械"),
        "绳索转体": ExerciseGuide(
            summary: "侧对滑轮双手拉绳转体（伐木），由上到下、由下到上或水平，练腹斜肌和旋转力量",
            steps: [
                "侧对滑轮站立，双手握把手，手臂伸直",
                "收紧核心，用躯干和髋带动把绳索拉向身体另一侧",
                "高位滑轮由上往下斜拉，低位滑轮由下往上斜拉",
                "控制着回到起始位置，做完一侧换另一侧",
            ],
            cautions: [
                "手臂只是传导，不要用手臂拉",
                "后脚可随转动转脚跟，保护膝盖",
            ],
            mistakes: [], breathing: nil, equipment: "绳索器械或弹力带"),
        "普拉提单腿伸展": ExerciseGuide(
            summary: "普拉提经典动作：抬头仰卧，双腿交替屈伸，练腹部控制",
            steps: [
                "仰卧，抬起头和肩，双膝抱向胸口",
                "一腿向斜上方伸直，同时双手抱住另一侧膝盖",
                "交替换腿，腹部保持收紧、下背贴地",
                "直腿版本双手握住抬起的腿，另一腿伸直下放",
            ],
            cautions: [
                "颈部不适时头放回地面",
                "腿越低难度越大",
            ],
            mistakes: [], breathing: nil, equipment: "瑜伽垫"),
        "仰卧开合": ExerciseGuide(
            summary: "仰卧双腿抬起做开合动作，练下腹和髋部",
            steps: [
                "仰卧，双手放在臀下，下背贴地",
                "双腿伸直抬离地面",
                "双腿向两侧打开再合拢",
                "保持腹部收紧，不让腰拱起",
            ],
            cautions: [
                "腰部不适时屈膝或抬高腿",
                "动作控制，不靠甩",
            ],
            mistakes: [], breathing: nil, equipment: "瑜伽垫"),
    ]

    static let variantsCore: [String: GuideVariant] = [
        "器械卷腹": GuideVariant(base: "绳索卷腹", summary: "坐姿卷腹器械，可调重量练腹直肌",
            keyPoints: [
                "调好座椅，双手握把手或胸口抵住垫子",
                "脚勾住脚垫，髋部固定",
                "用腹部把胸口卷向骨盆，不要用手臂拉",
                "控制还原",
            ], replacesSteps: true),
        "仰卧起坐": GuideVariant(base: "卷腹", summary: "从仰卧到坐起的全程腹部动作，幅度比卷腹大，髋屈肌参与更多",
            keyPoints: [
                "仰卧屈膝，脚踩地，可固定双脚",
                "双手放在胸前或耳侧",
                "先卷起上背，再继续坐起到上身接近竖直",
                "慢慢逐节躺回",
            ], replacesSteps: true),
        "反向平板支撑": GuideVariant(base: "平板支撑", summary: "面朝上用手和脚撑起身体，练身体后侧链和肩部",
            keyPoints: [
                "坐地双腿伸直，双手撑在臀后，指尖朝脚",
                "抬起臀部使身体从肩到脚成一直线",
                "肩膀下沉，不要耸肩",
                "保持规定时间",
            ], replacesSteps: true),
        "剪刀腿": GuideVariant(base: "仰卧举腿", summary: "仰卧双腿伸直离地，上下或左右交替摆动，练下腹",
            keyPoints: [
                "仰卧，双手放在臀下，下背贴地",
                "双腿伸直抬离地面约 15-30 厘米",
                "一上一下或左右交叉交替摆动",
                "下背始终贴地，做不到就把腿抬高",
            ], replacesSteps: true),
        "侧卷腹": GuideVariant(base: "卷腹", summary: "卷腹时把肩膀卷向对侧膝盖或侧向卷起，侧重腹斜肌",
            keyPoints: [
                "仰卧屈膝，双手轻放耳侧",
                "卷起时一侧肩胛离地并转向对侧膝盖",
                "也可侧躺向上侧屈",
                "两侧交替或分组完成",
            ], replacesSteps: true),
        "雨刷器": GuideVariant(base: "仰卧举腿", summary: "仰卧举腿后左右摆向两侧，练腹斜肌和核心旋转控制",
            keyPoints: [
                "仰卧，双臂向两侧伸开压住地面",
                "双腿并拢抬起至与地面垂直（屈膝版本更容易）",
                "慢慢把腿倒向一侧，不碰地再回到中间",
                "换另一侧，肩膀不离地",
            ], replacesSteps: true),
        "仰卧触脚跟": GuideVariant(base: "卷腹", summary: "仰卧屈膝，抬起肩膀左右交替伸手去摸脚跟，练腹斜肌",
            keyPoints: [
                "仰卧屈膝，脚跟靠近臀部",
                "肩胛抬离地面并保持住",
                "侧屈用手去够同侧脚跟",
                "左右交替，头颈放松",
            ], replacesSteps: true),
        "哥本哈根侧平板": GuideVariant(base: "侧平板支撑", summary: "上方腿搭在凳上的侧平板，强化大腿内收肌和腹斜肌",
            keyPoints: [
                "侧卧，肘在肩正下方",
                "上方腿的膝盖（屈膝版）或脚踝搭在长凳上",
                "用上方腿内侧发力把身体撑起成一直线，下方腿悬空",
                "保持规定时间后换边",
            ], replacesSteps: true),
        "空中蹬车": GuideVariant(base: "卷腹", summary: "仰卧肘碰对侧膝、双腿交替蹬车，练腹斜肌和腹直肌",
            keyPoints: [
                "仰卧，双手轻扶耳侧，肩胛离地",
                "一腿屈膝靠近胸口，同时对侧手肘转向它，另一腿伸直",
                "左右交替",
                "节奏稳定，不靠甩",
            ], replacesSteps: true),
        "V字起身": GuideVariant(base: "卷腹", summary: "仰卧同时抬起上身和双腿在空中成 V 字，进阶腹部动作",
            keyPoints: [
                "仰卧，手臂伸过头顶，双腿伸直",
                "同时抬起上身和双腿，手去摸脚尖",
                "顶端保持平衡片刻",
                "慢慢放下，下背不要猛砸地面",
            ], replacesSteps: true),
        "站姿过头转体": GuideVariant(base: "俄罗斯转体", summary: "站立双手举哑铃过头，上身左右转动，练腹斜肌和躯干旋转控制",
            keyPoints: [
                "双脚与肩同宽站稳，膝盖微屈，双手各握一只哑铃举过头顶",
                "收紧腹部和臀部，骨盆朝前不动",
                "上身慢慢转向一侧，手臂保持在头顶",
                "回到正中再转向另一侧，用轻重量控制速度",
            ], equipment: "哑铃", cautions: ["腰部不适时减小幅度或改用更轻的重量"], replacesSteps: true),
        "坐姿收腹举腿": GuideVariant(base: "仰卧举腿", summary: "坐在地上或凳边，上身后仰，双腿屈膝收向胸口再伸出，练下腹",
            keyPoints: [
                "坐在地面或长凳边缘，双手撑在身后，上身微微后仰",
                "双腿并拢抬离地面",
                "屈膝把膝盖收向胸口，同时上身稍微前靠",
                "再把腿向前伸出但不落地，重复",
            ], replacesSteps: true),
        "船式": GuideVariant(base: "平板支撑", summary: "坐姿后仰、双腿抬起成 V 字并保持，练腹部和髋屈肌的静态力量",
            keyPoints: [
                "坐在地上，屈膝，双手扶在大腿后侧",
                "上身后仰，背部挺直，双脚抬离地面",
                "能力够就把腿伸直、手臂向前平举，身体成 V 字",
                "保持规定时间，自然呼吸",
            ], replacesSteps: true),
        "反向卷腹": GuideVariant(base: "仰卧举腿", summary: "把骨盆卷离地面的卷腹，侧重下腹",
            keyPoints: [
                "仰卧，双手放在身体两侧",
                "屈膝抬起双腿，大腿垂直地面",
                "用腹部把臀部卷离地面、膝盖靠向胸口",
                "慢慢放下，不靠甩腿",
            ], replacesSteps: true),
        "平板上下撑": GuideVariant(base: "平板支撑", summary: "在肘撑和手撑平板之间来回切换，练核心稳定和肱三头肌",
            keyPoints: [
                "从肘撑平板开始，身体成一直线",
                "一只手撑到肩下推起，另一只手跟上，变成手撑平板",
                "再依次把两侧手肘放回地面",
                "两侧轮流先起，髋部尽量不左右晃",
            ], equipment: "瑜伽垫", replacesSteps: true),
        "仰卧蝴蝶开合": GuideVariant(base: "仰卧开合", summary: "仰卧双腿屈膝外展成蝴蝶状，抬腿收腹，练下腹",
            keyPoints: [
                "仰卧，双腿抬起，脚底相对、膝盖向两侧打开",
                "下背贴地，双手放在身体两侧",
                "腹部发力把双腿向上抬起，再慢慢放低",
                "双腿全程悬空，不落地",
            ], equipment: "瑜伽垫", replacesSteps: true),
        "侧平板抬腿": GuideVariant(base: "侧平板支撑", summary: "侧平板支撑中反复抬起上方腿，练臀中肌和腹斜肌",
            keyPoints: [
                "侧卧，前臂撑在肩膀正下方，抬起髋部成侧平板",
                "身体从头到脚成一直线",
                "髋部保持不掉，把上方腿向上抬起再放下",
                "做完一侧换另一侧",
            ], equipment: "瑜伽垫", replacesSteps: true),
        "平板触脚尖": GuideVariant(base: "平板支撑", summary: "从平板撑把臀部推高成倒 V，用手去碰对侧脚尖，动态练核心",
            keyPoints: [
                "从高位平板开始，手在肩正下方",
                "臀部向上抬起成倒 V，同时一只手去碰对侧脚尖或小腿",
                "回到平板，换另一只手",
                "动作中双腿尽量伸直",
            ], equipment: "瑜伽垫", replacesSteps: true),
        "侧平板卷腹": GuideVariant(base: "侧平板支撑", summary: "侧平板支撑中上方手肘和膝盖相碰，动态练腹斜肌",
            keyPoints: [
                "前臂撑地做侧平板，上方手放在头侧",
                "上方膝盖向上提起，同时上方手肘向下靠近膝盖",
                "碰到后伸展回侧平板",
                "髋部保持抬起，做完一侧换另一侧",
            ], equipment: "瑜伽垫", replacesSteps: true),
        "吊环屈体": GuideVariant(base: "平板支撑", summary: "双脚套在吊环上撑成平板，把臀部抬高成倒 V，练腹部和肩",
            keyPoints: [
                "双脚套进吊环或悬挂带脚套，双手撑地成高位平板",
                "手臂伸直，双腿保持伸直",
                "腹部发力把臀部向上抬起成倒 V",
                "慢慢放回平板，不塌腰",
            ], equipment: "TRX 悬挂带或吊环", replacesSteps: true),
        "平板开合跳": GuideVariant(base: "平板支撑", summary: "高位平板姿势下双脚跳开再并拢，提高心率同时练核心",
            keyPoints: [
                "高位平板，双手在肩正下方",
                "双脚同时向两侧跳开，再跳回并拢",
                "跳动时臀部不上翘也不下塌",
                "按设定时间保持节奏",
            ], equipment: "无", replacesSteps: true),
        "罗马椅侧屈": GuideVariant(base: "哑铃体侧屈", summary: "侧身卡在 45° 罗马椅上做侧屈起身，练腹斜肌和腰方肌",
            keyPoints: [
                "侧身靠在 45° 罗马椅上，髋部侧面贴住垫子，双脚固定",
                "双手抱头或交叉放在胸前",
                "上身向下侧屈，再用腹斜肌把身体抬回一直线",
                "不要扭转身体，做完一侧换另一侧",
            ], equipment: "45° 罗马椅", replacesSteps: true),
        "肘撑俯卧撑": GuideVariant(base: "平板支撑", summary: "从肘撑平板用手掌压地把手臂撑直，练核心和肱三头肌",
            keyPoints: [
                "从肘撑平板开始，手掌平放在地上",
                "手掌下压，把两侧手肘同时撑离地面，直到手臂伸直",
                "再慢慢弯肘回到前臂着地",
                "全程身体成一直线，靠三头和肩发力",
            ], equipment: "瑜伽垫", replacesSteps: true),
        "腹肌过山车": GuideVariant(base: "器械卷腹", summary: "跪在弧形滑轨上把膝盖向胸口卷起，从下往上练腹部",
            keyPoints: [
                "跪在器械膝垫上，双手握住上方把手，前臂靠稳",
                "腹部发力把膝盖沿弧形轨道拉向胸口",
                "顶端卷起骨盆，停顿片刻",
                "控制着让膝垫滑回起点",
            ], equipment: "腹肌过山车（弧形滑轨器械）", replacesSteps: true),
        "蟹式触足": GuideVariant(base: "反向平板支撑", summary: "蟹式撑起后转体，用手去碰对侧脚尖，练腹斜肌和肩",
            keyPoints: [
                "坐地屈膝，双手撑在身后，抬起臀部成蟹式",
                "一侧脚向上踢起，对侧手去碰脚尖",
                "回到蟹式，换另一侧",
                "撑地手臂伸直，臀部不落地",
            ], equipment: "无", replacesSteps: true),
        "转体平板支撑": GuideVariant(base: "平板支撑", summary: "高位平板转成侧撑、手臂指向上方，再转回，动态练核心",
            keyPoints: [
                "高位平板，手在肩正下方",
                "身体转向一侧，一只手向上伸直，成侧撑",
                "转回平板，再转向另一侧",
                "转体时双脚跟着转，髋部不下塌",
            ], equipment: "瑜伽垫", replacesSteps: true),
    ]
}
