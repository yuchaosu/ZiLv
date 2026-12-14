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

/// 管理食物库的列表：内置食物按类别分节、节内按拼音排（排序预先算好一次），自己的食物按新建时间。
/// 原有条目和成分表导入的条目混在一起排，不分先后
enum FoodLibrary {
    struct BuiltInSection: Identifiable, Equatable {
        let group: FoodGroup
        let foods: [FoodItem]
        var id: String { group.rawValue }
        var title: String { group.title }
    }

    /// 排序用的拼音（小写、去声调，字与字之间空格）。逐字查拼音（按字缓存，见 SearchText.pinyin）：
    /// 上千个名称整串转写要半秒多，逐字查快得多
    static func sortKey(_ name: String) -> String {
        var out = ""
        var lastHan = false
        for ch in name.lowercased() {
            if let u = ch.unicodeScalars.first, ch.unicodeScalars.count == 1, SearchText.isHan(u.value) {
                let p = SearchText.pinyin(u.value)
                if !out.isEmpty && !out.hasSuffix(" ") { out += " " }
                out += p.isEmpty ? String(ch) : String(decoding: p, as: UTF8.self)
                lastHan = true
            } else {
                if lastHan && (ch.isLetter || ch.isNumber) { out += " " }
                out.append(ch)
                lastHan = false
            }
        }
        return out
    }

    /// 全部内置食物按拼音排好（只算一次；搜索索引也用这个顺序，同分时不按来源排）
    static let pinyinSorted: [FoodItem] = FoodDatabase.all.map { (sortKey($0.name), $0) }
        .sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1.name < $1.1.name }
        .map(\.1)

    /// 全部内置食物，按类别分节（类别顺序见 FoodGroup），节内按拼音。只算一次
    static let builtInSections: [BuiltInSection] = sections(pinyinSorted)

    /// items 已按拼音排好
    static func sections(_ items: [FoodItem]) -> [BuiltInSection] {
        let by = Dictionary(grouping: items, by: \.group)
        return FoodGroup.allCases.compactMap { g in by[g].map { BuiltInSection(group: g, foods: $0) } }
    }

    /// 去掉隐藏的（没有隐藏时直接用预先算好的）
    static func visibleSections(hidden: Set<String>) -> [BuiltInSection] {
        guard !hidden.isEmpty else { return builtInSections }
        return builtInSections.compactMap { s in
            let fs = s.foods.filter { !hidden.contains($0.name) }
            return fs.isEmpty ? nil : BuiltInSection(group: s.group, foods: fs)
        }
    }

    /// 某一栏里的内置食物：只放在「食材」栏（内置库是原料和常见菜；快餐店的菜品不在这里）
    static func builtInCount(tab: FoodKind, hidden: Set<String>) -> Int {
        tab == .ingredient ? FoodDatabase.all.count - hidden.filter { FoodDatabase.named($0) != nil }.count : 0
    }

    /// 已隐藏的内置食物（按拼音排序；名称已不在内置库里的忽略）
    static func hiddenFoods(_ hidden: Set<String>) -> [FoodItem] {
        pinyinSorted.filter { hidden.contains($0.name) }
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
