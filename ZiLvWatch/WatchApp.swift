import SwiftUI
import WatchKit
import HealthKit

@main
struct ZiLvWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchAppDelegate

    init() { WeightUnit.migrateIfNeeded() }

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .tint(.brand)
                .task {
                    PhoneConnector.shared.activate()
                    await WatchStore.shared.recoverIfNeeded()
                    #if DEBUG
                    WatchStore.shared.openDebugScreen()
                    await WatchStore.shared.sendSyncTestIfRequested()
                    #endif
                }
        }
    }
}

final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    /// App 在训练中被系统终止后重新启动：接回训练会话
    func handleActiveWorkoutRecovery() {
        Task { @MainActor in await WatchStore.shared.recoverIfNeeded() }
    }

    /// iPhone 上开始训练时用 HKHealthStore.startWatchApp 启动了手表：马上开始体能训练会话，
    /// 测量心率和活动能量（训练的 uid 随后通过 iPhone 的训练状态绑定）
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        let raw = workoutConfiguration.activityType.rawValue
        let indoor = workoutConfiguration.locationType != .outdoor
        Task { @MainActor in
            PhoneConnector.shared.activate()
            WatchStore.shared.handleWorkoutLaunch(activityRaw: raw, indoor: indoor)
        }
    }
}

/// 手表只有训练模式：选计划日 → 训练 → 总结
struct WatchRootView: View {
    private let store = WatchStore.shared

    var body: some View {
        if let summary = store.summary {
            WorkoutSummaryView(summary: summary,
                               plan: (store.plan?.days.flatMap(\.exercises) ?? []) + (store.plan?.today?.exercises ?? [])) { store.summary = nil }
        } else if let o = store.outdoorSummary {
            WatchOutdoorSummaryView(result: o) { store.outdoorSummary = nil }
        } else if let s = store.outdoor {
            if !s.started {
                WatchCardioPrepareView(store: store, session: s)
            } else if s.stopped {
                WatchCardioFinishView(store: store, session: s)
            } else {
                WatchOutdoorView(store: store, session: s)
            }
        } else if let p = store.phoneOutdoor, let o = p.outdoor {
            WatchPhoneOutdoorView(store: store, state: p, outdoor: o)
        } else if store.training != nil {
            TrainingView(store: store)
        } else {
            NavigationStack { PlanListView(store: store) }
        }
    }
}

extension Color {
    /// 主色「紫律紫」（手表背景始终为黑色，用偏亮的紫）
    static let brand = Color(red: 0.66, green: 0.56, blue: 1.00)
}

extension WatchSetKind {
    var color: Color {
        switch self {
        case .warmup: return .orange
        case .working: return .brand
        case .drop: return .purple
        case .failure: return .red
        }
    }
}

/// 时长格式：mm:ss 或 h:mm:ss
func watchClock(_ t: TimeInterval) -> String {
    let s = max(0, Int(t))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60)
                     : String(format: "%02d:%02d", s / 60, s % 60)
}

#if DEBUG
extension WatchStore {
    /// 调试：启动参数 `-watchScreen training|rest|summary|autoset|autosetControls` 直接进入对应界面（配合 `-watchSamplePlan YES`）
    func openDebugScreen() {
        guard let screen = UserDefaults.standard.string(forKey: "watchScreen"),
              let day = plan?.days.first(where: { !$0.isRest && !$0.exercises.isEmpty }) else { return }
        switch screen {
        case "training", "rest":
            start(day: day)
            toggleCurrentSet()
            if screen == "rest" { startRest(90) } else { skipRest() }
        case "autoset", "autosetControls":
            // 自动记组：模拟检测到比计划多 2 次的一组，显示撤销 / 调整横幅
            start(day: day)
            if let name = training?.exercises.first?.name { setAutoSet(true, for: name) }
            if screen == "autoset" {
                let planned = training?.exercises.first?.sets.first?.reps ?? 8
                let reps = (0..<(planned + 2)).map { AutoSetRep(t: Double($0) * 3, rom: 0.4, duration: 0.8) }
                handleAutoSet(AutoSetEvent(reps: reps), requireMonitor: false)
            }
        case "summary":
            let ex = day.exercises.prefix(2).map { e in
                WatchFinishedExercise(name: e.name, recordType: e.recordType, restSeconds: e.restSeconds,
                                      sets: (0..<3).map { _ in WatchSetDTO(weight: 60, reps: 8, done: true) })
            }
            summary = WatchFinishedSession(uid: UUID().uuidString, title: day.title, planWeekdayIndex: day.weekdayIndex,
                                           startedAt: .now.addingTimeInterval(-52 * 60), endedAt: .now,
                                           exercises: Array(ex), healthWorkoutUUID: nil, activeEnergyKcal: 312,
                                           averageHeartRate: 128)
        default:
            break
        }
    }

    /// 调试：启动参数 `-watchSendTest YES`。等收到 iPhone 同步来的计划后，
    /// 用计划第一天的动作生成一条已完成训练，走正式的 PhoneConnector.send 传回 iPhone（测试双向同步）
    func sendSyncTestIfRequested() async {
        guard UserDefaults.standard.bool(forKey: "watchSendTest") else { return }
        for _ in 0..<60 where plan == nil { try? await Task.sleep(for: .milliseconds(500)) }
        guard let day = plan?.days.first(where: { !$0.isRest && !$0.exercises.isEmpty }) else { return }
        let ex = day.exercises.prefix(2).map { e in
            WatchFinishedExercise(name: e.name, recordType: e.recordType, restSeconds: e.restSeconds,
                                  sets: (0..<3).map { _ in WatchSetDTO(weight: 50, reps: 8, done: true) })
        }
        let f = WatchFinishedSession(uid: "watch-sync-test-\(Int(Date.now.timeIntervalSince1970))", title: day.title,
                                     planWeekdayIndex: day.weekdayIndex,
                                     startedAt: .now.addingTimeInterval(-40 * 60), endedAt: .now,
                                     exercises: Array(ex), healthWorkoutUUID: nil, activeEnergyKcal: 0,
                                     averageHeartRate: nil)
        PhoneConnector.shared.send(f)
        summary = f
    }
}
#endif
