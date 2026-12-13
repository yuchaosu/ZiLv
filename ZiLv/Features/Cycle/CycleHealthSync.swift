import Foundation
import HealthKit

/// 经期数据与「健康」App 的同步。所有失败（模拟器、未授权、无权限）都静默降级，不影响本地记录。
@MainActor
final class CycleHealthSync {
    static let shared = CycleHealthSync()

    private var store: HKHealthStore { HealthKitManager.shared.store }
    private let menstrualFlow = HKCategoryType(.menstrualFlow)
    private let spotting = HKCategoryType(.intermenstrualBleeding)
    private var authorized = false

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }
    /// 跟随 App 全局的「自动同步到健康」开关
    var isEnabled: Bool { isAvailable && HealthKitManager.shared.autoSync }

    /// 初始化：忘掉「已授权」
    func resetForAppReset() { authorized = false }

    /// 只申请经期相关类型的权限
    @discardableResult
    func requestAuthorization() async -> Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "skipHealthAuth") { return false }
        #endif
        guard isAvailable else { return false }
        if authorized { return true }
        var read: Set<HKObjectType> = [menstrualFlow, spotting]
        read.insert(HKQuantityType(.basalBodyTemperature))
        read.insert(HKCategoryType(.ovulationTestResult))
        do {
            try await store.requestAuthorization(toShare: [menstrualFlow, spotting], read: read)
            authorized = true
        } catch {
            authorized = false
        }
        return authorized
    }

    // MARK: - 写入

    /// 按当前记录重写某天的样本：先删除旧样本，再按经量写入新样本
    func sync(_ day: PeriodDay, isCycleStart: Bool) async {
        guard isEnabled else { return }
        await requestAuthorization()
        if let old = day.healthSampleID {
            await deleteSample(id: old)
            day.healthSampleID = nil
        }
        guard let sample = makeSample(for: day, isCycleStart: isCycleStart) else { return }
        do {
            try await store.save(sample)
            day.healthSampleID = sample.uuid.uuidString
            day.syncedAsCycleStart = isCycleStart
        } catch {
            // 未授权或无权限：仅保存在本地
        }
    }

    /// 删除本 App 写入的某个样本
    func deleteSample(id: String) async {
        guard isAvailable, let uuid = UUID(uuidString: id) else { return }
        let predicate = HKQuery.predicateForObjects(with: [uuid])
        for type in [menstrualFlow, spotting] {
            _ = try? await store.deleteObjects(of: type, predicate: predicate)
        }
    }

    private func makeSample(for day: PeriodDay, isCycleStart: Bool) -> HKCategorySample? {
        let start = Calendar.current.startOfDay(for: day.date)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start
        switch day.flow {
        case .none:
            return nil
        case .spotting:
            return HKCategorySample(type: spotting, value: HKCategoryValue.notApplicable.rawValue,
                                    start: start, end: end)
        case .light, .medium, .heavy:
            let value: HKCategoryValueVaginalBleeding = day.flow == .light ? .light : day.flow == .medium ? .medium : .heavy
            // 月经流量样本必须带「周期开始」元数据
            return HKCategorySample(type: menstrualFlow, value: value.rawValue, start: start, end: end,
                                    metadata: [HKMetadataKeyMenstrualCycleStart: isCycleStart])
        }
    }

    // MARK: - 读取

    struct ImportedDay: Equatable {
        var date: Date
        var flow: FlowLevel
        /// 本 App 写入的样本 UUID（他人写入的样本无法由本 App 删除，故不记录）
        var sampleID: String?
    }

    /// 读取最近 12 个月的经期流量与点滴出血，按天合并（同一天取最大经量）
    func fetchLastYear() async -> [ImportedDay] {
        guard isAvailable, await requestAuthorization() else { return [] }
        let start = Calendar.current.date(byAdding: .month, value: -12, to: .now) ?? .now
        let predicate = HKQuery.predicateForSamples(withStart: start, end: .now.addingTimeInterval(86_400))
        let myBundle = Bundle.main.bundleIdentifier ?? ""
        var byDay: [Date: ImportedDay] = [:]

        func merge(_ samples: [HKCategorySample], map: (Int) -> FlowLevel) {
            for s in samples {
                let flow = map(s.value)
                guard flow != .none else { continue }
                let d = Calendar.current.startOfDay(for: s.startDate)
                let mine = s.sourceRevision.source.bundleIdentifier == myBundle
                if let existing = byDay[d], Self.rank(existing.flow) >= Self.rank(flow) { continue }
                byDay[d] = ImportedDay(date: d, flow: flow, sampleID: mine ? s.uuid.uuidString : nil)
            }
        }

        let flowQuery = HKSampleQueryDescriptor(predicates: [.categorySample(type: menstrualFlow, predicate: predicate)],
                                                sortDescriptors: [SortDescriptor(\.startDate)])
        if let samples = try? await flowQuery.result(for: store) {
            merge(samples) { raw in
                switch HKCategoryValueVaginalBleeding(rawValue: raw) {
                case .light: return .light
                case .medium, .unspecified: return .medium
                case .heavy: return .heavy
                default: return .none
                }
            }
        }
        let spotQuery = HKSampleQueryDescriptor(predicates: [.categorySample(type: spotting, predicate: predicate)],
                                                sortDescriptors: [SortDescriptor(\.startDate)])
        if let samples = try? await spotQuery.result(for: store) {
            merge(samples) { _ in .spotting }
        }
        return byDay.values.sorted { $0.date < $1.date }
    }

    static func rank(_ f: FlowLevel) -> Int {
        FlowLevel.allCases.firstIndex(of: f) ?? 0
    }
}
