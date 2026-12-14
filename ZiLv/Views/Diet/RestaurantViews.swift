import SwiftUI
import SwiftData

/// 快餐店：按官方营养数据点选记录
struct RestaurantListView: View {
    @State var meal: MealType
    let date: Date
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if RestaurantMenus.all.isEmpty {
                    ContentUnavailableView("暂无餐厅数据", systemImage: "takeoutbag.and.cup.and.straw")
                }
                ForEach(RestaurantMenus.all) { r in
                    NavigationLink {
                        RestaurantMenuView(restaurant: r, meal: meal, date: date) { dismiss() }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(r.name)  \(r.nameZh)").font(.headline)
                            Text("\(r.items.count) 个菜品 · 官方数据 \(r.retrieved)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .tourAnchor(r.id == RestaurantMenus.all.first?.id ? "restaurant.first" : nil)
                }
            }
            .navigationTitle("快餐店")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.tourAnchor("restaurantList.cancel") } }
        }
        .tourScreen("restaurantList")
    }
}

struct RestaurantMenuView: View {
    let restaurant: RestaurantMenu
    @State var meal: MealType
    let date: Date
    var onDone: () -> Void
    @State private var query = ""
    @State private var category: String?
    @State private var selected: RestaurantItem?

    var body: some View {
        let search = FoodSearch.run(query, index: FuzzyIndex(restaurant.items.filter { category == nil || $0.category == category }) { i in
            [.name(i.name)] + (i.nameZh.map { [.alias($0)] } ?? []) + [.alias(i.category)]
        }, facts: FoodFacts.restaurant, embedText: { $0.nameZh ?? $0.name })
        let items = search.elements
        let reasons = Dictionary(search.hits.map { ($0.element.id, $0.kind == .name && !search.showsSimilarHeader ? nil : $0.reason) },
                                 uniquingKeysWith: { a, _ in a })
        // 使用指南指向的第一个菜品
        let firstID = search.showsSimilarHeader ? items.first?.id
            : groupedCategories(items).first.flatMap { c in items.first { $0.category == c } }?.id
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        chip("全部", category == nil) { category = nil }
                        ForEach(restaurant.categories, id: \.self) { c in chip(c, category == c) { category = c } }
                    }
                }
                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
            }
            IntentChipsRow(chips: search.chips, query: $query)
            if items.isEmpty && !query.isEmpty {
                SearchSuggestionsRow(suggestions: search.suggestions.map(\.displayName), query: $query)
            }
            ForEach(search.showsSimilarHeader ? [search.headerText] : groupedCategories(items), id: \.self) { c in
                Section(c) {
                    ForEach(search.showsSimilarHeader ? items : items.filter { $0.category == c }) { item in
                        FoodPickRow(target: .restaurant(restaurant, item), anchor: item.id == firstID ? "restaurantMenu.first" : nil) {
                            selected = item
                        } label: {
                            HStack {
                                FoodThumbnail(dishName: item.name, category: item.category, size: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.displayName).foregroundStyle(.primary)
                                    Text(macroLine(item)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                SearchReasonTag(text: reasons[item.id] ?? nil)
                                Text("\(Int(item.calories)) 千卡").font(.subheadline.monospacedDigit()).foregroundStyle(.primary)
                            }
                        }
                    }
                }
            }
            Section {
                Text("数据来源：\(restaurant.source)（\(restaurant.retrieved) 获取）").font(.caption2)
                if let note = restaurant.note { Text(note).font(.caption2) }
                Text("以官方数据为准；菜单和配方可能变化，定制（去酱、加料）会影响热量。").font(.caption2)
            }
            .foregroundStyle(.secondary)
        }
        .searchable(text: $query, prompt: "Big Mac、Chicken Sandwich…")
        .task { await SemanticEmbedder.prewarmInBackground(restaurant.items.map { $0.nameZh ?? $0.name }) }
        .navigationTitle(restaurant.name)
        .tourScreen("restaurantMenu")
        .sheet(item: $selected) { item in
            RestaurantItemSheet(restaurant: restaurant, item: item, meal: meal, date: date) { onDone() }
                .presentationDetents([.medium, .large])
        }
    }

    private func groupedCategories(_ items: [RestaurantItem]) -> [String] {
        restaurant.categories.filter { c in items.contains { $0.category == c } }
    }

    private func macroLine(_ i: RestaurantItem) -> String {
        var parts: [String] = []
        if let p = i.protein { parts.append("蛋白 \(p.cleanString) 克") }
        if let c = i.carbs { parts.append("碳水 \(c.cleanString) 克") }
        if let f = i.fat { parts.append("脂肪 \(f.cleanString) 克") }
        if let na = i.sodium { parts.append("钠 \(Int(na))mg") }
        if let s = i.serving { parts.append(s) }
        return parts.joined(separator: " · ")
    }

    private func chip(_ title: String, _ on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline)
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(on ? Color.brand : Color(.tertiarySystemFill), in: Capsule())
                .foregroundStyle(on ? .white : .primary)
        }
        .buttonStyle(.plain)
    }
}

struct RestaurantItemSheet: View {
    let restaurant: RestaurantMenu
    let item: RestaurantItem
    @State var meal: MealType
    let date: Date
    var onDone: () -> Void
    @Environment(\.modelContext) private var context
    @Environment(HealthKitManager.self) private var health
    @Environment(\.dismiss) private var dismiss
    /// 份数留空（0），选了才能记录
    @State private var servings: Double = 0
    /// ± 最多加到的份数
    static let maxServings = 10.0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        FoodThumbnail(dishName: item.name, category: item.category, size: 120)
                        Spacer()
                    }
                    Picker("餐次", selection: $meal) {
                        ForEach(MealType.allCases) { Text($0.title).tag($0) }
                    }
                    // ± 按整份加减（1.3 按 + 变 2）；按 − 到 0 =「份数未选」。半份等小数在框里手动输入
                    Stepper {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text("份数")
                                Spacer()
                                TextField("未选", value: $servings.emptyWhenZero, format: .number.precision(.fractionLength(0...2)))
                                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit()
                                    .frame(maxWidth: 60)
                                Text("份").foregroundStyle(.secondary)
                            }
                            if let s = item.serving {
                                Text("每份 \(s)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } onIncrement: {
                        servings = min(Self.maxServings, FoodMeasure.countUp(servings))
                    } onDecrement: {
                        servings = FoodMeasure.countDown(servings, minimum: 0)
                    }
                    .tourAnchor("restaurantItem.servings")
                    LabeledContent("热量", value: "\(Int(item.calories * servings)) 千卡")
                    NutritionLine(n: item.nutrition.scaled(servings))
                }
                Section("营养分析") {
                    LabelAnalysisView(per100: item.per100, extras: item.extras,
                                      servingGrams: item.gramsPerServing, unit: "份")
                }
            }
            .navigationTitle(item.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.tourAnchor("restaurantItem.cancel") }
                ToolbarItem(placement: .confirmationAction) {
                    Button("记录") {
                        // 使用指南进行中只演示，不记录
                        guard !TutorialCenter.isActive else { return }
                        let ing = item.ingredient(restaurant: restaurant, servings: servings)
                        let entry = FoodEntry(date: date, meal: meal, name: ing.name, ingredients: [ing], source: .database,
                                              note: "官方数据：\(restaurant.source)")
                        RecordStore.addFood(entry, context: context, health: health)
                        dismiss()
                        onDone()
                    }
                    .disabled(servings <= 0)
                    .tourAnchor("restaurantItem.record")
                }
            }
        }
        .tourScreen("restaurantItem")
    }
}
