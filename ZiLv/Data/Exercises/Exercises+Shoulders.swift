// 动作库补充数据：由分类脚本按其他 App 动作清单的分类结果批量生成，之后可直接在本文件维护。指导内容为本 App 自己编写。
import Foundation

// MARK: - 肩：补充动作

extension ExerciseLibrary {
    static let addedShoulders: [Exercise] = [
        make("地雷杆推举", .shoulders, .barbell, 4.5, [.shoulders, .chest, .triceps]),
        make("绕头旋转", .shoulders, .kettlebell, 3.0, [.shoulders, .abs], .reps),
        make("后束划船", .shoulders, .dumbbell, 4.0, [.shoulders, .traps]),
        make("YTW 上举", .shoulders, .dumbbell, 3.0, [.shoulders, .traps]),
        make("肩外旋", .shoulders, .dumbbell, 2.5, [.shoulders]),
        make("古巴推举", .shoulders, .dumbbell, 3.0, [.shoulders, .traps]),
        make("壶铃推举", .shoulders, .kettlebell, 5.0, [.shoulders, .triceps]),
        make("绳索推肩", .shoulders, .cable, 4.0, [.shoulders, .triceps]),
        make("绳索反向飞鸟", .shoulders, .cable, 3.5, [.shoulders, .traps]),
        make("器械侧平举", .shoulders, .machine, 3.5, [.shoulders]),
        make("弹力带推举", .shoulders, .band, 3.5, [.shoulders, .triceps]),
        make("弹力带直立划船", .shoulders, .band, 3.5, [.shoulders, .traps]),
        make("倒立撑", .shoulders, .bodyweight, 6.0, [.shoulders, .triceps]),
        make("TRX Y字上举", .shoulders, .trx, 3.5, [.traps, .shoulders]),
        make("TRX 前平举", .shoulders, .trx, 3.5, [.shoulders, .abs]),
        make("TRX 后束划船", .shoulders, .trx, 3.5, [.shoulders, .traps]),
        make("TRX 面拉", .shoulders, .trx, 3.5, [.shoulders, .traps]),
        make("俯卧绕臂", .shoulders, .bodyweight, 2.5, [.traps, .shoulders]),
        make("借力推举", .shoulders, .kettlebell, 5.5, [.shoulders, .triceps, .quads, .glutes]),
        make("十字伸展", .shoulders, .dumbbell, 3.5, [.shoulders]),
        make("反重力推举", .shoulders, .barbell, 3.5, [.traps, .shoulders]),
        make("弯举推举", .shoulders, .dumbbell, 4.5, [.biceps, .shoulders, .triceps]),
        make("杠铃片方向盘", .shoulders, .barbell, 3.0, [.shoulders, .obliques]),
        make("毛巾侧平举", .shoulders, .bodyweight, 2.5, [.shoulders]),
        make("背后杠铃上举", .shoulders, .barbell, 3.0, [.shoulders, .traps]),
    ]
}

extension ExerciseGuides {
    static let guidesShoulders: [String: ExerciseGuide] = [
        "地雷杆推举": ExerciseGuide(
            summary: "杠铃一端固定，单手把另一端斜向上推出，对肩关节更友好",
            steps: [
                "杠铃一端插在地雷杆座或抵住墙角，另一端加片",
                "站立或半跪，单手握杠端放在肩前",
                "收紧核心，把杠铃向前上方推到手臂伸直",
                "控制着收回肩前，做完一侧换手",
            ],
            cautions: [
                "躯干不要侧倾或后仰",
                "肩部不适时缩小幅度",
            ],
            mistakes: [], breathing: nil, equipment: "杠铃、地雷杆座"),
        "绕头旋转": ExerciseGuide(
            summary: "手持壶铃或杠铃片绕头部画圈（Halo），活动肩关节、练肩部稳定",
            steps: [
                "双手倒握壶铃把手或捏住杠铃片，放在胸前",
                "让重量贴近头部绕一圈到脑后再回到胸前",
                "躯干保持直立，核心收紧",
                "顺时针、逆时针交替",
            ],
            cautions: [
                "重量宜轻，重在控制",
                "小心别碰到头",
            ],
            mistakes: [], breathing: nil, equipment: "壶铃或杠铃片"),
        "YTW 上举": ExerciseGuide(
            summary: "俯卧或俯身把手臂举成 Y、T、W 字形，练下斜方肌、菱形肌和肩袖",
            steps: [
                "俯卧在上斜凳上或俯身站立，双手持很轻的哑铃或徒手",
                "Y 字：拇指朝上，手臂向前上方斜举",
                "T 字：手臂向两侧平举",
                "W 字：屈肘向后拉，肩胛夹紧下沉",
                "每个姿势顶端停 1-2 秒",
            ],
            cautions: [
                "重量宁轻勿重，不要耸肩",
                "下背保持中立",
            ],
            mistakes: [], breathing: nil, equipment: "上斜凳、轻哑铃"),
        "肩外旋": ExerciseGuide(
            summary: "肘部固定、前臂向外转开，练肩袖（冈下肌、小圆肌），保护肩关节",
            steps: [
                "侧卧或站立，肘部弯曲 90° 贴住体侧，可在肘与身体间夹毛巾",
                "手持轻哑铃、弹力带或绳索把手，前臂放在腹前",
                "上臂不动，把前臂向外转开",
                "慢慢转回",
            ],
            cautions: [
                "重量非常轻即可",
                "疼痛时停止",
            ],
            mistakes: [], breathing: nil, equipment: "轻哑铃、弹力带或绳索"),
        "古巴推举": ExerciseGuide(
            summary: "直立划船接外旋再推举的组合，练肩袖和三角肌",
            steps: [
                "站立双手持轻哑铃，像直立划船一样把肘抬到与肩同高",
                "保持肘高，前臂向上外旋到竖直",
                "把哑铃推过头顶",
                "按相反顺序慢慢回到起始位置",
            ],
            cautions: [
                "重量要轻",
                "肩部夹痛时降低肘的高度",
            ],
            mistakes: [], breathing: nil, equipment: "轻哑铃"),
        "倒立撑": ExerciseGuide(
            summary: "倒立姿势屈臂下放再推起，高阶自重肩部训练",
            steps: [
                "面向墙踢腿成倒立，双手略宽于肩",
                "核心收紧、身体成一直线",
                "屈肘把头顶慢慢下放接近地面",
                "用力推起到手臂伸直",
            ],
            cautions: [
                "先练好派克俯卧撑和靠墙倒立",
                "地面垫软垫，颈部有伤勿做",
            ],
            mistakes: [], breathing: nil, equipment: "墙面、软垫"),
    ]

