import Foundation

/// 循环里一天的信息（排程只需要这些，不依赖动作库，便于测试）
struct TrainingCycleDay: Hashable, Identifiable {
    var id: UUID
    var title: String
    var kind: DayKind
    /// 主要练到的部位（chest / back / legs / shoulders / arms / core…；臀并入 legs）
    var muscles: Set<String> = []

    var isLegDay: Bool { muscles.contains("legs") }
    var isHighIntensity: Bool { kind == .hiit }
}

/// 一天的安排 / 结果
enum DayStatus: Hashable {
    /// 计划训练（今天或以后）：练 dayID
    case train
    /// 已完成循环里的日子
    case done
    /// 休息：默认休息日 / 用户点了「今天休息」/ 没练也没标记，自动算休息
    case rest(RestReason)
    /// 顺延：没练，休息预算已用完（或固定训练日没练），循环不往前走
    case deferred
    /// 出行中：循环暂停，不占休息预算
    case travel
    /// 排程插入的恢复日（低强度），避免连练同一部位 / HIIT 挨着腿日 / 连续 3 天高强度
    case recovery
    /// 「单独一天」的附加项目（如有氧日）
    case addOnDay(AddOnKind)
    /// 今天只做有氧
    case cardioOnly
    /// 练了别的（不算循环里的日子）
    case extra
}

enum RestReason: Hashable {
    case planned, explicit, auto
}

struct ScheduledDay: Hashable, Identifiable {
    var id: Date { date }
    var date: Date
    var status: DayStatus
    /// 计划练 / 已完成的循环日
    var dayID: UUID? = nil
    var doneIDs: [UUID] = []
    /// 这天要做的附加项目
    var addOns: [AddOnKind] = []
    /// 已经做过的附加项目（今天）
    var doneAddOns: [AddOnKind] = []
    /// 附加项目是低强度（休息日）
    var lowIntensityAddOns = false
    var deload = false
    var note: String? = nil

    var isRest: Bool { if case .rest = status { return true }; return false }
    /// 单独一天的附加项目日（如有氧日），今天已经做过了（跑步记录等）
    var isAddOnDayDone: Bool { if case .addOnDay(let k) = status { return doneAddOns.contains(k) }; return false }
}

struct RollingInput {
    var cycle: [TrainingCycleDay]
    var settings: RollingSettings
    var events: [CycleEvent] = []
    /// 有任何运动记录的日子
    var workoutDays: Set<Date> = []
    /// 实际做了附加项目的日期（有氧 / HIIT / 柔韧）
    var addOnDates: [AddOnKind: [Date]] = [:]
    /// 计划开始日（settings.cycleStart 优先）
    var start: Date
    var today: Date
}

struct RollingResult {
    var today: ScheduledDay
    /// 今天起 7 天（含今天）
    var projection: [ScheduledDay]
    /// 开始日到昨天的回放结果
    var history: [ScheduledDay]
    /// 本轮还没练的循环日（顺序即接下来的顺序）
    var queue: [UUID]
    /// 下一次要练的（今天计划练的；今天已练完 / 休息则是下一个）
    var nextDayID: UUID?
    var restUsedThisWeek: Int
    var restBudget: Int
    /// 今天有运动记录但没对应到循环：问「算作完成「X」吗？」
    var needsMatchPrompt: Bool
    var lastAddOn: [AddOnKind: Date]
    var restLeftThisWeek: Int { max(0, restBudget - restUsedThisWeek) }
}

/// 滚动训练计划的排程引擎（纯逻辑）：回放历史，得出今天的安排和未来 7 天的预测。
///
/// 规则：
/// - 循环只有在完成了循环里的某一天时才往前走（完成哪天就把哪天从本轮划掉，可以换着练）；明确跳过也会划掉。
/// - 每周（周一到周日）有休息预算 N。用户点「今天休息」或过去某天没练也没标记，都占用预算；预算用完还没练 = 顺延，循环不动。
///   默认休息日在预算还够时才休，预算被浮动休息用掉后，默认休息日变成训练日。
/// - 出行期间循环暂停，不占预算；出行时练了循环里的日子照常推进。
/// - 附加项目（有氧 / HIIT / 柔韧）按「每天 / 隔 N 天 / 每周 N 次」，从实际最近一次做的日期算。
/// - 「隔 N 天 · 单独一天」按最近几天实际（或补记）是哪种日子交替：上次做附加项目之后练够 N 个训练日，就轮到附加项目日。
///   休息 / 出行 / 顺延 / 练了别的不算，也不打断交替（休息完接着该练的那种）。
///   用户标记过的日子以标记为准，不看那天的运动记录（例如力量日顺带的走路、热身有氧不算有氧日）。
/// - 预测时的约束：同一部位间隔 ≥ 48 小时；HIIT 不挨着腿日（前后一天）；高强度（HIIT）最多连续 2 天，否则插恢复日。
enum RollingScheduler {

