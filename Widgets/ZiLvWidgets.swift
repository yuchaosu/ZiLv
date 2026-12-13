import WidgetKit
import SwiftUI
import ActivityKit

@main
struct ZiLvWidgets: WidgetBundle {
    var body: some Widget { WorkoutLiveActivity() }
}

private let brand = Color(red: 0.55, green: 0.42, blue: 0.95)

/// 锁屏、灵动岛：训练中的组数和休息倒计时，户外的距离和进度
struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { ctx in
            HStack(spacing: 12) {
                Image(systemName: ctx.state.kind == "outdoor" ? "figure.hiking" : "dumbbell.fill")
                    .font(.title2).foregroundStyle(brand)
                VStack(alignment: .leading, spacing: 3) {
                    Text(ctx.attributes.title).font(.caption).foregroundStyle(.secondary)
                    Text(ctx.state.line1).font(.headline).lineLimit(1)
                    Text(ctx.state.line2).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    ProgressView(value: ctx.state.progress).tint(brand)
                }
                Spacer()
                VStack(alignment: .trailing) {
                    if let end = ctx.state.restEnd, end > .now {
                        Text(ctx.state.restLabel ?? "休息").font(.caption2).foregroundStyle(.secondary)
                        Text(timerInterval: Date.now...end, countsDown: true).font(.title3.monospacedDigit().bold())
                            .foregroundStyle(brand).frame(width: 64)
                    } else {
                        Text("用时").font(.caption2).foregroundStyle(.secondary)
                        Text(ctx.state.startedAt, style: .timer).font(.title3.monospacedDigit().bold()).frame(width: 72)
                    }
                }
            }
            .padding()
            .activityBackgroundTint(Color.black.opacity(0.25))
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: ctx.state.kind == "outdoor" ? "figure.hiking" : "dumbbell.fill").foregroundStyle(brand)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let end = ctx.state.restEnd, end > .now {
                        Text(timerInterval: Date.now...end, countsDown: true).monospacedDigit().foregroundStyle(brand).frame(width: 56)
                    } else {
                        Text(ctx.state.startedAt, style: .timer).monospacedDigit().frame(width: 64)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading) {
                        Text(ctx.state.line1).font(.headline)
                        Text(ctx.state.line2).font(.subheadline).foregroundStyle(.secondary)
                        ProgressView(value: ctx.state.progress).tint(brand)
                    }
                }
            } compactLeading: {
                Image(systemName: ctx.state.kind == "outdoor" ? "figure.hiking" : "dumbbell.fill").foregroundStyle(brand)
            } compactTrailing: {
                if let end = ctx.state.restEnd, end > .now {
                    Text(timerInterval: Date.now...end, countsDown: true).monospacedDigit().frame(width: 40)
                } else {
                    Text("\(Int(ctx.state.progress * 100))%").monospacedDigit()
                }
            } minimal: {
                Image(systemName: ctx.state.kind == "outdoor" ? "figure.hiking" : "dumbbell.fill").foregroundStyle(brand)
            }
        }
    }
}
