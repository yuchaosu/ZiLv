import Foundation
import SwiftData

/// 训练结束后问「本次和计划不同，要更新计划吗？」：找计划里那一天、算差异、写回 / 记下已处理。
/// 手机上结束训练时在完成汇总上弹；手表结束的训练同步过来后，首页出一张卡片，点开是同一个弹窗
@MainActor
enum PlanReview {
    struct Pending: Identifiable {
        var id: String { session.uid }
        let session: WorkoutSession
        let plan: WorkoutPlan
        let day: PlanDay
        let items: [PlanDiffItem]
    }

    /// 这次训练要不要问：按计划开始（能找到计划里那一天）、已结束、没处理过、不是随时练 / 减量周，且有差异
    static func pending(_ s: WorkoutSession, plan: WorkoutPlan?) -> Pending? {
        guard let plan, s.planDiffHandled != true, !s.isQuick, !s.isActive,
              let id = s.planDayID, let day = plan.days.first(where: { $0.id.uuidString == id }), !day.isRest,
              // 减量周的重量本来就比计划轻，不问
              !WorkoutTitles.splitDeload(s.title).deload else { return nil }
        let items = PlanDiff.compute(plan: day, session: s.exercises)
        return items.isEmpty ? nil : Pending(session: s, plan: plan, day: day, items: items)
    }

    /// 首页卡片：最近一次结束的按计划训练还没处理、和计划不同（只看最近一次，更早的不再问）
    static func latestPending(sessions: [WorkoutSession], plan: WorkoutPlan?) -> Pending? {
        guard let last = sessions.filter({ !$0.isActive && $0.planDayID != nil && !$0.isQuick })
            .max(by: { $0.startedAt < $1.startedAt }) else { return nil }
        return pending(last, plan: plan)
    }

    /// 处理：勾选的差异写回计划那一天（没勾选 = 不更新，只这一次），记下已处理
    static func resolve(_ p: Pending, selected: Set<String>, context: ModelContext) {
        if !selected.isEmpty, let cur = p.plan.days.first(where: { $0.id == p.day.id }) {
            // 按当前的这一天写回（弹窗期间计划可能被改过；差异按 id 定位）
            p.plan.update(PlanDiff.apply(p.items, selected: selected, to: cur), context: context)
        }
        p.session.planDiffHandled = true
        try? context.save()
    }

    /// 手表结束的训练：按手表带来的计划日 id（旧版手表只有星期几）找到计划里那一天
    static func planDayID(_ f: WatchFinishedSession, plan: WorkoutPlan?) -> String? {
        guard f.isQuick != true, let plan else { return nil }
        if let id = f.planDayID, plan.days.contains(where: { $0.id.uuidString == id }) { return id }
        guard let i = f.planWeekdayIndex, i >= 0 else { return nil }
        let days = plan.isRolling ? plan.cycleDays : plan.days
        return days.first { $0.weekdayIndex == i }?.id.uuidString
    }
}
