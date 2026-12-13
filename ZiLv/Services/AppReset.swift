import Foundation
import SwiftData
import Observation
import UIKit
import UserNotifications
import WidgetKit
import BackgroundTasks
import os

/// App 数据库里的全部模型。新增 @Model 时加在这里：数据库和「初始化」都按这份清单（有测试检查是否漏掉）
enum AppSchema {
    static let models: [any PersistentModel.Type] = [
        UserProfile.self, FoodEntry.self, WorkoutRecord.self, WeightRecord.self, WorkoutPlan.self,
        CustomFood.self, Recipe.self, RecipeBatch.self, CustomExercise.self, WorkoutSession.self,
        BarPathSession.self, PeriodDay.self, OutdoorRoute.self, BodyMeasurement.self, ExerciseGroup.self,
        BuiltInFoodPhoto.self,
    ]
    static var schema: Schema { Schema(models) }
}

/// 存密钥的地方（真机用钥匙串；测试里换成内存实现）
protocol SecretStore {
    func removeAll()
}

struct KeychainSecretStore: SecretStore {
    func removeAll() { KeychainStore.removeAll() }
}

/// 「初始化紫律」：删除 App 在本机保存的全部数据，回到刚安装时的状态。
/// 不动「健康」App 里的数据；系统权限（健康、定位、相机、照片、通知、运动与健身）App 无法自行撤销，由用户在设置里关闭。
enum AppReset {
    nonisolated private static let log = Logger(subsystem: "com.ycsu.ZiLv", category: "AppReset")

    // MARK: 二次确认

    /// 第二步要输入的文字
    static let confirmPhrase = "初始化"

    /// 输入和确认文字一致（忽略首尾空格）才能点「确定删除全部数据」
    static func confirmationMatches(_ input: String) -> Bool {
        input.trimmingCharacters(in: .whitespacesAndNewlines) == confirmPhrase
    }

    /// 现在不能初始化的原因（nil = 可以）
    static func blocker(activeWorkouts: Int, phoneLiveWorkout: Bool, busy: Set<String>,
                        watchLive: Bool, tutorialActive: Bool) -> String? {
        if tutorialActive { return "正在进行使用指南，结束引导后才能初始化。" }
        if activeWorkouts > 0 || phoneLiveWorkout || busy.contains("session") {
            return "有正在进行的训练，结束或放弃后才能初始化。"
        }
        if busy.contains("outdoorSession") { return "正在户外记录，结束后才能初始化。" }
        if watchLive { return "手表上有正在进行的训练，结束后才能初始化。" }
        return nil
    }

    // MARK: 记录

    /// 删除数据库里每一种模型的全部记录，返回删除的条数
    @MainActor
    @discardableResult
    static func deleteAllRecords(_ context: ModelContext, models: [any PersistentModel.Type] = AppSchema.models) throws -> Int {
        var n = 0
        for m in models { n += try deleteAll(m, in: context) }
        try context.save()
        return n
    }

    @MainActor
    private static func deleteAll<T: PersistentModel>(_ type: T.Type, in context: ModelContext) throws -> Int {
        // 一条条删除（级联关系由 SwiftData 处理；已被级联删除的跳过）
        let all = try context.fetch(FetchDescriptor<T>()).filter { !$0.isDeleted }
        for o in all { context.delete(o) }
        return all.count
    }

    // MARK: 设置与偏好

    /// 清空一个 UserDefaults 域（App 自己的设置或 App Group 共享设置）
    static func clearDefaults(_ d: UserDefaults, domain: String) {
        d.removePersistentDomain(forName: domain)
        d.synchronize()
    }

    /// 清空后补回「只执行一次」的迁移标记（新数据本来就是新格式，不需要再迁移）
    static func restoreLaunchMarkers(_ d: UserDefaults) {
        d.set(ExerciseRenames.currentVersion, forKey: ExerciseRenames.versionKey)
        WeightUnit.migrateIfNeeded(d)
    }

    // MARK: 文件

    /// 要清空的目录：只删第一层里不在保留名单上的项目
    struct FileTarget {
        var directory: URL
        var keepNames: Set<String> = []
        var keepPrefixes: [String] = []

        func keeps(_ name: String) -> Bool {
            keepNames.contains(name) || keepPrefixes.contains { name.hasPrefix($0) }
        }
    }

