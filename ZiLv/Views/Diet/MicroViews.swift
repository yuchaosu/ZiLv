import SwiftUI

/// 营养素列表：数值 +（有参考值时）占每日参考量的比例。
/// 不指定 only 时：膳食纤维、钠等常见项直接列出，维生素、矿物质各自折叠成一组。
/// allTargets（分析时显示全部标准）：每行下面列出中国 / 美国 / 欧盟三种参考值，占比只按主标准（targets）算
struct MicroNutrientRows: View {
    let micros: Micros
    var targets: [Micro: MicroReference.Target]? = nil
    var only: [Micro]? = nil
    var allTargets: [HealthStandard: [Micro: MicroReference.Target]]? = nil
    var primary: HealthStandard = .current
    /// 三大营养素：给了时按营养成分表的层级排（脂肪 → 饱和脂肪，碳水 → 糖、膳食纤维）
    var macros: Nutrition? = nil
    /// 热量和三大营养素的建议量（饮食页的当天目标）：给了时这四行也显示占建议的百分比
    var macroTargets: MacroTargets? = nil
    @State private var open: Set<Micro.Group> = []

    var body: some View {
        if let only {
            ForEach(only) { row($0) }
        } else {
            ForEach(Array(NutritionFactsLayout.rows(withMacros: macros != nil).enumerated()), id: \.offset) { _, r in
                switch r.item {
                case .micro(let m): row(m, indent: r.indent)
                case .energy: macroRow("热量", "\(Int((macros?.calories ?? 0).rounded())) 千卡",
                                       intake: macros?.calories, target: macroTargets?.calories, overIsBad: true)
                case .protein: macroRow("蛋白质", String(format: "%.1f 克", macros?.protein ?? 0),
                                        intake: macros?.protein, target: macroTargets?.protein)
                case .fat: macroRow("脂肪", String(format: "%.1f 克", macros?.fat ?? 0),
                                    intake: macros?.fat, target: macroTargets?.fat)
                case .carbs: macroRow("碳水化合物", String(format: "%.1f 克", macros?.carbs ?? 0),
                                      intake: macros?.carbs, target: macroTargets?.carbs)
                }
            }
            ForEach([Micro.Group.vitamin, .mineral], id: \.self) { g in
                DisclosureGroup(isExpanded: Binding(get: { open.contains(g) },
                                                    set: { if $0 { open.insert(g) } else { open.remove(g) } })) {
                    ForEach(g.members) { row($0) }
                } label: {
                    let n = g.members.filter { micros[$0] != nil }.count
                    HStack {
                        Text(g.title).font(.subheadline)
                        Spacer()
                        Text(n > 0 ? "有数据 \(n) / \(g.members.count) 项" : "暂无数据")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("micro-rows-\(g == .vitamin ? "vitamin" : "mineral")")
            }
        }
        if micros.unknownGrams >= 1 {
            Text("有约 \(Int(micros.unknownGrams)) 克食物缺少这些营养素的数据（手动输入、拍照识别的非库内食材等），实际摄入会更多。")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    /// 热量超过目标标橙；三大营养素只给比例（不同饮食模式下多少算好不一样，不上色）
    private func macroRow(_ title: String, _ value: String, intake: Double? = nil, target: Double? = nil,
                          overIsBad: Bool = false) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.subheadline)
            Spacer()
            Text(value).font(.subheadline.monospacedDigit())
            if let intake, let target, let pct = NutrientPercent.value(intake, of: target) {
                Text("\(pct)%")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(overIsBad && pct > 100 ? Color.orange : Color.secondary)
                    .frame(width: 64, alignment: .trailing)
            }
        }
    }

    @ViewBuilder private func row(_ m: Micro, indent: Bool = false) -> some View {
        if let allTargets {
            VStack(alignment: .leading, spacing: 3) {
                singleRow(m, indent: indent)
                referenceColumns(MicroReferenceTable.row(m, intake: micros[m], all: allTargets, primary: primary))
            }
        } else {
            singleRow(m, indent: indent)
        }
    }

    /// 三种参考值（中国 / 美国 / 欧盟），主标准加粗；有 UL 的写在下面
    private func referenceColumns(_ r: MicroReferenceRow) -> some View {
        HStack(alignment: .top, spacing: 4) {
            ForEach(r.columns, id: \.standard) { c in
                VStack(alignment: .leading, spacing: 0) {
                    Text(c.standard.regionName + (c.isLimit ? " 上限" : ""))
                        .font(.system(size: 9, weight: c.isPrimary ? .bold : .regular))
                        .foregroundStyle(c.isPrimary ? Color.brand : .secondary)
                    Text(c.value.map { r.micro.format($0) } ?? "—")
                        .font(.caption2.monospacedDigit().weight(c.isPrimary ? .semibold : .regular))
                        .foregroundStyle(c.isPrimary ? .primary : .secondary)
                    if let u = c.upper {
                        Text("UL \(r.micro.format(u))").font(.system(size: 9).monospacedDigit()).foregroundStyle(.tertiary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(r.micro.unitName).font(.system(size: 9)).foregroundStyle(.tertiary).frame(width: 30, alignment: .trailing)
        }
        .padding(.leading, 2)
        .accessibilityIdentifier("micro-ref-\(r.micro.rawValue)")
    }

    private func singleRow(_ m: Micro, indent: Bool = false) -> some View {
        HStack(spacing: 10) {
            Text(NutritionFactsLayout.title(m.title, indent: indent)).font(.subheadline)
            Spacer()
            if let v = micros[m] {
                let t = targets?[m]
                let overUL = t?.upper.map { v > $0 } ?? false
                VStack(alignment: .trailing, spacing: 1) {
                    Text("\(m.format(v)) \(m.unitName)").font(.subheadline.monospacedDigit())
                    if overUL, let u = t?.upper {
                        Text("超过可耐受最高摄入量 \(m.format(u)) \(m.unitName)").font(.caption2).foregroundStyle(.red)
                    }
                }
                if let t, t.value > 0 {
                    let r = v / t.value
                    Text(t.isLimit ? "上限 \(Int((r * 100).rounded()))%" : "\(Int((r * 100).rounded()))%")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(overUL ? .red : color(r, limit: t.isLimit))
                        .frame(width: 64, alignment: .trailing)
                }
            } else {
                Text("暂无数据").font(.caption).foregroundStyle(.tertiary)
            }
        }
    }

    private func color(_ r: Double, limit: Bool) -> Color {
        if limit { return r > 1 ? .red : (r > 0.8 ? .orange : .secondary) }
        return r >= 1 ? .green : (r >= 0.5 ? .secondary : .orange)
    }
}

/// 饮食页：当天的微量营养素（点开看全部）
struct DayMicroCard: View {
    let entries: [FoodEntry]
    let profile: UserProfile
    /// 当天的热量和三大营养素目标（详情页这四行显示占建议的百分比）
    var macroTargets: MacroTargets? = nil

    var body: some View {
        let micros = entries.reduce(Micros()) { $0 + $1.micros }
        let targets = MicroReference.targets(for: profile)
        NavigationLink {
            DayMicroDetailView(micros: micros, gl: GlycemicLoad(entries.flatMap(\.analysisIngredients)).gl, profile: profile,
                               macros: entries.reduce(Nutrition()) { $0 + Nutrition(calories: $1.calories, protein: $1.protein, carbs: $1.carbs, fat: $1.fat) },
                               macroTargets: macroTargets)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text("营养素").font(.subheadline.bold())
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), spacing: 6) {
                    ForEach(Micro.highlights) { m in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 2) {
                                Text(m.title).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                Spacer(minLength: 0)
                                // 占建议量的百分比（钠、糖等是上限：超过标红）
                                if let v = micros[m], let t = targets[m], let pct = NutrientPercent.text(v, of: t.value) {
                                    Text(pct).font(.caption2.monospacedDigit())
                                        .foregroundStyle(t.isLimit && v > t.value ? Color.red : Color.secondary)
                                }
                            }
                            if let v = micros[m], let t = targets[m] {
                                let over = t.isLimit && v > t.value
                                Text("\(m.format(v)) \(m.unitName)")
                                    .font(.caption.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                                    .foregroundStyle(over ? Color.red : Color.primary)
                                ProgressView(value: min(v, t.value), total: max(t.value, 0.001))
                                    .tint(over ? .red : (t.isLimit ? .orange : (v >= t.value ? .green : .brand)))
                                    .scaleEffect(y: 0.6)
                            } else {
                                Text("—").font(.caption)
                            }
                        }
                        .padding(.trailing, 6)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// 今天的营养素（全部）：打开「分析时显示全部标准」时每项列出中国 / 美国 / 欧盟三种参考值，占比按主标准
struct DayMicroDetailView: View {
    let micros: Micros
    let gl: Double
    let profile: UserProfile
    var macros: Nutrition? = nil
    var macroTargets: MacroTargets? = nil
    @AppStorage(HealthStandard.storageKey) private var stdRaw = HealthStandard.china.rawValue
    @AppStorage(AnalysisDisplay.showAllKey) private var showAll = true

    var body: some View {
        let primary = HealthStandard(rawValue: stdRaw) ?? .china
        let kcal = CalorieCalculator.targets(for: profile).calories
        let targets = MicroReference.targets(sex: profile.sex, age: profile.age, kcal: kcal, standard: primary)
        List {
            Section("血糖负荷") {
                LabeledContent("全天 GL") {
                    HStack(spacing: 6) {
                        Text("\(Int(gl.rounded()))").monospacedDigit()
                        Text(gl < 80 ? "低" : (gl <= 120 ? "中" : "高")).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                MicroNutrientRows(micros: micros, targets: targets,
                                  allTargets: showAll ? MicroReferenceTable.targets(sex: profile.sex, age: profile.age, kcal: kcal) : nil,
                                  primary: primary, macros: macros, macroTargets: macroTargets)
            } footer: {
                Text(footer(primary))
            }
        }
        .navigationTitle("今天的营养素")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func footer(_ primary: HealthStandard) -> String {
        let std = primary.intakeSource
        let all = showAll ? "每项下面列出中国、美国、欧盟三种参考值（UL 为可耐受最高摄入量），百分比按主标准算。" : ""
        let macro = macroTargets != nil ? "热量和三大营养素的百分比是占当天目标（饮食页的目标，随饮食模式和训练日调整）的比例。" : ""
        return macro + all + "参考值按\(std)的成年人数值，随性别、年龄和热量目标调整；钠、糖、饱和脂肪、胆固醇是上限，越少越好；维生素、矿物质超过可耐受最高摄入量（UL）时标红（只针对补充剂的 UL，如维生素 A、E、烟酸、叶酸，不在这里比较）。营养素数据以《中国食物成分表》（标准版第 6 版，经 GitHub Sanotsu/china-food-composition-data 整理）为主，缺项用 USDA FoodData Central（公有领域）补充；中式菜肴按常见做法的食材比例推算，仅供参考。两个来源都没有生物素、碘、铬、钼、氯，内置食物这几项显示「暂无数据」，可从包装成分表或自建食物补充。"
    }
}

/// 一条饮食记录的食材成分（从「编辑」页点进来）
struct EntryIngredientsView: View {
    @Bindable var entry: FoodEntry
    @State private var ingredients: [Ingredient] = []
    @State private var loaded = false

    var body: some View {
        ScrollViewReader { proxy in
        Form {
            IngredientListEditor(ingredients: $ingredients, title: "这道菜的食材", scrollProxy: proxy)
                .onChange(of: ingredients) { _, new in if loaded { entry.ingredients = new } }
            Section("营养") {
                MicroNutrientRows(micros: ingredients.totalMicros,
                                  macros: Nutrition(calories: entry.calories, protein: entry.protein, carbs: entry.carbs, fat: entry.fat))
                GlycemicRows(ingredients: ingredients)
            }
        }
        }
        .navigationTitle("食材成分")
        .keyboardDoneButton()
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !loaded else { return }
            ingredients = entry.ingredients
            loaded = true
        }
    }
}

/// 血糖生成指数 / 血糖负荷
struct GlycemicRows: View {
    let ingredients: [Ingredient]

    var body: some View {
        let load = GlycemicLoad(ingredients)
        if let gi = load.gi {
            LabeledContent("血糖生成指数 GI") {
                HStack(spacing: 6) {
                    Text("\(Int(gi.rounded()))").monospacedDigit()
                    LevelTag(level: GlycemicIndex.giLevel(gi))
                }
            }
            LabeledContent("血糖负荷 GL") {
                HStack(spacing: 6) {
                    Text(load.gl < 10 ? String(format: "%.1f", load.gl) : "\(Int(load.gl.rounded()))").monospacedDigit()
                    LevelTag(level: GlycemicIndex.glLevel(load.gl))
                }
            }
            if ingredients.count == 1, let v = ingredients[0].glycemic {
                Text("GI 取自「\(v.reference)」。").font(.caption2).foregroundStyle(.secondary)
            }
            if load.uncoveredCarbs >= 1 {
                Text("另有约 \(Int(load.uncoveredCarbs)) 克碳水来自没有 GI 数据的食材，未计入 GL。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        } else if load.uncoveredCarbs >= 1 {
            LabeledContent("血糖生成指数 GI", value: "暂无数据")
        }
    }
}

struct LevelTag: View {
    let level: GlycemicIndex.Level
    var body: some View {
        Text(level.rawValue)
            .font(.caption2.bold())
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
    private var color: Color { level == .low ? .green : (level == .medium ? .orange : .red) }
}

/// 维生素、矿物质的填写：分两组，各自可折叠；有数据的组打开时默认展开
struct MicroGroupEditor: View {
    @Binding var values: [Micro: Double]
    /// 不在这里列出的项（例如成分表识别页已在上面单独列出的）
    var excluding: Set<Micro> = []
    var placeholder = "未填"
    @State private var open: Set<Micro.Group> = []
    @State private var didSetOpen = false

    var body: some View {
        ForEach([Micro.Group.vitamin, .mineral], id: \.self) { g in
            let list = g.members.filter { !excluding.contains($0) }
            if !list.isEmpty {
                DisclosureGroup(isExpanded: Binding(get: { open.contains(g) },
                                                    set: { if $0 { open.insert(g) } else { open.remove(g) } })) {
                    ForEach(list) { m in
                        EditValueRow(title: m.formTitle, value: binding(m), unit: m.unitName, decimals: 2, placeholder: placeholder)
                    }
                } label: {
                    let n = list.filter { values[$0] != nil }.count
                    Text(n > 0 ? "\(g.title)（已填 \(n) / \(list.count) 项）" : "\(g.title)（\(list.count) 项）")
                }
                .accessibilityIdentifier("micro-group-\(g == .vitamin ? "vitamin" : "mineral")")
            }
        }
        .onAppear {
            guard !didSetOpen else { return }
            didSetOpen = true
            for g in [Micro.Group.vitamin, .mineral] where g.members.contains(where: { values[$0] != nil && !excluding.contains($0) }) { open.insert(g) }
        }
    }

    private func binding(_ m: Micro) -> Binding<Double?> {
        Binding(get: { values[m] }, set: { values[m] = $0.map { max($0, 0) } })
    }
}
