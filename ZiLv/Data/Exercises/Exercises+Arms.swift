// 动作库补充数据：由分类脚本按其他 App 动作清单的分类结果批量生成，之后可直接在本文件维护。指导内容为本 App 自己编写。
import Foundation

// MARK: - 手臂：补充动作

extension ExerciseLibrary {
    static let addedArms: [Exercise] = [
        make("蜘蛛弯举", .arms, .dumbbell, 3.5, [.biceps]),
        make("上斜哑铃弯举", .arms, .dumbbell, 3.5, [.biceps]),
        make("器械弯举", .arms, .machine, 3.5, [.biceps]),
        make("TRX 二头弯举", .arms, .trx, 3.5, [.biceps, .forearms], .reps),
        make("弹力带弯举", .arms, .band, 3.0, [.biceps]),
        make("毛巾弯举", .arms, .bodyweight, 2.5, [.biceps], .reps),
        make("反握弯举", .arms, .barbell, 3.0, [.forearms, .biceps]),
        make("反向腕弯举", .arms, .dumbbell, 2.5, [.forearms]),
        make("绳索过头臂屈伸", .arms, .cable, 3.5, [.triceps]),
        make("器械三头下压", .arms, .machine, 3.5, [.triceps]),
        make("器械臂屈伸", .arms, .machine, 4.0, [.triceps, .chest]),
        make("器械三头伸展", .arms, .machine, 3.5, [.triceps]),
        make("TRX 三头伸展", .arms, .trx, 3.5, [.triceps, .abs], .reps),
        make("平板臂屈伸", .arms, .bodyweight, 4.0, [.triceps, .abs], .reps),
        make("俯身臂屈伸", .arms, .dumbbell, 3.0, [.triceps]),
        make("单臂侧向臂屈伸", .arms, .band, 3.0, [.triceps], .reps),
        make("锤式腕弯举", .arms, .dumbbell, 2.5, [.forearms]),
    ]
}

extension ExerciseGuides {
    static let guidesArms: [String: ExerciseGuide] = [
        "TRX 二头弯举": ExerciseGuide(
            summary: "拉住悬挂带身体后倾，靠屈肘把身体拉起，练二头肌",
            steps: [
                "面对固定点握住把手，掌心向上，身体后倾、手臂伸直",
                "身体成一直线，核心收紧",
                "上臂保持高度不动，屈肘把身体拉向把手",
                "慢慢伸直手臂还原",
            ],
            cautions: [
                "脚越靠前难度越大",
                "不要靠伸髋借力",
            ],
            mistakes: [], breathing: nil, equipment: "TRX 悬挂带或吊环"),
        "毛巾弯举": ExerciseGuide(
            summary: "用自己的腿或另一只手通过毛巾提供阻力做弯举，没有器械时练二头",
            steps: [
                "坐姿把毛巾绕过一只脚底，双手握住毛巾两端",
                "腿向下压提供阻力，手臂屈肘把毛巾拉起",
                "顶端停 1-2 秒，再在腿的阻力下慢慢放下",
                "阻力大小靠腿的力量调节",
            ],
            cautions: [
                "阻力循序渐进",
                "保持背部挺直",
            ],
            mistakes: [], breathing: nil, equipment: "毛巾"),
        "TRX 三头伸展": ExerciseGuide(
            summary: "握住悬挂带身体前倾，屈肘下放再伸肘推回，练三头肌",
            steps: [
                "背对固定点握住把手，手臂前伸，身体前倾成一直线",
                "上臂保持不动，屈肘让头部移到双手之间",
                "用三头肌把手臂推直回到起始位置",
                "脚越靠后难度越大",
            ],
            cautions: [
                "核心收紧防止塌腰",
                "肘部疼痛时减小倾斜角度",
            ],
            mistakes: [], breathing: nil, equipment: "TRX 悬挂带或吊环"),
        "平板臂屈伸": ExerciseGuide(
            summary: "前臂平板支撑与高位平板之间用伸肘推起，练三头肌（平板三头伸展）",
            steps: [
                "从前臂平板支撑开始，双手掌在肩前",
                "用掌根发力伸肘，把前臂推离地面到手臂伸直",
                "再慢慢屈肘回到前臂着地",
                "难度大时改为跪姿",
            ],
            cautions: [
                "身体保持一条直线",
                "手肘疼痛时停止",
            ],
            mistakes: [], breathing: nil, equipment: "瑜伽垫"),
    ]

