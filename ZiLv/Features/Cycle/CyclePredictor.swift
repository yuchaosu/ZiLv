import Foundation

/// 一次经期（连续出血日，中间最多允许间隔 1 天无记录）
struct PeriodSpan: Equatable {
    let start: Date
    let end: Date
    /// 经期天数（含首尾）
    let length: Int
}

/// 周期阶段
enum CyclePhase: String, CaseIterable, Identifiable {
    case menstrual, follicular, fertile, luteal
    var id: String { rawValue }

    var title: String {
        switch self {
        case .menstrual: return "月经期"
        case .follicular: return "卵泡期"
        case .fertile: return "排卵期"
        case .luteal: return "黄体期"
        }
    }

    var subtitle: String {
        switch self {
        case .menstrual: return "子宫内膜脱落，激素处于低位"
        case .follicular: return "雌激素逐渐升高，精力回升"
        case .fertile: return "易孕期，雌激素达峰、LH 激增"
        case .luteal: return "孕酮升高，体温略升"
        }
    }

    var symbol: String {
        switch self {
        case .menstrual: return "drop.fill"
        case .follicular: return "leaf.fill"
        case .fertile: return "sparkles"
        case .luteal: return "moon.fill"
        }
    }
}

/// 某一天的周期信息
struct CycleDayInfo: Equatable {
    var phase: CyclePhase
    /// 是否为（推算的）排卵日
    var isOvulationDay: Bool
    /// 当天是否有已记录的月经出血
    var isRecordedFlow: Bool
    /// 是否为预测（未来日期或尚未发生的周期）
    var isPredicted: Bool
    /// 周期第 N 天（从 1 开始）
    var cycleDay: Int
    /// 该周期的长度（天）
    var cycleLength: Int
    /// 距该周期结束、下次月经开始的天数
    var daysUntilNextPeriod: Int
    /// 下次月经开始日
    var nextPeriodStart: Date
    /// 该周期的排卵日
    var ovulationDay: Date
}

/// 纯函数式的周期预测：输入每日经量，输出经期、平均值和任意日期的阶段。
///
/// 算法：
/// - 连续出血日（间隔 ≥ 2 天无出血则视为新经期；单独的点滴出血不开始经期）推导经期；
/// - 平均周期 = 最近最多 6 个完整周期的平均值（排除 21–45 天以外的异常值），无完整周期时用默认值；
/// - 平均经期 = 最近最多 6 次已结束经期的平均值；
/// - 下次月经 = 上次开始日 + 平均周期；排卵日 = 下次月经 − 14（黄体期约 14 天）；易孕期 = 排卵日 −5 … +1。
struct CyclePredictor {
    static let validCycleRange = 21...45
    static let validPeriodRange = 1...10
    static let lutealLength = 14
    static let maxSamples = 6
    /// 周期长度标准差超过该值视为不规律
    static let irregularStdDev = 7.0

    let calendar: Calendar
    let today: Date
    /// 推导出的经期（按时间升序）
    let periods: [PeriodSpan]
    /// 所有相邻经期之间的周期长度（升序，含异常值）
    let allCycleLengths: [Int]
    /// 参与平均的周期长度（排除异常值后最近 6 个）
    let usedCycleLengths: [Int]
    let averageCycleLength: Int
    let averagePeriodLength: Int
    /// 周期长度标准差（少于 2 个有效周期时为 nil）
    let cycleLengthStdDev: Double?
    /// 当前经期是否仍在进行（最近一次经期延续到今天/昨天且未手动结束）
    let isPeriodOngoing: Bool
    /// 月经推迟天数（超过预测日仍未记录）
    let daysLate: Int

    private let ref: Date
    private let todayIdx: Int
    private let flowIdx: Set<Int>
    private let starts: [Int]
    private let ends: [Int]
    /// 下一次（预测）月经开始的日序号
    private let nextStartIdx: Int?

