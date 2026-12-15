import Foundation
import HealthKit

// MARK: - 有氧小类

/// 「有氧」里的小类（动作库在有氧里按它分组）。球类、水上、冰雪、格斗都是耗能型运动，归在有氧下面，
/// 开始有氧训练时都能选。小类按「健康」的运动类型自动归，自建动作选了运动类型也会自动分好
enum CardioGroup: String, CaseIterable, Identifiable {
    case runWalk, cycling, water, machine, classes, ball, winter, combat, outdoor, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .runWalk: return "跑走徒步"
        case .cycling: return "骑行"
        case .water: return "游泳水上"
        case .machine: return "有氧器械"
        case .classes: return "操课 / HIIT / 舞蹈"
        case .ball: return "球类"
        case .winter: return "冰雪"
        case .combat: return "格斗"
        case .outdoor: return "户外与其他"
        case .other: return "其他有氧"
        }
    }

    /// 健身房里的器械，但「健康」运动类型是户外项目的：按名字纠正（滑雪机写入「健康」时仍记为越野滑雪）
    static let machineByName: Set<String> = ["滑雪机"]

    /// 按「健康」的运动类型归类（自建动作没有具体类型时为 other）
    static func of(_ hk: HKWorkoutActivityType) -> CardioGroup {
        switch hk {
        case .running, .walking, .hiking, .wheelchairWalkPace, .wheelchairRunPace, .trackAndField:
            return .runWalk
        case .cycling, .handCycling:
            return .cycling
        case .swimming, .paddleSports, .sailing, .surfingSports, .waterFitness, .waterPolo, .waterSports, .underwaterDiving:
            return .water
        case .elliptical, .rowing, .stairClimbing, .stairs:
            return .machine
        case .highIntensityIntervalTraining, .cardioDance, .socialDance, .stepTraining, .jumpRope, .mixedCardio,
             .crossTraining, .fitnessGaming:
            return .classes
        case .basketball, .soccer, .badminton, .tableTennis, .tennis, .volleyball, .pickleball, .americanFootball,
             .australianFootball, .baseball, .softball, .cricket, .handball, .hockey, .lacrosse, .rugby, .racquetball,
             .squash, .bowling, .golf, .discSports:
            return .ball
        case .downhillSkiing, .snowboarding, .crossCountrySkiing, .snowSports, .skatingSports, .curling:
            return .winter
        case .boxing, .kickboxing, .martialArts, .wrestling, .fencing:
            return .combat
        case .climbing, .archery, .equestrianSports, .fishing, .hunting, .gymnastics, .swimBikeRun:
            return .outdoor
        default:
            return .other
        }
    }
}

extension Exercise {
    /// 在动作库「有氧」里的小类；不是有氧的为 nil。旧版自建的「球类」动作并进有氧 → 球类
    var cardioGroup: CardioGroup? {
        guard bodyPart == .cardio || bodyPart == .sports else { return nil }
        if bodyPart == .sports || category == .ball { return .ball }
        if CardioGroup.machineByName.contains(name) { return .machine }
        return CardioGroup.of(healthType)
    }

    /// 动作库里显示在哪一类：旧的「球类」（.sports）并进「有氧」
    var libraryPart: BodyPart { bodyPart == .sports ? .cardio : bodyPart }
}

extension BodyPart {
    /// 动作库 / 新建动作里列出的分类：「球类」并进了「有氧」，不再单列（原始值保留给旧数据）
    static var libraryParts: [BodyPart] { allCases.filter { $0 != .sports } }
}

extension ExerciseCategory {
    /// 算有氧（有氧日、开始有氧时可选）：有氧，以及旧数据里的「球类」
    var isAerobic: Bool { self == .cardio || self == .ball }
}

// MARK: - 动作库的大类 / 小类

/// 动作库的三大类：力量（按部位）/ 有氧（按小类）/ 拉伸与恢复（拉伸身心、热身、日常活动）。
/// 拉伸和日常不算有氧：放进有氧会让一次瑜伽、家务也算成有氧日
enum LibraryClass: String, CaseIterable, Identifiable {
    case strength, cardio, recovery
    var id: String { rawValue }
    var title: String {
        switch self {
        case .strength: return "力量"
        case .cardio: return "有氧"
        case .recovery: return "拉伸与恢复"
        }
    }

    static func of(_ part: BodyPart) -> LibraryClass {
        if part.isStrength { return .strength }
        if part == .cardio || part == .sports { return .cardio }
        return .recovery
    }

