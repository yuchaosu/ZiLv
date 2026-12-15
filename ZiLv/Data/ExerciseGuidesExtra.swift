import Foundation

/// 变式动作的指导：在基础动作的要领前加上这个变式的要点（内容为本 App 自己编写）
struct GuideVariant {
    /// 基础动作（ExerciseGuides.table 里的名字）
    let base: String
    let summary: String
    /// 与基础动作不同的要点，排在步骤最前面
    let keyPoints: [String]
    /// 器械（nil = 沿用基础动作）
    var equipment: String? = nil
    /// 额外的注意事项
    var cautions: [String] = []
    /// true：keyPoints 就是完整步骤（动作做法与基础动作不同），只沿用基础动作的注意事项、常见错误和呼吸
    var replacesSteps = false
}

extension ExerciseGuides {
    /// 内置表 → 补充动作 → 变式 → 别名 / 变体全名对应的标准动作
    static func lookup(_ name: String) -> ExerciseGuide? { lookup(name, depth: 0) }

    private static func lookup(_ name: String, depth: Int) -> ExerciseGuide? {
        guard depth < 4 else { return nil }
        if let g = table[name] ?? extraTable[name] ?? generatedGuides[name] ?? activityGuides[name] { return g }
        if let v = variants[name] ?? generatedVariants[name], let b = lookup(v.base, depth: depth + 1) {
            return ExerciseGuide(summary: v.summary, steps: v.replacesSteps ? v.keyPoints : v.keyPoints + b.steps,
                                 cautions: v.cautions + b.cautions, mistakes: b.mistakes, breathing: b.breathing,
                                 equipment: v.equipment ?? b.equipment)
        }
        let canonical = ExerciseLibrary.canonicalName(name)
        return canonical != name ? lookup(canonical, depth: depth + 1) : nil
    }

    // MARK: - 补充动作（完整指导）

