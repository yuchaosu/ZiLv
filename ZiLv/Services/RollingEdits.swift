import Foundation

/// 过去某天的标记（调整过去的日子 / 接入现在的进度）
struct PastDayMark: Hashable {
    enum State: Hashable {
        /// 未标记：让系统按记录和预算自动判断
        case auto
        case rest
        /// 练了循环里的这一天
        case trained(UUID)
        /// 只做了有氧（不推进循环、不占预算）
        case cardio
        /// 练了别的，不算进循环
        case extra
        case travel
    }
    var state: State = .auto
    /// 另外也做了有氧（附加）
    var cardio = false
}

/// 补记过去的日子、重新定位循环：只改计划里的标记（cycleLogData），不生成运动记录
enum RollingEdits {
    /// 调整过去的日子会改写的标记种类（跳过、从第 N 天继续不在其中）
    static let editableKinds: Set<CycleEvent.Kind> = [.completed, .rest, .extra, .cardioOnly, .travel, .addOn]

    static func weekStart(_ d: Date, calendar cal: Calendar = .mondayFirst) -> Date {
        cal.dateInterval(of: .weekOfYear, for: d)?.start ?? cal.startOfDay(for: d)
    }

    /// 可调整的过去日子：本周一到昨天（含上周时从上周一开始），按日期先后
    static func pastDays(today: Date, includeLastWeek: Bool, calendar cal: Calendar = .mondayFirst) -> [Date] {
        let t = cal.startOfDay(for: today)
        var d = weekStart(t, calendar: cal)
        if includeLastWeek { d = cal.date(byAdding: .day, value: -7, to: d) ?? d }
        var out: [Date] = []
        while d < t {
            out.append(d)
            d = cal.date(byAdding: .day, value: 1, to: d) ?? t
        }
        return out
    }

    /// 某天现在的标记
    static func mark(on day: Date, events: [CycleEvent], calendar cal: Calendar = .mondayFirst) -> PastDayMark {
        let evs = events.filter { cal.isDate($0.date, inSameDayAs: day) }
        var m = PastDayMark()
        if let id = evs.first(where: { $0.kind == .completed })?.dayID {
            m.state = .trained(id)
        } else if evs.contains(where: { $0.kind == .travel }) {
            m.state = .travel
        } else if evs.contains(where: { $0.kind == .rest }) {
            m.state = .rest
        } else if evs.contains(where: { $0.kind == .cardioOnly }) {
            m.state = .cardio
        } else if evs.contains(where: { $0.kind == .extra }) {
            m.state = .extra
        }
        m.cardio = m.state != .cardio && evs.contains { $0.kind == .addOn && ($0.addOn ?? .cardio) == .cardio }
        return m
    }

    /// 把改过的日子写进记录：这天原有的可调整标记全部换成新的；没改的日子不动
    static func applying(_ marks: [Date: PastDayMark], to events: [CycleEvent], calendar cal: Calendar = .mondayFirst) -> [CycleEvent] {
        var out = events
        for (day, m) in marks.sorted(by: { $0.key < $1.key }) where m != mark(on: day, events: out, calendar: cal) {
            out.removeAll { editableKinds.contains($0.kind) && cal.isDate($0.date, inSameDayAs: day) }
            let noon = cal.date(byAdding: .hour, value: 12, to: cal.startOfDay(for: day)) ?? day
            switch m.state {
            case .auto: break
            case .rest: out.append(CycleEvent(kind: .rest, date: noon, note: "补记"))
            case .trained(let id): out.append(CycleEvent(kind: .completed, date: noon, dayID: id, note: "补记"))
            case .cardio: out.append(CycleEvent(kind: .cardioOnly, date: noon, note: "补记"))
            case .extra: out.append(CycleEvent(kind: .extra, date: noon, note: "补记"))
            case .travel: out.append(CycleEvent(kind: .travel, date: noon, note: "补记"))
            }
            if m.cardio, m.state != .cardio, m.state != .travel {
                out.append(CycleEvent(kind: .addOn, date: noon, note: "补记", addOn: .cardio))
            }
        }
        return out
    }

    /// 从 dayID 这一天继续（这天之前的定位被替换）；nil = 撤销这天的定位
    static func anchoring(_ dayID: UUID?, on date: Date, events: [CycleEvent], calendar cal: Calendar = .mondayFirst) -> [CycleEvent] {
        var out = events.filter { !($0.kind == .anchor && cal.isDate($0.date, inSameDayAs: date)) }
        if let dayID { out.append(CycleEvent(kind: .anchor, date: date, dayID: dayID)) }
        return out
    }

    /// 接入现在的进度：先补记过去的日子，再记上次有氧，最后从今天起定位到「下一次」（nil = 按记录推算，撤销今天的定位）
    static func join(base: [CycleEvent], marks: [Date: PastDayMark], lastCardio: Date?, nextDay: UUID?,
                     today: Date = .now, calendar cal: Calendar = .mondayFirst) -> [CycleEvent] {
        var out = applying(marks, to: base, calendar: cal)
        if let d = lastCardio {
            let day = cal.startOfDay(for: d)
            if cal.isDate(day, inSameDayAs: today) {
                if !out.contains(where: { $0.kind == .addOn && cal.isDate($0.date, inSameDayAs: today) }) {
                    out.append(CycleEvent(kind: .addOn, date: today, note: "补记", addOn: .cardio))
                }
            } else {
                var m = mark(on: day, events: out, calendar: cal)
                if m.state != .cardio { m.cardio = true }
                out = applying([day: m], to: out, calendar: cal)
            }
        }
        return anchoring(nextDay, on: today, events: out, calendar: cal)
    }
}

extension WorkoutPlan {
    /// 从循环里的某一天继续（今天起），不虚构训练
    func continueFrom(dayID: UUID, date: Date = .now) {
        cycleEvents = RollingEdits.anchoring(dayID, on: date, events: cycleEvents)
    }
}
