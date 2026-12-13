import Foundation
import HealthKit

// 动作的别名与变体。
//
// - 别名：同一个动作的不同叫法（杠铃卧推 = 卧推），只用于搜索和按名字匹配。
// - 变体：同一个动作的握法 / 站姿 / 器械 / 角度等变化（坐姿划船 · V把）。训练时在动作内部选择，
//   历史、个人纪录、估算 1RM 和力量增长建议默认按动作连续统计，需要时可以按变体筛选。
//
// 名称表见 Exercises/ExerciseNameTable.swift。旧数据里直接用变体全名记录的动作（如「宽距卧推」）
// 查找时会解析成「卧推 · 宽距」，不需要迁移数据。

extension Exercise {
    /// 带上预选变体的副本
    func withVariant(_ v: String?) -> Exercise {
        var e = self
        e.pickedVariant = v
        return e
    }
}

/// 名字解析结果：标准动作名 + 变体（nil = 标准 / 未指定）
struct ExerciseRef: Hashable {
    var base: String
    var variant: String?

    /// 显示名，如「坐姿划船 · V把」
    var displayName: String { ExerciseRef.display(base, variant) }

    static func display(_ base: String, _ variant: String?) -> String {
        guard let v = variant, !v.isEmpty else { return base }
        return base + " · " + v
    }
}

extension ExerciseLibrary {
    // MARK: 构造

    /// 力量 / 颈部 / 热身 / 拉伸 / 有氧动作的统一构造（生成的数据文件用）
    static func make(_ name: String, _ part: BodyPart, _ eq: Equipment, _ met: Double, _ muscles: [Muscle],
                     _ record: RecordType? = nil, hk: HKWorkoutActivityType? = nil) -> Exercise {
        let freeWeight = eq == .bodyweight || eq == .trx
        switch part {
        case .warmup, .flexibility:
            return Exercise(name: name, category: .flexibility, met: met,
                            healthType: hk ?? (part == .warmup ? .preparationAndRecovery : .flexibility),
                            bodyPart: part, equipment: eq, recordType: record ?? .time, builtinMuscles: muscles)
        case .cardio, .sports, .daily:
            return Exercise(name: name, category: .cardio, met: met, healthType: hk ?? .mixedCardio,
                            bodyPart: part, equipment: eq, recordType: record ?? .time, builtinMuscles: muscles)
        default:
            return Exercise(name: name, category: .strength, met: met,
                            healthType: freeWeight ? .functionalStrengthTraining : (hk ?? .traditionalStrengthTraining),
                            bodyPart: part, equipment: eq, recordType: record ?? (freeWeight ? .reps : .weightReps),
                            builtinMuscles: muscles)
        }
    }

    // MARK: 名称归一化与查表

    /// 查找用的名字：去掉空格，半角括号统一成全角，英文小写
    static func normalize(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s {
            if ch.isWhitespace { continue }
            switch ch {
            case "(": out.append("（")
            case ")": out.append("）")
            default: out.append(contentsOf: ch.lowercased())
            }
        }
        return out
    }

