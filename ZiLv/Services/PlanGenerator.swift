import Foundation

struct PlanOptions {
    var goal: FitnessGoal
    var experience: ExperienceLevel
    var daysPerWeek: Int
    var minutesPerSession: Int
    var hasGym: Bool
}

/// 根据目标、训练水平、每周天数、可用器械生成一周训练计划。
/// 规则参考 ACSM 运动处方指南与常见的分化训练方案。
enum PlanGenerator {

    private enum Session {
        case fullBody(Int), upper, lower, push, pull, legs
        case strengthPlusCardio(String, [Slot])
        case hiit, liss, mobility
        case easyRun, intervalRun, tempoRun, longRun, crossTrain, runnerStrength
    }

    private enum Slot { case squat, hinge, lunge, horizontalPush, verticalPush, horizontalPull, verticalPull, arms, shoulders, calves, core }

    static func generate(options input: PlanOptions, profile: UserProfile) -> WorkoutPlan {
        var o = input
        o.minutesPerSession = max(15, min(180, o.minutesPerSession))   // 与资料页可填范围一致
        let days = max(2, min(6, o.daysPerWeek))
        let sessions = schedule(goal: o.goal, days: days, level: o.experience)
        let trainingIdx = weekdayIndices(days)
        let body = profile.body

        var planDays: [PlanDay] = []
        for i in 0..<7 {
            if let pos = trainingIdx.firstIndex(of: i) {
                planDays.append(build(sessions[pos], weekday: i, o: o, age: profile.age))
            } else {
                planDays.append(PlanDay(weekdayIndex: i, title: "休息 / 主动恢复", focus: "散步、拉伸，保证 7-9 小时睡眠",
                                        isRest: true,
                                        exercises: [ex("散步", minutes: 30, note: "轻松步行，不追求速度"),
                                                    ex("拉伸", minutes: 10, note: "全身静态拉伸，每个动作 30 秒")]))
            }
        }

        let weeklyBurn = planDays.filter { !$0.isRest }.reduce(0.0) { $0 + estimatedCalories(for: $1, body: body) }
        let targets = CalorieCalculator.targets(for: profile)
        var summary = """
        目标：\(o.goal.title) · 每周训练 \(days) 天 · 每次约 \(o.minutesPerSession) 分钟 · \(o.hasGym ? "健身房" : "居家（哑铃/自重）")
        预计每周训练消耗约 \(Int(weeklyBurn)) 千卡。
        饮食建议：每日约 \(Int(targets.calories)) 千卡，蛋白质 \(Int(targets.protein)) g、碳水 \(Int(targets.carbs)) g、脂肪 \(Int(targets.fat)) g。

        """
        summary += progressionAdvice(o.goal, level: o.experience)

        if o.goal == .loseFat || o.goal == .recomp, profile.weightKg > profile.targetWeightKg {
            let baseline = CalorieCalculator.dailyBaseline(body, activity: profile.activity)
            let weeklyDeficit = (baseline - targets.calories) * 7 + weeklyBurn
            if weeklyDeficit > 0 {
                let weeks = (profile.weightKg - profile.targetWeightKg) * 7700 / weeklyDeficit
                summary += "\n按此计划执行，预计约 \(Int(weeks.rounded(.up))) 周可从 \(profile.weightKg.cleanString) kg 减到 \(profile.targetWeightKg.cleanString) kg（脂肪约 7700 千卡/千克）。"
            }
        }

        return WorkoutPlan(goal: o.goal, title: "\(o.goal.title) · \(days) 天/周", summary: summary, days: planDays)
    }

    static func estimatedCalories(for day: PlanDay, body: BodyMetrics) -> Double {
        day.exercises.reduce(0) { total, e in
            total + CalorieCalculator.exerciseCalories(met: e.met, minutes: e.durationMinutes, body: body)
        }
    }

    // MARK: - 周安排