    init(flowDays: [(date: Date, flow: FlowLevel)],
         today: Date = .now,
         defaultCycleLength: Int = 28,
         defaultPeriodLength: Int = 5,
         endedPeriodStart: Date? = nil,
         fixedCycleLength: Int? = nil,
         calendar: Calendar = .current) {
        self.calendar = calendar
        let ref = calendar.startOfDay(for: Date(timeIntervalSince1970: 0))
        self.ref = ref
        func idx(_ d: Date) -> Int {
            calendar.dateComponents([.day], from: ref, to: calendar.startOfDay(for: d)).day ?? 0
        }
        func date(_ i: Int) -> Date { calendar.date(byAdding: .day, value: i, to: ref) ?? ref }

        self.today = calendar.startOfDay(for: today)
        let tIdx = idx(today)
        self.todayIdx = tIdx

        let flow = Set(flowDays.filter { $0.flow.isPeriod }.map { idx($0.date) })
        self.flowIdx = flow
        let spans = Self.groupPeriods(flow.sorted())
        self.starts = spans.map(\.start)
        self.ends = spans.map(\.end)
        self.periods = spans.map { PeriodSpan(start: date($0.start), end: date($0.end), length: $0.end - $0.start + 1) }

        // 周期长度
        let lengths = zip(starts.dropFirst(), starts).map { $0 - $1 }
        self.allCycleLengths = lengths
        let used = Array(lengths.filter { Self.validCycleRange.contains($0) }.suffix(Self.maxSamples))
        self.usedCycleLengths = used
        // 用户固定了周期长度：一直按它预测；否则按记录的平均值（记录不足时用默认值）
        let avgCycle = fixedCycleLength.map { min(max($0, 21), 45) }
            ?? (used.isEmpty ? defaultCycleLength : Int(Self.mean(used).rounded()))
        self.averageCycleLength = avgCycle
        self.cycleLengthStdDev = used.count >= 2 ? Self.stdDev(used) : nil

        // 当前经期是否进行中
        var ongoing = false
        if let lastStart = starts.last, let lastEnd = ends.last {
            let ended = endedPeriodStart.map { idx($0) == lastStart } ?? false
            // 只点了「来了」没逐天记录时，最近一次也算进行中（开始后不超过以往平均经期 + 2 天），
            // 避免把进行中的经期当成 1 天的经期拉低平均值
            let prior = spans.dropLast().map { $0.end - $0.start + 1 }.filter { Self.validPeriodRange.contains($0) }.suffix(Self.maxSamples)
            let priorAvg = prior.isEmpty ? defaultPeriodLength : Int(Self.mean(Array(prior)).rounded())
            ongoing = !ended && lastStart <= tIdx && (lastEnd >= tIdx - 1 || tIdx - lastStart < priorAvg + 2)
        }
        self.isPeriodOngoing = ongoing

        // 经期长度：最近 6 次已结束的经期
        let finished = ongoing ? Array(spans.dropLast()) : spans
        let periodLengths = finished.map { $0.end - $0.start + 1 }.filter { Self.validPeriodRange.contains($0) }
        let usedPeriods = Array(periodLengths.suffix(Self.maxSamples))
        self.averagePeriodLength = usedPeriods.isEmpty ? defaultPeriodLength : max(1, Int(Self.mean(usedPeriods).rounded()))

        // 下次月经；若已超过预测日仍未来潮，则顺延到明天并记录推迟天数
        if let lastStart = starts.last {
            let expected = lastStart + avgCycle
            if expected < tIdx {
                self.nextStartIdx = tIdx + 1
                self.daysLate = tIdx - expected
            } else {
                self.nextStartIdx = expected
                self.daysLate = 0
            }
        } else {
            self.nextStartIdx = nil
            self.daysLate = 0
        }
    }

    // MARK: - 汇总

    var hasHistory: Bool { !periods.isEmpty }

    /// 周期是否不规律（标准差 > 7 天），此时预测参考价值较低
    var isIrregular: Bool { (cycleLengthStdDev ?? 0) > Self.irregularStdDev }

    /// 下次月经开始日
    var nextPeriodStart: Date? { nextStartIdx.map(date) }

    /// 今天起距下次月经的天数
    var daysUntilNextPeriod: Int? { nextStartIdx.map { $0 - todayIdx } }