    private static let index: [String: Exercise] = Dictionary(all.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
    private static let normalizedIndex: [String: String] =
        Dictionary(all.map { (normalize($0.name), $0.name) }, uniquingKeysWith: { a, _ in a })

    /// 名称表解析结果：归一化名字 → (原名, 标准动作, 变体)
    private static let names: [String: (name: String, ref: ExerciseRef)] = {
        var map: [String: (String, ExerciseRef)] = [:]
        for line in nameTable.split(separator: "\n") {
            guard let eq = line.range(of: " = ") else { continue }
            let name = String(line[..<eq.lowerBound]).trimmingCharacters(in: .whitespaces)
            let target = line[eq.upperBound...]
            let parts = target.components(separatedBy: " · ")
            let ref = ExerciseRef(base: parts[0].trimmingCharacters(in: .whitespaces),
                                  variant: parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : nil)
            map[normalize(name)] = (name, ref)
        }
        return map
    }()

    /// 内置变体：标准动作 → 变体（按显示顺序）
    private static let variantsByBase: [String: [String]] = {
        var map: [String: [String]] = [:]
        for line in variantTable.split(separator: "\n") {
            guard let colon = line.range(of: ": ") else { continue }
            let base = String(line[..<colon.lowerBound]).trimmingCharacters(in: .whitespaces)
            map[base] = line[colon.upperBound...].components(separatedBy: ", ").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        return map
    }()

    /// 变体 → 名称表里对应的全名（用于查变体的指导要点）
    private static let fullNameOfVariant: [ExerciseRef: String] = {
        var map: [ExerciseRef: String] = [:]
        for (_, v) in names where v.ref.variant != nil { if map[v.ref] == nil || v.name.count < map[v.ref]!.count { map[v.ref] = v.name } }
        return map
    }()

    /// 某个动作的全部别名（用于搜索和详情页）
    static let aliasesByName: [String: [String]] = {
        var map: [String: [String]] = [:]
        for (_, v) in names where v.ref.variant == nil { map[v.ref.base, default: []].append(v.name) }
        return map.mapValues { $0.sorted() }
    }()

    /// 某个动作的变体全名（搜索用）：标准动作 → [(全名, 变体)]
    private static let variantNamesByBase: [String: [(name: String, variant: String)]] = {
        var map: [String: [(String, String)]] = [:]
        for (_, v) in names { if let variant = v.ref.variant { map[v.ref.base, default: []].append((v.name, variant)) } }
        return map
    }()

    /// 某个内置动作的变体全名（模糊搜索用）
    static func variantFullNames(of base: String) -> [(name: String, variant: String)] { variantNamesByBase[base] ?? [] }

    /// 名称表全部条目（测试 / 检查用）
    static var nameEntries: [(name: String, ref: ExerciseRef)] { names.values.map { ($0.name, $0.ref) } }

    // MARK: 解析

    /// 把任意叫法解析成「标准动作 + 变体」：标准名 → 别名 → 变体全名；找不到返回 nil
    static func resolve(_ name: String) -> ExerciseRef? {
        if index[name] != nil { return ExerciseRef(base: name, variant: nil) }
        let n = normalize(name)
        if let base = normalizedIndex[n] { return ExerciseRef(base: base, variant: nil) }
        if let hit = names[n], index[hit.ref.base] != nil { return hit.ref }
        return nil
    }

    /// 按名字找动作；别名和变体全名返回对应的标准动作
    static func named(_ name: String) -> Exercise? { resolve(name).flatMap { index[$0.base] } }

    /// 别名 / 变体全名 → 标准名（找不到原样返回，自建动作就是这种情况）
    static func canonicalName(_ name: String) -> String { resolve(name)?.base ?? name }

    /// 名字本身隐含的变体（旧数据「宽距卧推」→「宽距」）
    static func impliedVariant(_ name: String) -> String? { resolve(name)?.variant }

    /// 内置动作的变体（按显示顺序）
    static func builtinVariants(of base: String) -> [String] { variantsByBase[base] ?? [] }

    /// 变体的指导要点（名称表里有对应的独立指导时）：如「卧推 · 宽距」→ 宽距卧推的要点
    static func variantGuide(base: String, variant: String) -> GuideVariant? {
        guard let full = fullNameOfVariant[ExerciseRef(base: base, variant: variant)] else { return nil }
        return ExerciseGuides.variants[full]
    }

    // MARK: 搜索

    /// 搜索：名字、别名、变体名或变体全名包含关键词
    static func matches(_ e: Exercise, query: String) -> Bool { match(e, query: query) != nil }

    /// 搜索结果：nil = 不匹配；.some(nil) = 名字或别名匹配；.some(变体) = 只有某个变体匹配（选中时预选这个变体）
    static func match(_ e: Exercise, query: String) -> String?? {
        let q = normalize(query)
        guard !q.isEmpty else { return .some(nil) }
        if normalize(e.name).contains(q) || e.aliases.contains(where: { normalize($0).contains(q) }) { return .some(nil) }
        // 变体名完全相同优先，其次变体全名（拉杆坐姿划船（宽握）），再其次变体名包含关键词
        if let v = e.variants.first(where: { normalize($0) == q }) { return .some(v) }
        if e.custom == nil, let hit = (variantNamesByBase[e.name] ?? []).first(where: { normalize($0.name).contains(q) }) {
            return .some(hit.variant)
        }
        if let v = e.variants.first(where: { normalize($0).contains(q) }) { return .some(v) }
        return nil
    }
}

extension WeightUnit {
    /// iOS 端：按动作名（别名、变体全名也行）查器械后解析单位；动作库里没有的（自建动作）按动作设置 / 训练单位
    static func forExercise(_ name: String) -> WeightUnit {
        forExercise(name: ExerciseLibrary.canonicalName(name), equipment: ExerciseLibrary.named(name)?.equipment.rawValue)
    }
}
