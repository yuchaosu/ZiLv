import SwiftUI
import SwiftData
import PhotosUI
import VisionKit

// MARK: - 拍营养成分表

struct NutritionLabelScanView: View {
    var onSave: (CustomFood) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var pickerItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var reading: LabelReading?
    @State private var rawLines: [String] = []
    @State private var working = false
    @State private var showForm = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 240)
                            .frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    HStack {
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button { showCamera = true } label: { Label("拍照", systemImage: "camera") }.buttonStyle(.bordered)
                        }
                        PhotosPicker(selection: $pickerItem, matching: .images) { Label("相册", systemImage: "photo") }
                            .buttonStyle(.bordered)
                    }
                } footer: {
                    Text("在本机识别文字，不联网、不使用 AI。支持中国「营养成分表」、美国「Nutrition Facts」和台湾「營養標示」，表格式、文字式都可以。正对标签拍摄，避免反光和弯折。")
                }

                if working { Section { ProgressView("识别中…") } }

                if let r = reading {
                    Section {
                        LabeledContent("标签格式", value: r.format)
                        LabeledContent("标注基准", value: r.basis)
                    }
                    Section {
                        LabelValueRow(title: "能量", reading: r, per100: r.per100.kcal, unit: "千卡", decimals: 0,
                                      kj: r.energyKJ)
                        LabelValueRow(title: "蛋白质", reading: r, per100: r.per100.protein, unit: "g")
                        LabelValueRow(title: "脂肪", reading: r, per100: r.per100.fat, unit: "g")
                        if let v = r.saturatedFat { LabelValueRow(title: "　饱和脂肪", reading: r, per100: v, unit: "g") }
                        if let v = r.transFat { LabelValueRow(title: "　反式脂肪", reading: r, per100: v, unit: "g") }
                        if let v = r.cholesterolMg { LabelValueRow(title: "胆固醇", reading: r, per100: v, unit: "mg", decimals: 0) }
                        LabelValueRow(title: "碳水化合物", reading: r, per100: r.per100.carbs, unit: "g")
                        if let v = r.sugar { LabelValueRow(title: "　糖", reading: r, per100: v, unit: "g") }
                        if let v = r.addedSugar { LabelValueRow(title: "　添加糖", reading: r, per100: v, unit: "g") }
                        if let v = r.fiber { LabelValueRow(title: "膳食纤维", reading: r, per100: v, unit: "g") }
                        if let v = r.sodiumMg { LabelValueRow(title: "钠", reading: r, per100: v, unit: "mg", decimals: 0) }
                    } header: {
                        Text("识别结果（按标签\(r.basis)，可逐行对照包装）")
                    } footer: {
                        if r.isPerServing { Text("右侧灰字是换算后的每 100 g，App 内部按它计算。") }
                    }
                    if !r.warnings.isEmpty {
                        Section {
                            ForEach(r.warnings, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange) }
                        }
                    }
                    Section {
                        Button("核对并保存为我的食物") { showForm = true }
                    }
                    Section("识别到的原始文字") {
                        Text(rawLines.joined(separator: "\n")).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("营养成分表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
            .fullScreenCover(isPresented: $showCamera) { CameraPicker(image: $image).ignoresSafeArea() }
            .onChange(of: pickerItem) { _, item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self), let ui = UIImage(data: data) { image = ui }
                }
            }
            .onChange(of: image) { _, img in if let img { Task { await recognize(img) } } }
            .sheet(isPresented: $showForm) {
                CustomFoodFormView(prefill: reading) { food in
                    onSave(food)
                    dismiss()
                }
            }
            .errorAlert($error)
        }
    }

    private func recognize(_ img: UIImage) async {
        working = true
        defer { working = false }
        do {
            let rec = try await TextRecognizer.recognize(in: img)
            rawLines = rec.lines
            if rawLines.isEmpty { error = "没有识别到文字，请重新拍摄。"; return }
            reading = NutritionLabelParser.parse(lines: rec.lines, blocks: rec.blocks)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// 一行识别结果：主值是标签上印的数（便于核对），按每份标注时右侧附每 100 g
private struct LabelValueRow: View {
    let title: String
    let reading: LabelReading
    let per100: Double
    let unit: String
    var decimals = 1
    var kj: Double? = nil

    private func f(_ v: Double) -> String { String(format: "%.\(decimals)f", v) }

    var body: some View {
        LabeledContent(title) {
            VStack(alignment: .trailing, spacing: 1) {
                HStack(spacing: 6) {
                    if let kj { Text("\(Int(kj.rounded())) kJ").monospacedDigit() }
                    Text((kj == nil ? "" : "≈ ") + f(reading.printed(per100)) + " " + unit).monospacedDigit()
                        .foregroundStyle(kj == nil ? .primary : .secondary)
                }
                if reading.isPerServing {
                    Text("每100g " + f(per100) + " " + unit).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - 成分分析

/// 成品营养分析：按设置显示中国标准（GB 28050 / 中国居民膳食指南）和/或美国标准（FDA %DV / 营养声称）
struct LabelAnalysisView: View {
    let per100: Per100
    var extras = NutrientExtras()
    var servingGrams: Double = 100
    var unit: String = "份"
    @Query private var profiles: [UserProfile]
    @AppStorage(NutritionStandard.storageKey) private var standardRaw = NutritionStandard.both.rawValue

    private var standard: NutritionStandard { NutritionStandard(rawValue: standardRaw) ?? .both }
    private var serving: Double { max(servingGrams, 1) }
    private func perServing(_ v: Double) -> Double { v * serving / 100 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if standard.includesChina { chinaSection }
            if standard.includesUS {
                if standard.includesChina { Divider() }
                usSection
            }
            if let p = profiles.first {
                Divider()
                personalSection(p)
            }
        }
    }

    // MARK: 中国标准（每 100 g）

    private var chinaSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("中国标准（每 100 g）").font(.subheadline.bold())
            HStack(spacing: 8) {
                light("热量", level(per100.kcal, 150, 400), "\(Int(per100.kcal))千卡")
                light("脂肪", level(per100.fat, 3, 17.5), String(format: "%.1fg", per100.fat))
                if extras.sugar >= 0 { light("糖", level(extras.sugar, 5, 22.5), String(format: "%.1fg", extras.sugar)) }
                if extras.sodiumMg >= 0 { light("钠", level(extras.sodiumMg, 120, 600), "\(Int(extras.sodiumMg))mg") }
            }
            Text("绿色=低、黄色=中、红色=高").font(.caption2).foregroundStyle(.secondary)
            ForEach(chinaClaims, id: \.self) { Label($0, systemImage: "checkmark.seal").font(.footnote).foregroundStyle(Color.brand) }
            ForEach(chinaCautions, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange) }
        }
    }

    private var chinaClaims: [String] {
        var out: [String] = []
        if per100.protein >= 12 { out.append("高蛋白（≥12 g/100 g，GB 28050）") }
        else if per100.protein >= 6 { out.append("蛋白质来源（≥6 g/100 g）") }
        if per100.fat <= 0.5 { out.append("无脂（≤0.5 g/100 g）") } else if per100.fat <= 3 { out.append("低脂（≤3 g/100 g）") }
        if extras.sugar >= 0 && extras.sugar <= 0.5 { out.append("无糖（≤0.5 g/100 g）") }
        else if extras.sugar >= 0 && extras.sugar <= 5 { out.append("低糖（≤5 g/100 g）") }
        if extras.sodiumMg >= 0 && extras.sodiumMg <= 120 { out.append("低钠（≤120 mg/100 g）") }
        if extras.fiber >= 6 { out.append("高膳食纤维（≥6 g/100 g）") } else if extras.fiber >= 3 { out.append("膳食纤维来源（≥3 g/100 g）") }
        return out
    }

    private var chinaCautions: [String] {
        var out: [String] = []
        if per100.kcal > 400 { out.append("能量密度高，注意控制份量") }
        if per100.fat > 17.5 { out.append("高脂肪") }
        if extras.sugar > 22.5 { out.append("高糖") }
        if extras.sodiumMg > 600 { out.append("高钠（中国膳食指南建议每天食盐 < 5 g，约钠 2000 mg）") }
        return out
    }

    // MARK: 美国标准（每份，FDA）

    /// FDA 2016 新版营养标签的每日参考值（成人，2000 kcal 饮食）
    private static let dailyValues: [(String, KeyPath<USNutrients, Double>, Double, String)] = [
        ("Total Fat", \.fat, 78, "g"), ("Saturated Fat", \.saturatedFat, 20, "g"),
        ("Cholesterol", \.cholesterolMg, 300, "mg"), ("Sodium", \.sodiumMg, 2300, "mg"),
        ("Total Carbohydrate", \.carbs, 275, "g"), ("Dietary Fiber", \.fiber, 28, "g"),
        ("Added Sugars", \.addedSugar, 50, "g"), ("Protein", \.protein, 50, "g")
    ]

    private struct USNutrients {
        var fat, saturatedFat, cholesterolMg, sodiumMg, carbs, fiber, addedSugar, protein: Double
    }

    private var us: USNutrients {
        func v(_ x: Double) -> Double { x < 0 ? -1 : perServing(x) }
        return USNutrients(fat: perServing(per100.fat), saturatedFat: v(extras.saturatedFat),
                           cholesterolMg: v(extras.cholesterolMg), sodiumMg: v(extras.sodiumMg),
                           carbs: perServing(per100.carbs), fiber: v(extras.fiber),
                           addedSugar: v(extras.addedSugar), protein: perServing(per100.protein))
    }

    private var usSection: some View {
        let n = us
        return VStack(alignment: .leading, spacing: 6) {
            Text("美国标准（每份 \(Int(serving)) g，FDA %DV）").font(.subheadline.bold())
            Text("Calories \(Int(perServing(per100.kcal)))").font(.footnote.bold())
            ForEach(Self.dailyValues, id: \.0) { name, key, dv, u in
                let value = n[keyPath: key]
                if value >= 0 {
                    let pct = value / dv
                    HStack {
                        Text(name).font(.footnote)
                        Spacer()
                        Text(u == "mg" ? "\(Int(value)) mg" : String(format: "%.1f g", value))
                            .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                        Text(Comparator.pct(pct))
                            .font(.footnote.bold().monospacedDigit())
                            .frame(width: 48, alignment: .trailing)
                            .foregroundStyle(dvColor(name, pct))
                    }
                }
            }
            Text("FDA 判断法：单项 ≤5% DV 为低，≥20% DV 为高（纤维、蛋白质越高越好；脂肪、饱和脂肪、钠、添加糖越低越好）")
                .font(.caption2).foregroundStyle(.secondary)
            ForEach(usClaims, id: \.self) { Label($0, systemImage: "checkmark.seal").font(.footnote).foregroundStyle(Color.brand) }
            ForEach(usCautions, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange) }
        }
    }

    private func dvColor(_ name: String, _ pct: Double) -> Color {
        let goodWhenHigh = name == "Dietary Fiber" || name == "Protein"
        if pct >= 0.2 { return goodWhenHigh ? .brand : .red }
        if pct <= 0.05 { return goodWhenHigh ? .secondary : .brand }
        return .primary
    }

    /// FDA 营养声称（21 CFR 101），以标签的每份近似参考量（RACC）
    private var usClaims: [String] {
        let n = us
        let kcal = perServing(per100.kcal)
        var out: [String] = []
        if kcal <= 40 { out.append("Low calorie（≤40 kcal）") }
        if n.fat < 0.5 { out.append("Fat free（<0.5 g）") } else if n.fat <= 3 { out.append("Low fat（≤3 g）") }
        if n.saturatedFat >= 0 && n.saturatedFat <= 1 { out.append("Low saturated fat（≤1 g）") }
        if n.sodiumMg >= 0 {
            if n.sodiumMg < 5 { out.append("Sodium free（<5 mg）") }
            else if n.sodiumMg <= 140 { out.append("Low sodium（≤140 mg）") }
        }
        if extras.sugar >= 0 && perServing(extras.sugar) < 0.5 { out.append("Sugar free（<0.5 g）") }
        if n.protein >= 10 { out.append("High protein（≥20% DV）") } else if n.protein >= 5 { out.append("Good source of protein（≥10% DV）") }
        if n.fiber >= 5.6 { out.append("High fiber（≥20% DV）") } else if n.fiber >= 2.8 { out.append("Good source of fiber（≥10% DV）") }
        return out
    }

    private var usCautions: [String] {
        let n = us
        var out: [String] = []
        if n.sodiumMg / 2300 >= 0.2 { out.append("High sodium：一份 ≥20% DV（每日上限 2300 mg）") }
        if n.saturatedFat >= 0 && n.saturatedFat / 20 >= 0.2 { out.append("High saturated fat：一份 ≥20% DV") }
        if n.addedSugar >= 0 && n.addedSugar / 50 >= 0.2 { out.append("High added sugars：一份 ≥20% DV（美国膳食指南：添加糖 <10% 总热量）") }
        if extras.transFat > 0 { out.append("含反式脂肪，应尽量避免") }
        return out
    }

    // MARK: 对照个人目标

    private func personalSection(_ p: UserProfile) -> some View {
        let t = CalorieCalculator.targets(for: p)
        let n = per100.nutrition(grams: serving)
        let sodiumLimit: Double = standard == .china ? 2000 : 2300
        return VStack(alignment: .leading, spacing: 2) {
            Text("吃 1 \(unit)（\(Int(serving)) g）约 \(Int(n.calories)) 千卡，占你每日目标 \(Comparator.pct(n.calories / max(t.calories, 1)))")
            Text("蛋白质 \(Comparator.pct(n.protein / max(t.protein, 1))) · 脂肪 \(Comparator.pct(n.fat / max(t.fat, 1))) · 碳水 \(Comparator.pct(n.carbs / max(t.carbs, 1)))")
                .foregroundStyle(.secondary)
            if extras.sodiumMg >= 0 {
                Text("钠 \(Int(perServing(extras.sodiumMg))) mg，占每日上限（\(Int(sodiumLimit)) mg）\(Comparator.pct(perServing(extras.sodiumMg) / sodiumLimit))")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.footnote)
    }

    private func level(_ v: Double, _ low: Double, _ high: Double) -> Color {
        v <= low ? .brand : (v > high ? .red : .yellow)
    }

    private func light(_ title: String, _ c: Color, _ v: String) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption2.bold())
            Text(v).font(.caption2.monospacedDigit())
        }
        .padding(.vertical, 6).frame(maxWidth: .infinity)
        .background(c.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(c, lineWidth: 1))
    }
}

