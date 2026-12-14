import Foundation

/// iPhone 训练页每组的灰色参考值：计划里这一组的值（开始训练时预填在组里的数值）→ 没有就上次同一组。
/// 逐组计划接入后只需改 hint(for:recordType:previous:)
enum SessionHints {
    static func hint(for s: WorkoutSet, recordType: RecordType, previous p: WorkoutSet?) -> SetHint {
        var h = SetHint()
        switch recordType {
        case .weightReps:
            if s.weight > 0 { h.weight = s.weight; h.weightEntry = s.weightEntry }
            else if let p, p.weight > 0 { h.weight = p.weight; h.weightEntry = p.weightEntry }
            if s.reps > 0 { h.reps = s.reps } else if let p, p.reps > 0 { h.reps = p.reps }
        case .reps:
            if s.reps > 0 { h.reps = s.reps } else if let p, p.reps > 0 { h.reps = p.reps }
        case .time:
            if s.seconds > 0 { h.seconds = s.seconds } else if let p, p.seconds > 0 { h.seconds = p.seconds }
        case .distanceTime:
            // 有氧以计时为主：时长按计划；距离不按上次给参考（没填 = 没有）
            if s.seconds > 0 { h.seconds = s.seconds }
        }
        return h
    }

    /// 还没做、也没设过参考值的组：数值作为灰色参考（不算用户填的），完成时没改的字段按参考值记录。
    /// 分左右的动作右侧照旧按上次预填
    static func prepare(_ s: inout WorkoutSet, recordType: RecordType, mode: SideMode, previous p: WorkoutSet?) {
        guard !s.done, s.filled == nil else { return }
        let h = hint(for: s, recordType: recordType, previous: p)
        if let p, mode != .bilateral, p.hasSides, !s.hasSides, recordType != .distanceTime {
            if recordType == .weightReps { s.copyRightWeight(from: p) }
            if mode.recordsSides {
                s.rightReps = p.rightReps
                s.rightSeconds = p.rightSeconds
            }
        }
        s.applyHint(h)
    }
}