    static func weekdayIndices(_ days: Int) -> [Int] {
        switch days {
        case 2: return [1, 4]           // 周二、周五
        case 3: return [0, 2, 4]        // 一三五
        case 4: return [0, 1, 3, 4]     // 一二四五
        case 5: return [0, 1, 2, 4, 5]
        default: return [0, 1, 2, 3, 4, 5]
        }
    }

    private static func schedule(goal: FitnessGoal, days: Int, level: ExperienceLevel) -> [Session] {
        switch goal {
        case .gainMuscle:
            switch days {
            case 2: return [.fullBody(0), .fullBody(1)]
            case 3: return level == .beginner ? [.fullBody(0), .fullBody(1), .fullBody(2)] : [.push, .pull, .legs]
            case 4: return [.upper, .lower, .upper, .lower]
            case 5: return [.push, .pull, .legs, .upper, .lower]
            default: return [.push, .pull, .legs, .push, .pull, .legs]
            }
        case .recomp:
            // 减脂增肌：以力量训练为主，配少量有氧
            let a = Session.strengthPlusCardio("全身力量 A + 有氧", [.squat, .horizontalPush, .horizontalPull, .core])
            let b = Session.strengthPlusCardio("全身力量 B + 有氧", [.hinge, .verticalPush, .verticalPull, .lunge, .core])
            switch days {
            case 2: return [a, b]
            case 3: return [.fullBody(0), .fullBody(1), a]
            case 4: return [.upper, .lower, .upper, b]
            case 5: return [.push, .pull, .legs, .upper, .liss]
            default: return [.push, .pull, .legs, .upper, .lower, .liss]
            }
        case .loseFat:
            let a = Session.strengthPlusCardio("全身力量 A + 有氧", [.squat, .horizontalPush, .horizontalPull, .core])
            let b = Session.strengthPlusCardio("全身力量 B + 有氧", [.hinge, .verticalPush, .verticalPull, .lunge, .core])
            let up = Session.strengthPlusCardio("上肢力量 + 有氧", [.horizontalPush, .horizontalPull, .verticalPush, .verticalPull, .core])
            let low = Session.strengthPlusCardio("下肢力量 + 有氧", [.squat, .hinge, .lunge, .calves, .core])
            switch days {
            case 2: return [a, b]
            case 3: return [a, .hiit, b]
            case 4: return [up, low, .hiit, .liss]
            case 5: return [up, low, .hiit, a, .liss]
            default: return [up, low, .hiit, a, .liss, .hiit]
            }
        case .keepFit:
            switch days {
            case 2: return [.fullBody(0), .fullBody(1)]
            case 3: return [.fullBody(0), .liss, .fullBody(1)]
            case 4: return [.fullBody(0), .liss, .fullBody(1), .mobility]
            case 5: return [.fullBody(0), .liss, .fullBody(1), .mobility, .hiit]
            default: return [.fullBody(0), .liss, .fullBody(1), .mobility, .fullBody(2), .liss]
            }
        case .endurance:
            switch days {
            case 2: return [.tempoRun, .longRun]
            case 3: return [.easyRun, .intervalRun, .longRun]
            case 4: return [.easyRun, .intervalRun, .runnerStrength, .longRun]
            case 5: return [.easyRun, .intervalRun, .crossTrain, .tempoRun, .longRun]
            default: return [.easyRun, .intervalRun, .runnerStrength, .tempoRun, .crossTrain, .longRun]
            }
        }
    }

    // MARK: - 单次训练