    static let variantsArms: [String: GuideVariant] = [
        "蜘蛛弯举": GuideVariant(base: "二头弯举", summary: "胸口趴在上斜凳上、手臂自然下垂做弯举，上臂无法借力，顶峰收缩强",
            keyPoints: [
                "胸口贴住约 45° 的上斜凳，手臂垂直向下持哑铃",
                "上臂保持竖直不动",
                "只屈肘向上卷起，顶端用力挤压二头",
                "控制下放到手臂伸直",
            ], replacesSteps: true),
        "上斜哑铃弯举": GuideVariant(base: "二头弯举", summary: "靠在上斜凳上弯举，手臂位于身体后方，二头肌长头拉伸更充分",
            keyPoints: [
                "凳子调到 45-60°，背部贴住靠背",
                "手臂自然垂向后下方，掌心朝前",
                "上臂保持不动，屈肘举起哑铃",
                "控制下放到手臂伸直",
            ], replacesSteps: true),
        "器械弯举": GuideVariant(base: "牧师凳弯举", summary: "二头弯举器械，轨迹固定、上臂有支撑",
            keyPoints: [
                "调好座椅让肘关节对准器械转轴",
                "上臂贴紧垫子，反握把手",
                "只屈肘把把手拉向肩前",
                "控制下放至手臂接近伸直",
            ], replacesSteps: true),
        "弹力带弯举": GuideVariant(base: "二头弯举", summary: "脚踩弹力带做弯举，居家练二头",
            keyPoints: [
                "（弹力带）双脚踩住弹力带中段，双手握两端",
                "越往上阻力越大，顶端停住再慢慢放下",
            ]),
        "反握弯举": GuideVariant(base: "杠铃弯举", summary: "掌心向下握杠的弯举，练肱桡肌、前臂伸肌和肱肌",
            keyPoints: [
                "站立，正手握杠（掌心朝下），握距与肩同宽",
                "上臂贴近身体，手腕保持伸直",
                "屈肘举至胸前",
                "控制下放，重量比普通弯举轻",
            ], replacesSteps: true),
        "反向腕弯举": GuideVariant(base: "腕弯举", summary: "掌心朝下的腕弯举，练前臂伸肌，平衡握力训练",
            keyPoints: [
                "坐姿，前臂放在大腿或凳上，手腕悬空",
                "掌心朝下握哑铃或杠铃",
                "只动手腕把手背向上抬起",
                "控制下放",
            ], replacesSteps: true),
        "绳索过头臂屈伸": GuideVariant(base: "三头臂屈伸", summary: "背对滑轮把绳索从脑后向前上方伸直，练三头肌长头",
            keyPoints: [
                "背对滑轮握住绳子，身体前倾成弓步，也可跪姿",
                "上臂贴近耳侧，肘部指向前方",
                "只伸肘把绳子推向前上方",
                "控制着让绳子回到脑后",
            ], replacesSteps: true),
        "器械三头下压": GuideVariant(base: "绳索下压", summary: "坐姿三头下压器械，轨迹固定，适合大重量或力竭组",
            keyPoints: [
                "调好座椅，双手握把手放在胸前",
                "肘部贴近身体",
                "向下压到手臂伸直，顶端挤压三头",
                "控制还原",
            ], replacesSteps: true),
        "器械臂屈伸": GuideVariant(base: "双杠臂屈伸", summary: "坐姿臂屈伸器械，模拟双杠臂屈伸但可调重量",
            keyPoints: [
                "坐好系上腿垫，双手握两侧把手",
                "身体保持直立，肘部向后",
                "向下压把手到手臂伸直，侧重三头",
                "控制还原到肘约 90°",
            ], replacesSteps: true),
        "器械三头伸展": GuideVariant(base: "三头臂屈伸", summary: "上臂放在垫子上的三头伸展器械，孤立三头肌",
            keyPoints: [
                "调好座椅，上臂平放在垫子上，肘关节对准转轴",
                "握住把手，前臂竖直",
                "只伸肘把把手推开，顶端挤压三头",
                "控制还原",
            ], replacesSteps: true),
        "俯身臂屈伸": GuideVariant(base: "三头臂屈伸", summary: "俯身固定上臂，向后伸直手肘，孤立练肱三头肌",
            keyPoints: [
                "屈髋俯身，背部挺直，双手持哑铃",
                "上臂贴近身体并与地面大致平行",
                "只动前臂，向后伸直手肘",
                "顶端停顿后慢慢弯回，上臂保持不动",
            ], equipment: "哑铃", replacesSteps: true),
        "单臂侧向臂屈伸": GuideVariant(base: "三头臂屈伸", summary: "上臂抬到肩高，对抗弹力带把前臂向外侧伸直，练肱三头肌",
            keyPoints: [
                "弹力带固定在身体一侧，与肩同高",
                "远离锚点的手握住弹力带，上臂抬到肩高横在胸前，屈肘",
                "上臂保持不动，把前臂向外侧伸直",
                "慢慢回到屈肘，做完一侧换另一侧",
            ], equipment: "弹力带", replacesSteps: true),
        "锤式腕弯举": GuideVariant(base: "腕弯举", summary: "拇指朝上竖握哑铃，手腕向上翘起，练前臂桡侧",
            keyPoints: [
                "坐姿，前臂放在大腿上，竖握哑铃，手腕伸出膝盖外",
                "前臂保持不动，用手腕把哑铃前端向上翘起",
                "翘到最高后慢慢放低",
                "用较轻的重量，幅度小、速度慢",
            ], equipment: "哑铃", replacesSteps: true),
    ]
}