    /// 这一大类下面的小类（列表分区和第二排筛选按这个顺序）
    var sections: [LibrarySection] {
        switch self {
        case .strength: return BodyPart.libraryParts.filter(\.isStrength).map { .part($0) }
        case .cardio: return CardioGroup.allCases.map { .cardio($0) }
        case .recovery: return [BodyPart.flexibility, .warmup, .daily].map { .part($0) }
        }
    }
}

/// 动作库里的一个小类：力量 / 拉伸与恢复按部位，有氧按小类
enum LibrarySection: Hashable, Identifiable {
    case part(BodyPart)
    case cardio(CardioGroup)
    var id: String {
        switch self {
        case .part(let p): return "p:" + p.rawValue
        case .cardio(let g): return "c:" + g.rawValue
        }
    }
    var title: String {
        switch self {
        case .part(let p): return p.title
        case .cardio(let g): return g.title
        }
    }
    var libraryClass: LibraryClass {
        switch self {
        case .part(let p): return LibraryClass.of(p)
        case .cardio: return .cardio
        }
    }
    /// 全部小类，按大类顺序
    static var all: [LibrarySection] { LibraryClass.allCases.flatMap(\.sections) }

    /// 某个动作在不在这个小类
    func contains(_ e: Exercise) -> Bool {
        switch self {
        case .part(let p): return e.libraryPart == p
        case .cardio(let g): return e.cardioGroup == g
        }
    }

    /// 这个小类里的内置动作
    var builtins: [Exercise] { ExerciseLibrary.all.filter(contains) }

    /// 打开动作库时指定的部位 → 选中的小类（有氧整类选中，不指定小类）
    static func from(_ part: BodyPart) -> (LibraryClass, LibrarySection?) {
        let c = LibraryClass.of(part)
        return (c, c == .cardio ? nil : .part(part))
    }
}

extension Exercise {
    var libraryClass: LibraryClass { LibraryClass.of(libraryPart) }
}

// MARK: - 「健康」里有、原来动作库没有的运动

/// 有氧 / 身心 / 日常活动（MET 取自 2024 Adult Compendium of Physical Activities，注释里是条目编号；
/// Compendium 没有对应条目的写明借用了哪一条）
private func A(_ name: String, _ hk: HKWorkoutActivityType, _ met: Double,
               part: BodyPart = .cardio, category: ExerciseCategory = .cardio) -> Exercise {
    Exercise(name: name, category: category, met: met, healthType: hk, bodyPart: part, equipment: .none, recordType: .time)
}

