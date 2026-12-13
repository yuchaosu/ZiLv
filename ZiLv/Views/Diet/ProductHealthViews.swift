import SwiftUI
import SwiftData
import PhotosUI

// MARK: - 配料表 + 成分健康度（成品表单、拍营养成分表页共用）

/// 「配料表」录入（拍照识别 / 相册 / 粘贴 / 手改）和「成分健康度」卡片
struct ProductIngredientsSections: View {
    @Binding var edit: LabelEdit

    var body: some View {
        IngredientsCaptureSection(text: $edit.ingredientsText)
        let report = edit.healthReport
        if !report.isEmpty {
            Section {
                ProductHealthCard(report: report)
            } header: {
                Text("成分健康度")
            } footer: {
                Text("按配料表和营养成分规则估计，仅供参考；GB 2760 许可的添加剂按规定范围和限量使用是安全的。点每一条可看说明。")
            }
        }
    }
}

/// 拍包装上的配料表：本机 Vision 识别文字，找出「配料」一段；也可以粘贴、直接修改
struct IngredientsCaptureSection: View {
    @Binding var text: String
    @State private var image: UIImage?
    @State private var pickerItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var working = false
    @State private var note: String?
    @State private var error: String?

    private var cameraAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        Section {
            HStack(spacing: 8) {
                if cameraAvailable {
                    Button { showCamera = true } label: {
                        // 显式白色：Label 的图标在 borderedProminent 里会跟着 tint 变成同色看不见
                        HStack(spacing: 6) { Image(systemName: "camera.fill"); Text("拍配料表") }.foregroundStyle(.white)
                    }
                        .buttonStyle(.borderedProminent)
                    PhotosPicker(selection: $pickerItem, matching: .images) { Label("相册", systemImage: "photo") }
                        .buttonStyle(.bordered)
                } else {
                    PhotosPicker(selection: $pickerItem, matching: .images) { Label("配料表照片", systemImage: "photo") }
                        .buttonStyle(.borderedProminent)
                }
                PasteButton(payloadType: String.self) { strings in
                    guard let s = strings.first?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return }
                    Task { @MainActor in text = s; note = nil }
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.capsule)
            }
            .fullScreenCover(isPresented: $showCamera) { CameraPicker(image: $image).ignoresSafeArea() }
            .onChange(of: pickerItem) { _, item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self), let ui = UIImage(data: data) { image = ui }
                }
            }
            .onChange(of: image) { _, img in if let img { Task { await recognize(img) } } }
            .errorAlert($error)
            .tourAnchor("ingredients.capture")
            if working { ProgressView("识别中…") }
            TextField("配料表原文（拍照后可逐字修改，也可以直接输入）", text: $text, axis: .vertical)
                .lineLimit(2...10)
                .font(.footnote)
            if let note { Label(note, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange) }
        } header: {
            Text("配料表")
        } footer: {
            Text("对着包装上的「配料表」拍一张，在本机识别文字，不联网、不使用 AI；拍营养成分表时同一张照片里有配料表也会一起识别。按条码查到的配料（Open Food Facts）只在这里空着时补上，以包装为准。")
        }
    }

    private func recognize(_ img: UIImage) async {
        working = true
        defer { working = false }
        do {
            let rec = try await TextRecognizer.recognize(in: img)
            if let s = IngredientParser.extractSection(lines: rec.lines) {
                text = s; note = nil
            } else if !rec.lines.isEmpty {
                text = IngredientParser.joinLines(rec.lines)
                note = "没找到「配料」字样，已放入全部识别文字，请删掉不是配料的部分。"
            } else {
                error = "没有识别到文字，请正对配料表重新拍摄。"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - 成分健康度卡片

extension HealthGrade {
    var color: Color {
        switch self {
        case .good: return .brand
        case .fair: return .orange
        case .caution: return .red
        }
    }
    var symbol: String {
        switch self {
        case .good: return "checkmark.seal.fill"
        case .fair: return "minus.circle.fill"
        case .caution: return "exclamationmark.triangle.fill"
        }
    }
}

extension TrafficLevel {
    var color: Color { [Color.brand, .yellow, .red][rawValue] }
}

extension HealthReason.Severity {
    var symbol: String {
        switch self {
        case .positive: return "checkmark.circle"
        case .info: return "info.circle"
        case .minor: return "exclamationmark.circle"
        case .major: return "exclamationmark.triangle.fill"
        }
    }
    var color: Color {
        switch self {
        case .positive: return .brand
        case .info: return .secondary
        case .minor: return .orange
        case .major: return .red
        }
    }
}

extension AdditiveTier {
    var color: Color {
        switch self {
        case .permitted: return .secondary
        case .note: return .orange
        case .caution: return .red
        }
    }
}

struct ProductHealthCard: View {
    let report: ProductHealthReport
    @State private var expanded: Set<String> = []
    @State private var showAdditives = false

    private var novaText: String? {
        guard let n = report.nova else { return nil }
        switch n {
        case 4: return "超加工（估计）"
        case 1: return "少加工"
        default: return "加工食品"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if report.hasIngredients { countChips }
            if !report.lights.isEmpty { lightsRow }
            if !report.reasons.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(report.reasons) { reasonRow($0) }
                }
            }
            if !report.additives.isEmpty { additiveList }
        }
        .padding(.vertical, 4)
    }

    private var header: some View {
        HStack(spacing: 10) {
            if let g = report.grade {
                Label(g.title, systemImage: g.symbol)
                    .font(.headline)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(g.color.opacity(0.15), in: Capsule())
                    .foregroundStyle(g.color)
            } else {
                Text("数据不足").font(.headline).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 1) {
                if let novaText { Text("加工程度：\(novaText)").font(.caption) }
                Text(report.hasIngredients ? "配料 \(report.list.topLevelCount) 样 · 添加剂 \(report.additives.count) 种" : "还没有配料表，只按营养成分判断")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var countChips: some View {
        ChipFlow(spacing: 6) {
            if report.counts.isEmpty {
                chip("未识别到添加剂", color: .brand)
            }
            ForEach(report.counts, id: \.group) { c in
                chip("\(c.group) \(c.count)", color: c.group == "代糖" || c.group == "色素" || c.group == "防腐剂" ? .orange : .secondary)
            }
            ForEach(IngredientFlag.allCases.filter { report.flags[$0] != nil && $0 != .salt && $0 != .refinedCarb }) { f in
                chip(f.title, color: f == .addedSugar ? .orange : .red)
            }
            ForEach(report.allergens) { a in chip("过敏原·\(a.title)", color: .purple) }
        }
    }

    private func chip(_ text: String, color: Color) -> some View {
        Text(text).font(.caption.bold())
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(color == .secondary ? Color.primary : color)
    }

    private var lightsRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                ForEach(report.lights) { l in
                    VStack(spacing: 2) {
                        Text("\(l.nutrient) \(l.level.title)").font(.caption2.bold())
                        Text(l.valueText).font(.caption2.monospacedDigit())
                    }
                    .padding(.vertical, 5).frame(maxWidth: .infinity)
                    .background(l.level.color.opacity(0.22), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(l.level.color, lineWidth: 1))
                }
            }
            Text("交通灯按英国 FSA 每 100 g（饮料每 100 mL）标准").font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func reasonRow(_ r: HealthReason) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                if expanded.contains(r.id) { expanded.remove(r.id) } else { expanded.insert(r.id) }
            }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: r.severity.symbol).foregroundStyle(r.severity.color)
                    Text(r.title).font(.footnote).foregroundStyle(.primary).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: expanded.contains(r.id) ? "chevron.up" : "chevron.down").font(.caption2).foregroundStyle(.tertiary)
                }
                if expanded.contains(r.id) {
                    Text(r.detail).font(.caption).foregroundStyle(.secondary).padding(.leading, 22)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var additiveList: some View {
        DisclosureGroup(isExpanded: $showAdditives) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(report.additives) { a in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(a.name).font(.footnote.bold())
                            Text(a.category.title).font(.caption2).foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                            Text(a.tier.title).font(.caption2.bold()).foregroundStyle(a.tier.color)
                        }
                        if a.printed != a.name { Text("配料表写作：\(a.printed)").font(.caption2).foregroundStyle(.secondary) }
                        Text(a.note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, 4)
        } label: {
            Text("识别到的添加剂（\(report.additives.count)）").font(.footnote)
        }
    }
}