// MARK: - 扫条码

struct BarcodeLookupView: View {
    var onSave: (CustomFood) -> Void
    @Environment(\.dismiss) private var dismiss
    @Query private var customFoods: [CustomFood]
    @State private var code = ""
    @State private var reading: LabelReading?
    @State private var loading = false
    @State private var showForm = false
    @State private var error: String?

    private var scannerAvailable: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    var body: some View {
        NavigationStack {
            Form {
                if scannerAvailable && reading == nil {
                    Section {
                        BarcodeScanner { scanned in
                            if code != scanned { code = scanned; Task { await lookup() } }
                        }
                        .frame(height: 220)
                        .listRowInsets(EdgeInsets())
                    } footer: { Text("把商品条码放进取景框") }
                }
                Section {
                    TextField("条码数字", text: $code).keyboardType(.numberPad)
                    Button { Task { await lookup() } } label: {
                        if loading { ProgressView() } else { Text("查询") }
                    }
                    .disabled(code.count < 8 || loading)
                } footer: {
                    Text("在 Open Food Facts 公共数据库查询，只发送条码号。国产商品收录不全，查不到时请拍营养成分表。")
                }
                if let r = reading {
                    Section("\(r.brand) \(r.name)") {
                        LabeledContent("能量", value: "\(Int(r.per100.kcal)) 千卡/100g")
                        LabeledContent("蛋白 / 脂肪 / 碳水", value: String(format: "%.1f / %.1f / %.1f g", r.per100.protein, r.per100.fat, r.per100.carbs))
                        ForEach(r.warnings, id: \.self) { Text($0).font(.footnote).foregroundStyle(.orange) }
                        Button("核对并保存为我的食物") { showForm = true }
                    }
                }
            }
            .navigationTitle("扫条码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
            .sheet(isPresented: $showForm) {
                CustomFoodFormView(prefill: reading) { food in onSave(food); dismiss() }
            }
            .errorAlert($error)
        }
    }

    private func lookup() async {
        let digits = code.filter(\.isNumber)
        // 已保存过的商品直接用本地数据
        if let saved = customFoods.first(where: { $0.barcode == digits && !digits.isEmpty }) {
            onSave(saved); dismiss(); return
        }
        loading = true
        defer { loading = false }
        do { reading = try await OpenFoodFacts.lookup(digits) }
        catch { self.error = error.localizedDescription }
    }
}

/// VisionKit 实时条码扫描（需要真机，模拟器不支持）
struct BarcodeScanner: UIViewControllerRepresentable {
    var onScan: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])],
                                           qualityLevel: .balanced, isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        try? vc.startScanning()
        return vc
    }

    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onScan: (String) -> Void
        init(onScan: @escaping (String) -> Void) { self.onScan = onScan }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in items {
                if case .barcode(let b) = item, let v = b.payloadStringValue {
                    onScan(v)
                    return
                }
            }
        }
    }
}
