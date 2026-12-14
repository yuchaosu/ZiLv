import Foundation

/// 训练的名称规则（iPhone 和手表共用）。
///
/// 「力量日 / 有氧日 / 休息 / 柔韧」是计划里**这一天的性质**，不是训练的名称：
/// 训练显示实际做的项目——有氧显示项目名（「跑步」「跑步 + 跳绳」「跑步等 3 项」），
/// 力量按部位（「胸 + 三头」），部位太多 / 有全身动作概括不了时叫「综合训练」。
/// 用户自己起的名字照旧优先。
enum WorkoutTitles {
    /// 力量内容杂、概括不了时的名称
    static let mixedStrength = "综合训练"
    /// 什么都没有时
    static let fallback = "训练"
    /// 减量周训练标题的后缀
    static let deloadSuffix = "（减量）"
    /// 力量部位最多列几个，再多就叫「综合训练」
    static let maxStrengthParts = 3
    /// 有氧项目最多列几个，再多就「跑步等 3 项」
    static let maxCardioNames = 2

    /// 日子的性质 / 旧版自动写进训练标题的名字（不当作用户起的名字）。HIIT 是训练方式且用来识别 HIIT 日，不在其中
    static let dayNatureNames: Set<String> = [
        "力量日", "有氧日", "休息日", "柔韧日", "训练日",
        "力量", "有氧", "休息", "柔韧", "出行",
        "力量训练", "有氧训练", "训练"
    ]

    /// 去掉减量后缀：(名字, 是否减量)
    static func splitDeload(_ title: String) -> (base: String, deload: Bool) {
        let t = title.trimmingCharacters(in: .whitespaces)
        guard t.hasSuffix(deloadSuffix) else { return (t, false) }
        return (String(t.dropLast(deloadSuffix.count)).trimmingCharacters(in: .whitespaces), true)
    }

    /// 标题是不是「没起名字」：空的，或只是日子的性质（力量日、有氧…，可带「（减量）」）
    static func isGeneric(_ title: String) -> Bool {
        let base = splitDeload(title).base
        return base.isEmpty || dayNatureNames.contains(base)
    }

    /// 新建训练时存进 WorkoutSession.title 的值：日子的性质不当名字存（留空，显示时按实际项目），减量后缀保留
    static func storedTitle(_ dayTitle: String, deload: Bool = false) -> String {
        let (base, wasDeload) = splitDeload(dayTitle)
        let name = dayNatureNames.contains(base) ? "" : base
        return name + (deload || wasDeload ? deloadSuffix : "")
    }

    /// 显示用的标题：用户起的名字优先；否则按实际项目（auto），减量的带上后缀
    static func display(_ title: String, auto: () -> String) -> String {
        guard isGeneric(title) else { return title }
        return auto() + (splitDeload(title).deload ? deloadSuffix : "")
    }

    /// 有氧等项目名：去重，1–2 个用「 + 」连起来，更多「跑步等 3 项」
    static func namesLabel(_ names: [String]) -> String? {
        let list = unique(names)
        guard let first = list.first else { return nil }
        return list.count <= maxCardioNames ? list.joined(separator: " + ") : "\(first)等 \(list.count) 项"
    }

    /// 力量部位：去重，最多 3 个用「 + 」连起来；更多，或含「全身」→「综合训练」
    static func strengthLabel(_ parts: [String]) -> String? {
        let list = unique(parts)
        guard !list.isEmpty else { return nil }
        if list.count > maxStrengthParts || list.contains("全身") { return mixedStrength }
        return list.joined(separator: " + ")
    }

    /// 合成名称：力量部位在前，再是有氧 / 其他项目
    /// - strengthParts: 力量动作的部位（「胸」「三头」）
    /// - strengthNames: 部位不明的力量动作名（自建动作、旧版手表）
    /// - cardio: 有氧项目名；other: 拉伸、球类等
    static func compose(strengthParts: [String], strengthNames: [String] = [], cardio: [String], other: [String] = []) -> String {
        var strength: String?
        if strengthNames.isEmpty {
            strength = strengthLabel(strengthParts)
        } else if strengthParts.isEmpty, unique(strengthNames).count <= maxCardioNames {
            strength = unique(strengthNames).joined(separator: " + ")
        } else {
            let all = unique(strengthParts) + unique(strengthNames)
            strength = all.count <= maxStrengthParts && !all.contains("全身") ? all.joined(separator: " + ") : mixedStrength
        }
        let rest = namesLabel(cardio + other)
        let parts = [strength, rest].compactMap { $0 }
        return parts.isEmpty ? fallback : parts.joined(separator: " + ")
    }

    private static func unique(_ list: [String]) -> [String] {
        var seen: [String] = []
        for s in list where !s.isEmpty && !seen.contains(s) { seen.append(s) }
        return seen
    }
}

extension WorkoutTitles {
    /// 手表上的训练名称（手表没有动作库）：起了名字的照旧；日子性质的按实际项目——
    /// 力量用 iPhone 算好的部位（WatchPlanExercise.titlePart；旧版 iPhone 没发时用动作名），有氧等用项目名（带变体）
    static func watchDisplay(_ title: String, exercises: [WatchFinishedExercise], plan: [WatchPlanExercise]) -> String {
        display(title) {
            let done = exercises.filter { !$0.doneSets.isEmpty }
            var parts: [String] = [], strengthNames: [String] = [], cardio: [String] = []
            for e in done.isEmpty ? exercises : done {
                let pe = plan.first { $0.name == e.name }
                let strength = pe?.isStrength ?? (e.recordType == .weightReps || e.recordType == .reps)
                if strength {
                    if let p = pe?.titlePart { parts.append(p) } else { strengthNames.append(e.displayName) }
                } else {
                    cardio.append(e.displayName)
                }
            }
            return compose(strengthParts: parts, strengthNames: strengthNames, cardio: cardio)
        }
    }
}
