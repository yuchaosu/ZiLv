import SwiftUI
import SwiftData

/// 可编辑的食材清单：每行 = 食材 · 状态 + 数量 + 单位
struct IngredientListEditor: View {
    @Binding var ingredients: [Ingredient]
    var title: String = "食材"
    /// 所在表单的滚动代理：加了食材后滚到新的一行
    var scrollProxy: ScrollViewProxy? = nil
    @State private var showPicker = false

    var body: some View {
        Section {
            ForEach($ingredients) { $item in
                IngredientRow(item: $item)
                    .tourAnchor(item.id == ingredients.first?.id ? "recipe.firstIngredient" : nil)
                    .tourAnchor(item.id == ingredients.first?.id ? "ingredients.first" : nil)
            }
            .onDelete { ingredients.remove(atOffsets: $0) }
            .onMove { ingredients.move(fromOffsets: $0, toOffset: $1) }
            Button {
                // 先收起键盘：否则选完食材后焦点回到之前的输入框，页面跳回去
                dismissKeyboard()
                showPicker = true
            } label: { Label("添加食材", systemImage: "plus.circle") }
                .id(AppendAnchor.add)
                .tourAnchor("recipe.addIngredient")
                .sheet(isPresented: $showPicker) {
                    FoodPickerView {
                        ingredients.append($0)
                        scrollProxy?.scrollAfterAppend(to: AppendAnchor.add)
                    }
                    .tourScreen("foodPicker")
                }
        } header: {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int(ingredients.totalGrams)) g · \(Int(ingredients.totalNutrition.calories)) 千卡")
            }
        } footer: {
            Text("点状态标签切换生/熟、去皮/带皮、水煮/煎/炒等；左滑删除。克数均为可食部。")
        }
    }
}

struct IngredientRow: View {
    @Binding var item: Ingredient
    @FocusState private var focused: Bool

    private var food: FoodItem? { item.source == .database ? FoodDatabase.named(item.name) : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                FoodThumbnail(foodName: item.name, variant: item.variant, source: item.source, size: 32)
                Text(item.name).font(.body)
                if let food, food.hasVariants {
                    Menu {
                        ForEach(food.variants, id: \.label) { v in
                            Button(v.label) { apply(v, of: food) }
                        }
                    } label: {
                        Text(item.variant).font(.caption.bold())
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color.brand.opacity(0.15), in: Capsule())
                            .foregroundStyle(Color.brand)
                    }
                } else if !item.variant.isEmpty {
                    Text(item.variant).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(Int(item.nutrition.calories)) 千卡").font(.subheadline.monospacedDigit())
            }
            HStack(spacing: 8) {
                Button { step(-1) } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                TextField("数量", value: $item.amount.emptyWhenZero, format: .number)
                    .keyboardType(.decimalPad)
                    .focused($focused)
                    .multilineTextAlignment(.center)
                    .frame(width: 64)
                    .padding(.vertical, 4)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 6))
                Button { step(1) } label: { Image(systemName: "plus.circle") }.buttonStyle(.borderless)
                Menu {
                    ForEach(units, id: \.self) { u in
                        Button(unitLabel(u)) { item.switchUnit(to: u) }
                    }
                } label: {
                    HStack(spacing: 2) { Text(item.unit); Image(systemName: "chevron.up.chevron.down").font(.caption2) }
                }
                Spacer()
                if let note = conversionNote {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
            }
            Text("蛋白 \(item.nutrition.protein, specifier: "%.1f") · 碳水 \(item.nutrition.carbs, specifier: "%.1f") · 脂肪 \(item.nutrition.fat, specifier: "%.1f") g")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    /// 液体：设置里的体积单位（默认毫升）在前；固体：克在前
    private var units: [String] {
        let vol = VolumeUnit.current.symbol
        var list = item.isLiquid ? [vol, "g"] : ["g"]
        let u = food.map { $0.unit(for: $0.variant(item.variant) ?? $0.defaultVariant) }
            ?? (Ingredient.isMetric(item.unit) ? item.altUnit : item.unit)
        if let u, !Ingredient.isMetric(u) { list.append(u) }
        // 自建食物的全部常用单位 / 份量单位
        for o in item.unitOptions ?? [] where !list.contains(o.name) { list.append(o.name) }
        if !list.contains(item.unit) { list.append(item.unit) }
        // 美制单位：液体用液量盎司，固体用盎司 / 磅
        if item.isLiquid {
            // 另一种体积单位放最后（公制 ↔ 美制）
            for v in VolumeUnit.allCases.map(\.symbol) where !list.contains(v) { list.append(v) }
        } else {
            for us in ["oz", "lb"] where !list.contains(us) { list.append(us) }
            if ["杯", "罐", "盒", "瓶"].contains(u ?? ""), !list.contains("fl oz") { list.append("fl oz") }
        }
        return list
    }

    private func unitLabel(_ u: String) -> String {
        if u == "g" { return "克 (g)" }
        if u == Ingredient.ml { return "毫升 (mL)" }
        if u == "fl oz" && item.isLiquid { return "液量盎司 (fl oz)" }
        if item.isLiquid, let d = item.density {
            return "\(u)（≈\(VolumeUnit.current.text(item.gramsPerUnit(u) / d))）"
        }
        return "\(u)（≈\(item.gramsPerUnit(u).cleanStringOne) g）"
    }

    /// 数量旁边的换算说明：份量单位 → 毫升（或 fl oz）/ 克；体积单位且密度不是 1 时 → 克
    private var conversionNote: String? {
        if item.unit == "g" { return nil }
        if item.isLiquid, Ingredient.isVolume(item.unit) {
            if item.unit != VolumeUnit.current.symbol, let ml = item.milliliters { return "≈" + VolumeUnit.current.text(ml) }
            guard let d = item.density, abs(d - 1) > 0.01 else { return nil }
            return "≈\(Int(item.grams.rounded())) g"
        }
        if let ml = item.milliliters { return "≈" + VolumeUnit.current.text(ml) }
        return "≈\(Int(item.grams)) g"
    }

    private func step(_ dir: Double) {
        let delta = Ingredient.isMetric(item.unit) ? (item.amount >= 100 ? 10.0 : 5.0) : 0.5
        item.amount = max(0, item.amount + dir * delta)
    }

    private func apply(_ v: FoodVariant, of food: FoodItem) {
        let grams = item.grams
        item.variant = v.label
        item.per100 = v.per100
        item.unitGrams = food.unitGrams(for: v)
        if !Ingredient.isMetric(item.unit) {
            item.unit = food.unit(for: v)
            // 生熟切换时数量（个数）通常不变，克数按新状态的单位重量变化
        } else {
            item.amount = (grams / item.gramsPerUnit(item.unit)).rounded()
        }
    }
}

