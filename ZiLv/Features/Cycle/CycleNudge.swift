import SwiftUI
import SwiftData

/// 首页经期提示：预测经期前两天到预测经期最后一天之间出现，可按实际情况更新开始 / 结束
enum CycleNudge {
    enum State: Equatable {
        /// 预计 n 天后开始（0 = 今天）
        case soon(days: Int, start: Date)
        /// 已过预测日还没来
        case late(days: Int)
        /// 经期第 n 天，预计 end 结束
        case ongoing(day: Int, start: Date, predictedEnd: Date)
    }

    static func state(_ p: CyclePredictor, endedPeriodStart: Date?, today: Date = .now,
                      calendar: Calendar = .current) -> State? {
        guard p.hasHistory else { return nil }
        let t = calendar.startOfDay(for: today)
        func days(_ a: Date, _ b: Date) -> Int { calendar.dateComponents([.day], from: a, to: b).day ?? 0 }
        // 本次经期已开始且没点「结束」：从开始日到预测最后一天（多留 2 天，经期偏长时也能点结束）
        if let last = p.lastPeriod, endedPeriodStart.map({ calendar.isDate($0, inSameDayAs: last.start) }) != true {
            let predictedEnd = calendar.date(byAdding: .day, value: max(1, p.averagePeriodLength) - 1, to: last.start) ?? last.start
            let n = days(last.start, t)
            if n >= 0, t <= (calendar.date(byAdding: .day, value: 2, to: predictedEnd) ?? predictedEnd) {
                return .ongoing(day: n + 1, start: last.start, predictedEnd: predictedEnd)
            }
        }
        if p.daysLate > 0 { return .late(days: p.daysLate) }
        if let n = p.daysUntilNextPeriod, let start = p.nextPeriodStart, (0...2).contains(n) {
            return .soon(days: n, start: start)
        }
        return nil
    }
}

struct CycleNudgeCard: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \PeriodDay.date) private var records: [PeriodDay]
    @AppStorage(CycleSettings.endedPeriodKey) private var endedPeriodStamp: Double = 0
    @AppStorage(CycleSettings.defaultCycleKey) private var defaultCycle = 28
    @State private var done: String?

    var body: some View {
        let p = CyclePredictor(records: records)
        let ended = endedPeriodStamp > 0 ? Date(timeIntervalSince1970: endedPeriodStamp) : nil
        if let state = CycleNudge.state(p, endedPeriodStart: ended) {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Label(title(state), systemImage: "drop.fill").font(.headline).foregroundStyle(.pink)
                    Text(detail(state)).font(.subheadline).foregroundStyle(.secondary)
                    HStack {
                        switch state {
                        case .soon, .late:
                            Menu {
                                Button("今天") { start(0) }
                                Button("昨天") { start(-1) }
                                Button("前天") { start(-2) }
                            } label: { Label("已经来了", systemImage: "checkmark.circle") }
                        case .ongoing(let day, _, _):
                            Menu {
                                Button("今天结束") { finish(0) }
                                if day > 1 { Button("昨天结束") { finish(-1) } }
                            } label: { Label("已经结束", systemImage: "checkmark.circle") }
                        }
                        Spacer()
                        NavigationLink("经期日历") { CycleHomeView() }.font(.subheadline)
                    }
                    .buttonStyle(.bordered)
                    .tint(.pink)
                    if let done { Text(done).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
    }

    private func title(_ s: CycleNudge.State) -> String {
        switch s {
        case .soon(let n, _): return n == 0 ? "经期预计今天开始" : "经期预计 \(n) 天后开始"
        case .late(let n): return "经期比预测晚了 \(n) 天"
        case .ongoing(let day, _, _): return "经期第 \(day) 天"
        }
    }

    private func detail(_ s: CycleNudge.State) -> String {
        let md = Date.FormatStyle().month(.defaultDigits).day()
        switch s {
        case .soon(_, let start): return "预计 \(start.formatted(md)) 开始，记得随身带卫生巾、棉条。提前来了就点「已经来了」，预测会按实际更新。"
        case .late: return "来了以后点「已经来了」，下次预测会按实际日期调整。"
        case .ongoing(_, _, let end): return "预计 \(end.formatted(md)) 结束。提前或推迟结束都可以按实际点「已经结束」，平均经期会随之更新。"
        }
    }

    private func start(_ offset: Int) {
        guard !TutorialCenter.isActive else { return }
        CycleStore.startPeriod(today: Date.now.startOfDay.adding(days: offset), context)
        done = "已记录开始日，预测已更新。"
    }

    private func finish(_ offset: Int) {
        guard !TutorialCenter.isActive else { return }
        CycleStore.finishPeriod(on: Date.now.startOfDay.adding(days: offset), context)
        done = "已记录结束，预测已更新。"
    }
}
