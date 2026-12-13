import Foundation

/// 按动作记住的左右记录方式（训练 / 计划 / 动作组里改过就记住，下次同一动作默认用它；设置 → 训练里可以查看和恢复）。
/// 键是显示名（「卧推」「卧推 · 哑铃」），不同变体分开记
enum SideModePrefs {
    static let key = "exercise_side_modes"

    static func key(_ name: String, variant: String?) -> String {
        ExerciseRef.display(ExerciseLibrary.canonicalName(name), variant ?? ExerciseLibrary.impliedVariant(name))
    }

    static var all: [String: SideMode] {
        ((UserDefaults.standard.dictionary(forKey: key) as? [String: String]) ?? [:]).compactMapValues(SideMode.init(rawValue:))
    }

    static func get(_ name: String, variant: String?) -> SideMode? { all[key(name, variant: variant)] }

    /// 记住；与动作库默认相同时不记（列表里只留真正改过的）。nil = 恢复默认
    static func set(_ m: SideMode?, for name: String, variant: String?) {
        let k = key(name, variant: variant)
        var d = (UserDefaults.standard.dictionary(forKey: key) as? [String: String]) ?? [:]
        let def = ExerciseLibrary.named(name)?.defaultSideMode(variant: variant ?? ExerciseLibrary.impliedVariant(name))
        d[k] = m.flatMap { $0 == def ? nil : $0.rawValue }
        UserDefaults.standard.set(d, forKey: key)
    }

    /// 设置里按显示名恢复默认
    static func remove(displayKey: String) {
        var d = (UserDefaults.standard.dictionary(forKey: key) as? [String: String]) ?? [:]
        d[displayKey] = nil
        UserDefaults.standard.set(d, forKey: key)
    }
    static func set(_ m: SideMode, displayKey: String) {
        var d = (UserDefaults.standard.dictionary(forKey: key) as? [String: String]) ?? [:]
        d[displayKey] = m.rawValue
        UserDefaults.standard.set(d, forKey: key)
    }
}

/// 逐边动作左侧做完后的「换边」时间（设置 → 训练；0 = 不计时，直接换到右侧）
enum SideSwitchPrefs {
    static let key = "side_switch_seconds"
    static let options = [0, 5, 10, 15, 20, 30]
    static var seconds: Int {
        get { UserDefaults.standard.object(forKey: key) as? Int ?? SideSwitch.defaultSeconds }
        set { UserDefaults.standard.set(max(0, newValue), forKey: key) }
    }
}