    private static func build(_ s: Session, weekday: Int, o: PlanOptions, age: Int) -> PlanDay {
        let hrMax = 208 - 0.7 * Double(age) // Tanaka 公式
        func zone(_ lo: Double, _ hi: Double) -> String { "心率 \(Int(hrMax * lo))-\(Int(hrMax * hi)) 次/分" }
        let minutes = Double(o.minutesPerSession)
        let warmup = ex("拉伸", minutes: 5, note: "热身：动态拉伸 + 关节活动")
        let cooldown = ex("拉伸", minutes: 5, note: "放松：目标肌群静态拉伸")

        func strengthDay(_ title: String, _ slots: [Slot], strengthMinutes: Double) -> [PlanExercise] {
            var list = [warmup]
            var used = Set<String>()
            var spent = 5.0
            for slot in slots {
                guard let e = pick(slot, gym: o.hasGym, avoid: used) else { continue }
                let rx = prescription(goal: o.goal, level: o.experience, compound: isCompound(slot))
                let p = strengthExercise(e, rx: rx, slot: slot)
                if spent + p.durationMinutes > strengthMinutes, list.count > 2 { break }
                spent += p.durationMinutes
                used.insert(e)
                list.append(p)
            }
            return list
        }

        switch s {
        case .fullBody(let v):
            let variants: [[Slot]] = [
                [.squat, .horizontalPush, .horizontalPull, .hinge, .shoulders, .core],
                [.hinge, .verticalPush, .verticalPull, .lunge, .arms, .core],
                [.lunge, .horizontalPush, .verticalPull, .squat, .calves, .core]
            ]
            let name = ["A", "B", "C"][v % 3]
            return PlanDay(weekdayIndex: weekday, title: "全身训练 \(name)", focus: "复合动作为主，兼顾推、拉、腿",
                           isRest: false, exercises: strengthDay("", variants[v % 3], strengthMinutes: minutes - 5) + [cooldown])
        case .upper:
            return PlanDay(weekdayIndex: weekday, title: "上肢", focus: "胸、背、肩、手臂", isRest: false,
                           exercises: strengthDay("", [.horizontalPush, .horizontalPull, .verticalPush, .verticalPull, .shoulders, .arms, .arms], strengthMinutes: minutes - 5) + [cooldown])
        case .lower:
            return PlanDay(weekdayIndex: weekday, title: "下肢 + 核心", focus: "股四头肌、臀腿后侧、核心", isRest: false,
                           exercises: strengthDay("", [.squat, .hinge, .lunge, .calves, .core, .core], strengthMinutes: minutes - 5) + [cooldown])
        case .push:
            return PlanDay(weekdayIndex: weekday, title: "推（胸 / 肩 / 三头）", focus: "胸大肌、三角肌前中束、肱三头肌", isRest: false,
                           exercises: strengthDay("", [.horizontalPush, .verticalPush, .horizontalPush, .shoulders, .arms], strengthMinutes: minutes - 5) + [cooldown])
        case .pull:
            return PlanDay(weekdayIndex: weekday, title: "拉（背 / 二头）", focus: "背阔肌、斜方肌、三角肌后束、肱二头肌", isRest: false,
                           exercises: strengthDay("", [.verticalPull, .horizontalPull, .horizontalPull, .shoulders, .arms], strengthMinutes: minutes - 5) + [cooldown])
        case .legs:
            return PlanDay(weekdayIndex: weekday, title: "腿（股四 / 臀腿 / 小腿）", focus: "下肢力量与肌肥大", isRest: false,
                           exercises: strengthDay("", [.squat, .hinge, .lunge, .squat, .calves, .core], strengthMinutes: minutes - 5) + [cooldown])
        case .strengthPlusCardio(let title, let slots):
            let strengthTime = (minutes * 0.6).rounded()
            let cardioTime = max(10, minutes - strengthTime - 5)
            let cardio = o.hasGym ? "椭圆机" : "快走"
            return PlanDay(weekdayIndex: weekday, title: title, focus: "力量保肌 + 有氧加大热量缺口，组间休息短", isRest: false,
                           exercises: strengthDay("", slots, strengthMinutes: strengthTime)
                               + [ex(cardio, minutes: cardioTime, note: "中等强度，\(zone(0.64, 0.76))"), cooldown])
        case .hiit:
            let moves = o.hasGym ? ["动感单车", "划船机", "波比跳", "登山跑"] : ["开合跳", "波比跳", "登山跑", "跳绳"]
            let work = max(12, minutes - 20)
            var list = [warmup]
            let per = (work / Double(moves.count)).rounded()
            for m in moves {
                list.append(ex(m, minutes: per, reps: "20 秒全力 / 40 秒休息", note: "全力段 \(zone(0.85, 0.95))"))
            }
            list.append(PlanExercise(name: "平板支撑", categoryRaw: ExerciseCategory.strength.rawValue, met: 3.8,
                                     sets: 3, reps: "45 秒", durationMinutes: 3, restSeconds: 30, tip: "核心收紧，身体成一条直线"))
            list.append(cooldown)
            return PlanDay(weekdayIndex: weekday, title: "HIIT + 核心", focus: "高强度间歇，提升心肺与后燃效应", isRest: false, exercises: list)
        case .liss:
            let move = o.hasGym ? "椭圆机" : "快走"
            return PlanDay(weekdayIndex: weekday, title: "中低强度有氧", focus: "中低强度稳态有氧，恢复友好", isRest: false,
                           exercises: [ex(move, minutes: minutes - 5, reps: "稳态", note: "能说话但唱不了歌，\(zone(0.6, 0.7))"),
                                       cooldown])
        case .mobility:
            return PlanDay(weekdayIndex: weekday, title: "柔韧 + 核心", focus: "改善灵活性、体态与核心稳定", isRest: false,
                           exercises: [ex("流瑜伽", minutes: (minutes * 0.6).rounded(), note: "跟随呼吸完成拜日式等序列"),
                                       PlanExercise(name: "平板支撑", categoryRaw: ExerciseCategory.strength.rawValue, met: 3.8,
                                                    sets: 3, reps: "30-60 秒", durationMinutes: 3, restSeconds: 30, tip: "避免塌腰"),
                                       PlanExercise(name: "臀桥", categoryRaw: ExerciseCategory.strength.rawValue, met: 3.5,
                                                    sets: 3, reps: "15 次", durationMinutes: 3, restSeconds: 30, tip: "顶峰收紧臀部 1 秒"),
                                       ex("泡沫轴放松", minutes: 8, note: "大腿前后侧、背部")])
        case .easyRun:
            return PlanDay(weekdayIndex: weekday, title: "轻松跑", focus: "有氧基础，跑量的主体", isRest: false,
                           exercises: [ex("慢跑", minutes: minutes - 5, reps: "可对话配速", note: zone(0.65, 0.75)), cooldown])
        case .intervalRun:
            return PlanDay(weekdayIndex: weekday, title: "间歇跑", focus: "提升最大摄氧量", isRest: false,
                           exercises: [ex("慢跑", minutes: 10, reps: "热身跑", note: "逐渐加速"),
                                       ex("跑步", minutes: max(15, minutes - 20), reps: o.experience == .beginner ? "1 分钟快 / 2 分钟慢 × 6" : "400 米快 × 8，间歇慢跑 90 秒",
                                          note: "快段 \(zone(0.88, 0.95))"),
                                       ex("慢跑", minutes: 5, reps: "放松跑", note: "")])
        case .tempoRun:
            return PlanDay(weekdayIndex: weekday, title: "节奏跑", focus: "提高乳酸阈，提升比赛配速", isRest: false,
                           exercises: [ex("慢跑", minutes: 10, reps: "热身跑", note: ""),
                                       ex("跑步", minutes: max(15, minutes - 20), reps: "舒适偏难的持续配速", note: zone(0.82, 0.88)),
                                       ex("慢跑", minutes: 5, reps: "放松跑", note: "")])
        case .longRun:
            let long = (minutes * (o.experience == .beginner ? 1.3 : 1.7)).rounded()
            return PlanDay(weekdayIndex: weekday, title: "长距离慢跑（LSD）", focus: "耐力核心课，每周最长的一次", isRest: false,
                           exercises: [ex("慢跑", minutes: long, reps: "慢且稳", note: "\(zone(0.65, 0.75))；每 2 周增加 10%"), cooldown])
        case .crossTrain:
            let move = o.hasGym ? "动感单车" : "骑行（户外）"
            return PlanDay(weekdayIndex: weekday, title: "交叉训练", focus: "低冲击有氧，减少跑步损伤", isRest: false,
                           exercises: [ex(move, minutes: minutes - 5, reps: "稳态", note: zone(0.65, 0.75)), cooldown])
        case .runnerStrength:
            return PlanDay(weekdayIndex: weekday, title: "跑者力量", focus: "单腿力量、臀中肌与核心，提升跑步稳定性", isRest: false,
                           exercises: strengthDay("", [.lunge, .hinge, .squat, .calves, .core, .core], strengthMinutes: minutes - 5) + [cooldown])
        }
    }