    /// 删除各目录里 App 自己的文件，返回删除的项目数
    @discardableResult
    static func clearFiles(_ targets: [FileTarget], fileManager fm: FileManager = .default) -> Int {
        var n = 0
        for t in targets {
            guard let items = try? fm.contentsOfDirectory(at: t.directory, includingPropertiesForKeys: nil,
                                                          options: []) else { continue }
            for url in items where !t.keeps(url.lastPathComponent) {
                do { try fm.removeItem(at: url); n += 1 } catch {
                    log.error("删除失败 \(url.lastPathComponent, privacy: .public)：\(error.localizedDescription, privacy: .public)")
                }
            }
        }
        return n
    }

    /// App 沙盒和 App Group 容器里要清空的位置。
    /// 保留：正在使用的数据库文件（记录已逐条删除）、设置文件（用 UserDefaults 清空，直接删文件会被缓存写回）、系统自己的目录
    static func appFileTargets(bundleID: String = Bundle.main.bundleIdentifier ?? "com.ycsu.ZiLv",
                               groupContainer: URL? = FileManager.default.containerURL(
                                   forSecurityApplicationGroupIdentifier: TodaySnapshot.appGroup)) -> [FileTarget] {
        let library = URL.libraryDirectory
        var t: [FileTarget] = [
            FileTarget(directory: .documentsDirectory),
            FileTarget(directory: .temporaryDirectory),
            // 轨迹分析视频在 Documents；体态照片、AI 记忆、待恢复的备份在 Application Support
            FileTarget(directory: .applicationSupportDirectory, keepPrefixes: ["default.store", ".default_SUPPORT", "com.apple"]),
            // 离线地图、浏览地图缓存；系统的网络缓存用 URLCache 清
            FileTarget(directory: .cachesDirectory, keepPrefixes: ["com.apple", bundleID]),
            FileTarget(directory: library, keepNames: ["Preferences", "Caches", "Application Support", "SplashBoard",
                                                        "Saved Application State", "HTTPStorages"],
                       keepPrefixes: ["com.apple"]),
        ]
        if let g = groupContainer {
            t.append(FileTarget(directory: g, keepNames: ["Library"]))
            t.append(FileTarget(directory: g.appending(path: "Library"), keepNames: ["Preferences"]))
        }
        return t
    }

    // MARK: 整体执行

    /// 真正执行初始化（App 内只从 AppResetCenter 调用）
    @MainActor
    static func perform(context: ModelContext, secrets: SecretStore = KeychainSecretStore()) async {
        // 1. 停止和「健康」的连接、通知、后台任务、锁屏实时活动、手表
        await HealthKitManager.shared.resetForAppReset()
        CycleHealthSync.shared.resetForAppReset()
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
        try? await center.setBadgeCount(0)
        BGTaskScheduler.shared.cancelAllTaskRequests()
        LiveActivityManager.endOrphans(trainingInProgress: false)
        WatchSync.shared.resetForAppReset()

        // 2. 全部记录
        do { try deleteAllRecords(context) } catch { log.error("删除记录失败：\(error.localizedDescription, privacy: .public)") }

        // 3. 文件和缓存
        let removed = clearFiles(appFileTargets())
        URLCache.shared.removeAllCachedResponses()
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        MapTileStore.shared.prepareDirectories()

        // 4. 设置与偏好（App 自己的 + 和手表 / 小组件共享的）
        if let id = Bundle.main.bundleIdentifier { clearDefaults(.standard, domain: id) }
        if let g = UserDefaults(suiteName: TodaySnapshot.appGroup) { clearDefaults(g, domain: TodaySnapshot.appGroup) }
        restoreLaunchMarkers(.standard)

        // 5. AI 接口密钥
        secrets.removeAll()

        // 6. 内存里的状态
        CoachStore.shared.resetAll()
        FoodPhotoIndex.shared.clear()
        TutorialCenter.shared.resetForAppReset()
        WidgetCenter.shared.reloadAllTimelines()
        log.info("初始化完成，删除文件 \(removed)")
    }
}

/// 初始化的进行状态：根视图据此显示「正在初始化」→「还需要你手动关闭的权限」→ 首次使用
@MainActor
@Observable
final class AppResetCenter {
    static let shared = AppResetCenter()

    enum Phase: Equatable { case idle, resetting, done }
    private(set) var phase: Phase = .idle

    /// 用户最终确认：根视图先换成进度页（收起所有引用旧记录的页面），再执行
    func start() {
        guard phase == .idle, !TutorialCenter.isActive else { return }
        phase = .resetting
    }

    func run(context: ModelContext) async {
        guard phase == .resetting else { return }
        // 等弹出页收起、旧页面销毁后再删除记录
        try? await Task.sleep(for: .milliseconds(500))
        await AppReset.perform(context: context)
        phase = .done
    }

    /// 看完权限说明：进入首次使用（引导建资料）
    func finish() { phase = .idle }
}
