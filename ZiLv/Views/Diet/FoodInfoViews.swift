import SwiftUI
import SwiftData

// MARK: - ⓘ：打开只读的食物详情

/// 食材 / 成品行右边的 ⓘ：只打开「食物详情」（只读），不触发这一行本身的动作
struct FoodInfoButton: View {
    let target: FoodInfoTarget
    @State private var shown: FoodInfoTarget?

    var body: some View {
        Button { FoodRowTap.dispatch(.info, primary: {}, info: { shown = target }) } label: {
            Image(systemName: "info.circle").imageScale(.large).foregroundStyle(Color.brand)
                .frame(minWidth: 32, minHeight: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("食物详情")
        .accessibilityIdentifier("food.info")
        .sheet(item: $shown) { FoodInfoSheet(target: $0) }
    }
}

/// 列表里可点的一行食物 + 右边的 ⓘ。整行和 ⓘ 是两个独立的按钮（List 里同一行的两个 borderless / plain 按钮各管各的）
struct FoodPickRow<Label: View>: View {
    let target: FoodInfoTarget?
    var anchor: TourAnchor? = nil
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        HStack(spacing: 6) {
            Button { FoodRowTap.dispatch(.row, primary: action, info: {}) } label: {
                label().contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .tourAnchor(anchor)
            // 使用指南指向的那一行（例如「食物库」第一行 food.first），界面测试按它找
            .accessibilityIdentifier(anchor?.id ?? "")
            if let target { FoodInfoButton(target: target) }
        }
    }
}

// MARK: - 记录详情里的「食物库」行

/// 记录 / 菜谱里的一样食物：左边图片，中间名称和每 100 g 热量、内置 / 自定义标签，右边 ⓘ（没对上食物库时没有）
struct FoodLibraryItemRow: View {
    let ingredient: Ingredient
    let target: FoodInfoTarget?
    /// 显示这一样的用量（菜的每样食材）
    var showAmount = false

    var body: some View {
        HStack(spacing: 10) {
            thumbnail
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(ingredient.displayName).lineLimit(1)
                    FoodTag(text: tag, color: target == nil ? .orange : (tagIsCustom ? .brand : .secondary))
                }
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if let target { FoodInfoButton(target: target) }
        }
        .accessibilityIdentifier("entry.food")
    }

    @ViewBuilder private var thumbnail: some View {
        switch target {
        case .custom(let c):
            FoodThumbnail(foodName: c.name, variant: c.variant, source: c.source, photo: c.photoData, size: 44)
        case .restaurant(_, let item):
            FoodThumbnail(dishName: item.name, category: item.category, size: 44)
        case .recipe(let r):
            FoodThumbnail(dishName: r.name, size: 44)
        default:
            FoodThumbnail(foodName: ingredient.name, variant: ingredient.variant, source: ingredient.source, size: 44)
        }
    }

    private var tagIsCustom: Bool { if case .custom = target { return true } else { return false } }

    private var tag: String {
        switch target {
        case .builtIn: return "内置"
        case .custom: return "自定义"
        case .restaurant: return "快餐"
        case .recipe: return "菜谱"
        case nil: return ingredient.source == .photoAI ? "识别估算" : "不在食物库"
        }
    }

    private var detail: String {
        var parts: [String] = []
        if let d = ingredient.density {
            let v = VolumeUnit.current
            parts.append("\(Int((ingredient.per100.kcal * d * v.referenceML / 100).rounded())) 千卡/\(v.referenceText)")
        } else {
            parts.append("\(Int(ingredient.per100.kcal.rounded())) 千卡/100 克")
        }
        if showAmount { parts.append(ingredient.amountText) }
        return parts.joined(separator: " · ")
    }
}

/// 饮食记录详情页的「食物库」分区：成品一行，菜每样食材一行；手动输入的没有明细，只显示名称
struct EntryFoodLibrarySection: View {
    let entry: FoodEntry
    @Query private var customFoods: [CustomFood]

