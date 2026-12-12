import WidgetKit
import SwiftUI

@main
struct ZiLvWatchWidgets: WidgetBundle {
    var body: some Widget { TodayComplication() }
}

private let brand = Color(red: 0.66, green: 0.56, blue: 1.0)

struct TodayEntry: TimelineEntry {
    var date: Date
    var snapshot: TodaySnapshot?
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: .now, snapshot: TodaySnapshot(date: .now, remainingKcal: 650, budgetKcal: 2000, intakeKcal: 1350,
                                                       proteinG: 90, proteinTargetG: 130, workoutTitle: "上肢推"))
    }
    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(TodayEntry(date: .now, snapshot: TodaySnapshot.load() ?? placeholder(in: context).snapshot))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let s = TodaySnapshot.load()
        // 过了午夜旧数据作废；之后由手表 App 收到新数据时刷新
        let midnight = Calendar.current.startOfDay(for: .now.addingTimeInterval(86400))
        let valid = s?.isToday == true ? s : nil
        var entries = [TodayEntry(date: .now, snapshot: valid)]
        // 限时进食：窗口开始 / 结束时刷新一次，去掉过期的倒计时
        if let b = valid?.windowEnd ?? valid?.windowOpen, b > .now, b < midnight {
            entries.append(TodayEntry(date: b, snapshot: valid))
        }
        completion(Timeline(entries: entries, policy: .after(midnight)))
    }
}

/// 表盘：今天还可以吃多少、今天的训练
struct TodayComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: TodayProvider()) { e in
            TodayComplicationView(entry: e).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("紫律 · 今天")
        .description("还可以吃多少、今天的训练")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

struct TodayComplicationView: View {
    let entry: TodayEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let s = entry.snapshot
        switch family {
        case .accessoryCircular:
            Gauge(value: s?.fraction ?? 0) {
                Image(systemName: "fork.knife")
            } currentValueLabel: {
                Text(s.map { "\(Int($0.remainingKcal))" } ?? "--").font(.system(.body, design: .rounded).bold())
            }
            .gaugeStyle(.accessoryCircular)
            .tint(brand)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text("紫律").font(.caption2).foregroundStyle(brand)
                Text(s.map { "还可以吃 \(Int($0.remainingKcal)) 千卡" } ?? "打开 iPhone 上的紫律").font(.headline).lineLimit(1)
                if let s, let end = s.windowEnd, end > entry.date {
                    // 限时进食：进食窗口倒计时
                    Text("进食中 剩 \(end, style: .timer)").font(.caption2).foregroundStyle(.green).lineLimit(1)
                } else if let s, let open = s.windowOpen, open > entry.date {
                    Text("断食中 \(open, style: .timer) 后开饭").font(.caption2).foregroundStyle(brand).lineLimit(1)
                } else if let s, let line = s.dietLine, s.windowEnd == nil, s.windowOpen == nil {
                    Text(line).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                } else if let s {
                    Text("蛋白 \(Int(s.proteinG))/\(Int(s.proteinTargetG)) g" + (s.workoutTitle.map { " · \($0)" } ?? " · 休息日"))
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        case .accessoryCorner:
            Image(systemName: "fork.knife").widgetLabel { Text(s.map { "\(Int($0.remainingKcal)) 千卡" } ?? "--") }
        default:
            Text(s.map { "还可吃 \(Int($0.remainingKcal)) 千卡" } ?? "紫律")
        }
    }
}
