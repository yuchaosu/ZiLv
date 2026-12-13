import Foundation
import SwiftData

/// 动作库整理后，已保存的训练 / 计划里「标准动作 + 变体」的改名迁移。
///
/// 训练记录和计划里保存的是动作名和变体名两个字符串。动作库调整归类后（某个变体移到别的动作下、
/// 或者变体拆成了独立动作），旧数据里的（旧动作, 旧变体）在新库里不存在了，需要改写成新的写法，
/// 历史、个人纪录和按变体筛选才能接上。只收录旧变体在新库里已经不存在的组合，含义不会歧义。
/// 用变体全名直接记的旧数据（如「毛巾超人划船」）查名称表就能解析，不需要迁移。
enum ExerciseRenames {
    /// 已执行过的迁移版本（UserDefaults）
    static let versionKey = "exerciseRenameVersion"
    static let currentVersion = 1

    /// 第 1 版（动作库归类修正）：旧（标准动作, 变体）→ 新（标准动作, 变体）
    static let table: [ExerciseRef: ExerciseRef] = [
        ExerciseRef(base: "毛巾划船", variant: "仰卧屈膝"): ExerciseRef(base: "仰卧地板划船", variant: nil),
        ExerciseRef(base: "毛巾划船", variant: "超人"): ExerciseRef(base: "俯卧毛巾下拉", variant: nil),
        ExerciseRef(base: "壶铃单臂划船", variant: "开肘后束"): ExerciseRef(base: "后束划船", variant: "壶铃单臂"),
        ExerciseRef(base: "器械直臂下拉", variant: "悍马机"): ExerciseRef(base: "器械下拉", variant: "悍马大剪刀"),
        ExerciseRef(base: "毛巾划船", variant: "滑地下拉"): ExerciseRef(base: "地面滑行下拉", variant: nil),
        ExerciseRef(base: "辅助引体向上", variant: "坐姿等长"): ExerciseRef(base: "坐姿等长引体", variant: nil),
        ExerciseRef(base: "平板支撑", variant: "交替上下"): ExerciseRef(base: "平板上下撑", variant: nil),
        ExerciseRef(base: "熊爬", variant: "原地保持"): ExerciseRef(base: "平板支撑", variant: "熊式"),
        ExerciseRef(base: "悍马机划船", variant: "单臂支撑俯身"): ExerciseRef(base: "悍马俯身划船", variant: "单臂支撑"),
        ExerciseRef(base: "悍马机划船", variant: "俯身"): ExerciseRef(base: "悍马俯身划船", variant: nil),
        ExerciseRef(base: "悍马机划船", variant: "支撑俯身"): ExerciseRef(base: "悍马俯身划船", variant: "支撑"),
        ExerciseRef(base: "俯身哑铃划船", variant: "旋转"): ExerciseRef(base: "旋转划船", variant: nil),
        ExerciseRef(base: "俯身壶铃划船", variant: "交替转体"): ExerciseRef(base: "旋转划船", variant: "壶铃交替"),
        ExerciseRef(base: "绳索俯身划船", variant: "站姿旋转"): ExerciseRef(base: "旋转划船", variant: "绳索"),
        ExerciseRef(base: "弹力带划船", variant: "单臂扭转"): ExerciseRef(base: "旋转划船", variant: "弹力带坐姿"),
        ExerciseRef(base: "T杠划船", variant: "俯卧支撑"): ExerciseRef(base: "海豹划船", variant: "T杠"),
        ExerciseRef(base: "背部拉伸", variant: "过顶"): ExerciseRef(base: "肩臂拉伸", variant: "反向过顶"),
        ExerciseRef(base: "仰卧屈臂上拉", variant: "壶铃臀桥"): ExerciseRef(base: "臀桥直臂上拉", variant: nil),
        ExerciseRef(base: "引体向上", variant: "弹跳"): ExerciseRef(base: "辅助引体向上", variant: "跳跃"),
        ExerciseRef(base: "站姿提膝", variant: "交替"): ExerciseRef(base: "仰卧举腿", variant: "交替"),
        ExerciseRef(base: "手枪深蹲", variant: "弹力带"): ExerciseRef(base: "保加利亚分腿蹲", variant: "弹力带"),
        ExerciseRef(base: "前蹲", variant: "双壶铃接提踵"): ExerciseRef(base: "前蹲接提踵", variant: nil),
        ExerciseRef(base: "雪橇推", variant: "坐姿后推"): ExerciseRef(base: "坐姿雪橇蹬推", variant: nil),
        ExerciseRef(base: "自重弓步", variant: "接踢腿"): ExerciseRef(base: "弓步踢腿", variant: nil),
        ExerciseRef(base: "自重弓步", variant: "后撤接踢腿"): ExerciseRef(base: "弓步踢腿", variant: "后撤"),
        ExerciseRef(base: "弹力带侧向走", variant: "鸭步前行"): ExerciseRef(base: "怪兽走", variant: nil),
        ExerciseRef(base: "坐姿提踵", variant: "版本2"): ExerciseRef(base: "提踵", variant: "坐姿腿举机"),
        ExerciseRef(base: "坐姿提踵", variant: "深蹲机"): ExerciseRef(base: "提踵", variant: "坐姿腿举机"),
        ExerciseRef(base: "自重弓步", variant: "滑地后撤"): ExerciseRef(base: "毛巾腿弯举", variant: "滑盘"),
        ExerciseRef(base: "自重深蹲", variant: "接高抬腿"): ExerciseRef(base: "深蹲提膝", variant: nil),
        ExerciseRef(base: "驴踢腿", variant: "弹力带站姿"): ExerciseRef(base: "绳索后踢腿", variant: "弹力带"),
        ExerciseRef(base: "坐姿腿弯举", variant: "单腿"): ExerciseRef(base: "站姿腿弯举", variant: nil),
        ExerciseRef(base: "俯卧腿弯举", variant: "弹力带站姿"): ExerciseRef(base: "站姿腿弯举", variant: "弹力带"),
        ExerciseRef(base: "腿举", variant: "版本2"): ExerciseRef(base: "腿举", variant: "坐姿水平"),
        ExerciseRef(base: "哈克深蹲", variant: "坐姿器械"): ExerciseRef(base: "腿举", variant: "坐姿水平"),
        ExerciseRef(base: "腿举", variant: "连动仰卧版本2"): ExerciseRef(base: "腿举", variant: "连动仰卧"),
        ExerciseRef(base: "哈克深蹲", variant: "仰卧"): ExerciseRef(base: "腿举", variant: "垂直"),
        ExerciseRef(base: "登阶", variant: "跳跃"): ExerciseRef(base: "跳跃登阶", variant: nil),
        ExerciseRef(base: "仰卧开合", variant: "蝴蝶"): ExerciseRef(base: "仰卧蝴蝶开合", variant: nil),
        ExerciseRef(base: "哑铃体侧屈", variant: "徒手屈臂"): ExerciseRef(base: "体侧拉伸", variant: "站姿屈臂"),
        ExerciseRef(base: "侧平板支撑", variant: "髋外展"): ExerciseRef(base: "侧平板抬腿", variant: nil),
        ExerciseRef(base: "弓步蹲", variant: "原地分腿"): ExerciseRef(base: "保加利亚分腿蹲", variant: "自重"),
        ExerciseRef(base: "反向挺身", variant: "青蛙式"): ExerciseRef(base: "内收肌拉伸", variant: "青蛙后摇"),
        ExerciseRef(base: "器械后踢", variant: "挂片后摆"): ExerciseRef(base: "反向挺身", variant: "器械"),
        ExerciseRef(base: "器械后踢", variant: "史密斯青蛙蹬"): ExerciseRef(base: "史密斯青蛙后蹬", variant: nil),
        ExerciseRef(base: "平板支撑", variant: "触脚尖"): ExerciseRef(base: "平板触脚尖", variant: nil),
        ExerciseRef(base: "自重深蹲", variant: "接侧踢"): ExerciseRef(base: "深蹲侧踢", variant: nil),
        ExerciseRef(base: "相扑硬拉", variant: "双壶铃高拉"): ExerciseRef(base: "相扑高拉", variant: "双壶铃"),
        ExerciseRef(base: "驴踢腿", variant: "弹力带跪姿"): ExerciseRef(base: "绳索后踢腿", variant: "弹力带"),
        ExerciseRef(base: "驴踢腿", variant: "弹力带俯身"): ExerciseRef(base: "绳索后踢腿", variant: "弹力带俯身"),
        ExerciseRef(base: "高翻", variant: "哑铃"): ExerciseRef(base: "翻举", variant: nil),
        ExerciseRef(base: "腹部拉伸", variant: "动态天鹅"): ExerciseRef(base: "臀部拉伸", variant: "动态天鹅"),
        ExerciseRef(base: "驴踢腿", variant: "站姿"): ExerciseRef(base: "驴踢腿", variant: nil),
        ExerciseRef(base: "跪姿俯卧撑", variant: "旋转"): ExerciseRef(base: "T字俯卧撑", variant: nil),
        ExerciseRef(base: "吊环俯卧撑", variant: "转侧平板"): ExerciseRef(base: "T字俯卧撑", variant: "吊环"),
        ExerciseRef(base: "器械三头伸展", variant: "过顶"): ExerciseRef(base: "三头臂屈伸", variant: "器械"),
        ExerciseRef(base: "深度俯卧撑", variant: "台阶"): ExerciseRef(base: "俯卧撑", variant: "交替上台阶"),
        ExerciseRef(base: "跪姿俯卧撑", variant: "划船"): ExerciseRef(base: "俯卧撑划船", variant: "跪姿"),
        ExerciseRef(base: "仰卧臂屈伸", variant: "哑铃单臂"): ExerciseRef(base: "俯身臂屈伸", variant: "单臂"),
        ExerciseRef(base: "平板臂屈伸", variant: "高难度"): ExerciseRef(base: "凳上臂屈伸", variant: "抬脚"),
        ExerciseRef(base: "三头臂屈伸", variant: "弹力带单臂"): ExerciseRef(base: "单臂侧向臂屈伸", variant: nil),
        ExerciseRef(base: "器械弯举", variant: "正握牧师凳"): ExerciseRef(base: "反握弯举", variant: "器械牧师凳"),
        ExerciseRef(base: "眼镜蛇俯卧撑", variant: "派克转"): ExerciseRef(base: "眼镜蛇俯卧撑", variant: nil),
        ExerciseRef(base: "哑铃卧推", variant: "窄距"): ExerciseRef(base: "窄距卧推", variant: "哑铃"),
        ExerciseRef(base: "史密斯卧推", variant: "V把"): ExerciseRef(base: "窄距卧推", variant: "史密斯V把"),
        ExerciseRef(base: "YTW 上举", variant: "吊环Y字"): ExerciseRef(base: "TRX Y字上举", variant: nil),
        ExerciseRef(base: "反向划船", variant: "椅间反手弯举"): ExerciseRef(base: "TRX 二头弯举", variant: "椅间屈膝"),
        ExerciseRef(base: "前平举", variant: "吊环"): ExerciseRef(base: "TRX 前平举", variant: nil),
        ExerciseRef(base: "后束划船", variant: "吊环单臂"): ExerciseRef(base: "TRX 后束划船", variant: "单臂"),
        ExerciseRef(base: "后束划船", variant: "吊环"): ExerciseRef(base: "TRX 后束划船", variant: nil),
        ExerciseRef(base: "面拉", variant: "TRX"): ExerciseRef(base: "TRX 面拉", variant: nil),
        ExerciseRef(base: "面拉", variant: "吊环"): ExerciseRef(base: "TRX 面拉", variant: "吊环"),
        ExerciseRef(base: "上斜哑铃弯举", variant: "版本2"): ExerciseRef(base: "上斜哑铃弯举", variant: nil),
        ExerciseRef(base: "YTW 上举", variant: "俯卧环绕"): ExerciseRef(base: "俯卧绕臂", variant: nil),
        ExerciseRef(base: "侧平举", variant: "上斜俯身"): ExerciseRef(base: "俯身飞鸟", variant: "上斜俯卧"),
        ExerciseRef(base: "壶铃推举", variant: "借力推"): ExerciseRef(base: "借力推举", variant: nil),
        ExerciseRef(base: "侧平举", variant: "十字"): ExerciseRef(base: "十字伸展", variant: nil),
        ExerciseRef(base: "推举", variant: "EZ杆反重力"): ExerciseRef(base: "反重力推举", variant: nil),
        ExerciseRef(base: "壶铃推举", variant: "俯身前伸"): ExerciseRef(base: "反重力推举", variant: "壶铃俯身"),
        ExerciseRef(base: "器械弯举", variant: "牧师凳版本2"): ExerciseRef(base: "器械弯举", variant: "牧师凳"),
        ExerciseRef(base: "哑铃推举", variant: "弯举上推"): ExerciseRef(base: "弯举推举", variant: nil),
        ExerciseRef(base: "侧平举", variant: "徒手旋腕"): ExerciseRef(base: "徒手旋腕侧平举", variant: nil),
        ExerciseRef(base: "绕头旋转", variant: "杠铃片"): ExerciseRef(base: "杠铃片方向盘", variant: nil),
        ExerciseRef(base: "侧平举", variant: "毛巾"): ExerciseRef(base: "毛巾侧平举", variant: nil),
        ExerciseRef(base: "侧平举", variant: "毛巾高难度"): ExerciseRef(base: "毛巾侧平举", variant: "高难度"),
        ExerciseRef(base: "手臂画圈", variant: "甩臂"): ExerciseRef(base: "甩臂", variant: nil),
        ExerciseRef(base: "YTW 上举", variant: "绳索Y字"): ExerciseRef(base: "绳索侧平举", variant: "Y字"),
        ExerciseRef(base: "肩外旋", variant: "侧卧"): ExerciseRef(base: "肩外旋", variant: "站姿"),
        ExerciseRef(base: "后束划船", variant: "杠铃上举"): ExerciseRef(base: "背后杠铃上举", variant: nil),
        ExerciseRef(base: "牧师凳弯举", variant: "哑铃锤式"): ExerciseRef(base: "锤式弯举", variant: "牧师凳"),
        ExerciseRef(base: "上斜哑铃弯举", variant: "锤式"): ExerciseRef(base: "锤式弯举", variant: "上斜"),
        ExerciseRef(base: "蜘蛛弯举", variant: "锤式"): ExerciseRef(base: "锤式弯举", variant: "俯卧上斜"),
        ExerciseRef(base: "弹力带弯举", variant: "锤式"): ExerciseRef(base: "锤式弯举", variant: "弹力带"),
        ExerciseRef(base: "腕弯举", variant: "锤式"): ExerciseRef(base: "锤式腕弯举", variant: nil),
        ExerciseRef(base: "侧平板支撑", variant: "肘碰膝"): ExerciseRef(base: "侧平板卷腹", variant: nil),
        ExerciseRef(base: "侧平板支撑", variant: "抬腿"): ExerciseRef(base: "侧平板抬腿", variant: nil),
        ExerciseRef(base: "反向平板支撑", variant: "交叉腿"): ExerciseRef(base: "剪刀腿", variant: "坐姿撑地"),
        ExerciseRef(base: "单腿臀桥", variant: "直腿保持"): ExerciseRef(base: "单腿臀桥保持", variant: nil),
        ExerciseRef(base: "仰卧举腿", variant: "直腿举髋"): ExerciseRef(base: "反向卷腹", variant: "直腿"),
        ExerciseRef(base: "仰卧举腿", variant: "举髋"): ExerciseRef(base: "反向卷腹", variant: "直腿"),
        ExerciseRef(base: "卷腹", variant: "吊环"): ExerciseRef(base: "反向卷腹", variant: "吊环"),
        ExerciseRef(base: "悬垂举腿", variant: "吊环屈体"): ExerciseRef(base: "吊环屈体", variant: nil),
        ExerciseRef(base: "器械卷腹", variant: "侧向"): ExerciseRef(base: "哑铃体侧屈", variant: "器械"),
        ExerciseRef(base: "平板支撑", variant: "开合跳"): ExerciseRef(base: "平板开合跳", variant: nil),
        ExerciseRef(base: "悬垂举腿", variant: "器械"): ExerciseRef(base: "悬垂举腿", variant: "双杠"),
        ExerciseRef(base: "雨刷器", variant: "转体抬腿"): ExerciseRef(base: "悬垂举腿", variant: "双杠转体"),
        ExerciseRef(base: "相扑硬拉", variant: "壶铃高拉"): ExerciseRef(base: "相扑高拉", variant: nil),
        ExerciseRef(base: "绳索转体", variant: "版本2"): ExerciseRef(base: "绳索转体", variant: "高位下劈"),
        ExerciseRef(base: "侧卷腹", variant: "45度"): ExerciseRef(base: "罗马椅侧屈", variant: nil),
        ExerciseRef(base: "器械卷腹", variant: "摆动"): ExerciseRef(base: "腹肌过山车", variant: "杠杆式"),
        ExerciseRef(base: "反向平板支撑", variant: "蟹式触足"): ExerciseRef(base: "蟹式触足", variant: nil),
        ExerciseRef(base: "平板支撑", variant: "扭转"): ExerciseRef(base: "转体平板支撑", variant: nil),
        ExerciseRef(base: "臀桥", variant: "脊柱逐节"): ExerciseRef(base: "转体平板支撑", variant: "肘撑滚动"),
        ExerciseRef(base: "农夫行走", variant: "过头壶铃"): ExerciseRef(base: "过头负重行走", variant: nil),
        ExerciseRef(base: "高翻", variant: "双壶铃推举"): ExerciseRef(base: "高翻推举", variant: nil),
        ExerciseRef(base: "高翻", variant: "壶铃单臂推举"): ExerciseRef(base: "高翻推举", variant: "单臂"),
        ExerciseRef(base: "肩臂拉伸", variant: "过头三头"): ExerciseRef(base: "三头肌拉伸", variant: nil),
        ExerciseRef(base: "肩臂拉伸", variant: "背后正反手"): ExerciseRef(base: "三头肌拉伸", variant: "背后扣手"),
        ExerciseRef(base: "背部拉伸", variant: "铁十字"): ExerciseRef(base: "仰卧转体拉伸", variant: nil),
        ExerciseRef(base: "背部拉伸", variant: "坐姿下背"): ExerciseRef(base: "体侧拉伸", variant: "坐姿"),
        ExerciseRef(base: "背部拉伸", variant: "站姿上举扭转"): ExerciseRef(base: "体侧拉伸", variant: "站姿上举"),
        ExerciseRef(base: "腘绳肌拉伸", variant: "体前屈动态"): ExerciseRef(base: "动态体前屈", variant: nil),
        ExerciseRef(base: "内收肌拉伸", variant: "动态侧弓步"): ExerciseRef(base: "动态侧弓步", variant: nil),
        ExerciseRef(base: "背部拉伸", variant: "坐姿俯身"): ExerciseRef(base: "坐姿体前屈", variant: nil),
        ExerciseRef(base: "背部拉伸", variant: "脊柱前屈"): ExerciseRef(base: "坐姿体前屈", variant: nil),
        ExerciseRef(base: "背部拉伸", variant: "婴儿式"): ExerciseRef(base: "婴儿式", variant: nil),
        ExerciseRef(base: "背部拉伸", variant: "悬垂"): ExerciseRef(base: "悬垂", variant: nil),
        ExerciseRef(base: "胸部拉伸", variant: "环抱后展"): ExerciseRef(base: "扩胸运动", variant: nil),
        ExerciseRef(base: "泡沫轴放松", variant: "腿交叉"): ExerciseRef(base: "泡沫轴放松", variant: "臀部"),
        ExerciseRef(base: "泡沫轴放松", variant: "全身"): ExerciseRef(base: "泡沫轴放松", variant: "胸"),
        ExerciseRef(base: "背部拉伸", variant: "坐姿猫牛"): ExerciseRef(base: "猫牛式", variant: "坐姿"),
        ExerciseRef(base: "背部拉伸", variant: "猫式"): ExerciseRef(base: "猫牛式", variant: nil),
        ExerciseRef(base: "肩胛灵活性", variant: "上回旋"): ExerciseRef(base: "绳索肩胛上回旋", variant: nil),
        ExerciseRef(base: "肩胛灵活性", variant: "下回旋"): ExerciseRef(base: "绳索肩胛下回旋", variant: nil),
        ExerciseRef(base: "肩胛灵活性", variant: "后缩"): ExerciseRef(base: "绳索肩胛后缩", variant: nil),
        ExerciseRef(base: "髋屈肌拉伸", variant: "进阶"): ExerciseRef(base: "股四头肌拉伸", variant: "俯卧弹力带"),
        ExerciseRef(base: "手臂画圈", variant: "内外旋"): ExerciseRef(base: "肩关节内外旋", variant: nil),
        ExerciseRef(base: "扩胸运动", variant: "斜凳"): ExerciseRef(base: "背部拉伸", variant: "凳上跪姿背阔肌"),
        ExerciseRef(base: "胸部拉伸", variant: "胸背"): ExerciseRef(base: "背部拉伸", variant: "扶凳俯身"),
        ExerciseRef(base: "背部拉伸", variant: "站姿扭转"): ExerciseRef(base: "胸椎旋转", variant: "站姿"),
        ExerciseRef(base: "背部拉伸", variant: "跪姿扭转"): ExerciseRef(base: "胸椎旋转", variant: "跪姿"),
        ExerciseRef(base: "腹部拉伸", variant: "站姿转体"): ExerciseRef(base: "胸椎旋转", variant: "站姿"),
        ExerciseRef(base: "髋屈肌拉伸", variant: "跑者"): ExerciseRef(base: "腘绳肌拉伸", variant: "跑者"),
        ExerciseRef(base: "股四头肌拉伸", variant: "站姿"): ExerciseRef(base: "腘绳肌拉伸", variant: "站姿抬腿"),
        ExerciseRef(base: "颈部拉伸", variant: "下巴触胸"): ExerciseRef(base: "腹部拉伸", variant: "坐姿抱头"),
        ExerciseRef(base: "髋屈肌拉伸", variant: "仰头"): ExerciseRef(base: "跪姿后仰", variant: nil),
        ExerciseRef(base: "颈部前屈", variant: "仰卧"): ExerciseRef(base: "颈部前屈", variant: nil),
        ExerciseRef(base: "颈部拉伸", variant: "环绕"): ExerciseRef(base: "颈部环绕", variant: nil),
    ]