extension ExerciseLibrary {
    static let healthActivities: [Exercise] = [
        // 球类
        A("美式橄榄球", .americanFootball, 8.0),            // 15230 Football, touch, flag, general
        A("澳式足球", .australianFootball, 8.3),            // 无对应条目，借用 15560 Rugby, union, team, competitive
        A("棒球", .baseball, 5.0),                         // 15620 Softball or baseball, general, moderate effort
        A("垒球", .softball, 5.0),                         // 15620
        A("板球", .cricket, 4.8),                          // 15150 Cricket, batting, bowling, fielding
        A("手球", .handball, 8.0),                         // 15330 Handball, team
        A("曲棍球 / 冰球", .hockey, 8.0),                   // 15360 Hockey, ice, general（曲棍球 15350 为 7.8）
        A("长曲棍球", .lacrosse, 8.0),                      // 15460 Lacrosse
        A("英式橄榄球", .rugby, 8.3),                       // 15560 Rugby, union, team, competitive
        A("美式壁球（回力球）", .racquetball, 7.0),           // 15530 Racquetball, general
        A("壁球", .squash, 7.3),                           // 15652 Squash, general
        A("保龄球", .bowling, 3.8),                         // 15092 Bowling, indoor, bowling alley
        A("高尔夫", .golf, 4.5),                            // 15255 Golf, general
        A("极限飞盘", .discSports, 8.0),                     // 15250 Frisbee, ultimate
        A("飞盘（休闲）", .discSports, 3.0),                  // 15240 Frisbee playing, general
        // 游泳水上
        A("皮划艇", .paddleSports, 5.0),                     // 18100 Kayaking, moderate effort
        A("桨板（SUP）", .paddleSports, 6.5),                // 18224 Stand up paddle boarding, general
        A("帆船 / 帆板", .sailing, 3.0),                     // 18120 Sailing, boat and board sailing, windsurfing, general
        A("冲浪", .surfingSports, 3.0),                      // 18220 Surfing, body or board, general
        A("水中健身", .waterFitness, 5.5),                    // 18355 Water aerobics, water calisthenics, general
        A("水球", .waterPolo, 10.0),                         // 18360 Water polo
        A("浮潜", .waterSports, 5.0),                        // 18210 Snorkeling
        A("水肺潜水", .underwaterDiving, 7.0),                // 18200 Skindiving, scuba diving, general
        // 冰雪
        A("越野滑雪", .crossCountrySkiing, 8.5),               // 19090 Skiing, cross country, 4.0-4.9 mph, moderate speed and effort, general
        A("高山滑雪", .downhillSkiing, 6.3),                  // 19160 Skiing, downhill, alpine or snowboarding, moderate effort
        A("单板滑雪", .snowboarding, 7.5),                    // 19201 Snowboarding, recreational, moderate pace
        A("雪鞋徒步", .snowSports, 5.3),                      // 19190 Snow shoeing, moderate effort
        A("雪地雪橇", .snowSports, 7.0),                      // 19180 Sledding, tobogganing, bobsledding, luge
        A("滑冰", .skatingSports, 7.0),                       // 19030 Skating, ice, general
        A("轮滑", .skatingSports, 7.5),                       // 15591 Roller blading, in-line skating, recreational pace
        A("冰壶", .curling, 4.0),                            // 15170 Curling
        // 格斗
        A("踢拳 / 搏击操", .kickboxing, 7.3),                  // 15457 Kickboxing
        A("武术（跆拳道 / 空手道 / 柔道）", .martialArts, 10.3), // 15430 Martial Arts, moderate pace（慢速 / 初学练习 15425 为 5.3）
        A("摔跤", .wrestling, 6.0),                           // 15730 Wrestling, competitive
        A("击剑", .fencing, 6.0),                             // 15200 Fencing, general
        // 户外与其他
        A("攀岩", .climbing, 8.0),                            // 15533 Rock or mountain climbing
        A("抱石", .climbing, 8.8),                            // 15534 Rock climbing, free boulder
        A("射箭", .archery, 4.3),                             // 15010 Archery (non-hunting)
        A("骑马", .equestrianSports, 5.5),                    // 15370 Horseback riding, general
        A("钓鱼", .fishing, 3.5),                             // 04001 Fishing, general
        A("狩猎", .hunting, 5.0),                             // 04100 Hunting, general
        A("体操", .gymnastics, 3.8),                          // 15300 Gymnastics, general
        A("田径", .trackAndField, 6.0),                        // 15733 Track and field（跳跃类）；投掷 15732 为 4.0，跨栏 15734 为 10.0
        A("铁人三项", .swimBikeRun, 7.5),                      // 无综合条目（只有跑步分段 12620，13.0），借用本库「骑行」7.5
        // 跑走（轮椅：Wheelchair Compendium，METWC）
        A("轮椅（步行速度）", .wheelchairWalkPace, 2.9),         // 90635 Wheeling – self-selected speed
        A("轮椅（跑步速度）", .wheelchairRunPace, 7.9),          // 90160 Wheeling – racing
        // 有氧器械 / 操课
        A("爬楼梯（真实楼梯）", .stairs, 6.8),                   // 17131 Stair climbing, general
        A("综合有氧", .mixedCardio, 7.3),                       // 02000 Aerobic, general
        A("踏板操", .stepTraining, 7.8),                       // 02004 Bench step class, general
        A("交叉训练", .crossTraining, 5.0),                     // 无对应条目，借用 02035 Circuit training, moderate effort
        A("体感游戏", .fitnessGaming, 4.0),                     // 02143 Video, exercise workouts, TV conditioning programs, moderate
        // 拉伸 / 身心
        A("芭蕾形体（Barre）", .barre, 3.8, part: .flexibility, category: .flexibility),   // 无对应条目，借用 02022 Calisthenics, moderate effort
        A("冥想 / 身心练习", .mindAndBody, 2.3, part: .flexibility, category: .flexibility), // 无对应条目，借用 02101 Stretching, mild
        A("整理放松", .cooldown, 2.3, part: .flexibility, category: .flexibility),         // 02101 Stretching, mild
        // 核心（力量部位，按时长记）
        Exercise(name: "核心训练（综合）", category: .strength, met: 2.8, healthType: .coreTraining,
                 bodyPart: .core, equipment: .bodyweight, recordType: .time,
                 builtinMuscles: [.abs, .obliques, .lowerBack]),                         // 02024 Calisthenics, light effort（卷腹、平板支撑）
        // 日常
        A("户外游戏 / 陪孩子玩", .play, 5.8, part: .daily, category: .daily),              // 15135 Children's games, adults playing, moderate effort
    ]
}