    /// 未来若干次预测的月经开始日（含下一次）
    func predictedStarts(count: Int = 3) -> [Date] {
        guard let n = nextStartIdx else { return [] }
        return (0..<max(0, count)).map { date(n + $0 * averageCycleLength) }
    }

    /// 下一次排卵日
    var nextOvulationDay: Date? {
        guard let info = info(on: today) else { return nil }
        // 若今天已过本周期排卵日，则取下一周期的排卵日
        if dayIndex(info.ovulationDay) >= todayIdx { return info.ovulationDay }
        return nextStartIdx.map { date($0 + averageCycleLength - Self.lutealLength) }
    }

    /// 最近一次经期
    var lastPeriod: PeriodSpan? { periods.last }

    // MARK: - 任意日期的阶段

    func phase(on date: Date) -> CyclePhase? { info(on: date)?.phase }

    func info(on day: Date) -> CycleDayInfo? {
        let x = dayIndex(day)
        guard let first = starts.first, let next1 = nextStartIdx, x >= first else { return nil }

        let frameStart: Int
        let frameNext: Int
        let ovulation: Int
        let periodEnd: Int
        var predictedFrame = false

        if let i = starts.lastIndex(where: { $0 <= x }), i < starts.count - 1 {
            // 位于两次已记录经期之间：用实际的下次开始日回推排卵日
            frameStart = starts[i]
            frameNext = starts[i + 1]
            ovulation = frameNext - Self.lutealLength
            periodEnd = ends[i]
        } else if x < next1 {
            // 最近一次经期所在周期
            let last = starts.count - 1
            frameStart = starts[last]
            frameNext = next1
            ovulation = frameStart + averageCycleLength - Self.lutealLength
            periodEnd = isPeriodOngoing ? max(ends[last], frameStart + averagePeriodLength - 1) : ends[last]
        } else {
            // 预测周期
            let k = (x - next1) / averageCycleLength
            frameStart = next1 + k * averageCycleLength
            frameNext = frameStart + averageCycleLength
            ovulation = frameNext - Self.lutealLength
            periodEnd = frameStart + averagePeriodLength - 1
            predictedFrame = true
        }

        let phase: CyclePhase
        if x <= periodEnd {
            phase = .menstrual
        } else if x >= ovulation - 5 && x <= ovulation + 1 {
            phase = .fertile
        } else if x < ovulation - 5 {
            phase = .follicular
        } else {
            phase = .luteal
        }

        return CycleDayInfo(phase: phase,
                            isOvulationDay: x == ovulation && phase == .fertile,
                            isRecordedFlow: flowIdx.contains(x),
                            isPredicted: predictedFrame || x > todayIdx,
                            cycleDay: x - frameStart + 1,
                            cycleLength: frameNext - frameStart,
                            daysUntilNextPeriod: frameNext - x,
                            nextPeriodStart: date(frameNext),
                            ovulationDay: date(ovulation))
    }

    // MARK: - 工具

    /// 把排好序的出血日序号分组为经期：相邻出血日间隔 ≥ 2 天无出血则分开
    static func groupPeriods(_ sorted: [Int]) -> [(start: Int, end: Int)] {
        var result: [(start: Int, end: Int)] = []
        for d in sorted {
            if let last = result.last, d - last.end <= 2 {
                result[result.count - 1].end = d
            } else {
                result.append((d, d))
            }
        }
        return result
    }

    static func mean(_ xs: [Int]) -> Double {
        guard !xs.isEmpty else { return 0 }
        return Double(xs.reduce(0, +)) / Double(xs.count)
    }

    /// 总体标准差
    static func stdDev(_ xs: [Int]) -> Double {
        guard xs.count >= 2 else { return 0 }
        let m = mean(xs)
        let v = xs.reduce(0.0) { $0 + pow(Double($1) - m, 2) } / Double(xs.count)
        return v.squareRoot()
    }

    private func dayIndex(_ d: Date) -> Int {
        calendar.dateComponents([.day], from: ref, to: calendar.startOfDay(for: d)).day ?? 0
    }

    private func date(_ i: Int) -> Date {
        calendar.date(byAdding: .day, value: i, to: ref) ?? ref
    }
}
