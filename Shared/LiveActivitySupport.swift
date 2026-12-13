#if os(iOS)
import Foundation
import ActivityKit

/// 锁屏和灵动岛上的训练实时活动
struct WorkoutActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// strength / outdoor
        var kind: String
        /// 第一行，如「卧推 · 第 2/4 组」「徒步 · 已完成 32%」
        var line1: String
        /// 第二行，如「60 kg × 8」「2.50 km · ↑182 m」
        var line2: String
        var restEnd: Date?
        var startedAt: Date
        /// 进度（0–1）
        var progress: Double
        /// 倒计时的标题（「换边」；nil = 组间休息。旧版本没有这个键）
        var restLabel: String? = nil
    }
    var title: String
}
#endif
