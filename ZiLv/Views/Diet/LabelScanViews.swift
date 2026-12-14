import SwiftUI
import SwiftData
import PhotosUI
import VisionKit

// MARK: - 拍营养成分表

struct NutritionLabelScanView: View {
    var onSave: (CustomFood) -> Void
    /// 从食材 / 成品表单打开：识别结果带回表单对比，不在这里保存
    var onCompare: ((LabelEdit) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var image: UIImage?
    @State private var pickerItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var reading: LabelReading?
    @State private var rawLines: [String] = []
    @State private var working = false
    @State private var error: String?
    /// 识别结果（可修改）：数值按标签上印的（每份标注时就是每份），保存时再换算每 100 g
    @State private var edit = LabelEdit()
    @State private var askUsable = false
    /// 加条码对比：条码数据库 / 我已保存的同条码食物
    @Query private var customFoods: [CustomFood]
    @State private var sources: [NutritionSource] = []
    @State private var lookingUp = false
    @State private var sourceNote: String?
    @State private var showBarcodeScanner = false
    @State private var scanNote: String?
    /// 截图用：直接显示一份识别结果
    var debugReading: LabelReading? = nil

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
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
                    // 使用指南：点这里不开相机，直接显示示例识别结果
                    .tourAnchor("label.capture")
                } footer: {
                    Text("在本机识别文字，不联网、不使用 AI。支持中国「营养成分表」、美国「Nutrition Facts」和台湾「營養標示」，表格式、文字式都可以。正对标签拍摄，避免反光；瓶子、罐子等弯曲的包装让成分表处在画面中间。")
                }

                if working { Section { ProgressView("识别中…") } }