/// 简单的换行排列（标签一行放不下就换行）
struct ChipFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x > 0, x + sz.width > width { x = 0; y += rowH + spacing; rowH = 0 }
            x += sz.width + spacing
            maxX = max(maxX, x - spacing)
            rowH = max(rowH, sz.height)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x > bounds.minX, x + sz.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
    }
}

// MARK: - 列表小标签 / 记录详情

/// 我的成品列表里的小标签：有配料表时显示评级
struct ProductHealthBadge: View {
    let food: CustomFood
    var body: some View {
        if food.ingredientsText?.isEmpty == false, let g = food.healthReport.grade {
            FoodTag(text: g.title, color: g.color)
                .accessibilityLabel("成分健康度\(g.title)")
        }
    }
}

/// 成品记录详情页：按记录里带的配料表（旧记录按同名的我的成品）显示成分健康度
struct EntryProductHealthSection: View {
    let entry: FoodEntry
    @Query private var foods: [CustomFood]

    var body: some View {
        let list = entry.ingredients
        if list.count == 1, let i = list.first {
            let text = i.ingredientsText ?? foods.first { $0.kind == .product && $0.displayName == i.name }?.ingredientsText
            if let text, !text.isEmpty {
                let report = ProductHealth.analyze(ingredients: text, nutrition: Self.nutrition(i))
                Section {
                    ProductHealthCard(report: report)
                } header: {
                    Text("成分健康度")
                } footer: {
                    Text("按配料表和营养成分规则估计，仅供参考。配料表在「我的成品」里修改。")
                }
            }
        }
    }