    static let extraTable: [String: ExerciseGuide] = [
        "弹力带肩部热身拉伸": ExerciseGuide(
            summary: "推类训练前的肩部热身：激活肩袖与上背，增加肩关节活动度",
            steps: [
                "双手握弹力带，握距略宽于肩，手臂前平举",
                "肩胛后缩，向两侧拉开弹力带至胸前，停 1 秒再慢慢还原（拉开练习）",
                "保持手臂伸直，把弹力带从身前经头顶绕到身后再绕回（绕肩练习），握距越宽越容易",
                "最后单手做外旋：肘贴体侧弯 90°，前臂向外转开",
            ],
            cautions: [
                "阻力选轻的，目的是热身不是力竭",
                "绕肩时出现夹痛就加宽握距或减小幅度",
                "肩部有伤病史时先咨询专业人士",
            ],
            mistakes: [
                "耸肩代偿",
                "动作太快、靠惯性甩带子",
            ],
            breathing: "自然呼吸，拉开时呼气",
            equipment: "弹力带"
        ),

        "单边绳索侧拉": ExerciseGuide(
            summary: "单侧绳索练三角肌中束（也带到后束与斜方肌）。按「侧身单臂、低位滑轮向外侧上拉」理解",
            steps: [
                "滑轮调到最低，侧身站立，远离滑轮的一只手握把手（绳索从身前斜穿）",
                "另一只手扶住器械，身体可略向外倾",
                "微屈肘，手臂向身体外侧、略偏前方拉起至与肩同高",
                "顶点停 1 秒，控制着慢慢放回",
                "做完一侧换另一侧",
            ],
            cautions: [
                "重量宁轻勿重，感受中束发力",
                "肩部夹痛时降低高度、减小重量",
                "腰背保持中立，不要靠身体摆动",
            ],
            mistakes: [
                "耸肩，变成斜方肌发力",
                "手肘高于手腕太多或手腕先抬",
                "放下太快，失去离心控制",
            ],
            breathing: "上拉呼气，下放吸气",
            equipment: "绳索器械、单手把手"
        ),

        "杠铃片夹胸": ExerciseGuide(
            summary: "双手用力夹住杠铃片向前推出，持续挤压练胸大肌内侧",
            steps: [
                "站立或仰卧，双掌相对夹住一片杠铃片置于胸前",
                "双手持续用力向内挤压杠铃片",
                "保持挤压，把杠铃片向前推至手臂接近伸直",
                "控制着收回胸前，全程不放松挤压",
            ],
            cautions: [
                "选能稳定夹住的重量，防止滑落砸脚",
                "手腕保持中立，不要后折",
            ],
            mistakes: [
                "只推不夹，变成前平举",
                "耸肩含胸",
            ],
            breathing: "推出呼气，收回吸气",
            equipment: "杠铃片"
        ),

        "Pallof 推": ExerciseGuide(
            summary: "抗旋转核心训练：对抗侧向拉力保持躯干不转，练腹斜肌和腹横肌",
            steps: [
                "弹力带或绳索固定在胸口高度，侧对固定点站立",
                "双手握把手贴在胸口，向外跨一步让带子有张力",
                "收紧腹部，双手向正前方推直，身体不被拉转",
                "停 2 秒，慢慢收回胸口",
                "做完一侧转身做另一侧",
            ],
            cautions: [
                "张力从小开始，以能保持躯干不动为准",
                "腰痛时站姿改为半跪姿更稳",
            ],
            mistakes: [
                "身体被拉得转向固定点",
                "推出时耸肩或憋气",
            ],
            breathing: "推出呼气，收回吸气",
            equipment: "弹力带或绳索器械"
        ),

        "双力臂": ExerciseGuide(
            summary: "引体向上接撑起的进阶自重动作，练背、胸、三头和爆发力",
            steps: [
                "假握或正握单杠，身体略前摆蓄力",
                "爆发式把杠拉到下胸，身体顺势前倾",
                "快速翻腕把肘转到杠上方",
                "撑起至手臂伸直，再控制着下放",
            ],
            cautions: [
                "需能完成 10 个以上标准引体向上、10 个双杠臂屈伸再尝试",
                "肩、肘有伤者不建议",
                "先用弹力带辅助练习转换阶段",
            ],
            mistakes: [
                "单侧先翻上去，两臂不同步",
                "完全靠甩腿，下放失控",
            ],
            breathing: "拉起前吸气，翻转撑起时呼气",
            equipment: "单杠"
        ),

        "毛巾划船": ExerciseGuide(
            summary: "居家用毛巾制造阻力的划船类动作，练背阔肌和上背，可俯卧、坐姿或俯身做",
            steps: [
                "双手抓住毛巾两端，向外拉紧",
                "保持拉紧，向身体方向划拉，肩胛向后夹",
                "顶点停 1-2 秒，慢慢伸回",
                "俯卧版：趴地，手臂前伸后把毛巾拉向胸口，胸部微离地",
            ],
            cautions: [
                "阻力来自自己对拉毛巾的力量，全程保持拉紧",
                "俯卧版腰部不适时减小抬胸幅度",
            ],
            mistakes: [
                "毛巾松了，动作变成空做",
                "耸肩、用手臂硬拉",
            ],
            breathing: "拉向身体时呼气，伸回吸气",
            equipment: "毛巾"
        ),

        "肩胛屈伸": ExerciseGuide(
            summary: "只动肩胛不屈肘的小幅动作，练肩胛下沉与稳定，适合作为引体或臂屈伸的辅助",
            steps: [
                "坐在凳边或撑在双杠上，双手撑住，手臂伸直",
                "放松让肩膀向耳朵方向上升",
                "手臂保持伸直，用力把肩膀往下压，身体随之升起",
                "停 1 秒后慢慢放回",
            ],
            cautions: [
                "幅度很小是正常的，全程手肘不弯",
                "肩前侧疼痛时停止",
            ],
            mistakes: [
                "屈肘变成臂屈伸",
                "动作过快，没有停顿",
            ],
            breathing: "下压呼气，放松吸气",
            equipment: "凳子或双杠"
        ),

        "背部拉伸": ExerciseGuide(
            summary: "背阔肌、竖脊肌和胸椎的放松拉伸合集（猫式伸展、跪姿背阔肌拉伸、仰卧抱膝等），训练后或久坐后做",
            steps: [
                "猫式：四点跪姿，吸气塌腰抬头，呼气拱背低头，交替 8-10 次",
                "跪姿背阔肌：跪坐臀部向后，双手前伸贴地，向一侧移手拉伸对侧",
                "仰卧下背：仰卧抱双膝贴胸，或屈膝倒向一侧做扭转",
                "每个姿势保持 20-30 秒",
            ],
            cautions: [
                "拉伸感以轻微酸胀为宜，不应疼痛",
                "腰椎间盘问题者避免大幅度扭转和弯腰",
            ],
            mistakes: [
                "憋气、弹震式拉伸",
                "时间太短，肌肉还没放松",
            ],
            breathing: "缓慢深呼吸，呼气时再放松一点",
            equipment: "瑜伽垫"
        ),
    ]

