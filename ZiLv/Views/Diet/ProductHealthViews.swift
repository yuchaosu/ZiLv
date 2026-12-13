import SwiftUI
import SwiftData
import PhotosUI

// MARK: - 配料表 + 成分健康度（成品表单、拍营养成分表页共用）

/// 「配料表」录入（拍照识别 / 相册 / 粘贴 / 手改）和「成分健康度」卡片
struct ProductIngredientsSections: View {
    @Binding var edit: LabelEdit

    @AppStorage(HealthStandard.storageKey) private var healthStdRaw = HealthStandard.china.rawValue
    @AppStorage(AnalysisDisplay.showAllKey) private var showAll = true
    /// 营养评分类别（nil = 自动判断）
    @State private var nutriCategory: NutriCategory?

    var body: some View {
        IngredientsCaptureSection(text: $edit.ingredientsText, scanned: $edit.ingredientsScanned)
        let std = HealthStandard(rawValue: healthStdRaw) ?? .china
        let model = edit.healthModel(primary: std, showAll: showAll, nutriCategory: nutriCategory)
        if !model.isEmpty {
            Section {
                StandardAnalysisCard(model: model, nutriCategory: $nutriCategory)
            } header: {
                Text("成分健康度")
            } footer: {
                Text("按配料表和营养成分规则估计，仅供参考；许可的添加剂按规定范围和限量使用是安全的。点每一条可看说明。")
            }
        }
    }
}

/// 拍包装上的配料表：本机 Vision 识别文字，找出「配料」一段；也可以粘贴、直接修改
/// 扫描 / 拍照按钮后面的绿色对钩：这条食物已经扫过条码 / 拍过营养成分表 / 拍过配料表
struct ScanDoneMark: View {
    var small = false
    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(small ? .caption2 : .body)
            .foregroundStyle(.green)
            .background(small ? Circle().fill(Color(.systemBackground)) : nil)
            .accessibilityLabel("已扫描")
            .accessibilityIdentifier("scan.done")
    }
}

struct IngredientsCaptureSection: View {
    @Binding var text: String
    /// 拍过配料表（识别成功后置 true，按钮后面显示绿色对钩）
    var scanned: Binding<Bool>? = nil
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
                if scanned?.wrappedValue == true { ScanDoneMark() }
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
                scanned?.wrappedValue = true
            } else if !rec.lines.isEmpty {
                text = IngredientParser.joinLines(rec.lines)
                scanned?.wrappedValue = true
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

// MARK: - 三种标准的摘要（分析时显示全部标准）

/// 摘要的一行：标准名（主标准标「主」）+ 评级 + 最重要的几条结论；点开展开
struct StandardSummaryRowView: View {
    let row: StandardSummaryRow
    let expanded: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(row.standard.title).font(.subheadline.bold()).foregroundStyle(.primary)
                        if row.isPrimary {
                            Text("主").font(.caption2.bold())
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Color.brand.opacity(0.15), in: Capsule())
                                .foregroundStyle(Color.brand)
                                .accessibilityIdentifier("std.primary")
                        }
                        if let g = row.grade {
                            Label(g.title, systemImage: g.symbol).font(.caption.bold())
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(g.color.opacity(0.15), in: Capsule())
                                .foregroundStyle(g.color)
                        }
                        Spacer(minLength: 0)
                    }
                    Text(row.findings.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption2).foregroundStyle(.tertiary)
                    .padding(.top, 4)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("std.row.\(row.standard.rawValue)")
    }
}

/// 每个标准一个下拉框：标题行是摘要，展开后是这个标准自己的完整分析（默认展开主标准）；展开的非主标准可以「设为主标准」
struct StandardSummaryList<Detail: View>: View {
    let rows: [StandardSummaryRow]
    let primary: HealthStandard
    @ViewBuilder var detail: (HealthStandard) -> Detail
    /// 与默认（只展开主标准）不同的标准
    @State private var toggled: Set<HealthStandard> = []

