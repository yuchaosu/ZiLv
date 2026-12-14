import Foundation

/// 使用指南的章节目录。加一章：在 `Chapters/` 里新建一个文件写 `extension TourChapter { static func xxx(_ c: Context) -> TourChapter? }`，
/// 再把它加进下面的 `registry`（顺序就是列表里的顺序）。详见同目录 README.md
extension TourChapter {
    /// 决定章节 / 步骤要不要出现的环境（没有手表不讲手表、没配置服务商不讲智能分析……）
    struct Context: Equatable {
        var watchSupported = true
        var coachConfigured = false
    }

    /// 全部章节（返回 nil 的章节在当前环境下不显示）
    static let registry: [(Context) -> TourChapter?] = [
        quickStart,
        meal,
        labelScan,
        // MARK: c1
        barcode,
        recipe,
        myFoods,
        restaurant,
        // MARK: c2
        workoutSession,
        quickWorkout,
        exerciseLibrary,
        trainingStats,
        // MARK: c3
        barPath,
        outdoor,
        // MARK: c5
        bodyData,
        cycle,
        healthNotify,
        calendarStats,
        dataSettings,
        widgetsWatch,
        // MARK: c4
        aiFeatures,
        dietModes,
        // MARK: groups
        exerciseGroups,
        // MARK: end groups
        // MARK: c6
        rollingPlan,
    ]

    static func all(_ c: Context) -> [TourChapter] { registry.compactMap { $0(c) } }
    static func chapter(_ id: String, _ c: Context) -> TourChapter? { all(c).first { $0.id == id } }
    /// 所有可能出现的章节 id（重置用）
    static var allIDs: [String] {
        all(Context(watchSupported: true, coachConfigured: true)).map(\.id)
    }

    /// 第一次使用时「开始引导」走的那一章
    static let quickStartID = "quickStart"

    /// 指南内容各版本新增、看过旧版本的人升级后要问一次的章节
    static func whatsNew(_ versions: [Int]) -> [String] {
        // 版本 2：引导气泡替换了分页介绍，看过旧介绍的人也走一遍快速上手
        versions.contains(2) ? [quickStartID] : []
    }

    /// 标签名（「先点「饮食」」）
    static let tabNames = ["首页", "日历", "饮食", "训练", "我的"]

    // MARK: 通用的页面和请求

    /// 引导自己弹出的示例页（教怎么关闭弹出的页面）
    static let demoSheetScreen = "tourDemo"
    static let openDemoSheet: TourAction = "tour.openDemoSheet"
    static func switchTab(_ i: Int) -> TourAction { TourAction("tour.switchTab.\(i)") }

    /// 训练页「训练工具」（动作库、户外、轨迹分析、动作组、个人纪录、部位统计都在里面）
    static let toolsScreen = "trainingTools"
    /// 各章走进训练工具的那一步
    static let toolsStep = "tools"
}