                if let r = reading {
                    // 没识别到、有疑问的项目：放在照片下面、所有识别结果之前，先看到再核对
                    if !r.warnings.isEmpty {
                        Section {
                            ForEach(r.warnings, id: \.self) {
                                Label($0, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
                            }
                        } header: {
                            Text("请先核对这 \(r.warnings.count) 项")
                        }
                        .tourAnchor("label.warnings")
                    }
                    Section {
                        TextField("名称（如：全麦苏打饼干）", text: $edit.name)
                        TextField("品牌（可选）", text: $edit.brand)
                    }
                    Section {
                        LabeledContent("标签格式", value: r.format)
                        Picker("形态", selection: $edit.liquid) {
                            Text("固体（克）").tag(false)
                            Text(VolumeUnit.current == .ml ? "液体（毫升）" : "液体（液量盎司）").tag(true)
                        }
                        .pickerStyle(.segmented)
                        Picker("数值按", selection: $edit.perServing) {
                            Text(edit.liquid ? "每 100 毫升" : "每 100 克").tag(false)
                            Text("每份").tag(true)
                        }
                        .pickerStyle(.segmented)
                        if edit.perServing || edit.servingGrams > 0 {
                            if edit.liquid {
                                // 内部按毫升，显示按设置（毫升 / fl oz）
                                EditValueRow(title: "每份容量", value: servingVolume.emptyWhenZero, unit: VolumeUnit.current.symbol)
                            } else {
                                EditValueRow(title: "每份克数", value: $edit.servingGrams.emptyWhenZero, unit: "g")
                            }
                        }
                    } footer: {
                        Text("按标签上的标注基准（识别为「\(r.basis)」）。每份\(edit.liquid ? "容量" : "克数")识别错了直接改，下面的数值不变。"
                             + (edit.liquid ? "液体按 1 毫升 ≈ 1 克换算，油、蜂蜜等可保存后在「编辑食物」里改密度。" : ""))
                    }
                    Section {
                        EditValueRow(title: "能量", value: $edit.kJ, unit: "kJ", decimals: 0)
                            .id("label.energy")
                            .tourAnchor("label.energy")
                        EditValueRow(title: "热量", value: $edit.kcal, unit: "千卡", decimals: 0,
                                     note: r.energyEstimated ? "按三大营养素推算" : nil)
                            .tourAnchor("label.kcal")
                        EditValueRow(title: "蛋白质", value: $edit.protein, unit: "g")
                        EditValueRow(title: "脂肪", value: $edit.fat, unit: "g")
                            .id("label.fat")
                            .tourAnchor("label.fat")
                        EditValueRow(title: "　饱和脂肪", value: $edit.saturatedFat, unit: "g")
                        EditValueRow(title: "　反式脂肪", value: $edit.transFat, unit: "g")
                        EditValueRow(title: "胆固醇", value: $edit.cholesterolMg, unit: "mg", decimals: 0)
                        EditValueRow(title: "碳水化合物", value: $edit.carbs, unit: "g")
                        EditValueRow(title: "　糖", value: $edit.sugar, unit: "g")
                        EditValueRow(title: "　添加糖", value: $edit.addedSugar, unit: "g")
                        EditValueRow(title: "　膳食纤维", value: $edit.fiber, unit: "g")
                        EditValueRow(title: "钠", value: $edit.sodiumMg, unit: "mg", decimals: 0)
                    } header: {
                        Text("识别结果（\(edit.basisTitle)，可逐行对照包装修改）")
                    } footer: {
                        VStack(alignment: .leading, spacing: 6) {
                            // 中国营养成分表的强制标示项（1+6）还空着：中性提示，不拦保存
                            if ChinaLabelRules.appliesTo(format: r.format, rawLines: rawLines), let hint = ChinaLabelRules.missingHint(edit) {
                                Label(hint, systemImage: "info.circle")
                                    .accessibilityIdentifier("label.mandatoryHint")
                            }
                            Text(edit.perServing ? "数值和包装上印的一致；保存时自动换算成\(edit.liquid ? "每 100 毫升" : "每 100 克")。千焦和千卡改一个，另一个跟着换算。"
                                                 : "千焦和千卡改一个，另一个跟着换算（1 千卡 = 4.184 千焦）。")
                        }
                    }
                    microSection(r)
                    ProductIngredientsSections(edit: $edit)
                    if onCompare == nil {
                        // 加条码：随成品保存（下次扫码先找到它），也可查条码数据库对比成分
                        Section {
                            HStack {
                                TextField("条码（可选）", text: $edit.barcode).keyboardType(.numberPad)
                                if BarcodeScanSheet.isSupported {
                                    Button { dismissKeyboard(); showBarcodeScanner = true } label: {
                                        Image(systemName: "barcode.viewfinder").frame(minWidth: 44, minHeight: 36).contentShape(Rectangle())
                                            .overlay(alignment: .topTrailing) { if edit.barcodeChecked { ScanDoneMark(small: true) } }
                                    }
                                    .buttonStyle(.borderless).accessibilityLabel("扫条码")
                                }
                            }
                            if let scanNote { Text(scanNote).font(.footnote).foregroundStyle(.secondary) }
                            Button {
                                Task { await lookupBarcode() }
                            } label: {
                                HStack {
                                    Label("按条码查询并对比", systemImage: "barcode")
                                    Spacer()
                                    if lookingUp { ProgressView() } else if edit.barcodeChecked { ScanDoneMark() }
                                }
                            }
                            .disabled(edit.barcode.filter(\.isNumber).count < 8 || lookingUp)
                            if let sourceNote { Text(sourceNote).font(.footnote).foregroundStyle(.secondary) }
                        } header: {
                            Text("条码")
                        } footer: {
                            Text("条码查询使用 Open Food Facts，需要联网；查到的数值只补空着的项，和识别结果不同时在下面列出，由你选择。")
                        }
                        SourceCompareSection(edit: $edit, sources: sources)
                    }
                    Section {
                        if let onCompare {
                            Button("带回表单对比") { onCompare(edit); dismiss() }
                                .disabled(edit.kcal == nil)
                        } else {
                            Button("保存为我的成品") { askUsable = true }
                                .disabled(!edit.canSave)
                                .id("label.save")
                                .tourAnchor("label.save")
                        }
                    } footer: {
                        if onCompare == nil, edit.name.trimmingCharacters(in: .whitespaces).isEmpty { Text("填上名称才能保存。") }
                    }
                    Section("识别到的原始文字") {
                        Text(rawLines.joined(separator: "\n")).font(.caption.monospaced()).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
            // 使用指南：滚到要讲的那一行
            .onTourRequest("label.demoResult") {
                // 示例识别结果：只显示，保存在引导中被拦下
                edit = LabelEdit(TourDemo.labelReading); reading = TourDemo.labelReading
                rawLines = TourDemo.labelRawLines
            }
            .onTourRequest("label.scroll.fat") { proxy.scrollTo("label.fat", anchor: .center) }
            .onTourRequest("label.scroll.energy") { proxy.scrollTo("label.energy", anchor: .center) }
            .onTourRequest("label.scroll.save") { proxy.scrollTo("label.save", anchor: .center) }
            }
            .keyboardDoneButton()
            .navigationTitle("营养成分表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.tourAnchor("label.cancel") } }
            .fullScreenCover(isPresented: $showCamera) { CameraPicker(image: $image).ignoresSafeArea() }
            // 条码清空或改了号：那个号查到的数据库数据一起去掉
            .onChange(of: edit.barcode) { _, _ in
                if !edit.barcodeChecked { SourceCompare.remove(named: SourceCompare.barcodeSourceNames, from: &sources, edit: &edit) }
            }
            .sheet(isPresented: $showBarcodeScanner) {
                BarcodeScanSheet { code in
                    let result = BarcodeScanResult.apply(code, to: &edit.barcode)
                    scanNote = result.note
                    // 同一个号也查：云端数据可能更新了；查到数据才打对钩
                    Task { await lookupBarcode() }
                }
            }
            .onChange(of: pickerItem) { _, item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self), let ui = UIImage(data: data) { image = ui }
                }
            }
            .onChange(of: image) { _, img in if let img { Task { await recognize(img) } } }
            .onAppear {
                if reading == nil, let r = debugReading {
                    edit = LabelEdit(r); reading = r
                    rawLines = ["营养成分表", "项目 每份(30克) NRV%", "能量 544千焦 6%", "蛋白质 2.7克 5%", "…"]
                }
            }
            .errorAlert($error)
            .usableAsIngredientAlert(isPresented: $askUsable) { usable in
                edit.usableAsIngredient = usable
                if let r = reading { save(r) }
            }
        }
        .tourScreen("labelScan")
    }

    /// 维生素、矿物质：识别到的列在前面（可改），其余收在「补充其他项」里
    @ViewBuilder private func microSection(_ r: LabelReading) -> some View {
        let found = Micro.additional.filter { r.micros[$0] != nil }
        Section {
            ForEach(found) { m in
                EditValueRow(title: m.formTitle, value: microBinding(m), unit: m.unitName, decimals: 2,
                             note: r.microsFromPercent.contains(m) ? (r.format.contains("美国") ? "按每日参考值推算" : r.format.contains("欧盟") ? "按参考摄入量推算" : "按营养素参考值推算") : nil)
            }
            DisclosureGroup(found.isEmpty ? "补充维生素、矿物质（包装上有就填）" : "补充其他项") {
                MicroGroupEditor(values: $edit.moreMicros, excluding: Set(found))
            }
        } header: {
            Text(found.isEmpty ? "维生素、矿物质" : "维生素、矿物质（识别到 \(found.count) 项）")
        } footer: {
            Text("按\(edit.basisTitle)。只印了营养素参考值百分比 / 每日参考值百分比的项按参考值推算（中国标准、美国 FDA），请对照包装核对。")
        }
    }

    private func microBinding(_ m: Micro) -> Binding<Double?> {
        Binding(get: { edit.moreMicros[m] }, set: { edit.moreMicros[m] = $0.map { max($0, 0) } })
    }

    private var servingVolume: Binding<Double> {
        let v = VolumeUnit.current
        return Binding(get: { v.fromML(edit.servingGrams) }, set: { edit.servingGrams = v.toML($0) })
    }

    private func recognize(_ img: UIImage) async {
        working = true
        defer { working = false }
        do {
            let rec = try await TextRecognizer.recognize(in: img)
            rawLines = rec.lines
            if rawLines.isEmpty { error = "没有识别到文字，请重新拍摄。"; return }
            let r = NutritionLabelParser.parse(lines: rec.lines, blocks: rec.blocks, rows: rec.rows)
            let keep = edit
            edit = LabelEdit(r)
            if edit.name.isEmpty { edit.name = keep.name }
            if edit.barcode.isEmpty { edit.barcode = keep.barcode }
            edit.labelScanned = true
            edit.barcodeChecked = keep.barcodeChecked
            // 同一张照片里也拍到了配料表：一起识别（成分健康度）
            let section = IngredientParser.extractSection(lines: rec.lines)
            edit.ingredientsText = section ?? keep.ingredientsText
            edit.ingredientsScanned = section != nil || keep.ingredientsScanned
            reading = r
            sources = []
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func lookupBarcode() async {
        // 使用指南进行中不联网
        guard !TutorialCenter.isActive else { return }
        lookingUp = true
        defer { lookingUp = false }
        let r = await SourceLookup.byBarcode(edit.barcode, foods: customFoods)
        sourceNote = r.message
        if let s = r.source {
            SourceCompare.add(s, to: &sources, edit: &edit, ownName: "成分表")
            edit.barcodeChecked = true
            edit.barcodeCheckedOn = .now
        }
    }

    private func save(_ r: LabelReading) {
        // 使用指南进行中只演示（示例识别结果），不保存
        guard !TutorialCenter.isActive else { return }
        // 液体：每 100 mL / 每份毫升按密度 1 存（每 100 g / 克数），记录时按毫升
        let food = edit.makeFood(kind: .product, source: r.source)
        food.pendingSourcesData = SourceCompare.encodePending(current: edit, sources: sources)
        context.insert(food)
        onSave(food)
        dismiss()
    }
}

/// 扫描页上可修改的识别结果。数值是标签上印的（每份或每 100 g），nil = 没识别到
struct LabelEdit: Equatable {
    var name = ""
    var brand = ""
    var perServing = false
    /// 液体（标签按每 100 mL / 每份 xx mL 标注）：servingGrams 此时是毫升数，按密度 1 换算
    var liquid = false
    var servingGrams: Double = 0
    var kcal: Double?
    var protein: Double?
    var fat: Double?
    var carbs: Double?
    var saturatedFat: Double?
    var transFat: Double?
    var cholesterolMg: Double?
    var sugar: Double?
    var addedSugar: Double?
    var fiber: Double?
    var sodiumMg: Double?
    // 以下用于自建食物的编辑表单（扫描页用默认值）
    var variant = ""
    var barcode = ""
    /// 成品每份的单位名（瓶、袋…）
    var unit = "份"
    /// 液体密度（g/mL）；扫描页按 1
    var density: Double = 1
    /// 食材的常用单位（数量：固体克、液体毫升）；第一个是默认
    var commonUnits: [UnitDraft] = []
    /// 成品除每份之外的其他份量单位（数量：固体克、液体毫升）
    var extraServingUnits: [UnitDraft] = []
    /// 钾、钙、铁、维生素等（按标注基准，同其他数值）
    var moreMicros: [Micro: Double] = [:]
    /// 血糖生成指数（不随基准换算）与来源
    var gi: Double?
    var giReference = ""
    /// 成品也能当食材用
    var usableAsIngredient = false
    /// 成品切到食材表单时暂存的"按每份标注"（食材表单只显示每 100），切回成品 / 保存时还原
    var hiddenPerServing = false
    /// 配料表原文（见 ProductHealthViews）；清空时配料表的对钩一起去掉
    var ingredientsText = "" { didSet { if ingredientsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { ingredientsScanned = false } } }
    /// 扫过 / 查过的条码（数字）。对钩只跟这个号走：条码删了或改成别的号，对钩就没了
    var checkedBarcode: String?
    /// 这条食物扫过 / 查过条码、拍过营养成分表、拍过配料表（按钮后面的绿色对钩；保存时记下时间）
    var barcodeChecked: Bool {
        get { let d = barcode.filter(\.isNumber); return !d.isEmpty && checkedBarcode == d }
        set { checkedBarcode = newValue ? barcode.filter(\.isNumber) : nil }
    }
    /// 上次按条码查到数据的时间（「上次核对」）
    var barcodeCheckedOn: Date?
    var labelScanned = false
    var ingredientsScanned = false
    /// 来源对比里用户已经选定的项（NutrientField.rawValue）：全部选定才算解决
    var resolvedFields: Set<String> = []

    /// 第一个常用单位（兼容只有一个常用单位时的写法）
    var commonUnit: String {
        get { commonUnits.first?.name ?? "" }
        set { if commonUnits.isEmpty { commonUnits = [UnitDraft(name: newValue)] } else { commonUnits[0].name = newValue } }
    }
    var commonAmount: Double {
        get { commonUnits.first?.amount ?? 0 }
        set { if commonUnits.isEmpty { commonUnits = [UnitDraft(amount: newValue)] } else { commonUnits[0].amount = newValue } }
    }

    /// 千焦与千卡联动
    var kJ: Double? {
        get { kcal.map { $0 * 4.184 } }
        set { kcal = newValue.map { $0 / 4.184 } }
    }

    init() {}

    init(_ r: LabelReading) {
        name = r.name; brand = r.brand; barcode = r.barcode; ingredientsText = r.ingredientsText
        perServing = r.isPerServing
        liquid = r.isLiquid
        servingGrams = r.servingGrams ?? 0
        func p(_ v: Double?) -> Double? { v.map { r.printed($0) } }
        kcal = r.found.contains("energy") ? r.printed(r.per100.kcal) : nil
        // 标签上直接印了千焦的，用原值（避免千卡 → 千焦来回换算的小数误差）
        if let kj = r.energyKJ, !r.energyEstimated, abs(kj / 4.184 - (kcal ?? 0)) < 1 { kcal = kj / 4.184 }
        protein = r.found.contains("protein") ? r.printed(r.per100.protein) : nil
        fat = r.found.contains("fat") ? r.printed(r.per100.fat) : nil
        carbs = r.found.contains("carbs") ? r.printed(r.per100.carbs) : nil
        saturatedFat = p(r.saturatedFat); transFat = p(r.transFat); cholesterolMg = p(r.cholesterolMg)
        sugar = p(r.sugar); addedSugar = p(r.addedSugar); fiber = p(r.fiber); sodiumMg = p(r.sodiumMg)
        moreMicros = r.micros.filter { !Micro.dedicatedOnCustomFood.contains($0.key) }.mapValues { r.printed($0) }
        labelScanned = r.source == .label
        barcodeChecked = r.source == .barcode
        ingredientsScanned = r.source == .label && !r.ingredientsText.isEmpty
    }

    var basisTitle: String {
        if liquid { return perServing ? "每份 \(VolumeUnit.current.text(servingGrams))" : "每 100 毫升" }
        return perServing ? "每份 \(servingGrams.trimmedNumber) 克" : "每 100 克"
    }

    /// 热量填了（0 千卡的饮料也可以）、名称不空、按每份时份量不为 0
    var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && (kcal ?? -1) >= 0
            && (!perServing || servingGrams > 0)
    }

    /// 标签上印的数 ÷ 每 100 g 存储值。液体：每 100 mL = 每 100 g × 密度
    var printFactor: Double {
        let d = liquid ? max(density, 0.01) : 1
        return perServing && servingGrams > 0 ? servingGrams * d / 100 : d
    }

    /// 换算为每 100 g（可选项没识别到 = -1）
    var per100Values: (kcal: Double, protein: Double, carbs: Double, fat: Double, extras: NutrientExtras) {
        let k = 1 / printFactor
        func v(_ x: Double?) -> Double { (x ?? 0) * k }
        func o(_ x: Double?) -> Double { x.map { $0 * k } ?? -1 }
        return (v(kcal), v(protein), v(carbs), v(fat),
                NutrientExtras(sugar: o(sugar), sodiumMg: o(sodiumMg), saturatedFat: o(saturatedFat), transFat: o(transFat),
                               cholesterolMg: o(cholesterolMg), fiber: o(fiber), addedSugar: o(addedSugar)))
    }
}