    static let variantsShoulders: [String: GuideVariant] = [
        "后束划船": GuideVariant(base: "俯身飞鸟", summary: "俯身开肘划船（提拉），侧重三角肌后束和上背",
            keyPoints: [
                "屈髋俯身或俯卧在上斜凳上，哑铃垂于肩下",
                "上臂与躯干约成 90°，肘部向外向上拉",
                "拉到上臂与背部平齐，停 1 秒",
                "控制下放",
            ], replacesSteps: true),
        "壶铃推举": GuideVariant(base: "哑铃推举", summary: "壶铃从肩前架位推过头顶，重心在手背后侧，更考验肩部稳定",
            keyPoints: [
                "（壶铃）起始位置壶铃靠在前臂外侧、手腕伸直",
                "推起时前臂保持竖直，顶端二头肌靠近耳朵",
            ]),
        "绳索推肩": GuideVariant(base: "哑铃推举", summary: "绳索低位推肩，阻力方向稳定，常用跪姿完成",
            keyPoints: [
                "滑轮调低，跪或站在两个滑轮中间握住把手放在肩旁",
                "核心收紧，不要后仰",
                "向上推至手臂接近伸直",
                "控制下放至耳朵高度",
            ], replacesSteps: true),
        "绳索反向飞鸟": GuideVariant(base: "俯身飞鸟", summary: "两侧滑轮交叉拉开，练三角肌后束，全程有张力",
            keyPoints: [
                "滑轮调到肩高，左手握右侧绳、右手握左侧绳",
                "站在两个滑轮中间，手臂前伸微屈肘",
                "向两侧后方拉开至与身体成一直线",
                "控制着回到交叉位置",
            ], replacesSteps: true),
        "器械侧平举": GuideVariant(base: "侧平举", summary: "侧平举器械，轨迹固定，容易专注中束发力",
            keyPoints: [
                "调好座椅让肩关节对准器械转轴",
                "上臂外侧贴住垫子，握住把手",
                "用上臂推动垫子向两侧抬到与肩同高",
                "控制慢放",
            ], replacesSteps: true),
        "弹力带推举": GuideVariant(base: "哑铃推举", summary: "脚踩弹力带向上推举，居家练肩",
            keyPoints: [
                "（弹力带）双脚踩住弹力带中段，两手握两端放在肩前",
                "带子越往上越紧，顶端控制住再慢慢放下",
            ]),
        "弹力带直立划船": GuideVariant(base: "直立划船", summary: "脚踩弹力带向上提拉，练三角肌中束和斜方肌",
            keyPoints: [
                "双脚踩住弹力带，双手握两端垂于身前",
                "肘部领先向上提",
                "拉到肘与肩同高，不要高过肩",
                "控制下放",
            ], replacesSteps: true),
        "TRX Y字上举": GuideVariant(base: "YTW 上举", summary: "身体后倾，手臂向斜上方打开成 Y 字把身体拉起，练下斜方和三角肌",
            keyPoints: [
                "面向锚点，双手握把手，身体后倾，手臂前伸",
                "收紧核心和臀部，身体保持一直线",
                "手臂伸直向斜上方打开成 Y 字，把身体拉起",
                "控制着回到后倾，脚越靠前越难",
            ], equipment: "TRX 悬挂带或吊环", replacesSteps: true),
        "TRX 前平举": GuideVariant(base: "前平举", summary: "身体后倾，直臂向前上方举起带动身体站直，自重练三角肌前束",
            keyPoints: [
                "面向锚点站，双手握把手，手臂伸直放在身前低处，身体后倾",
                "收紧核心和臀部，身体保持一直线",
                "手臂伸直向前上方举起，带动身体站直",
                "慢慢放回，脚越靠前阻力越大",
            ], equipment: "TRX 悬挂带或吊环", replacesSteps: true),
        "TRX 后束划船": GuideVariant(base: "后束划船", summary: "身体后倾，开肘向后拉起身体，自重练三角肌后束和上背",
            keyPoints: [
                "面向锚点，双手正握把手，身体后倾",
                "手肘向两侧抬到与肩同高",
                "向后开肘把身体拉起，双手停在胸口两侧",
                "控制着伸直手臂回到后倾",
            ], equipment: "TRX 悬挂带或吊环", replacesSteps: true),
        "TRX 面拉": GuideVariant(base: "面拉", summary: "身体后倾，把把手拉向额头两侧，自重练三角肌后束和肩袖",
            keyPoints: [
                "面向锚点，双手握把手，手臂前伸，身体后倾",
                "手肘抬高，把把手拉向额头两侧",
                "顶端上臂外旋，拳头朝上，夹紧肩胛",
                "慢慢伸直手臂回到起始位置",
            ], equipment: "TRX 悬挂带或吊环", replacesSteps: true),
        "俯卧绕臂": GuideVariant(base: "YTW 上举", summary: "俯卧双臂离地，从头前绕到身后再绕回，练上背和肩部灵活性",
            keyPoints: [
                "俯卧，额头朝下，双臂向前伸直",
                "胸口和手臂微微抬离地面",
                "双臂沿身体两侧从头前绕到臀部，再绕回前方",
                "手臂全程不碰地，动作放慢",
            ], equipment: "瑜伽垫", replacesSteps: true),
        "借力推举": GuideVariant(base: "壶铃推举", summary: "先屈膝下沉再快速伸膝，借腿部的力把壶铃推过头顶",
            keyPoints: [
                "壶铃放在肩前架位，双脚与髋同宽",
                "微屈膝下沉，再快速伸膝伸髋",
                "借腿部的力量把壶铃推过头顶，手臂锁直",
                "控制着放回肩上",
            ], equipment: "壶铃", replacesSteps: true),
        "十字伸展": GuideVariant(base: "侧平举", summary: "前平举到肩高后向两侧打开成十字，同时练三角肌前束和中束",
            keyPoints: [
                "站立，双手持哑铃垂于身前",
                "手臂伸直向前平举到肩高",
                "保持高度把手臂向两侧打开成十字",
                "收回前方再放下，也可以反向做",
            ], equipment: "哑铃", replacesSteps: true),
        "反重力推举": GuideVariant(base: "YTW 上举", summary: "俯卧在上斜凳上沿身体方向把重量向前推出，练下斜方和肩胛上回旋",
            keyPoints: [
                "俯卧在上斜凳上，双手握杠，屈肘把杠放在头前方",
                "沿着身体的方向把杠向前上方推出，直到手臂伸直",
                "推到最远时肩胛向上转动，手臂与身体成一直线",
                "控制着屈肘收回",
            ], equipment: "EZ 杆或壶铃、上斜凳", replacesSteps: true),
        "弯举推举": GuideVariant(base: "哑铃推举", summary: "先弯举把哑铃举到肩前，再推过头顶，二头和肩的组合动作",
            keyPoints: [
                "站立，双手持哑铃垂于身体两侧，掌心朝前",
                "弯举把哑铃举到肩前",
                "接着把哑铃推过头顶",
                "按相反顺序放回：先回到肩前，再放下",
            ], equipment: "哑铃", replacesSteps: true),
        "杠铃片方向盘": GuideVariant(base: "前平举", summary: "双手持杠铃片平举在面前，像转方向盘一样左右转动",
            keyPoints: [
                "站立，双手握住杠铃片两侧，手臂伸直举到肩高",
                "像转方向盘一样把杠铃片转向一侧",
                "回到正中再转向另一侧",
                "手臂全程保持在肩高，身体不跟着转",
            ], equipment: "杠铃片", replacesSteps: true),
        "毛巾侧平举": GuideVariant(base: "侧平举", summary: "用毛巾给自己加阻力做侧平举，没有哑铃也能练三角肌中束",
            keyPoints: [
                "一只手握毛巾一端，另一只手在身前拉住另一端",
                "拉紧毛巾，握毛巾的手臂向侧面抬起，另一只手往下拉给阻力",
                "抬到与肩同高，停 1 秒",
                "保持张力慢慢放下，做完一侧换另一侧",
            ], equipment: "毛巾", replacesSteps: true),
        "背后杠铃上举": GuideVariant(base: "后束划船", summary: "站立在身后握杠，沿身体后侧向上提拉，练三角肌后束和斜方肌",
            keyPoints: [
                "站直，双手在身后握住杠铃，掌心朝后",
                "肩膀下沉，核心收紧",
                "手肘向上向后提，把杠铃沿身体后侧往上拉",
                "拉到最高处停 1 秒，再慢慢放回",
            ], equipment: "杠铃", replacesSteps: true),
    ]
}