    private func isOpen(_ s: HealthStandard) -> Bool { (s == primary) != toggled.contains(s) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 8) {
                    StandardSummaryRowView(row: row, expanded: isOpen(row.standard)) {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            if toggled.contains(row.standard) { toggled.remove(row.standard) } else { toggled.insert(row.standard) }
                        }
                    }
                    if isOpen(row.standard) {
                        Divider()
                        if !row.isPrimary {
                            HStack {
                                Spacer(minLength: 0)
                                Button("设为主标准") {
                                    toggled = []
                                    HealthStandard.set(row.standard)
                                }
                                .font(.caption)
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("std.setPrimary.\(row.standard.rawValue)")
                            }
                        }
                        detail(row.standard)
                    }
                }
                .padding(10)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityIdentifier("std.block.\(row.standard.rawValue)")
            }
        }
        .accessibilityIdentifier("std.summary")
        .padding(.vertical, 4)
    }
}

/// 食物分析卡片：显示全部标准时是三行摘要 + 展开的完整分析；否则只显示主标准
struct StandardAnalysisCard: View {
    let model: StandardAnalysisModel
    var nutriCategory: Binding<NutriCategory?>? = nil
    var expectsIngredients = true

    var body: some View {
        if model.showAll {
            StandardSummaryList(rows: model.rows, primary: model.primary) { s in
                if let r = model.report(s) {
                    ProductHealthCard(report: r, nutriCategory: nutriCategory, expectsIngredients: expectsIngredients)
                }
            }
        } else {
            ProductHealthCard(report: model.primaryReport, nutriCategory: nutriCategory, expectsIngredients: expectsIngredients)
        }
    }
}