/// 表单里的一个单位：名称 + 数量（固体克、液体毫升）
struct UnitDraft: Equatable, Identifiable {
    var id = UUID()
    var name = ""
    var amount: Double = 0
}

/// 一行可修改的识别结果：没识别到的显示灰色"未识别"，直接填
struct EditValueRow: View {
    let title: String
    @Binding var value: Double?
    let unit: String
    var decimals = 1
    var placeholder = "未识别"
    var note: String? = nil

    var body: some View {
        LabeledContent {
            HStack(spacing: 4) {
                TextField(placeholder, value: $value, format: .number.precision(.fractionLength(0...decimals)).grouping(.never))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(maxWidth: 100)
                // 度量衡单位显示中文（克 / 毫升 / 液量盎司），mg、μg 等不变
                Text(FoodMeasure.name(unit)).foregroundStyle(.secondary).frame(minWidth: 30, alignment: .leading)
            }
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if let note { Text(note).font(.caption2).foregroundStyle(.orange) }
            }
        }
    }
}

// MARK: - 成分分析

/// 成品营养分析（中国 / 美国 FDA / 欧盟）。声称、高低判断和成分健康度卡片共用 ProductHealth 的规则。
/// 打开「分析时显示全部标准」时上方三行摘要（主标准在前），点一行展开那个标准；关闭时只显示主标准。主标准只在设置里改
struct LabelAnalysisView: View {
    let per100: Per100
    var extras = NutrientExtras()
    var servingGrams: Double = 100
    var unit: String = "份"
    /// 液体（g/mL）：中国、欧盟按每 100 mL 判断（液体另有阈值），份量显示毫升
    var liquidDensity: Double? = nil
    @Query private var profiles: [UserProfile]
    @AppStorage(HealthStandard.storageKey) private var standardRaw = HealthStandard.china.rawValue
    @AppStorage(AnalysisDisplay.showAllKey) private var showAll = true