    // MARK: - 变式（基于已有动作）

    static let variants: [String: GuideVariant] = [
        // 胸：杠铃 / 史密斯
        "暂停卧推": GuideVariant(base: "卧推", summary: "杠铃落到胸口停 1-2 秒再推起，消除反弹，练起推力量",
                             keyPoints: ["（暂停）杠铃轻触胸口后静止 1-2 秒，全身保持紧张再推起"]),
        "宽距卧推": GuideVariant(base: "卧推", summary: "握距约为肩宽 1.5 倍以上，更偏胸大肌外侧、行程更短",
                             keyPoints: ["（宽距）握距明显宽于常规，杠铃下放到胸中部，肩部不适就收窄握距"]),
        "抬腿卧推": GuideVariant(base: "卧推", summary: "双脚抬离地面做卧推，去掉腿部驱动，练上肢稳定",
                             keyPoints: ["（抬腿）屈髋屈膝把脚抬起，核心收紧，重量比常规卧推轻"]),
        "上斜史密斯卧推": GuideVariant(base: "史密斯卧推", summary: "史密斯机上斜卧推，轨道固定，侧重上胸",
                                 keyPoints: ["（上斜）凳子调 30-45°，杠落在锁骨下方"]),
        "下斜史密斯卧推": GuideVariant(base: "史密斯卧推", summary: "史密斯机下斜卧推，侧重下胸",
                                 keyPoints: ["（下斜）凳子调 15-30° 下斜并固定双脚，杠落在下胸"]),
        // 胸：哑铃
        "下斜哑铃卧推": GuideVariant(base: "哑铃卧推", summary: "下斜凳上的哑铃卧推，侧重胸大肌下部",
                               keyPoints: ["（下斜）凳子下斜 15-30° 并勾住脚垫，哑铃推向下胸上方"]),
        "窄距哑铃卧推": GuideVariant(base: "哑铃卧推", summary: "两只哑铃靠拢推起，增加三头和胸内侧参与",
                               keyPoints: ["（窄距）两只哑铃间距约一拳，手肘贴近身体下放"]),
        "反手哑铃卧推": GuideVariant(base: "哑铃卧推", summary: "掌心朝向自己握哑铃卧推，上胸参与更多、肩部压力较小",
                               keyPoints: ["（反手）掌心朝脸，手肘贴近身体，下放到胸下部"]),
        "锤式哑铃卧推": GuideVariant(base: "哑铃卧推", summary: "掌心相对（中立握）的哑铃卧推，对肩部更友好",
                               keyPoints: ["（锤式）掌心相对，手肘与躯干约 30-45°"]),
        "哑铃地板卧推": GuideVariant(base: "哑铃卧推", summary: "躺在地上做哑铃卧推，大臂触地即停，行程短、保护肩",
                               keyPoints: ["（地板）仰卧屈膝，大臂轻触地面后停顿再推起，不要砸地"], equipment: "哑铃、瑜伽垫"),
        "哑铃挤压式卧推": GuideVariant(base: "哑铃卧推", summary: "两只哑铃全程互相挤压着推，持续刺激胸内侧",
                                keyPoints: ["（挤压）掌心相对，两只哑铃贴在一起并用力相互挤压，全程不分开"]),
        "上斜哑铃飞鸟": GuideVariant(base: "飞鸟", summary: "上斜凳做哑铃飞鸟，侧重上胸",
                               keyPoints: ["（上斜）凳子调 30-45°，哑铃在上胸上方合拢"]),
        "下斜哑铃飞鸟": GuideVariant(base: "飞鸟", summary: "下斜凳做哑铃飞鸟，侧重下胸",
                               keyPoints: ["（下斜）凳子下斜 15-30°，哑铃在下胸上方合拢"]),
        "哑铃低位飞鸟": GuideVariant(base: "飞鸟", summary: "站姿、哑铃从体侧低位向前上方合拢，侧重上胸",
                               keyPoints: ["（低位）站立，微屈肘，哑铃从大腿两侧向前上方划弧到胸前合拢"]),
        "仰卧屈臂上拉": GuideVariant(base: "飞鸟", summary: "哑铃过头上拉（Pullover），练胸大肌和背阔肌，扩展胸廓",
                               keyPoints: ["（上拉）横躺或仰卧凳上，双手托一只哑铃在胸上方，微屈肘向头后下放至大臂与耳平齐，再拉回胸上方"],
                               cautions: ["肩关节活动度不足时减小下放幅度"]),
        // 胸：壶铃
        "壶铃地板卧推": GuideVariant(base: "哑铃卧推", summary: "仰卧地面用壶铃卧推，壶铃垂在手腕外侧，稳定要求更高",
                               keyPoints: ["（壶铃地板）仰卧屈膝，壶铃球体贴前臂外侧，大臂触地停顿再推起；可左右交替"],
                               equipment: "壶铃、瑜伽垫"),
        "单臂壶铃地板卧推": GuideVariant(base: "哑铃卧推", summary: "单手壶铃地板卧推，躯干需抗旋转，左右分开记录",
                                  keyPoints: ["（单臂）仰卧地面，一只手推壶铃，另一只手放体侧，身体不歪；做完换手"],
                                  equipment: "壶铃、瑜伽垫"),
        "反手壶铃卧推": GuideVariant(base: "哑铃卧推", summary: "反手握壶铃卧推（可在凳上或地板），侧重上胸",
                               keyPoints: ["（反手壶铃）掌心朝脸握把手，手肘贴近身体"], equipment: "壶铃"),
        "壶铃地板飞鸟": GuideVariant(base: "飞鸟", summary: "仰卧地面用壶铃做飞鸟，大臂触地即停",
                               keyPoints: ["（地板）仰卧屈膝，微屈肘向两侧打开，大臂轻触地面后合拢"], equipment: "壶铃、瑜伽垫"),
        // 胸：绳索
        "平板绳索夹胸": GuideVariant(base: "绳索夹胸", summary: "平板凳放在龙门架中间仰卧夹胸，全程有张力",
                               keyPoints: ["（平板）滑轮调最低，平躺在两滑轮中间，像飞鸟一样合拢"]),
        "上斜绳索夹胸": GuideVariant(base: "绳索夹胸", summary: "低位向上的绳索夹胸（或上斜凳上做），侧重上胸",
                               keyPoints: ["（上斜）滑轮在低位，把手从下往上合拢到下巴高度"]),
        "下斜绳索夹胸": GuideVariant(base: "绳索夹胸", summary: "高位向下的绳索夹胸，侧重下胸",
                               keyPoints: ["（下斜）滑轮在高位，身体略前倾，把手向下合拢到腹前"]),
        // 胸：器械
        "上斜器械推胸": GuideVariant(base: "器械推胸", summary: "上斜角度的器械推胸，侧重上胸", keyPoints: ["（上斜）选上斜推胸机，把手对准上胸"]),
        "单臂器械推胸": GuideVariant(base: "器械推胸", summary: "器械单侧推胸（含悍马机单边），可发现并纠正左右差距",
                               keyPoints: ["（单臂）一只手推，另一只手扶住座椅，身体不转；做完换手"]),
        "悍马机推胸": GuideVariant(base: "器械推胸", summary: "挂片式（悍马）推胸机，左右独立运动，轨迹接近卧推",
                              keyPoints: ["（悍马机）两侧挂片重量相同，左右手同时推起"], equipment: "挂片式推胸机"),
        "上斜悍马机推胸": GuideVariant(base: "器械推胸", summary: "挂片式上斜推胸机，侧重上胸",
                                keyPoints: ["（上斜悍马）调座椅让把手对准上胸，左右同时推"], equipment: "挂片式推胸机"),
        "下斜悍马机推胸": GuideVariant(base: "器械推胸", summary: "挂片式下斜推胸机，侧重下胸",
                                keyPoints: ["（下斜悍马）把手对准下胸，向前下方推出"], equipment: "挂片式推胸机"),
        "器械坐姿下夹胸": GuideVariant(base: "双杠臂屈伸", summary: "坐姿臂屈伸器械（下压），练下胸和肱三头肌",
                                keyPoints: ["（器械）坐稳握住两侧把手，身体略前倾，向下压到手臂接近伸直"], equipment: "坐姿臂屈伸器"),
        "辅助双杠臂屈伸": GuideVariant(base: "双杠臂屈伸", summary: "用辅助器械减轻体重做臂屈伸，适合还做不了标准动作的人",
                                keyPoints: ["（辅助）跪在辅助踏板上，配重越大辅助越多；记录时填辅助的配重"],
                                equipment: "辅助引体/臂屈伸器"),
        // 胸：弹力带
        "弹力带夹胸": GuideVariant(base: "绳索夹胸", summary: "弹力带固定在身后做站姿夹胸（十字 / 高位飞鸟）",
                              keyPoints: ["（弹力带）弹力带固定在身后与胸同高或略高，向前合拢"], equipment: "弹力带"),
        "弹力带低位飞鸟": GuideVariant(base: "绳索夹胸", summary: "弹力带从低处向前上方合拢，侧重上胸",
                                keyPoints: ["（低位）弹力带踩在脚下或固定在低处，从下往上合拢到胸前"], equipment: "弹力带"),
        "弹力带推胸": GuideVariant(base: "器械推胸", summary: "弹力带绕过背后或固定在身后，向前推出（站 / 坐 / 卧均可）",
                              keyPoints: ["（弹力带）带子绕过上背或固定在身后，向前推到手臂伸直"], equipment: "弹力带"),
        "弹力带上斜推胸": GuideVariant(base: "器械推胸", summary: "弹力带向前上方推出，侧重上胸",
                                keyPoints: ["（上推）弹力带固定在低处，向前上方推出"], equipment: "弹力带"),
        "弹力带俯卧撑": GuideVariant(base: "俯卧撑", summary: "弹力带绕过上背压在手掌下做俯卧撑，顶端阻力更大",
                               keyPoints: ["（弹力带）弹力带两端压在两手掌下，绕过上背"], equipment: "弹力带"),
        // 胸：自重
        "负重俯卧撑": GuideVariant(base: "俯卧撑", summary: "背上加负重片或负重背心做俯卧撑，记录负重重量",
                              keyPoints: ["（负重）负重放在上背肩胛之间（不要压在腰上），或穿负重背心"]),
        "负重双杠臂屈伸": GuideVariant(base: "双杠臂屈伸", summary: "腰挂负重做双杠臂屈伸，记录负重重量",
                                keyPoints: ["（负重）用负重腰带挂杠铃片或哑铃，先从小重量开始"]),
        "跪姿俯卧撑": GuideVariant(base: "俯卧撑", summary: "膝盖着地的俯卧撑，适合入门或力竭后补组",
                              keyPoints: ["（跪姿）膝盖着地，膝到头保持一条直线，不要撅臀"]),
        "靠墙俯卧撑": GuideVariant(base: "俯卧撑", summary: "双手撑墙的俯卧撑，最简单的入门版本",
                              keyPoints: ["（靠墙）面对墙站立，双手撑墙与肩同高，脚离墙越远越难"]),
        "宽距俯卧撑": GuideVariant(base: "俯卧撑", summary: "双手比肩宽很多的俯卧撑，更偏胸",
                              keyPoints: ["（宽距）双手间距约肩宽 1.5 倍，下放时手肘向外但不超过 75°"]),
        "窄距俯卧撑": GuideVariant(base: "钻石俯卧撑", summary: "双手与肩同宽、手肘贴身的俯卧撑（臂屈伸式），偏肱三头肌",
                              keyPoints: ["（窄距）双手与肩同宽，下放时手肘贴着身体向后"]),
        "反手俯卧撑": GuideVariant(base: "俯卧撑", summary: "手指朝向脚的俯卧撑，增加二头和前臂参与",
                              keyPoints: ["（反手）手掌转向使手指朝脚，手放在肋骨两侧，手腕不适就停止"]),
        "下斜俯卧撑": GuideVariant(base: "俯卧撑", summary: "脚放高处的俯卧撑，侧重上胸和三角肌前束",
                              keyPoints: ["（下斜）双脚放在凳子或箱子上，脚越高越难"]),
        "深度俯卧撑": GuideVariant(base: "俯卧撑", summary: "双手撑在哑铃 / 壶铃 / 台阶上做俯卧撑，胸部可下沉到手平面以下，拉伸更充分",
                              keyPoints: ["（深度）双手撑在稳定的哑铃、壶铃或俯卧撑架上，胸部下沉到低于手的位置"]),
        "鼓掌俯卧撑": GuideVariant(base: "俯卧撑", summary: "爆发式推起、腾空击掌的俯卧撑，练上肢爆发力",
                              keyPoints: ["（鼓掌）快速用力推起让手离地，空中击掌后屈肘缓冲落地"],
                              cautions: ["手腕、肘有伤者不建议", "在软垫上练习"]),
        "单手俯卧撑": GuideVariant(base: "俯卧撑", summary: "单手支撑的高阶俯卧撑，左右分开记录",
                              keyPoints: ["（单手）双脚分开比肩宽，一只手放背后，支撑手在胸下方；做完换手"]),
        "射手俯卧撑": GuideVariant(base: "俯卧撑", summary: "一侧手臂伸直辅助、另一侧主要发力的俯卧撑，向单手俯卧撑过渡",
                              keyPoints: ["（射手）双手很宽，下放时身体移向一侧手，另一侧手臂保持伸直；左右分开记录"]),
        "侧姿俯卧撑": GuideVariant(base: "钻石俯卧撑", summary: "侧卧、单手撑地把上身推起，主要练肱三头肌",
                              keyPoints: ["（侧姿）侧卧，上方手撑在胸前地面，用这只手把上身推起；左右分开记录"]),
        "触肩俯卧撑": GuideVariant(base: "俯卧撑", summary: "俯卧撑顶端交替用手触碰对侧肩，增加核心抗旋转",
                              keyPoints: ["（触肩）推起后一只手抬起摸对侧肩，骨盆保持不晃，两侧交替"]),
        "伪俄挺俯卧撑": GuideVariant(base: "俯卧撑", summary: "手放在腰侧、身体前倾的俯卧撑，强化三角肌前束，是俄挺的入门",
                               keyPoints: ["（伪俄挺）手指朝外或朝脚放在腰旁，身体重心前移到手的前方"],
                               cautions: ["对手腕压力大，先充分热身"]),
        "眼镜蛇俯卧撑": GuideVariant(base: "俯卧撑", summary: "从下犬式俯冲向前、抬胸成眼镜蛇式的俯卧撑（含派克转眼镜蛇）",
                               keyPoints: ["（眼镜蛇）从臀部高抬的姿势开始，胸部贴近地面向前滑出，最后伸直手臂抬胸"]),
        "地板飞鸟": GuideVariant(base: "俯卧撑", summary: "手下垫滑盘或毛巾，俯卧撑姿势向两侧滑开再合拢，练胸",
                            keyPoints: ["（地板飞鸟）双手压滑盘 / 毛巾，向两侧滑开降低身体，再用胸部力量合拢；可跪姿降低难度"]),
        "吊环俯卧撑": GuideVariant(base: "俯卧撑", summary: "手撑吊环做俯卧撑，环不稳定，胸和核心参与更多",
                              keyPoints: ["（吊环）吊环离地约一拳，推起时把环向外转（RTO），全程控制环不晃"], equipment: "吊环"),
        "吊环夹胸": GuideVariant(base: "飞鸟", summary: "身体前倾、握吊环向两侧打开再合拢的自重飞鸟",
                            keyPoints: ["（吊环）站着身体前倾，手臂微屈向两侧打开，身体越平越难"], equipment: "吊环"),
        "吊环臂屈伸": GuideVariant(base: "双杠臂屈伸", summary: "在吊环上做臂屈伸，比双杠更难，需要较强的稳定性",
                              keyPoints: ["（吊环）撑在环上把环贴近身体，下放时保持环不外飘"], equipment: "吊环"),
        "凳上臂屈伸": GuideVariant(base: "双杠臂屈伸", summary: "双手撑在凳子 / 椅子边做臂屈伸，主要练肱三头肌",
                              keyPoints: ["（凳上）背对凳子双手撑在凳边，臀部贴近凳子下放，大臂约平行地面即可"],
                              equipment: "凳子或稳固的椅子", cautions: ["肩前侧有不适就减小下放幅度"]),
        // 背
        "反手杠铃划船": GuideVariant(base: "杠铃划船", summary: "反手（掌心朝前）握杠的杠铃划船，下背阔肌和二头参与更多",
                               keyPoints: ["（反手）掌心向前握杠，握距与肩同宽，杠拉向肚脐"]),
        "潘德雷划船": GuideVariant(base: "杠铃划船", summary: "每次从地面拉起、躯干接近水平的爆发式划船",
                              keyPoints: ["（潘德雷）上身接近与地面平行，每一下杠铃都放回地面停稳再拉"]),
        "海豹划船": GuideVariant(base: "杠铃划船", summary: "俯卧在高凳上划船（含俯卧杠铃 / 器械），去掉下背负担",
                            keyPoints: ["（海豹）胸口贴在高凳上，杠铃或把手在凳下，拉向凳底面"]),
        "单臂地雷杆划船": GuideVariant(base: "哑铃划船", summary: "地雷杆一端单手划船，左右分开记录",
                                keyPoints: ["（地雷杆）杠一端固定，站在杠旁俯身，单手握杠端拉向髋部；做完换手"], equipment: "杠铃、地雷杆座"),
        "半程硬拉": GuideVariant(base: "硬拉", summary: "从膝盖高度开始的硬拉（架上拉），练锁定和上背、握力",
                            keyPoints: ["（半程）杠铃放在深蹲架安全杠上，高度在膝盖附近"]),
        "史密斯划船": GuideVariant(base: "杠铃划船", summary: "史密斯机上的俯身划船（正手 / 反手），轨道固定",
                              keyPoints: ["（史密斯）站在杠后，俯身后把杠拉向腹部"], equipment: "史密斯机"),
        "俯身哑铃划船": GuideVariant(base: "杠铃划船", summary: "双手各持一只哑铃俯身划船，活动范围比杠铃大",
                               keyPoints: ["（哑铃）双手各握一只哑铃，可掌心相对或转体交替"], equipment: "哑铃"),
        "俯卧哑铃划船": GuideVariant(base: "哑铃划船", summary: "胸口贴上斜凳俯卧划船，去掉下背负担",
                               keyPoints: ["（俯卧）凳子调 30-45°，胸口贴凳，双手哑铃垂直下垂后拉起"]),
        "俯卧撑划船": GuideVariant(base: "哑铃划船", summary: "俯卧撑姿势撑在哑铃 / 壶铃上交替划船（叛逆划船），练背和核心",
                              keyPoints: ["（俯卧撑划船）双脚分开撑在两只哑铃上，一只手划起时骨盆不转，两侧交替"],
                              cautions: ["用六角哑铃更稳，防止滚动扭伤手腕"]),
        "壶铃单臂划船": GuideVariant(base: "哑铃划船", summary: "单手壶铃划船（可一手扶凳），左右分开记录",
                               keyPoints: ["（壶铃）壶铃握把与身体平行，拉向髋部"], equipment: "壶铃"),
        "俯身壶铃划船": GuideVariant(base: "杠铃划船", summary: "双手壶铃俯身划船（可同时或交替）",
                               keyPoints: ["（壶铃）双手各持一只壶铃俯身，同时或左右交替拉起"], equipment: "壶铃"),
        "颈后下拉": GuideVariant(base: "高位下拉", summary: "把横杆拉到颈后的高位下拉，对肩关节活动度要求高",
                            keyPoints: ["（颈后）头略前倾，横杆拉到颈后上方即可"],
                            cautions: ["肩关节活动度不足或有肩伤者改为拉到胸前"]),
        "单臂高位下拉": GuideVariant(base: "高位下拉", summary: "单手高位下拉（坐姿或跪地），左右分开记录",
                               keyPoints: ["（单臂）单手握把手，拉向同侧肩，躯干不转；做完换手"]),
        "单臂绳索划船": GuideVariant(base: "坐姿划船", summary: "单手绳索划船（坐姿或站姿，可带转体），左右分开记录",
                               keyPoints: ["（单臂）单手握把手拉向腰侧，另一侧保持稳定；做完换手"]),
        "绳索俯身划船": GuideVariant(base: "杠铃划船", summary: "低位绳索俯身划船（正手 / 反手），全程有张力",
                               keyPoints: ["（绳索）面对低位滑轮俯身，直杆拉向腹部"], equipment: "绳索器械、直杆"),
        "悍马机划船": GuideVariant(base: "器械划船", summary: "挂片式划船机（含俯身支撑式、挂片器），左右独立",
                              keyPoints: ["（悍马机）两侧挂片相同，胸口贴靠垫，拉到大臂在身体两侧"], equipment: "挂片式划船机"),
        "器械高位划船": GuideVariant(base: "器械划船", summary: "从斜上方向后下方拉的高位划船机，侧重上背和背阔肌",
                               keyPoints: ["（高位）把手在斜上方，向后下方拉到肋骨两侧"]),
        "器械下拉": GuideVariant(base: "高位下拉", summary: "固定轨迹的下拉器械（含挂片式），动作更稳定",
                            keyPoints: ["（器械）调好座椅和腿垫，按器械轨迹拉到胸前"], equipment: "下拉器械"),
        "器械直臂下拉": GuideVariant(base: "直臂下压", summary: "器械直臂下拉（俗称「大剪刀」/ 鹦鹉螺上拉机），孤立背阔肌",
                               keyPoints: ["（器械）大臂压在手臂垫上，手臂保持微屈，用背阔肌把垫子压到身体两侧"], equipment: "直臂下拉器械"),
        "单臂器械划船": GuideVariant(base: "器械划船", summary: "单侧器械划船（含悍马机单手），左右分开记录",
                               keyPoints: ["（单臂）一只手拉，另一只手扶稳，躯干不转；做完换手"]),
        "器械背屈伸": GuideVariant(base: "山羊挺身", summary: "坐姿背屈伸器械，练竖脊肌",
                              keyPoints: ["（器械）坐稳系好脚垫，背靠垫子向后伸展到躯干直立"], equipment: "背屈伸器械"),
        "TRX 划船": GuideVariant(base: "反向划船", summary: "悬挂带水平划船，身体越平越难",
                              keyPoints: ["（TRX）握悬挂带把手，身体后倾成一条直线，拉向胸口；可正握或反握"], equipment: "TRX 悬挂带"),
        "TRX 下拉": GuideVariant(base: "高位下拉", summary: "坐地或跪地用悬挂带做下拉",
                              keyPoints: ["（TRX）坐在悬挂点下方，握把手把身体往上拉，臀部可微离地"], equipment: "TRX 悬挂带"),
        "弹力带划船": GuideVariant(base: "坐姿划船", summary: "弹力带划船（坐姿、站姿、跪姿或俯身）",
                              keyPoints: ["（弹力带）弹力带套在脚底或固定在前方，拉向腹部"], equipment: "弹力带"),
        "弹力带单臂划船": GuideVariant(base: "坐姿划船", summary: "单手弹力带划船（可带转体），左右分开记录",
                                keyPoints: ["（单臂）单手拉弹力带到腰侧；做完换手"], equipment: "弹力带"),
        "弹力带下拉": GuideVariant(base: "高位下拉", summary: "弹力带固定在高处做下拉（坐、跪均可，正 / 反手）",
                              keyPoints: ["（弹力带）弹力带挂在高处，向下拉到胸前"], equipment: "弹力带"),
        "弹力带早安式": GuideVariant(base: "早安式", summary: "弹力带踩在脚下、套在颈后做髋铰链（反向早安）",
                               keyPoints: ["（弹力带）弹力带踩在脚下，另一端套在后颈 / 上背，屈髋后再站直"], equipment: "弹力带"),
        "负重引体向上": GuideVariant(base: "引体向上", summary: "腰挂负重做引体向上（正手或反手），记录负重重量",
                               keyPoints: ["（负重）用负重腰带挂杠铃片或哑铃，先从小重量开始"]),
        "反手引体向上": GuideVariant(base: "引体向上", summary: "掌心朝向自己握杠的引体向上，二头参与更多",
                               keyPoints: ["（反手）掌心朝脸，握距与肩同宽，拉到下巴过杠"]),
        "对握引体向上": GuideVariant(base: "引体向上", summary: "掌心相对（V 把 / 平行把）的引体向上，对肩肘友好",
                               keyPoints: ["（对握）握平行把手或 V 把，拉到胸口接近把手"]),
        "反向挺身": GuideVariant(base: "山羊挺身", summary: "上身固定、抬腿的反向挺身，练臀和下背，对腰椎压力小",
                            keyPoints: ["（反向）俯卧在高凳或上斜凳上，抓住凳子，双腿从下方抬到与身体一线"]),
        "吊环反向飞鸟": GuideVariant(base: "俯身飞鸟", summary: "身体后倾握吊环向两侧打开，练三角肌后束和上背",
                               keyPoints: ["（吊环）握环身体后倾，手臂伸直向两侧打开把身体拉起"], equipment: "吊环"),
        // 肩 / 手臂 / 其他
        "派克俯卧撑": GuideVariant(base: "推举", summary: "臀部高抬成倒 V 字的俯卧撑，用自重练肩，是倒立撑的入门",
                              keyPoints: ["（派克）臀部抬高，头朝两手之间下放，脚放凳上更难"], equipment: "无"),
        "单臂绳索下压": GuideVariant(base: "绳索下压", summary: "单手绳索下压（可侧身站），左右分开记录",
                               keyPoints: ["（单臂）单手握把手，大臂贴体侧，下压到手臂伸直；做完换手"]),
        "单臂牧师凳弯举": GuideVariant(base: "牧师凳弯举", summary: "坐姿单手哑铃牧师凳弯举，左右分开记录",
                                keyPoints: ["（单臂）大臂贴紧斜垫，单手握哑铃弯举；做完换手"], equipment: "哑铃、牧师凳"),
        "V把下拉": GuideVariant(base: "高位下拉", summary: "用 V 把（窄距对握）做高位下拉，侧重背阔肌下部",
                             keyPoints: ["（V 把）双手握 V 把，身体略后倾，拉到上胸"], equipment: "绳索器械、V 把"),
    ]
}
