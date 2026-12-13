import SwiftUI

/// 营养素列表：数值 +（有参考值时）占每日参考量的比例
struct MicroNutrientRows: View {
    let micros: Micros
    var targets: [Micro: MicroReference.Target]? = nil
    var only: [Micro] = Micro.allCases

    var body: some View {
        ForEach(only) { m in
            HStack(spacing: 10) {
                Text(m.title).font(.subheadline)
                Spacer()
                if let v = micros[m] {
                    Text("\(m.format(v)) \(m.unit)").font(.subheadline.monospacedDigit())
                    if let t = targets?[m], t.value > 0 {
                        let r = v / t.value
                        Text(t.isLimit ? "上限 \(Int((r * 100).rounded()))%" : "\(Int((r * 100).rounded()))%")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(color(r, limit: t.isLimit))
                            .frame(width: 64, alignment: .trailing)
                    }
                } else {
                    Text("暂无数据").font(.caption).foregroundStyle(.tertiary)
                }
            }
        }
        if micros.unknownGrams >= 1 {
            Text("有约 \(Int(micros.unknownGrams)) g 食物缺少这些营养素的数据（手动输入、拍照识别的非库内食材等），实际摄入会更多。")
                .font(.caption2).foregroundStyle(.secondary)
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

    var body: some View {
        let micros = entries.reduce(Micros()) { $0 + $1.micros }
        let targets = MicroReference.targets(for: profile)
        NavigationLink {
            List {
                Section("血糖负荷") {
                    let gl = GlycemicLoad(entries.flatMap(\.analysisIngredients)).gl
                    LabeledContent("全天 GL") {
                        HStack(spacing: 6) {
                            Text("\(Int(gl.rounded()))").monospacedDigit()
                            Text(gl < 80 ? "低" : (gl <= 120 ? "中" : "高")).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    MicroNutrientRows(micros: micros, targets: targets)
                } footer: {
                    Text(footer)
                }
            }
            .navigationTitle("今天的营养素")
            .navigationBarTitleDisplayMode(.inline)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text("营养素").font(.subheadline.bold())
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), spacing: 6) {
                    ForEach(Micro.highlights) { m in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.title).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            if let v = micros[m], let t = targets[m] {
                                let over = t.isLimit && v > t.value
                                Text("\(m.format(v)) \(m.unit)")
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

    private var footer: String {
        let std = NutritionStandard.current == .china ? "中国居民膳食营养素参考摄入量（2023）" : "美国膳食营养素参考摄入量（DRI）与膳食指南"
        return "参考值按\(std)的成年人数值，随性别、年龄和热量目标调整；钠、糖、饱和脂肪、胆固醇是上限，越少越好。营养素数据以《中国食物成分表》（标准版第 6 版，经 GitHub Sanotsu/china-food-composition-data 整理）为主，缺项用 USDA FoodData Central（公有领域）补充；中式菜肴按常见做法的食材比例推算，仅供参考。"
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
                LabeledContent("热量", value: "\(Int(entry.calories)) 千卡")
                NutritionLine(n: Nutrition(calories: entry.calories, protein: entry.protein, carbs: entry.carbs, fat: entry.fat))
            }
            Section("营养素") {
                GlycemicRows(ingredients: ingredients)
                MicroNutrientRows(micros: ingredients.totalMicros)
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
                Text("另有约 \(Int(load.uncoveredCarbs)) g 碳水来自没有 GI 数据的食材，未计入 GL。")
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