    private var standard: HealthStandard { HealthStandard(rawValue: standardRaw) ?? .china }
    private var serving: Double { max(servingGrams, 1) }
    private func perServing(_ v: Double) -> Double { v * serving / 100 }
    private var isLiquid: Bool { liquidDensity != nil }
    /// 判断数据（每 100 g，液体每 100 mL；带每份份量）：和成分健康度卡片用同一个结构
    private var nutrition: HealthNutrition {
        Self.nutrition(per100: per100, extras: extras, liquidDensity: liquidDensity, servingGrams: servingGrams)
    }
    static func nutrition(per100: Per100, extras: NutrientExtras, liquidDensity: Double?, servingGrams: Double) -> HealthNutrition {
        HealthNutrition(per100g: per100.fat, extras: extras, liquidDensity: liquidDensity,
                        kcal: per100.kcal, protein: per100.protein, servingGrams: servingGrams)
    }
    private var unitWord: String { isLiquid ? "100 毫升" : "100 克" }
    /// 份量文字：330 mL / 30 g
    private var servingText: String {
        if let d = liquidDensity { return VolumeUnit.current.text(serving / max(d, 0.01)) }
        return "\(Int(serving)) 克"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if showAll {
                let model = ProductHealth.model(ingredients: nil, nutrition: nutrition, primary: standard, showAll: true)
                StandardSummaryList(rows: model.rows, primary: standard) { s in section(s) }
            } else {
                section(standard)
            }
            if let p = profiles.first {
                Divider()
                personalSection(p)
            }
        }
    }

    @ViewBuilder private func section(_ s: HealthStandard) -> some View {
        switch s {
        case .china: chinaSection
        case .fda: usSection
        case .eu: euSection
        }
    }

    // MARK: 共用规则（测试里核对与成分健康度卡片一致）

    /// 声称 + 条件（与成分健康度卡片同一判断）
    static func claimTexts(_ n: HealthNutrition, standard: HealthStandard) -> [String] {
        ProductHealth.claimTexts(n, standard: standard)
    }

    /// 达到“高”的项，与成分健康度卡片的“偏高”一致（同一个 ProductHealth.lights）
    static func cautions(_ n: HealthNutrition, standard: HealthStandard) -> [String] {
        let highs = ProductHealth.lights(n, standard: standard).filter { $0.level == .high }
        var out: [String]
        switch standard {
        case .china:
            out = highs.map { l in
                let base = "\(l.nutrient)偏高（\(l.caption ?? "")）"
                return l.nutrient == "钠" ? base + "，中国居民膳食指南建议每天食盐不超过 5 克" : base
            }
        case .fda:
            out = highs.map { "\($0.nutrient)偏高：一份 \($0.valueText)，\($0.caption ?? "")（≥20% 为高）" }
            if let t = n.transFat, t > 0 { out.append("含反式脂肪，应尽量避免") }
        case .eu:
            out = highs.map { l in
                l.byPortion ? "\(l.nutrient)偏高（\(l.caption ?? "")，超过每份上限）"
                            : "\(l.nutrient)偏高（每 \(n.perML ? "100 毫升" : "100 克") \(l.valueText)，超过 \(l.high.cleanString) 克）"
            }
        }
        return out
    }

    private func claimsAndCautions(_ n: HealthNutrition, standard: HealthStandard) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Self.claimTexts(n, standard: standard), id: \.self) { Label($0, systemImage: "checkmark.seal").font(.footnote).foregroundStyle(Color.brand) }
            ForEach(Self.cautions(n, standard: standard), id: \.self) { Label($0, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange) }
        }
    }

    // MARK: 中国标准（每 100 g）

    private var chinaSection: some View {
        let n = nutrition
        let lights = ProductHealth.chinaLights(n)
        return VStack(alignment: .leading, spacing: 8) {
            Text("中国标准（每 \(unitWord)）").font(.subheadline.bold())
            HStack(spacing: 8) {
                light("热量", .secondary, "\(Int((n.kcal ?? 0).rounded()))千卡")
                ForEach(lights) { l in
                    light(l.nutrient, color(l.level), l.unit == "g" ? String(format: "%.1f 克", l.value) : "\(Int(l.value.rounded()))mg")
                }
            }
            Text("绿色=低、黄色=中、红色=高").font(.caption2).foregroundStyle(.secondary)
            claimsAndCautions(n, standard: .china)
        }
    }

    private func color(_ l: TrafficLevel) -> Color {
        switch l {
        case .low: return .brand
        case .medium: return .yellow
        case .high: return .red
        }
    }

    // MARK: 美国 FDA（每份）

    /// FDA 2016 新版营养标签的每日参考值（成人，2000 kcal 饮食）
    private static let dailyValues: [(String, KeyPath<USNutrients, Double>, Double, String)] = [
        ("脂肪", \.fat, 78, "g"), ("饱和脂肪", \.saturatedFat, 20, "g"),
        ("胆固醇", \.cholesterolMg, 300, "mg"), ("钠", \.sodiumMg, 2300, "mg"),
        ("碳水化合物", \.carbs, 275, "g"), ("膳食纤维", \.fiber, 28, "g"),
        ("添加糖", \.addedSugar, 50, "g"), ("蛋白质", \.protein, 50, "g")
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
            Text("美国 FDA（每份 \(servingText)，每日参考值）").font(.subheadline.bold())
            Text("热量 \(Int(perServing(per100.kcal))) 千卡").font(.footnote.bold())
            ForEach(Self.dailyValues, id: \.0) { name, key, dv, u in
                let value = n[keyPath: key]
                if value >= 0 {
                    percentRow(name, value: value, unit: u, pct: value / dv, goodWhenHigh: name == "膳食纤维" || name == "蛋白质")
                }
            }
            Text("单项占每日参考值 ≤5% 为低、≥20% 为高（纤维、蛋白质越高越好；脂肪、饱和脂肪、钠、添加糖越低越好）")
                .font(.caption2).foregroundStyle(.secondary)
            claimsAndCautions(nutrition, standard: .fda)
        }
    }

    private func percentRow(_ name: String, value: Double, unit u: String, pct: Double, goodWhenHigh: Bool) -> some View {
        HStack {
            Text(name).font(.footnote)
            Spacer()
            Text(u == "mg" ? "\(Int(value)) mg" : u == "kcal" ? "\(Int(value)) 千卡" : String(format: "%.1f 克", value))
                .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            Text(Comparator.pct(pct))
                .font(.footnote.bold().monospacedDigit())
                .frame(width: 48, alignment: .trailing)
                .foregroundStyle(pctColor(pct, goodWhenHigh: goodWhenHigh))
        }
    }

    private func pctColor(_ pct: Double, goodWhenHigh: Bool) -> Color {
        if pct >= 0.2 { return goodWhenHigh ? .brand : .red }
        if pct <= 0.05 { return goodWhenHigh ? .secondary : .brand }
        return .primary
    }

    // MARK: 欧盟（交通灯每 100 g / mL，参考摄入量按每份）

    /// Reg. (EU) 1169/2011 附录 XIII B 部分参考摄入量（RI）
    private var euRows: [(String, Double, Double, String)] {
        typealias R = HealthReference
        var rows: [(String, Double, Double, String)] = [("能量", perServing(per100.kcal), R.riKcal, "kcal"),
                                                        ("脂肪", perServing(per100.fat), R.riFat, "g")]
        if extras.saturatedFat >= 0 { rows.append(("饱和脂肪", perServing(extras.saturatedFat), R.riSatFat, "g")) }
        rows.append(("碳水化合物", perServing(per100.carbs), R.riCarbs, "g"))
        if extras.sugar >= 0 { rows.append(("糖", perServing(extras.sugar), R.riSugar, "g")) }
        rows.append(("蛋白质", perServing(per100.protein), R.riProtein, "g"))
        if extras.sodiumMg >= 0 { rows.append(("盐", perServing(extras.sodiumMg) * 2.5 / 1000, R.riSalt, "g")) }
        return rows
    }

    private var euSection: some View {
        let n = nutrition
        let lights = ProductHealth.fsaLights(n)
        return VStack(alignment: .leading, spacing: 8) {
            Text("欧盟（每 \(unitWord)）").font(.subheadline.bold())
            HStack(spacing: 8) {
                light("热量", .secondary, "\(Int((n.kcal ?? 0).rounded()))千卡")
                ForEach(lights) { l in light(l.nutrient, color(l.level), String(format: "%.1f 克", l.value)) }
            }
            Text("绿色=低、黄色=中、红色=高（英国食品标准局交通灯）").font(.caption2).foregroundStyle(.secondary)
            Text("每份 \(servingText) 占参考摄入量").font(.footnote.bold()).padding(.top, 2)
            ForEach(euRows, id: \.0) { name, v, ri, u in
                percentRow(name, value: v, unit: u, pct: v / ri, goodWhenHigh: name == "蛋白质")
            }
            claimsAndCautions(n, standard: .eu)
        }
    }

    // MARK: 对照个人目标

    private func personalSection(_ p: UserProfile) -> some View {
        let t = CalorieCalculator.targets(for: p)
        let n = per100.nutrition(grams: serving)
        let sodiumLimit = standard.sodiumLimitMg
        return VStack(alignment: .leading, spacing: 2) {
            Text("\(isLiquid ? "喝" : "吃") 1 \(unit)（\(servingText)）约 \(Int(n.calories)) 千卡，占你每日目标 \(Comparator.pct(n.calories / max(t.calories, 1)))")
            Text("蛋白质 \(Comparator.pct(n.protein / max(t.protein, 1))) · 脂肪 \(Comparator.pct(n.fat / max(t.fat, 1))) · 碳水 \(Comparator.pct(n.carbs / max(t.carbs, 1)))")
                .foregroundStyle(.secondary)
            if extras.sodiumMg >= 0 {
                Text("钠 \(Int(perServing(extras.sodiumMg))) mg，占每日上限（\(Int(sodiumLimit)) mg）\(Comparator.pct(perServing(extras.sodiumMg) / sodiumLimit))")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.footnote)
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
    /// 使用指南：示例条码的查询结果（不开相机、不联网、不保存）
    var demo: LabelReading? = nil

    private var scannerAvailable: Bool { demo == nil && DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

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
                if demo != nil && reading == nil {
                    // 使用指南：示例取景框（点它由引导换成示例结果）
                    Section {
                        Image(systemName: "barcode.viewfinder").font(.system(size: 80)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 160)
                            .tourAnchor("barcode.scan")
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
                        LabeledContent("能量", value: "\(Int(r.per100.kcal)) 千卡/100 克")
                            .tourAnchor("barcode.result")
                        LabeledContent("蛋白 / 脂肪 / 碳水", value: String(format: "%.1f / %.1f / %.1f 克", r.per100.protein, r.per100.fat, r.per100.carbs))
                        ForEach(r.warnings, id: \.self) { Text($0).font(.footnote).foregroundStyle(.orange) }
                    }
                    Section {
                        Button("核对并保存为我的食物") { showForm = true }
                            .tourAnchor("barcode.review")
                    }
                }
            }
            .navigationTitle("扫条码")
            .keyboardDoneButton()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.tourAnchor("barcode.cancel") } }
            .onTourRequest("barcode.showDemo") { let d = demo ?? TourDemo.barcodeReading; code = d.barcode; reading = d }
            .sheet(isPresented: $showForm) {
                CustomFoodFormView(prefill: reading) { food in onSave(food); dismiss() }
            }
            .errorAlert($error)
        }
        .tourScreen("barcode")
    }

    private func lookup() async {
        // 使用指南：示例结果，不联网
        if let demo { reading = demo; return }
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
    /// 只回报第一次扫到的（弹出页里用：扫到就关；同一个条码在取景框里会反复回报）
    var once = false

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])],
                                           qualityLevel: .balanced, isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        return vc
    }

    /// 在界面出现后再开始扫描（创建时视图还没进窗口，startScanning 可能失败，取景框一直黑着）
    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {
        context.coordinator.onScan = onScan
        guard !vc.isScanning else { return }
        DispatchQueue.main.async { if !vc.isScanning { try? vc.startScanning() } }
    }

    static func dismantleUIViewController(_ vc: DataScannerViewController, coordinator: Coordinator) {
        vc.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan, once: once) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onScan: (String) -> Void
        let once: Bool
        private var fired = false
        init(onScan: @escaping (String) -> Void, once: Bool) { self.onScan = onScan; self.once = once }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !(once && fired) else { return }
            for item in items {
                if case .barcode(let b) = item, let v = b.payloadStringValue {
                    fired = true
                    onScan(v)
                    return
                }
            }
        }
    }
}