    /// 改写一个（动作名, 变体）；不需要改返回 nil
    static func remap(name: String, variant: String?) -> ExerciseRef? {
        guard let v = variant, !v.isEmpty else { return nil }
        return table[ExerciseRef(base: ExerciseLibrary.canonicalName(name), variant: v)]
    }

    static func apply(_ e: inout SessionExercise) -> Bool {
        guard let new = remap(name: e.name, variant: e.variant) else { return false }
        e.name = new.base
        e.variant = new.variant
        return true
    }

    static func apply(_ e: inout PlanExercise) -> Bool {
        guard let new = remap(name: e.name, variant: e.variant) else { return false }
        e.name = new.base
        e.variant = new.variant
        return true
    }

    /// 启动时执行一次：改写全部训练记录和训练计划（重复执行也不会改错）
    @MainActor
    static func migrateIfNeeded(_ context: ModelContext, defaults: UserDefaults = .standard) {
        guard defaults.integer(forKey: versionKey) < currentVersion else { return }
        migrate(context)
        defaults.set(currentVersion, forKey: versionKey)
    }

    /// 返回改动的动作条数
    @MainActor @discardableResult
    static func migrate(_ context: ModelContext) -> Int {
        var changed = 0
        for s in (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? [] {
            var list = s.exercises
            var n = 0
            for i in list.indices where apply(&list[i]) { n += 1 }
            if n > 0 { s.exercises = list; changed += n }
        }
        for p in (try? context.fetch(FetchDescriptor<WorkoutPlan>())) ?? [] {
            var days = p.days
            var n = 0
            for d in days.indices {
                for i in days[d].exercises.indices where apply(&days[d].exercises[i]) { n += 1 }
            }
            if n > 0 { p.days = days; changed += n }
        }
        if changed > 0 { try? context.save() }
        return changed
    }
}
