import Foundation
import SwiftData

// 「常用」：食物库 / 动作库最上面的前 5 名。
//
// - 食物：每条饮食记录算一次。这一条里出现了这样食物（直接记的，或者是一道菜 / 一锅 / 拍照识别里的一样食材）就 +1，
//   同一条里出现几次也只算一次。身份 = 内置食物（名称 + 状态）或自建食物（名称 + 状态）；状态不同分开算。
//   拍照识别没对上食物库的食材（photoAI）选不回来，不计。
// - 动作：每次已结束的训练算一次。这次训练里这个动作至少完成了 1 组非热身组就 +1。
//   身份 = 标准动作名（ExerciseLibrary.canonicalName，别名 / 旧的变体全名归到一起）+ 变体；变体不同分开算。
// - 次数相同：最近一次更近的在前。
// - 只看最近的一批记录（饮食 1500 条、训练 400 次），每次打开页面算一次，搜索时不重算。

/// 按次数排序的通用部分
enum FrequentRanking {
    static let limit = 5

    /// 显示「常用」：没在搜索、不是示例数据、使用指南没在进行（引导里的页面保持原样，锚点不移位）
    static func shows(query: String, demo: Bool = false, touring: Bool) -> Bool {
        query.trimmingCharacters(in: .whitespaces).isEmpty && !demo && !touring
    }

    /// occurrences：每一次（一条饮食记录 / 一次训练）里出现的身份集合和日期。
    /// 返回全部身份，按次数从多到少；同次数最近一次更近的在前；再相同按名字（保证顺序稳定）
    static func ranked<K: Hashable>(_ occurrences: [(keys: Set<K>, date: Date)]) -> [K] {
        var count: [K: Int] = [:]
        var last: [K: Date] = [:]
        for o in occurrences {
            for k in o.keys {
                count[k, default: 0] += 1
                if let d = last[k], d >= o.date { continue }
                last[k] = o.date
            }
        }
        return count.keys.sorted { a, b in
            let ca = count[a]!, cb = count[b]!
            if ca != cb { return ca > cb }
            let da = last[a]!, db = last[b]!
            if da != db { return da > db }
            return String(describing: a) < String(describing: b)
        }
    }
}

// MARK: - 食物

/// 食物的稳定身份：内置（名称 + 状态）或自建（显示名 + 状态）
struct FoodRef: Hashable {
    var builtIn: Bool
    var name: String
    var variant: String

    init(builtIn: Bool, name: String, variant: String) {
        self.builtIn = builtIn; self.name = name; self.variant = variant
    }

    /// 记录里的一样食材对应的身份；拍照识别没对上库的不计
    init?(_ i: Ingredient) {
        switch i.source {
        case .database: self.init(builtIn: true, name: i.name, variant: i.variant)
        case .custom, .label, .barcode: self.init(builtIn: false, name: i.name, variant: i.variant)
        case .photoAI: return nil
        }
    }

    init(_ c: CustomFood) { self.init(builtIn: false, name: c.displayName, variant: c.variant) }
}

/// 「常用」里的一样食物
enum FrequentFood: Identifiable {
    case builtIn(FoodItem, FoodVariant)
    case custom(CustomFood)

    var id: AnyHashable {
        switch self {
        case .builtIn(let f, let v): return AnyHashable("b:\(f.name)|\(v.label)")
        case .custom(let c): return AnyHashable(c.persistentModelID)
        }
    }
}

enum FrequentFoods {
    static let scanLimit = 1500

    /// 每条记录里出现的食物身份
    static func refs(in ingredients: [Ingredient]) -> Set<FoodRef> { Set(ingredients.compactMap(FoodRef.init)) }

    static func ranked(_ entries: [(ingredients: [Ingredient], date: Date)]) -> [FoodRef] {
        FrequentRanking.ranked(entries.map { (refs(in: $0.ingredients), $0.date) })
    }

    /// 从数据库读最近的饮食记录并排名（只取日期和食材明细）
    static func ranked(context: ModelContext, scanLimit: Int = scanLimit) -> [FoodRef] {
        var d = FetchDescriptor<FoodEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        d.fetchLimit = scanLimit
        d.propertiesToFetch = [\.date, \.ingredientsData]
        let entries = (try? context.fetch(d)) ?? []
        return ranked(entries.map { ($0.ingredients, $0.date) })
    }

    /// 排名 → 现在还能选的食物（内置库里有这个状态 / 自建食物还在），取前 limit 个
    static func resolve(_ refs: [FoodRef], customFoods: [CustomFood], limit: Int = FrequentRanking.limit) -> [FrequentFood] {
        guard !refs.isEmpty else { return [] }
        let customs = Dictionary(customFoods.map { (FoodRef($0), $0) }, uniquingKeysWith: { a, _ in a })
        var out: [FrequentFood] = []
        for r in refs {
            if r.builtIn {
                guard let f = FoodDatabase.named(r.name),
                      let v = f.variant(r.variant) ?? (r.variant.isEmpty ? f.defaultVariant : nil) else { continue }
                out.append(.builtIn(f, v))
            } else {
                guard let c = customs[r] else { continue }
                out.append(.custom(c))
            }
            if out.count >= limit { break }
        }
        return out
    }
}

// MARK: - 动作

enum FrequentExercises {
    static let scanLimit = 400

    /// 这次训练里练过的动作身份：至少完成 1 组非热身组
    static func refs(in exercises: [SessionExercise]) -> Set<ExerciseRef> {
        Set(exercises.filter { $0.sets.contains { $0.done && !$0.isWarmup } }.map(ref))
    }

    static func ref(_ e: SessionExercise) -> ExerciseRef {
        let v = e.effectiveVariant
        return ExerciseRef(base: e.baseName, variant: v?.isEmpty == true ? nil : v)
    }

    static func ranked(_ sessions: [(exercises: [SessionExercise], date: Date)]) -> [ExerciseRef] {
        FrequentRanking.ranked(sessions.map { (refs(in: $0.exercises), $0.date) })
    }

    /// 从数据库读最近已结束的训练并排名
    static func ranked(context: ModelContext, scanLimit: Int = scanLimit) -> [ExerciseRef] {
        var d = FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.endedAt != nil },
                                                sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        d.fetchLimit = scanLimit
        d.propertiesToFetch = [\.startedAt, \.exercisesData]
        let sessions = (try? context.fetch(d)) ?? []
        return ranked(sessions.map { ($0.exercises, $0.startedAt) })
    }

    /// 排名 → 动作（自建 / 改过的内置优先用自己的那条），带上变体；filter 为动作库当前的部位 / 器械筛选
    static func resolve(_ refs: [ExerciseRef], customs: [CustomExercise], limit: Int = FrequentRanking.limit,
                        filter: (Exercise) -> Bool = { _ in true }) -> [Exercise] {
        guard !refs.isEmpty else { return [] }
        let mine = Dictionary(customs.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [Exercise] = []
        for r in refs {
            guard let e = mine[r.base]?.asExercise ?? ExerciseLibrary.named(r.base), filter(e) else { continue }
            out.append(e.withVariant(r.variant))
            if out.count >= limit { break }
        }
        return out
    }
}
