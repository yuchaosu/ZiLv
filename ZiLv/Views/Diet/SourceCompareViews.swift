import SwiftUI
import SwiftData

/// 多个来源（手填 / 营养成分表 / 条码数据库 / 我的食物）的对比：数值不同的项并排列出，选一个或自己输入。只是提示，不改用户填的
struct SourceCompareSection: View {
    @Binding var edit: LabelEdit
    let sources: [NutritionSource]

    var body: some View {
        if sources.count > 1 {
            let rows = SourceCompare.rows(current: edit, sources: sources)
            let differing = rows.filter(\.differs)
            Section {
                if differing.isEmpty {
                    Label("\(sources.map(\.name).joined(separator: "、"))的数值一致", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                        .listRowBackground(Color.green.opacity(0.12))
                } else {
                    Label(sources.count == 2 ? "两个来源数值不同，请选择" : "几个来源数值不同，请选择", systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .labelStyle(SourceWarningLabelStyle())
                        .listRowBackground(Color.yellow.opacity(0.18))
                        .tourAnchor("sources.differ")
                    ForEach(differing) { row in
                        SourceChoiceRow(row: row, sources: sources, basis: basis, edit: $edit)
                    }
                }
                DisclosureGroup("全部对比（\(basis)）") {
                    Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 6) {
                        GridRow {
                            Text("").gridColumnAlignment(.leading)
                            ForEach(sources) { Text($0.name).lineLimit(1) }
                        }
                        .font(.caption.bold()).foregroundStyle(.secondary)
                        ForEach(rows) { row in
                            GridRow {
                                Text(row.field.title).gridColumnAlignment(.leading)
                                ForEach(Array(row.values.enumerated()), id: \.offset) { _, v in
                                    Text(v.map { Self.format($0, row.field) } ?? "—")
                                        .foregroundStyle(row.differs ? Color.orange : .primary)
                                        .fontWeight(row.differs ? .bold : .regular)
                                }
                            }
                            .font(.caption.monospacedDigit())
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("来源对比")
            } footer: {
                Text("按\(basis)比较，相差 1% 以上就列出。只是提示：点一个来源的数值改用它，或自己输入；不选就保留当前填的。")
            }
        }
    }

    private var basis: String { edit.liquid ? "每 100 mL" : "每 100 g" }

    static func format(_ v: Double, _ f: NutrientField) -> String {
        f == .kcal || f.unit == "mg" ? String(format: "%.0f", v) : String(format: "%.1f", v)
    }
}

/// 黄色警告三角 + 正文色文字（黄色文字在浅色背景上看不清）
private struct SourceWarningLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.foregroundStyle(Color.yellow)
            configuration.title.foregroundStyle(Color.primary)
        }
    }
}

/// 一项数值不同：各来源的值并排可选，第三个选项「自己输入」（空着，填了才用）
private struct SourceChoiceRow: View {
    let row: SourceCompare.Row
    let sources: [NutritionSource]
    let basis: String
    @Binding var edit: LabelEdit
    @State private var custom: Double?
    @State private var typing = false

    var body: some View {
        let f = row.field
        let cur = edit.per100Unit(f)
        VStack(alignment: .leading, spacing: 6) {
            Text("\(f.title)（\(f.unit)/\(basis.replacingOccurrences(of: "每 ", with: ""))）").font(.subheadline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(sources.enumerated()), id: \.element.id) { i, s in
                        if let v = row.values[i] {
                            let on = !typing && cur.map { abs($0 - v) < 0.0001 } == true
                            Button {
                                typing = false
                                SourceCompare.pick(f, per100: v, into: &edit)
                            } label: {
                                chip("\(s.name) \(SourceCompareSection.format(v, f))", on: on)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    Button { typing = true; custom = nil } label: { chip("自己输入", on: typing) }
                        .buttonStyle(.borderless)
                }
            }
            if typing {
                HStack {
                    TextField("填\(basis)的数值", value: Binding(get: { custom }, set: {
                        custom = $0.map { max($0, 0) }
                        if let v = custom { SourceCompare.pick(f, per100: v, into: &edit) }
                    }), format: .number.precision(.fractionLength(0...1)).grouping(.never))
                    .keyboardType(.decimalPad).monospacedDigit()
                    Text(f.unit).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func chip(_ text: String, on: Bool) -> some View {
        Text(text).font(.caption.bold().monospacedDigit())
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(on ? Color.brand : Color.brand.opacity(0.12), in: Capsule())
            .foregroundStyle(on ? Color.white : Color.brand)
    }
}

/// 按条码找营养数据：先找我自己存过的食物，再查 Open Food Facts（需联网）
@MainActor
enum SourceLookup {
    static func byBarcode(_ code: String, foods: [CustomFood], excluding: CustomFood? = nil) async -> (source: NutritionSource?, message: String?) {
        let digits = code.filter(\.isNumber)
        guard digits.count >= 8 else { return (nil, "条码至少 8 位数字。") }
        if let mine = CustomFood.matching(barcode: digits, in: foods, excluding: excluding) {
            return (NutritionSource(name: "我的食物", edit: LabelEdit(food: mine)), "你已保存过这个条码：\(mine.displayName)。")
        }
        do {
            let r = try await OpenFoodFacts.lookup(digits)
            return (NutritionSource(name: "条码数据库", edit: LabelEdit(source: r)), nil)
        } catch OpenFoodFacts.LookupError.network {
            return (nil, "暂时连不上 Open Food Facts（可能没有网络）。条码已填好，保存后下次扫这个条码会先找到你的这条。")
        } catch {
            return (nil, error.localizedDescription)
        }
    }
}

#if DEBUG
/// 调试截图：-debugScreen sourcecompare（手填 vs 成分表，不保存）
struct SourceCompareDebugScreen: View {
    @State private var edit: LabelEdit = {
        var e = LabelEdit(); e.name = "全麦苏打饼干"; e.kcal = 480; e.protein = 9; e.fat = 18
        return e
    }()
    @State private var sources: [NutritionSource] = []

    var body: some View {
        NavigationStack {
            Form {
                Section { EditValueRow(title: "热量", value: $edit.kcal, unit: "千卡", decimals: 0) }
                SourceCompareSection(edit: $edit, sources: sources)
            }
            .navigationTitle("来源对比").navigationBarTitleDisplayMode(.inline)
        }
        .onAppear {
            guard sources.isEmpty else { return }
            var label = LabelEdit(); label.perServing = true; label.servingGrams = 30
            label.kcal = 150; label.protein = 3; label.fat = 5.4; label.carbs = 20; label.sodiumMg = 120
            SourceCompare.add(NutritionSource(name: "成分表", edit: label), to: &sources, edit: &edit, ownName: "手填")
        }
    }
}
#endif