    private struct DayLog {
        var muscles: Set<String> = []
        var leg = false
        var high = false
    }

    /// 一天是哪种日子（用于「隔 N 天 · 单独一天」的交替）
    private struct DayType {
        /// 完成的循环日的类型
        var trained: Set<DayKind> = []
        /// 做了的附加项目
        var addOns: Set<AddOnKind> = []
    }

    private struct State {
        var order: [UUID]
        var queue: [UUID]
        var restUsed: [Date: Int] = [:]
        var addOnDates: [AddOnKind: [Date]] = [:]
        var log: [Date: DayLog] = [:]
        var types: [Date: DayType] = [:]

        mutating func consume(_ id: UUID) {
            guard order.contains(id) else { return }
            if let i = queue.firstIndex(of: id) {
                queue.remove(at: i)
            } else {
                // 本轮已经练过：算进下一轮
                queue += order
                if let i = queue.firstIndex(of: id) { queue.remove(at: i) }
            }
            if queue.isEmpty { queue = order }
        }

        /// 从 id 这一天继续：本轮剩下的是它和它后面的日子
        mutating func anchor(_ id: UUID) {
            guard let i = order.firstIndex(of: id) else { return }
            queue = Array(order[i...])
        }

        mutating func markAddOn(_ k: AddOnKind, _ d: Date) {
            if !(addOnDates[k] ?? []).contains(d) { addOnDates[k, default: []].append(d) }
            types[d, default: DayType()].addOns.insert(k)
        }

        mutating func markTrained(_ info: TrainingCycleDay, _ d: Date) {
            types[d, default: DayType()].trained.insert(info.kind)
            if let k = AddOnKind.allCases.first(where: { $0.dayKind == info.kind }) { markAddOn(k, d) }
        }
    }