/// 表单里「扫条码」按钮弹出的扫描页：扫到一个条码就回报并关闭。
/// 相机不可用（没给相机权限、被限制）时说明原因，不显示一片黑
struct BarcodeScanSheet: View {
    var onScan: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    /// 设备支持实时扫码（模拟器不支持；DEBUG 下 -debugFakeScanner 时用假的扫描页，便于测试）
    static var isSupported: Bool {
        #if DEBUG
        if fakeCode != nil { return true }
        #endif
        return DataScannerViewController.isSupported
    }

    #if DEBUG
    /// -debugFakeScanner <条码>：假扫描页，点一下当作扫到这个条码
    static var fakeCode: String? { UserDefaults.standard.string(forKey: "debugFakeScanner") }
    #endif

    var body: some View {
        NavigationStack {
            scanner
                .navigationTitle("扫条码").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
    }

    @ViewBuilder private var scanner: some View {
        #if DEBUG
        if let code = Self.fakeCode {
            Button("模拟扫到 \(code)") { finish(code) }.buttonStyle(.borderedProminent)
        } else {
            realScanner
        }
        #else
        realScanner
        #endif
    }

    @ViewBuilder private var realScanner: some View {
        if DataScannerViewController.isAvailable {
            BarcodeScanner(onScan: finish, once: true).ignoresSafeArea()
        } else {
            ContentUnavailableView("相机不可用", systemImage: "camera.badge.ellipsis",
                                   description: Text("请在「设置」>「紫律」里允许使用相机后再扫；也可以直接输入条码数字。"))
        }
    }

    private func finish(_ code: String) {
        onScan(code)
        dismiss()
    }
}

/// 扫到条码后填进表单：和已填的一样时给出提示（不然看起来像没反应），不同则换成新的。返回是否需要查询
enum BarcodeScanResult: Equatable {
    case same, filled, replaced(old: String)

    static func apply(_ scanned: String, to barcode: inout String) -> BarcodeScanResult {
        let code = scanned.filter { !$0.isWhitespace }
        let old = barcode.filter { !$0.isWhitespace }
        if old == code { return .same }
        barcode = code
        return old.isEmpty ? .filled : .replaced(old: old)
    }

    var note: String {
        switch self {
        case .same: return "扫到的条码和已填的相同，正在查询云端是否有更新，数值不同会在下面列出。"
        case .filled: return "已填入扫到的条码。"
        case .replaced(let old): return "已换成扫到的条码（原来是 \(old)）。"
        }
    }
}