/// 选择食材：内置库 + 自建食物；找不到时可扫成分表、扫条码或手动新建
struct FoodPickerView: View {
    var dismissOnPick = true
    /// 记一餐还是做菜谱：只影响自建食物的默认单位和两节的先后
    var use: FoodUse = .recipe
    var onPick: (Ingredient) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \CustomFood.createdAt, order: .reverse) private var customFoods: [CustomFood]
    @State private var query = ""
    @State private var showLabel = false
    @State private var showBarcode = false
    @State private var manualKind: FoodKind?
    @State private var editing: CustomFood?
    @State private var builtInEdit: BuiltInEditTarget?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { showLabel = true } label: { Label("拍营养成分表（成品）", systemImage: "doc.text.viewfinder") }
                    Button { showBarcode = true } label: { Label("扫条码（Open Food Facts）", systemImage: "barcode.viewfinder") }
                    Menu {
                        ForEach(FoodKind.allCases) { k in
                            Button { manualKind = k } label: { Label("新建\(k.title)", systemImage: k.symbol) }
                        }
                    } label: { Label("手动新建食材 / 成品", systemImage: "square.and.pencil") }
                }
                let builtIns = FoodDatabase.search(query)
                // 基于内置复制的自定义食材放在它的内置原条目上方；原条目不在结果里时归到「我的食材」
                let copies = CustomFood.copiesByBuiltIn(customFoods, shown: builtIns)
                CustomFoodSections(foods: customFoods.filter { (query.isEmpty || $0.displayName.localizedCaseInsensitiveContains(query))
                                                               && !copies.placed.contains($0.persistentModelID) },
                                   use: use, onPick: { pick($0.ingredient(for: use)) }, editing: $editing)
                Section("食物库") {
                    ForEach(builtIns) { f in
                        ForEach(copies.byName[f.name] ?? []) { c in
                            Button { pick(c.ingredient(for: use)) } label: { CustomFoodRow(food: c) }
                                .swipeActions {
                                    Button("删除", role: .destructive) { context.delete(c) }
                                    Button("编辑") { editing = c }.tint(.brand)
                                }
                        }
                        Button { pick(f.pickedIngredient()) } label: {
                            row(f.name, detail: f.hasVariants ? f.variants.map(\.label).joined(separator: " / ") : f.servingText,
                                kcal: f.kcal, liquidDensity: f.density, builtInTag: copies.byName[f.name] != nil)
                        }
                        .tourAnchor(f.id == builtIns.first?.id ? "food.first" : nil)
                        .builtInFoodEditActions(f) { t in
                            // 已经复制过这一条：直接编辑那份副本
                            if let c = customFoods.first(where: { $0.basedOnBuiltInKey == t.id }) { editing = c } else { builtInEdit = t }
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "鸡蛋、鸡腿、米饭…")
            .navigationTitle("选择食材")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.tourAnchor("foodSearch.cancel") } }
            .sheet(isPresented: $showLabel) { NutritionLabelScanView { pick($0.ingredient(for: use)) } }
            .sheet(isPresented: $showBarcode) { BarcodeLookupView { pick($0.ingredient(for: use)) } }
            .sheet(item: $manualKind) { k in CustomFoodFormView(initialName: query, kind: k) { pick($0.ingredient(for: use)) } }
            .sheet(item: $editing) { f in CustomFoodFormView(existing: f) { _ in } }
            .sheet(item: $builtInEdit) { t in CustomFoodFormView(builtIn: t.food, builtInVariant: t.variant) }
        }
    }

    /// 液体的热量按每 100 mL（或每 8 fl oz，按设置）显示（= 每 100 g × 密度 × 体积）
    private func row(_ name: String, detail: String, kcal: Double, liquidDensity: Double? = nil, builtInTag: Bool = false) -> some View {
        HStack {
            FoodThumbnail(foodName: name, source: .database, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(name).foregroundStyle(.primary)
                    if builtInTag { FoodTag(text: "内置") }
                }
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(liquidDensity.map {
                let v = VolumeUnit.current
                return "\(Int((kcal * $0 * v.referenceML / 100).rounded())) 千卡/\(v.referenceText)"
            } ?? "\(Int(kcal)) 千卡/100g").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }

    private func pick(_ i: Ingredient) {
        onPick(i)
        if dismissOnPick { dismiss() }
    }
}