    static func compute(_ input: RollingInput, calendar cal: Calendar = .mondayFirst) -> RollingResult {
        let s = input.settings
        let today = cal.startOfDay(for: input.today)
        var start = cal.startOfDay(for: s.cycleStart ?? input.start)
        if start > today { start = today }
        // 减量周按原来的开始日算
        let deloadStart = start
        // 补记了开始日之前的日子（接入现在的进度 / 调整过去的日子）：从最早补记的那天起回放，标记才会算进当周预算
        if let earliest = input.events.filter({ $0.kind != .anchor }).map({ cal.startOfDay(for: $0.date) }).min(), earliest < start {
            start = earliest
        }
        if let earliest = cal.date(byAdding: .day, value: -1100, to: today), start < earliest { start = earliest }
        let infos = Dictionary(input.cycle.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let order = input.cycle.map(\.id)
        var st = State(order: order, queue: order)
        let budget = max(0, min(3, s.restBudget))

        // 实际做过的附加项目
        for (k, dates) in input.addOnDates { st.addOnDates[k] = Array(Set(dates.map { cal.startOfDay(for: $0) })) }
        // 每天是哪种日子：用户标记过的（完成 / 休息 / 有氧 / 练了别的 / 出行）以标记为准，没标记的看运动记录
        let declared = Set(input.events.filter { RollingEdits.editableKinds.contains($0.kind) }.map { cal.startOfDay(for: $0.date) })
        for d in declared { st.types[d] = DayType() }
        for (k, dates) in st.addOnDates {
            for d in dates where !declared.contains(d) { st.types[d, default: DayType()].addOns.insert(k) }
        }
        // 补记的附加项目 / 只做有氧也算实际做过（用于「隔 N 天」）
        for e in input.events {
            let k: AddOnKind? = e.kind == .addOn ? (e.addOn ?? .cardio) : (e.kind == .cardioOnly ? .cardio : nil)
            if let k { st.markAddOn(k, cal.startOfDay(for: e.date)) }
        }
        let workoutDays = Set(input.workoutDays.map { cal.startOfDay(for: $0) })
        var eventsByDay: [Date: [CycleEvent]] = [:]
        for e in input.events.sorted(by: { $0.date < $1.date }) { eventsByDay[cal.startOfDay(for: e.date), default: []].append(e) }
        // 开始日之前的完成 / 跳过也要算进循环位置
        for d in eventsByDay.keys.sorted() where d < start { apply(eventsByDay[d] ?? [], to: &st, infos: infos, day: d) }

        func weekStart(_ d: Date) -> Date { cal.dateInterval(of: .weekOfYear, for: d)?.start ?? d }
        func weekday(_ d: Date) -> Int { (cal.component(.weekday, from: d) + 5) % 7 }
        let travelMarks = Set(input.events.filter { $0.kind == .travel }.map { cal.startOfDay(for: $0.date) })
        func inTravel(_ d: Date) -> Bool { travelMarks.contains(d) || s.travel.contains { $0.contains(d, calendar: cal) } }
        func add(_ d: Date, _ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: d) ?? d }
        func daysBetween(_ a: Date, _ b: Date) -> Int { cal.dateComponents([.day], from: a, to: b).day ?? 0 }
        func isDeload(_ d: Date) -> Bool {
            let k = s.deloadEveryWeeks
            guard k >= 2 else { return false }
            let w = cal.dateComponents([.weekOfYear], from: weekStart(deloadStart), to: weekStart(d)).weekOfYear ?? 0
            return w % k == k - 1
        }

        // MARK: 回放过去
        var history: [ScheduledDay] = []
        var d = start
        while d < today {
            let evs = eventsByDay[d] ?? []
            var day = ScheduledDay(date: d, status: .extra)
            day.doneIDs = apply(evs, to: &st, infos: infos, day: d)
            day.dayID = day.doneIDs.first
            day.deload = isDeload(d)
            let completed = !day.doneIDs.isEmpty
            let explicitRest = evs.contains { $0.kind == .rest }
            let cardioOnly = evs.contains { $0.kind == .cardioOnly }
            let active = completed || workoutDays.contains(d) || cardioOnly || evs.contains { $0.kind == .extra || $0.kind == .addOn }
            let w = weekStart(d)
            if completed {
                day.status = .done
            } else if inTravel(d) {
                day.status = .travel
            } else if s.mode == .fixedDays {
                if explicitRest || !active {
                    day.status = s.trainingWeekdays.contains(weekday(d)) ? .deferred : .rest(.planned)
                } else {
                    day.status = cardioOnly ? .cardioOnly : .extra
                }
            } else if explicitRest {
                st.restUsed[w, default: 0] += 1
                day.status = .rest(.explicit)
            } else if active {
                day.status = cardioOnly ? .cardioOnly : .extra
            } else if st.restUsed[w, default: 0] < budget {
                st.restUsed[w, default: 0] += 1
                day.status = .rest(s.restWeekdays.contains(weekday(d)) ? .planned : .auto)
            } else {
                day.status = .deferred
            }
            if (st.addOnDates[.hiit] ?? []).contains(d) { st.log[d, default: DayLog()].high = true }
            history.append(day)
            d = add(d, 1)
        }

        // MARK: 今天 + 未来 6 天
        /// 默认休息日里，这天之后（含）还剩哪几天会休：只留最后 left 天
        func plannedRest(_ day: Date, left: Int) -> Bool {
            guard left > 0 else { return false }
            let ws = weekStart(day)
            let remaining = (0..<7).map { add(ws, $0) }
                .filter { $0 >= day && s.restWeekdays.contains(weekday($0)) && !inTravel($0) }
            return remaining.suffix(left).contains(day)
        }

        func lastAddOn(_ k: AddOnKind, before day: Date, in st: State) -> Date? {
            (st.addOnDates[k] ?? []).filter { $0 < day }.max()
        }

        /// 单独一天、隔 N 天：往前看，上次做这个附加项目之后已经练了几个训练日（休息 / 出行 / 顺延 / 练了别的不算）
        let earliestType = st.types.keys.min() ?? today
        func separateDayDue(_ r: AddOnRule, _ day: Date, _ st: State) -> Bool {
            var trainedDays = 0
            var d = add(day, -1)
            while d >= earliestType {
                if let t = st.types[d] {
                    if t.addOns.contains(r.kind) { return trainedDays >= max(1, r.n) }
                    if !t.trained.subtracting([r.kind.dayKind]).isEmpty { trainedDays += 1 }
                }
                d = add(d, -1)
            }
            return true
        }

        func isDue(_ r: AddOnRule, _ day: Date, _ st: State) -> Bool {
            let last = lastAddOn(r.kind, before: day, in: st)
            switch r.frequency {
            case .off: return false
            case .daily: return true
            case .everyNDays:
                if r.placement == .separateDay { return separateDayDue(r, day, st) }
                guard let last else { return true }
                return daysBetween(last, day) >= max(0, r.n) + 1
            case .perWeek:
                let n = max(1, min(7, r.n))
                let ws = weekStart(day)
                let count = (st.addOnDates[r.kind] ?? []).filter { $0 >= ws && $0 < day }.count
                guard count < n else { return false }
                let daysLeft = 7 - daysBetween(ws, day)
                if daysLeft <= n - count { return true }
                guard let last else { return true }
                return daysBetween(last, day) >= max(1, 7 / n)
            }
        }

        func hiitAllowed(_ day: Date, leg: Bool, _ st: State) -> Bool {
            let prev = st.log[add(day, -1)] ?? DayLog()
            let prev2 = st.log[add(day, -2)] ?? DayLog()
            if leg || prev.leg { return false }
            if prev.high && prev2.high { return false }
            return true
        }

        func choose(_ day: Date, _ st: State) -> UUID? {
            let prev = st.log[add(day, -1)] ?? DayLog()
            let prev2 = st.log[add(day, -2)] ?? DayLog()
            for id in st.queue {
                guard let info = infos[id] else { continue }
                if !prev.muscles.isDisjoint(with: info.muscles) { continue }
                if info.isLegDay && prev.high { continue }
                if info.isHighIntensity && prev.leg { continue }
                if info.isHighIntensity && prev.high && prev2.high { continue }
                return id
            }
            return nil
        }

        func plan(_ day: Date, isToday: Bool, _ st: inout State) -> ScheduledDay {
            var out = ScheduledDay(date: day, status: .train)
            out.deload = isDeload(day)
            if !isToday, inTravel(day) {
                out.status = .travel
                return out
            }
            let w = weekStart(day)
            var resting = false
            if s.mode == .fixedDays {
                resting = !s.trainingWeekdays.contains(weekday(day))
            } else if plannedRest(day, left: budget - st.restUsed[w, default: 0]) {
                st.restUsed[w, default: 0] += 1
                resting = true
            }
            if resting {
                out.status = .rest(.planned)
                for r in s.addOns where r.isOn && r.placement == .restDayLow && r.kind != .hiit && isDue(r, day, st) {
                    out.addOns.append(r.kind)
                    out.lowIntensityAddOns = true
                    st.markAddOn(r.kind, day)
                }
                return out
            }
            // 单独一天的附加项目到期：这天做它，循环顺延
            for r in s.addOns where r.isOn && r.placement == .separateDay && isDue(r, day, st) {
                if r.kind == .hiit && !hiitAllowed(day, leg: false, st) { continue }
                out.status = .addOnDay(r.kind)
                st.markAddOn(r.kind, day)
                if r.kind == .hiit { st.log[day, default: DayLog()].high = true }
                return out
            }
            var pick = choose(day, st)
            if pick == nil, isToday, let first = st.queue.first {
                pick = first
                out.note = "和昨天的训练部位重叠或强度太集中，可以考虑改成低强度或休息"
            }
            guard let id = pick, let info = infos[id] else {
                out.status = .recovery
                out.note = "恢复日：避免连续练同一部位 / 高强度，安排低强度有氧或拉伸"
                return out
            }
            if isToday, id != st.queue.first, out.note == nil {
                out.note = "调整了顺序：避免连续练同一部位或 HIIT 挨着腿日"
            }
            st.consume(id)
            out.dayID = id
            var log = DayLog(muscles: info.muscles, leg: info.isLegDay, high: info.isHighIntensity)
            st.markTrained(info, day)
            for r in s.addOns where r.isOn && r.placement == .afterStrength && r.kind.dayKind != info.kind && isDue(r, day, st) {
                if r.kind == .hiit && !hiitAllowed(day, leg: info.isLegDay, st) { continue }
                out.addOns.append(r.kind)
                st.markAddOn(r.kind, day)
                if r.kind == .hiit { log.high = true }
            }
            st.log[day] = log
            return out
        }

        // 今天
        let todayEvents = eventsByDay[today] ?? []
        var todayDay = ScheduledDay(date: today, status: .train)
        todayDay.doneIDs = apply(todayEvents, to: &st, infos: infos, day: today)
        let doneAddOnsToday = AddOnKind.allCases.filter { (st.addOnDates[$0] ?? []).contains(today) }
        let w0 = weekStart(today)
        var needsPrompt = false
        if inTravel(today) {
            todayDay.status = todayDay.doneIDs.isEmpty ? .travel : .done
            todayDay.dayID = todayDay.doneIDs.first ?? st.queue.first
        } else if !todayDay.doneIDs.isEmpty {
            todayDay.status = .done
            todayDay.dayID = todayDay.doneIDs.first
        } else if todayEvents.contains(where: { $0.kind == .rest }) {
            if s.mode != .fixedDays { st.restUsed[w0, default: 0] += 1 }
            todayDay.status = .rest(.explicit)
        } else if todayEvents.contains(where: { $0.kind == .cardioOnly }) {
            todayDay.status = .cardioOnly
        } else {
            // 已经做过的附加项目先不算进「到期」判断
            var probe = st
            for k in doneAddOnsToday { probe.addOnDates[k]?.removeAll { $0 == today } }
            todayDay = plan(today, isToday: true, &probe)
            for k in doneAddOnsToday { probe.markAddOn(k, today) }
            st = probe
            let acknowledged = todayEvents.contains { $0.kind == .extra }
            if workoutDays.contains(today), !acknowledged {
                if todayDay.status == .train || todayDay.status == .rest(.planned) { needsPrompt = true }
            }
        }
        todayDay.deload = isDeload(today)
        todayDay.doneAddOns = doneAddOnsToday
        if todayDay.status == .done, let id = todayDay.dayID, let info = infos[id] {
            st.log[today] = DayLog(muscles: info.muscles, leg: info.isLegDay, high: info.isHighIntensity)
        }

        let nextID: UUID? = todayDay.status == .train ? todayDay.dayID : st.queue.first
        let restUsed = st.restUsed[w0, default: 0]
        let lastAddOns = Dictionary(uniqueKeysWithValues: AddOnKind.allCases.compactMap { k in
            (st.addOnDates[k] ?? []).filter { $0 <= today }.max().map { (k, $0) }
        })
        // 今天计划练的那天还没真的练：队列里保留它（预测从今天之后接着排）
        var projection = [todayDay]
        var sim = st
        for i in 1..<7 {
            projection.append(plan(add(today, i), isToday: false, &sim))
        }
        var queue = st.queue
        if todayDay.status == .train, let id = todayDay.dayID {
            queue.removeAll { $0 == id }
            queue.insert(id, at: 0)
        }
        return RollingResult(today: todayDay, projection: projection, history: history, queue: queue,
                             nextDayID: nextID, restUsedThisWeek: restUsed, restBudget: budget,
                             needsMatchPrompt: needsPrompt, lastAddOn: lastAddOns)
    }

    /// 把某天的完成 / 跳过记录应用到循环；返回完成的循环日
    @discardableResult
    private static func apply(_ evs: [CycleEvent], to st: inout State, infos: [UUID: TrainingCycleDay], day: Date) -> [UUID] {
        var done: [UUID] = []
        for e in evs {
            guard let id = e.dayID, infos[id] != nil else { continue }
            switch e.kind {
            case .completed:
                st.consume(id)
                done.append(id)
                let info = infos[id]!
                var log = st.log[day] ?? DayLog()
                log.muscles.formUnion(info.muscles)
                log.leg = log.leg || info.isLegDay
                log.high = log.high || info.isHighIntensity
                st.log[day] = log
                st.markTrained(info, day)
            case .skipped:
                st.consume(id)
            case .anchor:
                st.anchor(id)
            default:
                break
            }
        }
        return done
    }
}