    // MARK: - 动作池

    private static func pick(_ slot: Slot, gym: Bool, avoid: Set<String>) -> String? {
        let pool: [String]
        switch slot {
        case .squat: pool = gym ? ["深蹲", "腿举"] : ["深蹲", "保加利亚分腿蹲"]
        case .hinge: pool = gym ? ["罗马尼亚硬拉", "硬拉"] : ["罗马尼亚硬拉", "臀桥"]
        case .lunge: pool = gym ? ["保加利亚分腿蹲", "弓步蹲"] : ["弓步蹲", "保加利亚分腿蹲"]
        case .horizontalPush: pool = gym ? ["卧推", "哑铃卧推", "飞鸟"] : ["俯卧撑", "哑铃卧推"]
        case .verticalPush: pool = gym ? ["推举", "哑铃推举"] : ["哑铃推举"]
        case .horizontalPull: pool = gym ? ["坐姿划船", "杠铃划船", "哑铃划船"] : ["哑铃划船"]
        case .verticalPull: pool = gym ? ["高位下拉", "引体向上"] : ["引体向上", "哑铃划船"]
        case .arms: pool = gym ? ["二头弯举", "三头臂屈伸", "双杠臂屈伸"] : ["二头弯举", "三头臂屈伸"]
        case .shoulders: pool = gym ? ["侧平举", "面拉"] : ["侧平举"]
        case .calves: pool = ["提踵"]
        case .core: pool = ["平板支撑", "卷腹", "俄罗斯转体"]
        }
        return pool.first { !avoid.contains($0) } ?? (slot == .core ? nil : pool.first)
    }

