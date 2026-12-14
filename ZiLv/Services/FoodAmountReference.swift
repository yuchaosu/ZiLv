import Foundation
import SwiftData

/// 记饮食「吃了多少」的参考值（灰色占位，不填就按它）：上次吃这个食物的量（连同单位）；没吃过就一份
@MainActor
enum FoodAmountReference {
    struct Amount: Equatable {
        var amount: Double
        var unit: String
    }

    /// 最近的饮食记录里，同一样食物（名称 + 状态）最近一次单独记录的量
    static func last(for i: Ingredient, context: ModelContext, limit: Int = 500) -> Amount? {
        var d = FetchDescriptor<FoodEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        d.fetchLimit = limit
        return last(for: i, in: (try? context.fetch(d)) ?? [])
    }

    /// entries 按时间从新到旧
    static func last(for i: Ingredient, in entries: [FoodEntry]) -> Amount? {
        for e in entries where e.name == i.displayName || e.name == i.name {
            let list = e.ingredients
            guard list.count == 1, let x = list.first, x.name == i.name, x.variant == i.variant, x.amount > 0 else { continue }
            return Amount(amount: x.amount, unit: x.unit)
        }
        return nil
    }

    /// 参考量：上次的（单位这样食物还能用时）；没有就一份（克 / 毫升为单位时按 100）
    static func reference(for i: Ingredient, last: Amount?) -> Amount {
        if let last, i.gramsPerUnit(last.unit) > 0 { return last }
        return Amount(amount: Ingredient.isMetric(i.unit) ? 100 : 1, unit: i.unit)
    }
}