    static func nutrition(_ i: Ingredient) -> HealthNutrition {
        let e = i.extras ?? []
        func m(_ x: Micro) -> Double { x.rawValue < e.count ? (e[x.rawValue] ?? -1) : -1 }
        return HealthNutrition(per100g: i.per100.fat,
                               extras: NutrientExtras(sugar: m(.sugar), sodiumMg: m(.sodium), saturatedFat: m(.saturatedFat)),
                               liquidDensity: i.density)
    }
}

// MARK: - 示例 / 调试截图（-debugScreen productHealth）

enum ProductHealthDemo {
    /// 示例配料表：含代糖、防腐剂、色素、植脂末，以及嵌套括号与 INS 编号
    static let ingredients = "配料：小麦粉、白砂糖、植物油（棕榈油）、植脂末、鸡蛋、全脂乳粉、食用盐、食品添加剂（碳酸氢钠、山梨酸钾(202)、阿斯巴甜（含苯丙氨酸）、安赛蜜、单,双甘油脂肪酸酯、柠檬黄、焦糖色(亚硫酸铵法)）、食用香精\n致敏物质提示：含有小麦、蛋、乳制品"

    static var edit: LabelEdit {
        var e = LabelEdit()
        e.name = "示例夹心饼干"; e.brand = "示例"
        e.kcal = 486; e.protein = 6.5; e.fat = 21; e.saturatedFat = 9.8; e.carbs = 66; e.sugar = 24; e.sodiumMg = 310; e.transFat = 0
        e.ingredientsText = ingredients
        return e
    }
}

struct ProductHealthDebugScreen: View {
    @State private var edit = ProductHealthDemo.edit
    var body: some View {
        NavigationStack {
            Form {
                Section { LabeledContent("名称", value: "\(edit.brand) \(edit.name)") }
                ProductIngredientsSections(edit: $edit)
            }
            .navigationTitle("成分健康度（示例）")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