    private static func isCompound(_ slot: Slot) -> Bool {
        switch slot {
        case .squat, .hinge, .lunge, .horizontalPush, .verticalPush, .horizontalPull, .verticalPull: return true
        default: return false
        }
    }

    private struct Rx { var sets: Int; var reps: String; var rest: Int }

    private static func prescription(goal: FitnessGoal, level: ExperienceLevel, compound: Bool) -> Rx {
        let extra = level == .beginner ? 0 : 1
        switch goal {
        case .gainMuscle:
            return compound ? Rx(sets: 3 + extra, reps: level == .advanced ? "6-8 次" : "8-10 次", rest: 120)
                            : Rx(sets: 3, reps: "10-15 次", rest: 75)
        case .recomp:
            return compound ? Rx(sets: 3 + extra, reps: "8-10 次", rest: 90) : Rx(sets: 3, reps: "10-12 次", rest: 60)
        case .loseFat:
            return Rx(sets: 3, reps: "12-15 次", rest: 45)
        case .keepFit:
            return Rx(sets: 3, reps: compound ? "10-12 次" : "12-15 次", rest: 60)
        case .endurance:
            return Rx(sets: 2 + extra, reps: "12-15 次", rest: 45)
        }
    }

    private static func strengthExercise(_ name: String, rx: Rx, slot: Slot) -> PlanExercise {
        let met = ExerciseLibrary.named(name)?.met ?? 4.5
        var reps = rx.reps
        var tip = tips[name] ?? "动作可控，最后 2 次接近力竭"
        if slot == .core {
            if name == "平板支撑" { reps = "30-60 秒" }
            tip = tips[name] ?? tip
        }
        return PlanExercise(name: name, categoryRaw: ExerciseCategory.strength.rawValue, met: met,
                            sets: rx.sets, reps: reps,
                            durationMinutes: CalorieCalculator.strengthMinutes(sets: rx.sets, restSeconds: rx.rest).rounded(),
                            restSeconds: rx.rest, tip: tip)
    }