// MARK: - 注意事项

private func G(_ summary: String, _ steps: [String], _ cautions: [String], _ mistakes: [String],
               _ equipment: String, breathing: String? = nil) -> ExerciseGuide {
    ExerciseGuide(summary: summary, steps: steps, cautions: cautions, mistakes: mistakes, breathing: breathing, equipment: equipment)
}

/// 通用的对抗类球类提醒
private let contactBall = ["充分热身，尤其是脚踝、膝盖和肩", "对抗中注意保护头颈，按规则佩戴护具", "胸痛、头晕或受伤时立即下场"]
/// 通用的水上提醒
private let waterSafety = ["不会游泳不要独自下水，按要求穿救生衣", "留意天气、水流和水温，结伴进行", "注意防晒和补水"]
/// 通用的冰雪提醒
private let snowSafety = ["戴头盔，按水平选择场地", "注意保暖和防晒，及时补水", "摔倒时顺势侧倒，避免手撑地"]

extension ExerciseGuides {
    static let activityGuides: [String: ExerciseGuide] = [
        "美式橄榄球": G("冲刺、变向与对抗交替的团队运动，练爆发和心肺",
                     ["跑动中保持低重心，变向前先减速", "接球时双手成框，球抱紧身体"],
                     contactBall + ["休闲玩建议选触身式 / 夺旗式，减少冲撞"],
                     ["不热身直接冲刺", "低头冲撞"], "橄榄球、护具（对抗式）"),
        "澳式足球": G("长距离奔跑、踢球与对抗结合的团队运动，心肺负荷大",
                   ["奔跑中抬头观察，提前选择路线", "踢球时支撑脚稳定，摆腿放松"],
                   contactBall, ["全程冲刺不调节节奏", "落地膝盖内扣"], "澳式足球、钉鞋"),
        "棒球": G("投、打、跑结合的团队运动，以短时爆发为主",
                ["击球时转髋带动上身，不只靠手臂", "投球前充分活动肩肘"],
                ["肩肘先热身，控制投球次数", "击球区和跑垒时戴头盔", "注意防晒和补水"],
                ["只用手臂发力投球", "跑垒急停不减速"], "球棒、手套、头盔"),
        "垒球": G("与棒球类似、节奏稍缓的团队球类，适合休闲",
                ["击球转髋发力，眼睛盯球", "接地滚球时屈膝降低重心"],
                ["先活动肩、腕和膝", "跑垒时注意脚下", "注意防晒和补水"],
                ["弯腰不屈膝接球", "投球前不热身"], "垒球、球棒、手套"),
        "板球": G("击球、投球与守备结合的团队运动，时间长、强度中等",
                ["击球时重心随挥拍前移", "投球助跑节奏均匀，落地缓冲"],
                ["长时间户外注意防晒补水", "击球手按规定戴护具", "投球前充分热身腰背"],
                ["投球落地膝盖锁死", "长时间站立不活动"], "板球拍、球、护具"),
        "手球": G("快速传切、跳投的团队运动，心肺和爆发要求高",
                ["跳投落地双脚着地、屈膝缓冲", "急停变向时降低重心"],
                contactBall, ["落地膝盖内扣", "不热身直接比赛"], "手球、室内运动鞋"),
        "曲棍球 / 冰球": G("持杆奔跑或滑行的团队运动，强度高、对抗多",
                       ["保持屈膝弓背的准备姿势", "传接时眼观全场，杆面贴地"],
                       contactBall + ["冰球需全套护具和头盔"], ["挥杆过高", "只用手臂控杆不动腿"], "球杆、护具、头盔"),
        "长曲棍球": G("持网兜杆奔跑传接的团队运动，跑动量大",
                   ["传球时转体带动手臂", "接球时兜网迎球后撤缓冲"],
                   contactBall + ["按规定戴头盔和护具"], ["只用手腕甩球", "跑动中低头看杆"], "长曲棍球杆、头盔、护具"),
        "英式橄榄球": G("持续奔跑与激烈对抗的团队运动，体能消耗大",
                     ["擒抱时头放在对方身体一侧，不正面撞", "传球向后，转体发力"],
                     contactBall + ["休闲玩建议选触式橄榄球（不擒抱）"], ["低头冲撞", "疲劳时继续高强度对抗"], "橄榄球、护齿"),
        "美式壁球（回力球）": G("在四面墙的场地里连续击球，变向频繁、强度高",
                         ["击球后回到场地中央", "挥拍转体，手腕放松"],
                         ["必须戴护目镜", "先活动肩、腕和膝", "注意与对手保持距离"],
                         ["不戴护目镜", "回球后站在原地不回位"], "回力球拍、球、护目镜"),
        "壁球": G("对墙击球、急停变向频繁的球类，心肺负荷高",
                ["每次击球后回到 T 区", "移动用小碎步，击球时跨步降低重心"],
                ["建议戴护目镜", "膝、踝和肩先热身", "心血管疾病者从低强度开始"],
                ["挥拍过大打到对手", "击球时膝盖锁死"], "壁球拍、球、护目镜"),
        "保龄球": G("低强度的休闲运动，练协调和专注",
                 ["助跑步伐均匀，最后一步滑步", "出球时手臂自然钟摆"],
                 ["选重量合适的球，过重易伤腕", "滑步区注意别滑倒", "腰背不适时减少局数"],
                 ["只用手腕甩球", "弯腰不屈膝"], "保龄球、保龄球鞋"),
        "高尔夫": G("步行与挥杆结合的中低强度运动，练协调和专注",
                 ["挥杆以转体为主，手臂跟随", "下杆时重心由后脚移到前脚"],
                 ["开球前活动腰、肩和腕", "步行打球注意防晒补水", "腰背不适时减少挥杆次数"],
                 ["只用手臂挥杆", "长时间单侧发力不做放松"], "球杆、球、高尔夫鞋"),
        "极限飞盘": G("持续跑动、变向接盘的团队运动，心肺负荷高",
                   ["掷盘时转体发力，手腕甩出", "接盘双手夹或单手抓，眼睛盯盘"],
                   ["充分热身脚踝和膝盖", "无身体接触，注意避免相撞", "注意补水防晒"],
                   ["急停不减速", "落地膝盖内扣"], "飞盘、钉鞋或运动鞋"),
        "飞盘（休闲）": G("轻松的传接飞盘，低强度活动",
                     ["掷盘时手腕带动，盘面放平", "接盘时眼睛盯盘，提前移动"],
                     ["场地平整，留意周围的人", "注意补水防晒"], ["站着不动只靠手臂", "用力过猛甩伤手腕"], "飞盘"),
        "皮划艇": G("以上肢和躯干划桨为主的水上有氧",
                 ["划桨时转体发力，不只靠手臂", "坐姿挺直，双脚抵住脚踏"],
                 waterSafety, ["只用手臂划桨", "弯腰驼背"], "皮划艇、桨、救生衣"),
        "桨板（SUP）": G("站立划桨，练平衡、核心和全身耐力",
                      ["双脚与肩同宽站在板中央，膝微屈", "划桨时用躯干转动带动"],
                      waterSafety + ["系好脚绳"], ["站得过直、膝盖锁死", "只用手臂划"], "桨板、桨、救生衣"),
        "帆船 / 帆板": G("借风航行的水上运动，强度随风况变化",
                      ["拉帆时用腿和躯干发力", "转向前先观察周围"],
                      waterSafety + ["出航前确认风力在自己的水平内"], ["弯腰拉绳伤腰", "不看天气出航"], "帆船或帆板、救生衣"),
        "冲浪": G("划水、起乘、站浪交替的水上运动，练平衡和上肢耐力",
                ["划水时胸部抬起，双手轮流深划", "起乘时双手撑板，一步站起"],
                waterSafety + ["选择适合自己水平的浪和浪区"], ["起乘太慢错过浪", "落水时用头先入水"], "冲浪板、防寒衣"),
        "水中健身": G("在水中做操，借水的阻力和浮力，关节压力小",
                   ["动作幅度放大，借水阻发力", "保持核心收紧，身体直立"],
                   ["在可站立的水深进行", "水温低时注意保暖", "有心血管疾病者从低强度开始"],
                   ["动作太快变成拍水", "憋气"], "泳衣、水中哑铃（可选）", breathing: "保持自然呼吸，不要憋气"),
        "水球": G("在深水中游动、传射的团队运动，强度很高",
                ["踩水保持身体高位", "传球时转体发力"],
                ["必须会游泳且耐力足够", "对抗中注意保护面部", "疲劳时及时上岸休息"], ["只用手臂踩水", "长时间憋气"], "水球、泳帽"),
        "浮潜": G("戴面镜和呼吸管在水面游动观察，强度中等",
                ["身体平趴水面，用脚蹼慢踢", "保持呼吸管露出水面"],
                waterSafety + ["结伴下水，不远离岸边或船"], ["踢水太快很快疲劳", "面镜进水时惊慌"], "面镜、呼吸管、脚蹼",
                breathing: "用嘴通过呼吸管缓慢深呼吸"),
        "水肺潜水": G("携带气瓶潜入水下，需要专业培训",
                   ["按培训要求下潜和上升，控制速度", "保持中性浮力，动作放慢"],
                   ["必须持证并结伴潜水", "上升时不要憋气，按规定做安全停留", "感冒鼻塞时不要下潜"],
                   ["上升过快", "下潜前不检查装备"], "潜水装备（需证书）", breathing: "持续缓慢呼吸，永远不要憋气"),
        "越野滑雪": G("在雪地上用雪杖和雪板滑行，全身参与的耐力运动",
                   ["蹬地与撑杖交替，节奏均匀", "重心随滑行前移，膝微屈"],
                   snowSafety + ["长距离前确认路线和天气，结伴进行"], ["只用腿蹬不撑杖", "一开始速度过快"], "越野雪板、雪杖"),
        "高山滑雪": G("沿雪道滑降，练下肢力量、平衡和协调",
                   ["屈膝屈髋，重心在两脚中间偏前", "转弯时用膝和踝带动雪板立刃"],
                   snowSafety, ["重心后坐", "直腿滑行"], "雪板、雪杖、头盔、雪镜"),
        "单板滑雪": G("双脚固定在一块板上滑降，练平衡和核心",
                   ["屈膝，重心在前脚略多", "转弯时用脚跟或脚尖立刃"],
                   snowSafety + ["初学者建议戴护腕和护臀"], ["重心后坐", "摔倒时手撑地"], "单板、头盔、雪镜、护具"),
        "雪鞋徒步": G("穿雪鞋在雪地行走，比普通徒步更耗能",
                   ["步幅略宽，抬脚落脚放慢", "上坡时身体前倾，用雪杖辅助"],
                   snowSafety + ["出发前确认路线和天气，避开雪崩风险区"], ["步子太大很快疲劳", "出汗后不及时保暖"], "雪鞋、雪杖"),
        "雪地雪橇": G("坐雪橇滑行，上坡拖拽时耗能较大",
                   ["坐稳，双脚在前控制方向", "滑行前确认坡道下方无人"],
                   snowSafety + ["不要头朝前趴着滑"], ["在有障碍物的坡道滑", "多人超载"], "雪橇、头盔"),
        "滑冰": G("在冰面滑行，练下肢、平衡和协调",
                ["屈膝，身体略前倾", "侧向蹬冰，收腿回到身体下方"],
                ["初学者戴头盔和护具", "冰刀要合脚、绑紧", "摔倒时侧倒，避免后脑着地"], ["直腿站立", "用脚尖向后蹬"], "冰鞋、头盔、护具"),
        "轮滑": G("穿轮滑鞋滑行，练下肢耐力和平衡",
                ["屈膝降低重心，身体略前倾", "侧向蹬地，学会刹车再加速"],
                ["戴头盔、护腕、护膝和护肘", "选平整、车少的场地", "先学会刹车"], ["直腿滑行", "不会刹车就下坡"], "轮滑鞋、全套护具"),
        "冰壶": G("投壶与擦冰结合的低到中等强度冰上运动",
                ["投壶时滑步平稳，手臂伸直送出", "擦冰时上身前倾，双手用力推刷"],
                ["冰面湿滑，穿防滑鞋套", "擦冰时注意腰背发力", "注意保暖"], ["投壶时身体歪斜", "弯腰不屈膝擦冰"], "冰壶刷、冰壶鞋"),
        "踢拳 / 搏击操": G("拳腿结合的高强度有氧，练全身协调和心肺",
                       ["出拳时转髋送肩，收拳护脸", "踢腿时支撑脚转动，不硬踢"],
                       ["先热身髋、膝、肩", "打靶时戴拳套和护具", "膝或腰不适时减少踢腿"],
                       ["出拳时手臂完全锁死", "踢腿时支撑脚不转"], "拳套、脚靶（可选）",
                       breathing: "出拳或出腿时短促呼气"),
        "武术（跆拳道 / 空手道 / 柔道）": G("技术动作与对练结合，练协调、力量和心肺",
                                      ["动作由下肢和躯干发力", "对练前先熟练基本动作"],
                                      ["在教练指导下练习，佩戴护具", "充分热身关节", "摔法练习在软垫上进行"],
                                      ["只用手臂发力", "不热身直接对练"], "道服、护具"),
        "摔跤": G("全身对抗的高强度运动，练力量和爆发",
                ["保持低重心和稳定站姿", "发力时用腿和髋，不只用手臂"],
                ["在软垫上、教练指导下进行", "充分热身颈、肩和膝", "注意皮肤卫生"], ["颈部硬顶", "疲劳时继续对抗"], "摔跤服、软垫"),
        "击剑": G("步法与刺击结合的对抗运动，练敏捷和反应",
                ["保持实战姿势，膝盖对准脚尖", "弓步时前脚跟先着地"],
                ["必须穿全套护具和面罩", "先热身膝和腕", "弓步落地注意缓冲"], ["弓步时膝盖超过脚尖太多", "只动手不动脚"], "剑、面罩、护具"),
        "攀岩": G("用四肢攀爬岩壁，练上肢、握力和核心",
                ["用腿发力推起身体，手臂主要保持平衡", "身体贴近岩壁，重心在脚上"],
                ["使用安全绳并检查保护装备", "先热身手指、肩和前臂", "量力而行，注意手指关节"], ["全靠手臂拉", "不检查绳结就爬"], "攀岩鞋、安全带、绳索"),
        "抱石": G("在低矮岩壁上不系绳攀爬，强度高、动作短",
                ["跳下或下落时屈膝缓冲", "先观察线路再出发"],
                ["下方要有足够厚的保护垫", "先热身手指、肩和前臂", "指关节或肩痛时休息"], ["直腿从高处跳下", "连续高难度不休息"], "攀岩鞋、镁粉、保护垫"),
        "射箭": G("静态瞄准与开弓结合的低强度运动，练上背和专注",
                ["站姿稳定，开弓用背部发力", "撒放后保持姿势不动"],
                ["在规定场地射箭，前方无人", "选择拉力合适的弓", "肩痛时减少次数"], ["只用手臂拉弓", "耸肩开弓"], "弓、箭、护臂"),
        "骑马": G("随马的步伐保持平衡，练核心和下肢",
                ["坐姿挺直，脚跟向下", "随马的节奏起坐，不僵硬"],
                ["戴头盔，在教练指导下骑", "穿有跟的靴子防止脚滑入马镫", "接近马时从侧前方，避免站在马后"], ["身体僵硬", "拉缰绳过猛"], "头盔、马靴"),
        "钓鱼": G("低强度的户外活动",
                ["抛竿时用腰和手臂配合", "长时间坐着时定时起身活动"],
                ["岸边湿滑，注意脚下", "水边按要求穿救生衣", "注意防晒和补水"], ["长时间不动", "雷雨天在水边钓鱼"], "鱼竿、救生衣（水边）"),
        "狩猎": G("在野外行走、攀爬和搬运，强度中等",
                ["按路线步行，注意脚下", "搬运重物时屈膝用腿发力"],
                ["遵守当地法规和安全守则", "穿醒目的安全服", "结伴进行并告知行程"], ["弯腰搬运", "独自进入陌生区域"], "安全服、合规装备"),
        "体操": G("翻滚、支撑与平衡动作，练柔韧、力量和控制",
                ["动作前充分热身，循序渐进", "落地时屈膝缓冲"],
                ["在教练指导下、有保护垫时练习", "腕、肩和腰先热身", "不做超出能力的动作"], ["不热身直接翻滚", "落地膝盖锁死"], "体操垫"),
        "田径": G("跑、跳、投等项目，按项目练速度、爆发或力量",
                ["起跳或投掷前先做专项热身", "落地屈膝缓冲"],
                ["投掷项目注意场地安全区", "跨栏、跳跃从低高度开始", "腿后侧有紧绷感时停止冲刺"], ["不热身直接冲刺", "落地膝盖内扣"], "钉鞋、器材（按项目）"),
        "铁人三项": G("游泳、骑行、跑步连续进行的耐力项目",
                   ["按分段控制配速，前段不冲太快", "转换时提前准备装备"],
                   ["按距离逐步增加训练量", "比赛中及时补水补能", "公开水域游泳结伴、戴醒目泳帽"],
                   ["开头配速过快", "不练习转换"], "泳具、自行车、跑鞋",
                   breathing: "游泳段规律换气，骑行和跑步保持能说话的强度"),
        "轮椅（步行速度）": G("以自己舒适的速度推行轮椅，中低强度有氧",
                         ["推圈时从后上方开始，向前推到底", "回手放松，节奏均匀"],
                         ["戴手套保护手掌", "注意肩部不适，控制时长", "选平整路面"], ["只用手腕推", "耸肩推行"], "轮椅、手套"),
        "轮椅（跑步速度）": G("快速推行轮椅，高强度有氧",
                         ["推圈幅度大、节奏快，躯干配合前倾", "高速时注意转向和刹车"],
                         ["在安全的跑道或场地进行", "先热身肩和手腕", "肩痛时降低强度"], ["耸肩发力", "不热身直接冲刺"], "竞速轮椅、手套、头盔"),
        "爬楼梯（真实楼梯）": G("走或跑真实楼梯，练下肢和心肺",
                           ["全脚掌踩稳台阶，身体略前倾", "下楼时放慢，必要时扶扶手"],
                           ["膝盖不适时以上楼为主，下楼坐电梯", "注意楼道照明和湿滑", "心血管疾病者从低强度开始"],
                           ["只用脚尖踩台阶", "下楼速度过快"], "无"),
        "综合有氧": G("不固定项目的有氧训练（多种器械或动作轮换），练心肺耐力",
                   ["中等强度：能说话但不能唱歌", "换项目时不要停太久"],
                   ["先热身 5-10 分钟", "心血管疾病者从低强度开始", "胸痛、头晕立即停止"], ["一开始强度过高", "做完不整理放松"], "按项目"),
        "踏板操": G("跟着节奏上下踏板，中高强度有氧",
                 ["整个脚掌踩上踏板", "下踏板时脚跟先落地"],
                 ["选择合适高度的踏板", "膝盖不适时降低踏板高度", "鞋子要防滑"], ["只用脚尖踩", "下踏板太远"], "踏板"),
        "交叉训练": G("把有氧、力量和体能练习组合在一起的训练",
                   ["动作之间安排短暂休息", "先保证动作标准再提速"],
                   ["按体能选择强度和重量", "充分热身", "疲劳时动作变形就停下"], ["追求速度牺牲动作", "不休息连续高强度"], "按项目"),
        "体感游戏": G("跟着体感游戏运动，强度随游戏变化",
                   ["留出足够的活动空间", "动作尽量做完整，不只动手"],
                   ["移开周围易碰到的物品", "注意补水，感到不适就停", "长时间玩注意休息眼睛"], ["只动手臂不动身体", "空间太小碰撞家具"], "游戏设备"),
        "芭蕾形体（Barre）": G("扶把杆做芭蕾式的小幅度动作，练下肢、臀和核心",
                          ["扶把站直，核心收紧", "小幅度、高次数，控制节奏"],
                          ["膝盖对准脚尖，不过度外开", "量力调整次数", "腰背不适时减小幅度"], ["塌腰", "膝盖内扣"], "把杆或椅背",
                          breathing: "发力时呼气，保持均匀呼吸"),
        "冥想 / 身心练习": G("以呼吸和专注为主的身心放松练习",
                         ["找一个安静、舒服的姿势", "把注意力放在呼吸上，走神时轻轻拉回"],
                         ["保持舒适坐姿，不必勉强盘腿", "感到不适时睁眼休息", "心理困扰明显时寻求专业帮助"],
                         ["刻意控制呼吸太用力", "评判自己做得不好"], "无", breathing: "自然、缓慢地用鼻子呼吸"),
        "整理放松": G("运动后的慢走和轻度拉伸，帮助心率回落",
                   ["先慢走或慢骑几分钟", "再拉伸主要用到的肌肉，每个 20-30 秒"],
                   ["拉伸到有轻微牵拉感即可，不要痛", "不要弹振式拉伸", "头晕时坐下休息"], ["运动后马上坐下不动", "拉伸时憋气"], "无",
                   breathing: "拉伸时缓慢呼气，放松肌肉"),
        "核心训练（综合）": G("卷腹、平板支撑等核心练习的组合，练躯干稳定",
                         ["腹部收紧，腰背不塌", "动作慢而可控"],
                         ["腰痛时选择平板支撑等静态动作", "颈部不要用力拉", "每组之间适当休息"], ["塌腰", "用手拉脖子起身"], "瑜伽垫",
                         breathing: "发力时呼气，不要憋气"),
        "户外游戏 / 陪孩子玩": G("和孩子跑跳、玩游戏，强度中等",
                            ["跟着游戏节奏活动，注意变换动作", "跑跳时落地屈膝"],
                            ["选择平整、安全的场地", "注意补水防晒", "量力而行，别突然冲刺"], ["不热身突然冲刺", "长时间弯腰"], "无"),
    ]
}
