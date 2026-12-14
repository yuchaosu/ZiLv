import Foundation
import SwiftData
import Network

/// 检查条码数据有没有更新：有条码的食物到 Open Food Facts 再查一遍，和保存的数值比较。
/// 只发送条码号。数值不同就存成"来源数值待选"（见 SourceCompare.encodePending），不改用户的数值
@MainActor
enum BarcodeUpdateChecker {
    /// 设置：每周自动检查一次（默认关；只在 Wi‑Fi 下）
    static let autoKey = "barcodeAutoCheckWeekly"
    static let lastRunKey = "barcodeAutoCheckLastRun"
    static let interval: TimeInterval = 7 * 24 * 3600

    struct Result: Equatable {
        var checked = 0
        var changed = 0
        var notFound = 0
        var failed = 0

        var summary: String {
            var parts = ["查了 \(checked + notFound + failed) 个条码"]
            parts.append(changed > 0 ? "\(changed) 个数值和保存的不同，已标「来源数值待选」，进去逐项选择" : "保存的数值都和条码数据库一致")
            if notFound > 0 { parts.append("\(notFound) 个在条码数据库里没找到") }
            if failed > 0 { parts.append("\(failed) 个没查成（可能没有网络）") }
            return parts.joined(separator: "；") + "。"
        }
    }

    static func hasCheckableBarcode(_ f: CustomFood) -> Bool { f.barcode.filter(\.isNumber).count >= 8 }

    /// 一条食物和查到的数据对比。返回：有没解决的差异
    @discardableResult
    static func apply(_ reading: LabelReading, to f: CustomFood, now: Date = .now) -> Bool {
        var e = LabelEdit(food: f)
        var sources: [NutritionSource]
        if let p = SourceCompare.decodePending(f.pendingSourcesData, liquid: e.liquid) {
            sources = p.sources
            e.resolvedFields = p.resolved
        } else {
            sources = [NutritionSource(name: "原来的", edit: e)]
        }
        // add 只用来更新来源列表；合并进 e 的空项不写回食物
        SourceCompare.add(NutritionSource(name: "条码数据库", edit: LabelEdit(source: reading)), to: &sources, edit: &e, ownName: "原来的")
        e = LabelEdit(food: f).withResolved(e.resolvedFields)
        f.barcodeCheckedAt = now
        f.barcodeCheckedCode = f.barcode.filter(\.isNumber)
        f.pendingSourcesData = SourceCompare.encodePending(current: e, sources: sources)
        return f.pendingSourcesData != nil
    }

    static func run(context: ModelContext,
                    lookup: (String) async throws -> LabelReading = { try await OpenFoodFacts.lookup($0) }) async -> Result {
        var r = Result()
        let foods = ((try? context.fetch(FetchDescriptor<CustomFood>())) ?? []).filter(hasCheckableBarcode)
        for f in foods {
            do {
                let reading = try await lookup(f.barcode)
                r.checked += 1
                if apply(reading, to: f) { r.changed += 1 }
            } catch OpenFoodFacts.LookupError.notFound {
                r.notFound += 1
            } catch OpenFoodFacts.LookupError.noNutrition {
                r.notFound += 1
            } catch {
                r.failed += 1
            }
        }
        try? context.save()
        return r
    }

    /// 打开了「每周自动检查」、距上次超过 7 天、当前是 Wi‑Fi 时检查一次
    static func runIfDue(_ context: ModelContext, defaults: UserDefaults = .standard, now: Date = .now) async {
        guard defaults.bool(forKey: autoKey), !TutorialCenter.isActive else { return }
        let last = defaults.double(forKey: lastRunKey)
        guard last == 0 || now.timeIntervalSince1970 - last >= interval else { return }
        guard await onWiFi() else { return }
        let r = await run(context: context)
        // 全都没查成（断网）不算这周检查过
        if r.checked + r.notFound > 0 || r.failed == 0 { defaults.set(now.timeIntervalSince1970, forKey: lastRunKey) }
    }

    /// 当前网络是 Wi‑Fi（且不是个人热点等按流量计费的）
    static func onWiFi() async -> Bool {
        await withCheckedContinuation { c in
            let monitor = NWPathMonitor()
            let once = OnceFlag()
            monitor.pathUpdateHandler = { path in
                guard once.take() else { return }
                monitor.cancel()
                c.resume(returning: path.status == .satisfied && path.usesInterfaceType(.wifi) && !path.isExpensive)
            }
            monitor.start(queue: DispatchQueue(label: "barcode.wifi"))
        }
    }
}

private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func take() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}

private extension LabelEdit {
    func withResolved(_ r: Set<String>) -> LabelEdit { var e = self; e.resolvedFields = r; return e }
}