    private static func ex(_ name: String, minutes: Double, reps: String = "持续", note: String) -> PlanExercise {
        let e = ExerciseLibrary.named(name)
        return PlanExercise(name: name, categoryRaw: (e?.category ?? .cardio).rawValue, met: e?.met ?? 3,
                            sets: 0, reps: reps, durationMinutes: minutes, restSeconds: 0, tip: note)
    }

    private static func progressionAdvice(_ goal: FitnessGoal, level: ExperienceLevel) -> String {
        switch goal {
        case .gainMuscle:
            return "进阶：采用双重递增——先在重量不变时把次数做到区间上限，再加重 2.5-5%。每 6-8 周安排 1 周减量（组数减半）。每周增重 0.25-0.5% 体重为宜。"
        case .recomp:
            return "进阶：以力量训练为主，用双重递增让力量持续上升；蛋白质每公斤体重约 2 g，热量只留小缺口。体重变化会很慢，主要看腰围下降、力量上升；每 4 周评估一次，力量下滑就把缺口调小。"
        case .loseFat:
            return "进阶：力量训练尽量维持重量以保留肌肉；有氧每 2 周增加 5 分钟或提高强度。每周减重 0.5-1% 体重为宜，连续 2 周体重不降再下调 100-150 千卡。"
        case .keepFit:
            return "进阶：每 4 周更换 1-2 个动作或增加 1 组，保持新鲜感；每周至少 150 分钟中等强度活动（WHO 建议）。"
        case .endurance:
            return "进阶：每周总跑量增幅不超过 10%（10% 原则），80% 的时间低强度、20% 高强度；每 4 周安排 1 个恢复周（跑量减 30%）。"
        }
    }

    private static let tips: [String: String] = [
        "深蹲": "膝盖与脚尖同向，蹲至大腿与地面平行，核心收紧",
        "硬拉": "杠铃贴腿，背部保持中立，用臀腿发力站起",
        "罗马尼亚硬拉": "微屈膝、髋部后移，感受腘绳肌拉伸",
        "卧推": "肩胛后缩下沉，杠铃落至乳头线附近",
        "哑铃卧推": "下放时肘部约 45°，顶端不锁死",
        "俯卧撑": "身体成直线，胸部接近地面；做不了可跪姿",
        "推举": "核心收紧不要后仰，杠铃从下巴前方推起",
        "哑铃推举": "坐姿或站姿，手肘略在身体前方",
        "高位下拉": "下拉至锁骨，想象手肘往口袋里插",
        "引体向上": "可用弹力带辅助；下放过程控制 2-3 秒",
        "坐姿划船": "挺胸，拉至腹部，肩胛骨夹紧",
        "杠铃划船": "上身前倾约 45°，背部平直",
        "哑铃划船": "单手撑凳，拉至髋部方向",
        "弓步蹲": "前膝不内扣，后膝接近地面",
        "保加利亚分腿蹲": "后脚放凳上，重心在前腿",
        "臀桥": "顶峰收紧臀部 1 秒，避免腰部代偿",
        "平板支撑": "核心收紧，身体成一条直线，不塌腰",
        "卷腹": "下背贴地，用腹肌卷起上半身",
        "侧平举": "小重量，手肘微屈，抬至与肩同高",
        "面拉": "绳索拉向额头，外旋肩部",
        "提踵": "顶端停顿 1 秒，下放充分拉伸"
    ]
}
