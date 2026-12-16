import Foundation
import SwiftData
import UIKit

/// 结束一场进行中的训练：训练页的「结束」和「手表上点结束、iPhone 训练页没打开」共用同一套流程
@MainActor
enum SessionFinisher {
    enum Outcome {
        /// 一组都没做：当作放弃，训练已删除
        case discarded
        /// 已保存。review = 和计划不同、要问要不要更新计划
        case saved(FinishSummary, review: PlanReview.Pending?)
    }

    /// 正在结束的训练（训练页和后台不会同时结束同一场）
    private static var inFlight: Set<String> = []

    /// 结束并保存。调用前把界面上的动作写回 session.exercises。正在结束同一场时返回 nil
    static func finish(_ session: WorkoutSession, profile: UserProfile, context: ModelContext,
                       health: HealthKitManager) async -> Outcome? {
        guard session.isActive, !inFlight.contains(session.uid) else { return nil }
        inFlight.insert(session.uid)
        defer { inFlight.remove(session.uid) }
        let live = LiveWorkoutManager.shared
        let watch = WatchWorkoutCoordinator.shared
        let exercises = session.exercises
        // 一组都没做就结束 = 放弃：手表的测量也放弃，不存「健康」
        let hasSets = exercises.contains { !$0.doneSets.isEmpty }
        PhoneSessionBridge.shared.ended(uid: session.uid, discarded: !hasSets)
        // 训练结束：锁屏实时活动和还没响的休息提醒一起收掉
        LiveActivityManager.end(id: session.uid)
        RestNotifier.schedule(at: nil)
        guard hasSets else {
            if live.isRecording(session.uid) { live.discard() }
            watch.discard(uid: session.uid)
            context.delete(session)
            return .discarded
        }
        // 数据优先级（WorkoutMeasurement）：紫律手表 > 其他设备（Apple Watch「体能训练」等）> iPhone 实时记录 > 估算
        let end = Date.now
        let watchResult = await watch.end(uid: session.uid)
        let watchMeasured = watchResult?.measured
        let coverage = watchResult.map {
            WorkoutMeasurement.coverage(sessionStart: session.startedAt, sessionEnd: end, watchStart: $0.startedAt, watchEnd: $0.endedAt)
        } ?? 0
        let external = WorkoutMeasurement.usable(watchMeasured) && coverage >= WorkoutMeasurement.minimumCoverage
            ? nil : await health.overlappingExternalWorkout(start: session.startedAt, end: end)
        let plan = WorkoutMeasurement.plan(watch: watchMeasured, watchCoverage: coverage, external: external,
                                           iPhoneLiveRecording: live.isRecording(session.uid))
        var measured = plan.measured
        switch plan.liveAction {
        case .discard: live.discard()
        case .finishAndUse: measured = await live.finish()
        case .none: break
        }
        // 心率区间（「健康」样本 + 训练中实时心率）；没有设备实测消耗时按心率估算
        let zones = await HeartRateAnalysis.zones(start: session.startedAt, end: end, uid: session.uid,
                                                  profile: profile, health: health)
        HeartRateLiveBuffer.shared.clear(uid: session.uid)
        // 距离：跑步 / 步行 / 骑行 / 游泳没填距离的组，从「健康」取这段时间的距离（紫律手表已测到距离的不再取）
        if (measured?.distanceM ?? 0) <= 0 {
            var ex = session.exercises
            if await HealthDistance.fill(&ex, sessionStart: session.startedAt, sessionEnd: end, provider: health) {
                session.exercises = ex
            }
        }
        session.endedAt = end
        // 先问更新计划（再由首页按更新后的计划判断滚动计划算不算完成）
        let review = PlanReview.pending(session, plan: PlanLibrary.active(in: context))
        let sessions = (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? []
        let result = SessionStore.finish(session, profile: profile, sessions: sessions, context: context, health: health,
                                         measured: measured, linkHealthWorkoutID: plan.linkHealthWorkoutID, zones: zones,
                                         heartRateKcal: HeartRateAnalysis.energyFallback(zones, measured: measured != nil,
                                                                                         body: profile.body))
        watch.clear(uid: session.uid)
        // 手表 / Apple Watch 的距离同步到 iPhone 要一会儿：现在没取到的，过一会儿再补一次
        if (measured?.distanceM ?? 0) <= 0, SessionStore.needsHealthDistance(session) {
            SessionStore.backfillDistanceSoon(sessionUID: session.uid, context: context, provider: health, delays: [.seconds(90)])
        }
        // 手表下次训练也带出这次的成绩
        WatchSync.shared.pushPlan(context: context)
        return .saved(result, review: review)
    }

    /// 手表上点了结束、iPhone 训练页没打开：在后台结束并保存。
    /// 汇总不弹（记录在训练列表里）；和计划不同时由首页卡片问要不要更新计划
    static func finishInBackground(_ session: WorkoutSession, context: ModelContext) {
        guard let profile = (try? context.fetch(FetchDescriptor<UserProfile>()))?.first else { return }
        // 在后台被唤起时多要一点时间（等手表结果、查「健康」要几秒）
        var task = UIBackgroundTaskIdentifier.invalid
        task = UIApplication.shared.beginBackgroundTask(withName: "finishSession") {
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        Task {
            _ = await finish(session, profile: profile, context: context, health: HealthKitManager.shared)
            try? context.save()
            if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
        }
    }
}