    var body: some View {
        let rows = FoodInfoResolver.rows(for: entry, customFoods: customFoods)
        Section {
            if rows.isEmpty {
                HStack(spacing: 10) {
                    FoodThumbnail(foodName: entry.name, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) { Text(entry.name).lineLimit(1); FoodTag(text: "不在食物库", color: .orange) }
                        Text("\(entry.source.title)，没有对应的食物库条目").font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    FoodLibraryItemRow(ingredient: r.ingredient, target: r.target, showAmount: rows.count > 1)
                }
            }
        } header: {
            Text(entry.detailKind == .dish ? "食物库 · 食材" : "食物库")
        } footer: {
            if rows.contains(where: { $0.target != nil }) { Text("点 ⓘ 看食物库里的详情（只读）。") }
        }
    }
}

// MARK: - 食物详情（只读）

struct FoodInfoSheet: View {
    let target: FoodInfoTarget
    @Environment(\.dismiss) private var dismiss
    @Query private var customFoods: [CustomFood]
    /// 内置食物：看哪个状态（只是查看，不改任何数据）
    @State private var variant: String?

    private var shownTarget: FoodInfoTarget {
        if case .builtIn(let f, let v) = target { return .builtIn(f, variant: variant ?? v) }
        return target
    }

    var body: some View {
        let info = FoodInfo.make(shownTarget)
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 8) {
                        thumbnail
                        Text(info.name).font(.title3.bold()).multilineTextAlignment(.center)
                        if let s = info.subtitle { Text(s).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                        HStack(spacing: 6) {
                            ForEach(info.tags, id: \.self) { FoodTag(text: $0, color: $0 == "自定义" ? .brand : .secondary) }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("foodInfo.header")
                    if info.variants.count > 1, case .builtIn(_, let v) = target {
                        Picker("状态", selection: Binding(get: { variant ?? v }, set: { variant = $0 })) {
                            ForEach(info.variants, id: \.self) { Text($0).tag($0) }
                        }
                    }
                }
                Section {
                    MicroNutrientRows(micros: info.micros, macros: info.per100.nutrition(grams: 100))
                    GlycemicRows(ingredients: info.glycemic)
                } header: {
                    Text(info.liquidDensity == nil ? "营养（每 100 克）" : "营养（每 100 克，密度 \(info.liquidDensity!.cleanString) 克/毫升）")
                }
                if !info.units.isEmpty {
                    Section("份量") {
                        ForEach(info.units, id: \.name) { u in
                            LabeledContent("1 \(u.name)（\(u.grams.cleanString) 克）",
                                           value: "\(Int((info.per100.kcal * u.grams / 100).rounded())) 千卡")
                        }
                    }
                }
                if !info.recipeIngredients.isEmpty {
                    Section("食材（当前用量）") {
                        ForEach(info.recipeIngredients) { i in
                            FoodLibraryItemRow(ingredient: i, target: FoodInfoResolver.resolve(i, customFoods: customFoods), showAmount: true)
                        }
                    }
                }
                if let text = info.ingredientsText {
                    Section("配料表") { Text(text).font(.footnote).textSelection(.enabled) }
                }
                FoodNutritionAnalysisSection(input: info.analysis, title: info.analysisTitle)
                if let b = info.barcode {
                    Section { LabeledContent("条码", value: b).monospacedDigit() }
                }
                Section {
                    ForEach(info.sources, id: \.self) { Text($0).font(.footnote) }
                } header: { Text("数据来源") } footer: {
                    Text(info.origin == .custom ? "这里只能查看；要修改请到「管理食物库」。" : "这里只能查看。")
                }
            }
            .navigationTitle("食物详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .accessibilityIdentifier("foodInfo.sheet")
    }

    @ViewBuilder private var thumbnail: some View {
        switch target {
        case .builtIn(let f, _): FoodThumbnail(foodName: f.name, source: .database, size: 96)
        case .custom(let c): FoodThumbnail(foodName: c.name, variant: c.variant, source: c.source, photo: c.photoData, size: 96)
        case .restaurant(_, let item): FoodThumbnail(dishName: item.name, category: item.category, size: 96)
        case .recipe(let r): FoodThumbnail(dishName: r.name, size: 96)
        }
    }
}

#if DEBUG
/// 调试截图：食物详情（-debugScreen foodinfo，可配 -debugFoodInfo 名称）
struct FoodInfoDebugScreen: View {
    var body: some View {
        let name = UserDefaults.standard.string(forKey: "debugFoodInfo") ?? "牛奶"
        if let (r, item) = FoodInfoResolver.restaurantItem(named: name) {
            FoodInfoSheet(target: .restaurant(r, item))
        } else {
            let f = FoodDatabase.named(name) ?? FoodDatabase.all[0]
            FoodInfoSheet(target: .builtIn(f, variant: f.defaultVariant.label))
        }
    }
}
#endif