struct ProductHealthCard: View {
    let report: ProductHealthReport
    /// 营养评分类别选择（nil = 自动）；nil 绑定 = 不显示类别选择
    var nutriCategory: Binding<NutriCategory?>? = nil
    /// 这类食物有没有配料表（食材、自制菜没有：不提“还没有配料表”）
    var expectsIngredients = true
    @State private var expanded: Set<String> = []
    @State private var showAdditives = false
    @State private var openAdditives: Set<String> = []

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
            if let nutriCategory, report.standard == .eu, report.nutriScore != nil { categoryPicker(nutriCategory) }
            if report.hasIngredients { countChips }
            if !report.lights.isEmpty { lightsRow }
            if !report.microHighlights.isEmpty { microRow }
            if !report.reasons.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(report.reasons) { reasonRow($0) }
                }
            }
            if !report.additives.isEmpty { additiveList }
            Text(report.standard.method).font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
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
            if let ns = report.nutriScore { nutriScoreBadge(ns) }
            VStack(alignment: .leading, spacing: 1) {
                if let novaText { Text("加工程度：\(novaText)").font(.caption) }
                Text(report.hasIngredients ? "配料 \(report.list.topLevelCount) 样 · 添加剂 \(report.additives.count) 种"
                     : expectsIngredients ? "还没有配料表，只按营养成分判断" : "按营养成分判断")
                    .font(.caption).foregroundStyle(.secondary)
                if report.hasIngredients, !report.unrecognized.isEmpty {
                    Text("未识别 \(report.unrecognized.count) 项").font(.caption2).foregroundStyle(.tertiary)
                        .accessibilityIdentifier("health.unrecognized")
                }
            }
        }
    }

    /// 营养评分的食品类别：自动判断不出时提示可以手选
    private func categoryPicker(_ selection: Binding<NutriCategory?>) -> some View {
        HStack(spacing: 4) {
            Text(report.nutriCategorySource == .fallback ? "营养评分类别未识别，按" : "营养评分按")
                .font(.caption).foregroundStyle(.secondary)
            Picker("营养评分类别", selection: selection) {
                Text("自动（\(report.nutriCategorySource == .user ? "选择" : report.nutriCategory.title)）").tag(NutriCategory?.none)
                ForEach(NutriCategory.allCases) { Text($0.title).tag(Optional($0)) }
            }
            .pickerStyle(.menu)
            .font(.caption)
            .accessibilityIdentifier("health.nutriCategory")
            Spacer(minLength: 0)
        }
    }

    private func nutriScoreBadge(_ ns: NutriScore) -> some View {
        let colors: [NutriScore.Letter: Color] = [.A: Color(red: 0.0, green: 0.51, blue: 0.25), .B: Color(red: 0.52, green: 0.73, blue: 0.18),
                                                  .C: Color(red: 0.98, green: 0.80, blue: 0.0), .D: Color(red: 0.93, green: 0.51, blue: 0.0),
                                                  .E: Color(red: 0.90, green: 0.24, blue: 0.07)]
        return VStack(spacing: 0) {
            Text(ns.letter.rawValue).font(.headline.bold()).foregroundStyle(.white)
            Text("营养评分").font(.system(size: 8, weight: .semibold)).foregroundStyle(.white)
        }
        .frame(width: 44, height: 36)
        .background(colors[ns.letter] ?? .gray, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel("营养评分 \(ns.letter.rawValue)")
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

    /// 点开一种添加剂：中英文名、INS / E 编号、功能类别、三地许可状态
    private func additiveDetail(_ a: FoundAdditive) -> some View {
        let info = a.info
        let codes = info?.codeText ?? (a.entry?.codes.isEmpty == false ? a.entry!.codes.map(AdditiveRecord.pretty).joined(separator: "、") : nil)
        return VStack(alignment: .leading, spacing: 3) {
            if let cn = info?.cn ?? (a.entry.map { _ in a.name }) { detailRow("中文名", cn) }
            if let en = info?.en { detailRow("英文名", en) }
            if let codes { detailRow("INS / E", codes) }
            detailRow("类别", info?.functionText ?? a.category.title)
            HStack(spacing: 6) {
                ForEach([HealthStandard.china, .fda, .eu]) { s in
                    let st = info?.status(s) ?? .unknown
                    Text("\(s.regionName) \(st.title)").font(.caption2.bold())
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(st.color.opacity(0.14), in: Capsule())
                        .foregroundStyle(st.color)
                        .accessibilityIdentifier("health.status.\(s.rawValue)")
                }
            }
            if let cfr = info?.cfr.first { Text("美国依据：\(cfr)").font(.caption2).foregroundStyle(.tertiary) }
        }
        .padding(.top, 4)
        .padding(8)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    private func detailRow(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(k).font(.caption2).foregroundStyle(.secondary).frame(width: 48, alignment: .leading)
            Text(v).font(.caption).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func chip(_ text: String, color: Color) -> some View {
        Text(text).font(.caption.bold())
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(color == .secondary ? Color.primary : color)
    }

    /// 维生素、矿物质的“来源 / 富含”
    private var microRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            ChipFlow(spacing: 6) {
                ForEach(report.microHighlights) { h in
                    chip("\(h.high ? "富含" : "")\(h.micro.title)\(h.high ? "" : "来源") \(Comparator.pct(h.share))", color: h.high ? .brand : .secondary)
                }
            }
            .accessibilityIdentifier("health.micros")
            Text(ProductHealth.microHighlightNote(report.standard, perML: report.lightsBasis.contains("mL"),
                                                  serving: report.lightsBasis.hasPrefix("每份") ? 1 : nil))
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var lightsRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                ForEach(report.lights) { l in
                    VStack(spacing: 2) {
                        Text("\(l.nutrient) \(l.level.title)").font(.caption2.bold()).lineLimit(1).minimumScaleFactor(0.8)
                        Text(l.valueText).font(.caption2.monospacedDigit())
                        if let c = l.caption {
                            Text(c).font(.system(size: 9).monospacedDigit()).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                    .padding(.vertical, 5).frame(maxWidth: .infinity)
                    .background(l.level.color.opacity(0.22), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(l.level.color, lineWidth: 1))
                }
            }
            Text(lightsNote).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var lightsNote: String {
        switch report.standard {
        case .eu:
            let portion = report.lights.contains { $0.byPortion } ? "；大份量每份超过参考摄入量的一定比例也判红" : ""
            return "交通灯按英国食品标准局\(report.lightsBasis)的阈值\(portion)"
        case .china: return "\(report.lightsBasis)：低按中国营养声称条件，高为达到每日参考量（营养素参考值 / 膳食指南上限）的 20%"
        case .fda: return "\(report.lightsBasis)占每日参考值的百分比：≤5% 低，≥20% 高"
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
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            if openAdditives.contains(a.id) { openAdditives.remove(a.id) } else { openAdditives.insert(a.id) }
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(a.name).font(.footnote.bold()).foregroundStyle(.primary)
                                Text(a.category.title).font(.caption2).foregroundStyle(.secondary)
                                Spacer(minLength: 0)
                                Text(a.tier.title).font(.caption2.bold()).foregroundStyle(a.tier.color)
                            }
                            if a.printed != a.name { Text("配料表写作：\(a.printed)").font(.caption2).foregroundStyle(.secondary) }
                            Text(a.note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                .multilineTextAlignment(.leading)
                            if openAdditives.contains(a.id) { additiveDetail(a) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("health.additive.\(a.name)")
                }
            }
            .padding(.top, 4)
        } label: {
            Text("识别到的添加剂（\(report.additives.count)）").font(.footnote)
        }
    }
}

extension HealthStandard {
    /// 状态小标签上的地区名
    var regionName: String {
        switch self {
        case .china: return "中国"
        case .fda: return "美国"
        case .eu: return "欧盟"
        }
    }
}

extension RegulatoryStatus {
    var color: Color {
        switch self {
        case .permitted: return .green
        case .notListed: return .orange
        case .banned: return .red
        case .unknown: return .secondary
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
        if food.ingredientsText?.isEmpty == false, let g = food.healthReport(standard: .current).grade {
            FoodTag(text: g.title, color: g.color)
                .accessibilityLabel("成分健康度\(g.title)")
        }
    }
}

/// 记录详情页的分析：菜按食材合计（一锅按整锅），成品按那样食物（有配料表时连配料一起分析），手动输入按记下的重量。
/// 三种标准共用一张卡片（主标准 + 「分析时显示全部标准」）
struct EntryAnalysisSection: View {
    let entry: FoodEntry
    @Query private var foods: [CustomFood]

    var body: some View {
        if let input = FoodAnalysisInput.entry(entry, customFoods: foods) {
            FoodNutritionAnalysisSection(input: input, title: input.ingredientsText != nil ? "成分健康度" : "营养分析")
        } else {
            Section("营养分析") {
                Text("这条记录没有重量，无法按每 100 g 判断。按克改一下份量后就能分析。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("food.analysis.unavailable")
        }
    }

    static func nutrition(_ i: Ingredient) -> HealthNutrition { FoodAnalysisInput.of(i).nutrition }
}

// MARK: - 食材、自制菜的营养分析

/// 营养分析（三种标准共用一张卡片）：内置食物、自建食材、菜谱、一锅都用它；成品另有带配料表的「成分健康度」。
/// 主标准跟随设置；打开「分析时显示全部标准」时三种标准各一行摘要
struct FoodNutritionAnalysisSection: View {
    let input: FoodAnalysisInput
    var title = "营养分析"
    @AppStorage(HealthStandard.storageKey) private var stdRaw = HealthStandard.china.rawValue
    @AppStorage(AnalysisDisplay.showAllKey) private var showAll = true
    @State private var nutriCategory: NutriCategory?

    var body: some View {
        let model = input.model(primary: HealthStandard(rawValue: stdRaw) ?? .china, showAll: showAll, nutriCategory: nutriCategory)
        // 有热量或脂肪就能判断：缺糖、钠等数据时照常显示能判断的几项，并注明缺了什么（不整张隐藏）
        if input.hasData {
            Section {
                StandardAnalysisCard(model: model, nutriCategory: $nutriCategory, expectsIngredients: input.ingredientsText != nil)
                if let note = input.note { Text(note).font(.caption2).foregroundStyle(.secondary) }
                if let missing = input.missingDataNote { Text(missing).font(.caption2).foregroundStyle(.secondary) }
            } header: {
                Text(title)
            } footer: {
                Text("按营养成分规则估计，仅供参考。点每一条可看说明。")
            }
            .accessibilityIdentifier("food.analysis")
        }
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
        e.fiber = 2.1; e.addedSugar = 22; e.servingGrams = 30
        e.ingredientsText = ingredients
        return e
    }
}

struct ProductHealthDebugScreen: View {
    @State private var edit = ProductHealthDemo.edit
    @State private var nutriCategory: NutriCategory?
    @AppStorage(HealthStandard.storageKey) private var healthStdRaw = HealthStandard.china.rawValue
    @AppStorage(AnalysisDisplay.showAllKey) private var showAll = true
    var body: some View {
        NavigationStack {
            Form {
                Section { LabeledContent("名称", value: "\(edit.brand) \(edit.name)") }
                // 截图时先看到卡片：成分健康度在前，配料表录入在后
                let std = HealthStandard(rawValue: healthStdRaw) ?? .china
                Section("成分健康度") {
                    StandardAnalysisCard(model: edit.healthModel(primary: std, showAll: showAll, nutriCategory: nutriCategory),
                                         nutriCategory: $nutriCategory)
                }
                IngredientsCaptureSection(text: $edit.ingredientsText)
            }
            .navigationTitle("成分健康度（示例）")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
