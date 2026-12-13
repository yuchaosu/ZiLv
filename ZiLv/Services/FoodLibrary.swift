import Foundation

// MARK: - 管理食物库：内置食物 + 自己的食物

/// 管理食物库里「隐藏」的内置食物（按内置名称，各状态一起隐藏）。内置数据本身不动，随时可以恢复。
/// 存在 App 自己的设置（UserDefaults.standard）里：备份时随 settings.plist 一起导出，「初始化」清空设置时一并清掉；
/// 没有数据库字段，不涉及迁移。
enum HiddenBuiltInFoods {
    static let key = "hiddenBuiltInFoods"

    /// 存储格式：每行一个名称（@AppStorage 能直接观察的字符串）
    static func parse(_ raw: String) -> Set<String> {
        Set(raw.split(separator: "\n").map(String.init).filter { !$0.isEmpty })
    }

    static func encode(_ names: Set<String>) -> String { names.sorted().joined(separator: "\n") }

    static func names(_ d: UserDefaults = .standard) -> Set<String> { parse(d.string(forKey: key) ?? "") }

    /// 隐藏一条内置食物。使用指南进行中不保存
    @MainActor
    static func hide(_ name: String, in d: UserDefaults = .standard) {
        guard !TutorialCenter.isActive, FoodDatabase.named(name) != nil else { return }
        var s = names(d)
        s.insert(name)
        d.set(encode(s), forKey: key)
    }

    /// 恢复显示（nil = 全部恢复）。使用指南进行中不保存
    @MainActor
    static func restore(_ name: String?, in d: UserDefaults = .standard) {
        guard !TutorialCenter.isActive else { return }
        var s = names(d)
        if let name { s.remove(name) } else { s.removeAll() }
        if s.isEmpty { d.removeObject(forKey: key) } else { d.set(encode(s), forKey: key) }
    }
}

/// 管理食物库的列表：内置食物按拼音首字母分节（排序预先算好一次），自己的食物按新建时间
enum FoodLibrary {
    struct LetterSection: Identifiable, Equatable {
        let letter: String
        let foods: [FoodItem]
        var id: String { letter }
    }

    /// 排序用的拼音（小写、去声调）
    static func sortKey(_ name: String) -> String {
        (name.applyingTransform(.mandarinToLatin, reverse: false)?
            .applyingTransform(.stripDiacritics, reverse: false) ?? name).lowercased()
    }

    /// 全部内置食物，按拼音排好、按首字母分节（A–Z，其余归到 #）。只算一次
    static let builtInSections: [LetterSection] = sections(FoodDatabase.all)

    static func sections(_ items: [FoodItem]) -> [LetterSection] {
        let keyed = items.map { (sortKey($0.name), $0) }.sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1.name < $1.1.name }
        var out: [LetterSection] = []
        var cur = "", bucket: [FoodItem] = []
        for (k, f) in keyed {
            let c = k.first.map { String($0).uppercased() } ?? "#"
            let letter = c.count == 1 && ("A"..."Z").contains(c) ? c : "#"
            if letter != cur, !bucket.isEmpty { out.append(LetterSection(letter: cur, foods: bucket)); bucket = [] }
            cur = letter
            bucket.append(f)
        }
        if !bucket.isEmpty { out.append(LetterSection(letter: cur, foods: bucket)) }
        // # 放最后
        return out.filter { $0.letter != "#" } + out.filter { $0.letter == "#" }
    }

    /// 去掉隐藏的（没有隐藏时直接用预先算好的）
    static func visibleSections(hidden: Set<String>) -> [LetterSection] {
        guard !hidden.isEmpty else { return builtInSections }
        return builtInSections.compactMap { s in
            let fs = s.foods.filter { !hidden.contains($0.name) }
            return fs.isEmpty ? nil : LetterSection(letter: s.letter, foods: fs)
        }
    }

    /// 某一栏里的内置食物：只放在「食材」栏（内置库是原料和常见菜；快餐店的菜品不在这里）
    static func builtInCount(tab: FoodKind, hidden: Set<String>) -> Int {
        tab == .ingredient ? FoodDatabase.all.count - FoodDatabase.all.filter { hidden.contains($0.name) }.count : 0
    }

    /// 已隐藏的内置食物（按拼音排序；名称已不在内置库里的忽略）
    static func hiddenFoods(_ hidden: Set<String>) -> [FoodItem] {
        builtInSections.flatMap(\.foods).filter { hidden.contains($0.name) }
    }
}

extension SmartResult where Element == FoodItem {
    /// 去掉隐藏的内置食物（命中、建议都去掉）
    func excludingHidden(_ hidden: Set<String>) -> SmartResult<FoodItem> {
        guard !hidden.isEmpty else { return self }
        var r = self
        r.hits = hits.filter { !hidden.contains($0.element.name) }
        r.suggestions = suggestions.filter { !hidden.contains($0.name) }
        guard !isEmptyQuery else { return r }
        // 完全一致 / 字面匹配按剩下的重新判断（被隐藏的那条不算）
        r.hasExact = r.hits.contains { $0.tier?.isExact == true || $0.tier == .pinyinExact }
        r.hasLiteral = r.hits.contains { h in
            guard h.kind == .name, let t = h.tier else { return false }
            return t.isLiteral || t == .pinyinExact || t == .pinyinPrefix
        }
        return r
    }
}
