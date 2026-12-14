import SwiftUI
import SwiftData
import VisionKit
import PhotosUI

// MARK: - 自建食物的编辑草稿（复用扫描页的 LabelEdit：数值按"标签上印的"基准，保存时换算每 100 g）

extension LabelEdit {
    /// 从已保存的食物载入：数值按保存时的基准显示（成品按每份标注的显示每份，其余每 100 g / 100 mL）
    init(food f: CustomFood) {
        self.init()
        name = f.name; brand = f.brand; variant = f.variant; barcode = f.barcode
        liquid = f.isLiquid
        density = f.isLiquid ? max(f.density, 0.01) : 1
        unit = f.unit.isEmpty ? "份" : f.unit
        servingGrams = f.unitGrams / (liquid ? density : 1)
        perServing = f.kind == .product && f.labelPerServing && servingGrams > 0
        hiddenPerServing = f.kind == .ingredient && f.labelPerServing && servingGrams > 0
        usableAsIngredient = f.usableAsIngredient
        let d = liquid ? density : 1
        commonUnits = f.commonUnits.map { UnitDraft(name: $0.name, amount: $0.grams / d) }
        extraServingUnits = FoodUnit.decode(f.extraServingUnitsData).map { UnitDraft(name: $0.name, amount: $0.grams / d) }
        let k = printFactor
        func o(_ v: Double) -> Double? { v < 0 ? nil : v * k }
        kcal = f.kcal * k; protein = f.protein * k; carbs = f.carbs * k; fat = f.fat * k
        sugar = o(f.sugar); sodiumMg = o(f.sodiumMg); saturatedFat = o(f.saturatedFat); transFat = o(f.transFat)
        cholesterolMg = o(f.cholesterolMg); fiber = o(f.fiber); addedSugar = o(f.addedSugar)
        moreMicros = f.moreMicros.mapValues { $0 * k }
        gi = f.giValue >= 0 ? f.giValue : nil
        giReference = f.giReference
        ingredientsText = f.ingredientsText ?? ""
        barcodeChecked = f.hasBarcodeCheck
        barcodeCheckedOn = f.hasBarcodeCheck ? f.barcodeCheckedAt : nil
        labelScanned = f.hasLabelScan
        ingredientsScanned = f.hasIngredientsScan
    }

    /// 所有数值乘以 k（未填的保持未填）
    private mutating func scaleValues(_ k: Double) {
        func s(_ v: inout Double?) { v = v.map { $0 * k } }
        s(&kcal); s(&protein); s(&carbs); s(&fat); s(&sugar); s(&sodiumMg); s(&saturatedFat)
        s(&transFat); s(&cholesterolMg); s(&fiber); s(&addedSugar)
        moreMicros = moreMicros.mapValues { $0 * k }
    }

    /// 改"数值按"的基准。keepNutrition：数值跟着换算（编辑已保存的食物）；否则数字不变，只是告诉 App 标签按什么标注
    mutating func setPerServing(_ new: Bool, keepNutrition: Bool) {
        guard new != perServing else { return }
        let old = printFactor
        perServing = new
        if keepNutrition, !new || servingGrams > 0 { scaleValues(printFactor / old) }
    }

    /// 改每份份量（克 / 毫升）。按每份标注时：keepNutrition 则换算数值，否则数值不变（标签上的数没错，是份量填错了）
    mutating func setServing(_ amount: Double, keepNutrition: Bool) {
        let old = servingGrams
        servingGrams = amount
        if keepNutrition, perServing, old > 0, amount > 0 { scaleValues(amount / old) }
    }

    /// 切换种类：食材表单只显示每 100 g / mL，成品按每份标注的先换算成每 100（营养不变），切回成品时还原每份显示
    mutating func prepare(for kind: FoodKind) {
        if kind == .ingredient {
            if perServing { hiddenPerServing = true; setPerServing(false, keepNutrition: true) }
        } else if hiddenPerServing {
            hiddenPerServing = false
            setPerServing(true, keepNutrition: true)
        }
    }

    /// 写回食物。成品的份量（unit / unitGrams）和食材的常用单位分开存，切换种类时隐藏的字段原样保留
    func apply(to f: CustomFood, kind: FoodKind) {
        let p = per100Values
        let d = liquid ? max(density, 0.01) : 1
        f.name = name.trimmingCharacters(in: .whitespaces)
        f.brand = brand.trimmingCharacters(in: .whitespaces)
        f.barcode = barcode.filter { !$0.isWhitespace }
        f.variant = variant.trimmingCharacters(in: .whitespaces)
        f.kcal = p.kcal; f.protein = p.protein; f.carbs = p.carbs; f.fat = p.fat
        f.sugar = p.extras.sugar; f.sodiumMg = p.extras.sodiumMg; f.saturatedFat = p.extras.saturatedFat
        f.transFat = p.extras.transFat; f.cholesterolMg = p.extras.cholesterolMg; f.fiber = p.extras.fiber
        f.addedSugar = p.extras.addedSugar
        f.isLiquid = liquid
        f.density = d
        let u = unit.trimmingCharacters(in: .whitespaces)
        f.unit = u.isEmpty ? "份" : u
        f.unitGrams = servingGrams > 0 ? max(servingGrams * d, 0.1) : 100
        f.labelPerServing = perServing || hiddenPerServing
        f.usableAsIngredient = usableAsIngredient
        f.commonUnits = commonUnits.map { FoodUnit(name: $0.name, grams: $0.amount * d) }
        f.extraServingUnitsData = FoodUnit.encode(FoodUnit.cleaned(extraServingUnits.map { FoodUnit(name: $0.name, grams: $0.amount * d) })
            .filter { $0.name != f.unit })
        let k = printFactor
        f.moreMicros = moreMicros.mapValues { $0 / k }
        f.giValue = gi.map { max($0, 0) } ?? -1
        f.giReference = gi == nil ? "" : giReference
        let ingr = ingredientsText.trimmingCharacters(in: .whitespacesAndNewlines)
        f.ingredientsText = ingr.isEmpty ? nil : ingr
        f.kind = kind
        // 扫描过的记下时间（已有的保留第一次的时间）
        // 没扫过 / 删掉了：清掉（成分表记成"删掉了"，不再按来源推断）
        if barcodeChecked {
            f.barcodeCheckedAt = barcodeCheckedOn ?? f.barcodeCheckedAt ?? .now
            f.barcodeCheckedCode = checkedBarcode
        } else {
            f.barcodeCheckedAt = nil
            f.barcodeCheckedCode = ""
        }
        if labelScanned {
            if f.labelScannedAt == nil || f.labelScannedAt == CustomFood.scanRemoved { f.labelScannedAt = .now }
        } else {
            // 拍成分表建的要记"删掉了"，否则会按来源推断成拍过
            f.labelScannedAt = f.source == .label ? CustomFood.scanRemoved : nil
        }
        if ingredientsScanned, !ingr.isEmpty {
            if f.ingredientsScannedAt == nil { f.ingredientsScannedAt = .now }
        } else {
            f.ingredientsScannedAt = nil
        }
    }

    /// 内置食物（原始数据）的某个状态
    init(builtIn f: FoodItem, variant v: FoodVariant) {
        self.init()
        name = f.name; variant = v.label
        liquid = f.density != nil
        density = f.density ?? 1
        commonUnits = [UnitDraft(name: f.unit(for: v), amount: f.unitGrams(for: v) / density)]
        let k = density
        kcal = v.per100.kcal * k; protein = v.per100.protein * k; carbs = v.per100.carbs * k; fat = v.per100.fat * k
        // 全部营养素（膳食纤维、钠、维生素、矿物质…）和 GI 一并带过来，分析时和内置那条一样
        let row = MicronutrientTable.per100[CustomFood.builtInKey(f.name, v.label)]
        func m(_ x: Micro) -> Double? { row.flatMap { x.rawValue < $0.count ? $0[x.rawValue].map { $0 * k } : nil } }
        fiber = m(.fiber); sugar = m(.sugar); saturatedFat = m(.saturatedFat); cholesterolMg = m(.cholesterol); sodiumMg = m(.sodium)
        for x in Micro.additional { if let val = m(x) { moreMicros[x] = val } }
        if let g = GlycemicIndex.value(name: f.name, variant: v.label) {
            gi = g.gi
            giReference = g.reference
        }
    }

    /// 「微量营养素」折叠里已填的项数（维生素、矿物质、GI）
    var filledMicroCount: Int { moreMicros.count + (gi == nil ? 0 : 1) }

    func makeFood(kind: FoodKind, source: IngredientSource) -> CustomFood {
        let f = CustomFood(name: name, per100: Per100(kcal: 0, protein: 0, carbs: 0, fat: 0), source: source)
        apply(to: f, kind: kind)
        return f
    }
}

// MARK: - 新建 / 编辑自建食物（食材、成品两种表单）

/// 自建食物表单弹出的页面
enum FoodFormSheet: String, Identifiable {
    case barcode, label
    var id: String { rawValue }
}

struct CustomFoodFormView: View {
    var initialName: String = ""
    var existing: CustomFood?
    var prefill: LabelReading?
    var kind: FoodKind = .ingredient
    /// 从搜索新建时的类别提示：是否液体（只带类别，不带任何营养数值）
    var initialLiquid = false
    /// 编辑内置食物（这一项 + 状态）：按内置数据预填，保存成一条新的自定义食材（记住基于哪条内置），内置那条不动
    var builtIn: FoodItem? = nil
    var builtInVariant = ""
    var onSave: (CustomFood) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var edit = LabelEdit()
    @State private var currentKind = FoodKind.ingredient
    @State private var loaded = false
    @State private var showMore = false
    /// 这个表单弹出的页面（扫条码 / 拍成分表）统一由一个 sheet(item:) 管理，避免多个 sheet 修饰符互相抢
    @State private var sheet: FoodFormSheet?
    /// 扫条码的结果提示（显示在条码栏下面）
    @State private var scanNote: String?
    @State private var confirmDelete = false
    @State private var askUsable = false
    @State private var confirmDiscard = false
    /// 其他来源（条码数据库 / 营养成分表 / 我已保存的食物）：用于对比，不覆盖已填的
    @State private var sources: [NutritionSource] = []
    @State private var lookingUp = false
    @State private var sourceNote: String?
    @Query private var allFoods: [CustomFood]
    /// 打开时的内容：和它比有没有改动（有改动时下滑不能关、点取消要确认）
    @State private var initial: LabelEdit?
    @State private var initialKind = FoodKind.ingredient
    /// 食物图片（已缩小、去元数据）；photoChanged = 这次打开后换过 / 删过
    @State private var photo: Data?
    @State private var photoChanged = false
    @State private var photoItem: PhotosPickerItem?
    @State private var cameraImage: UIImage?
    @State private var showCamera = false
    @State private var processingPhoto = false
    private var nutritionChanged: Bool { loaded && (initial != edit || initialKind != currentKind) }
    private var hasChanges: Bool { nutritionChanged || photoChanged }

    static let variantChips = ["生", "熟", "水煮", "蒸", "炒", "煎", "烤", "干"]
    static let commonUnitChips = ["个", "片", "根", "勺", "碗", "杯"]
    static let servingUnitChips = ["份", "瓶", "罐", "袋", "盒", "包", "块"]

    private var isEditing: Bool { existing != nil }
    /// 基于的内置食物（"鸡蛋·水煮"）
    private var basedOnText: String? {
        if let builtIn { return builtInVariant.isEmpty ? builtIn.name : "\(builtIn.name)·\(builtInVariant)" }
        guard let key = existing?.basedOnBuiltInKey, !key.isEmpty else { return nil }
        return key.hasSuffix("|") ? String(key.dropLast()) : key.replacingOccurrences(of: "|", with: "·")
    }
    private var per100Title: String { edit.liquid ? "每 100 mL" : "每 100 g" }
    private var amountUnit: String { edit.liquid ? VolumeUnit.current.symbol : "g" }
    private var unitName: String { edit.unit.trimmingCharacters(in: .whitespaces).isEmpty ? "份" : edit.unit }
    private var basisTitle: String {
        guard edit.perServing else { return per100Title }
        let amt = edit.servingGrams > 0 ? (edit.liquid ? VolumeUnit.current.text(edit.servingGrams) : "\(edit.servingGrams.trimmedNumber) g") : "份量未填"
        return "每\(unitName)（\(amt)）"
    }

    var body: some View {
        NavigationStack {
          ScrollViewReader { proxy in
            Form {
                if let basedOnText {
                    Section {
                        Label("自定义（基于内置「\(basedOnText)」）", systemImage: "square.on.square").foregroundStyle(Color.brand)
                            .tourAnchor("foodForm.basedOn")
                    } footer: {
                        Text("这是你的一份副本，内置那条原样保留；搜索和选择时两条都会出现（「自定义」「内置」标签）。不需要了删掉这份副本即可。")
                    }
                }
                photoSection
                Section {
                    Picker("种类", selection: kindBinding) {
                        ForEach(FoodKind.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .tourAnchor("foodForm.kind")
                } footer: {
                    Text(currentKind == .ingredient
                         ? "食材：按每 100 g（液体每 100 mL）录入，如自家常吃但库里没有的肉、菜、粮。"
                         : "成品：包装食品，按包装上的营养成分表录入。")
                    + Text("两种都能直接记一餐；食材和标了「也可作为食材」的成品能放进菜谱。切换种类只换表单，已填的内容都保留。")
                }
                if currentKind == .ingredient { ingredientSections } else { productSections }
                otherSourcesSection
                SourceCompareSection(edit: $edit, sources: sources)
                if isEditing {
                    Section {
                        Button("删除这个\(currentKind.title)", role: .destructive) { confirmDelete = true }
                    } footer: {
                        Text("修改或删除不会改动已经记下的饮食和菜谱：它们保存的是记录当时的营养数据。")
                    }
                }
            }
            .keyboardDoneButton()
            .navigationTitle(isEditing ? "编辑\(currentKind.title)" : "新建\(currentKind.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // 使用指南进行中不弹确认（填的内容本来就不保存）
                    Button("取消") { if hasChanges && !TutorialCenter.isActive { confirmDiscard = true } else { dismiss() } }
                        .tourAnchor("foodForm.cancel")
                        .confirmationDialog("放弃修改？", isPresented: $confirmDiscard, titleVisibility: .visible) {
                            Button("放弃修改", role: .destructive) { dismiss() }
                            Button("继续编辑", role: .cancel) {}
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    // 新建成品保存前问一次：能不能当食材用
                    Button("保存") { if currentKind == .product && (!isEditing || existing?.kind != .product) { askUsable = true } else { save() } }
                        .disabled(!canSave)
                        .tourAnchor("foodForm.save")
                }
            }
            .confirmationDialog("删除「\(edit.name)」？", isPresented: $confirmDelete, titleVisibility: .visible) {
                if let existing, existing.removal(from: .ingredient) != .delete {
                    // 同时在食材、成品两栏：可以只从一栏移走
                    Button("只从「食材」中移除", role: .destructive) {
                        if !TutorialCenter.isActive { existing.remove(from: .ingredient, in: context) }
                        dismiss()
                    }
                    Button("只从「成品」中移除", role: .destructive) {
                        if !TutorialCenter.isActive { existing.remove(from: .product, in: context) }
                        dismiss()
                    }
                    Button("全部删除", role: .destructive) {
                        if !TutorialCenter.isActive { context.delete(existing) }
                        dismiss()
                    }
                } else {
                    Button("删除", role: .destructive) {
                        if let existing, !TutorialCenter.isActive { context.delete(existing) }
                        dismiss()
                    }
                }
            } message: { Text("已记录的饮食和菜谱不受影响。") }
            .sheet(item: $sheet) { s in
                switch s {
                case .label:
                    // 拍营养成分表：识别结果带回这里对比，不单独保存
                    NutritionLabelScanView(onSave: { _ in }, onCompare: { e in
                        addSource(NutritionSource(name: "成分表", edit: e))
                        edit.labelScanned = true
                        if e.ingredientsScanned, edit.ingredientsText.isEmpty || edit.ingredientsText == e.ingredientsText { edit.ingredientsScanned = true }
                    })
                case .barcode:
                    BarcodeScanSheet { code in scanned(code) }
                }
            }
            .fullScreenCover(isPresented: $showCamera) { CameraPicker(image: $cameraImage).ignoresSafeArea() }
            // 条码清空或改了号：那个号查到的数据库数据一起去掉
            .onChange(of: edit.barcode) { _, _ in
                if !edit.barcodeChecked { SourceCompare.remove(named: SourceCompare.barcodeSourceNames, from: &sources, edit: &edit) }
            }
            .onChange(of: cameraImage) { _, img in
                guard let img else { return }
                cameraImage = nil
                processPhoto { FoodPhotoProcessor.process(img) }
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                photoItem = nil
                processPhoto {
                    guard let raw = try? await item.loadTransferable(type: Data.self) else { return nil }
                    return FoodPhotoProcessor.process(data: raw)
                }
            }
            .usableAsIngredientAlert(isPresented: $askUsable) { usable in
                edit.usableAsIngredient = usable
                save()
            }
            .onAppear(perform: load)
            .task {
                // 调试截图：-debugScrollTo units|more 滚到常用单位 / 微量营养素
                guard let target = UserDefaults.standard.string(forKey: "debugScrollTo") else { return }
                try? await Task.sleep(for: .milliseconds(600))
                proxy.scrollTo(target, anchor: .top)
            }
            // 使用指南：滚到要讲的那一行
            .onTourRequest("foodForm.scroll.usable") { proxy.scrollTo("foodForm.usable", anchor: .center) }
            .onTourRequest("foodForm.scroll.units") { proxy.scrollTo("units", anchor: .center) }
          }
        }
        .interactiveDismissDisabled(hasChanges)
        .tourScreen("foodForm")
    }

    private var canSave: Bool { edit.canSave && (currentKind == .product || !edit.perServing) }

    // MARK: 图片

    /// 内置食物换图（没改营养时只存图片，不复制）
    private var builtInPhotoKey: String? { builtIn?.name }

    private var photoSection: some View {
        Section {
            HStack(spacing: 14) {
                Group {
                    if let photo, let img = FoodPhotoCache.image(photo) {
                        Image(uiImage: img).resizable().scaledToFill()
                            .frame(width: 72, height: 72).clipShape(RoundedRectangle(cornerRadius: 14))
                    } else {
                        // 没设图片：内置配图（按名称）或默认图标
                        FoodThumbnail(foodName: builtIn?.name ?? edit.name, size: 72)
                    }
                }
                .overlay { if processingPhoto { ProgressView() } }
                .accessibilityIdentifier("foodForm.photo")
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button { dismissKeyboard(); showCamera = true } label: {
                                Label(photo == nil ? "拍照" : "重拍", systemImage: "camera")
                            }
                        }
                        PhotosPicker(selection: $photoItem, matching: .images) {
                            Label(photo == nil ? "从相册选" : "更换", systemImage: "photo.on.rectangle")
                        }
                    }
                    .buttonStyle(.bordered).controlSize(.small)
                    if photo != nil {
                        Button(role: .destructive) { setPhoto(nil) } label: {
                            Label(builtIn != nil ? "恢复默认图片" : "删除图片", systemImage: builtIn != nil ? "arrow.uturn.backward" : "trash")
                        }
                        .buttonStyle(.borderless).font(.subheadline)
                    }
                }
                .disabled(processingPhoto)
            }
            .tourAnchor("foodForm.photo")
        } header: {
            Text("图片")
        } footer: {
            Text(builtIn != nil
                 ? "只换图片不会复制成自定义食材，内置数据不变；改了营养才存成一份副本（带上这张图片）。只保存一张小图（长边 400 像素），不含拍摄位置等信息。"
                 : "列表和记录里显示这张图片。只保存一张小图（长边 400 像素），不含拍摄位置等信息。")
        }
    }

    private func setPhoto(_ data: Data?) {
        photo = data
        photoChanged = true
    }

    /// 缩小、转正、去元数据放到后台做
    private func processPhoto(_ work: @escaping @Sendable () async -> Data?) {
        processingPhoto = true
        Task {
            let data = await Task.detached(priority: .userInitiated) { await work() }.value
            processingPhoto = false
            if let data { setPhoto(data) }
        }
    }

    // MARK: 食材

    @ViewBuilder private var ingredientSections: some View {
        Section {
            TextField("名称（如：鸡胸肉）", text: $edit.name)
            TextField("品牌（可选）", text: $edit.brand)
            TextField("状态（可选，如：生、熟、水煮）", text: $edit.variant)
            chips(Self.variantChips, selected: edit.variant) { edit.variant = edit.variant == $0 ? "" : $0 }
        }
        formSection
        Section {
            EditValueRow(title: "热量", value: $edit.kcal, unit: "千卡", decimals: 0, placeholder: "必填")
            EditValueRow(title: "蛋白质", value: $edit.protein, unit: "g", placeholder: "未填")
            EditValueRow(title: "脂肪", value: $edit.fat, unit: "g", placeholder: "未填")
            EditValueRow(title: "　饱和脂肪", value: $edit.saturatedFat, unit: "g", placeholder: "未填")
            EditValueRow(title: "　反式脂肪", value: $edit.transFat, unit: "g", placeholder: "未填")
            EditValueRow(title: "胆固醇", value: $edit.cholesterolMg, unit: "mg", decimals: 0, placeholder: "未填")
            EditValueRow(title: "碳水化合物", value: $edit.carbs, unit: "g", placeholder: "未填")
            EditValueRow(title: "　糖", value: $edit.sugar, unit: "g", placeholder: "未填")
            EditValueRow(title: "　添加糖", value: $edit.addedSugar, unit: "g", placeholder: "未填")
            EditValueRow(title: "　膳食纤维", value: $edit.fiber, unit: "g", placeholder: "未填")
            EditValueRow(title: "钠", value: $edit.sodiumMg, unit: "mg", decimals: 0, placeholder: "未填")
        } header: { Text(per100Title) } footer: {
            Text("按营养成分表的顺序：饱和脂肪、反式脂肪算在脂肪里，糖、添加糖、膳食纤维算在碳水化合物里。除热量外都可以不填：空着表示没有数据（营养分析里不按 0 算）。")
        }
        Section {
            DisclosureGroup(microTitle, isExpanded: $showMore) { additionalRows }.id("more")
        } footer: {
            Text("维生素、矿物质和 GI，按\(per100Title)填写。都可以不填，不影响保存。")
        }
        Section {
            unitRows($edit.commonUnits, markDefault: true).id("units")
            addUnitControls($edit.commonUnits, chips: Self.commonUnitChips)
        } header: { Text("常用单位") } footer: {
            Text("可以加多个，如 1 个 = 50 g、1 勺 = 15 mL、1 碗 = 200 g；按住拖动排序，左滑删除。记一餐时默认用第一个；做菜谱时默认按\(edit.liquid ? "毫升" : "克")。所有单位都在单位菜单里可选。")
        }
        // 有任何营养数据就分析（0 千卡的也算；缺的项在卡片里注明）
        if let n = edit.healthNutrition {
            FoodNutritionAnalysisSection(input: FoodAnalysisInput(name: edit.name, nutrition: n, micros: edit.healthMicros))
        }
    }

    // MARK: 成品

    @ViewBuilder private var productSections: some View {
        Section {
            TextField("名称（如：全麦苏打饼干）", text: $edit.name)
            TextField("品牌（可选）", text: $edit.brand)
            HStack {
                TextField("条码（可选）", text: $edit.barcode).keyboardType(.numberPad)
                if BarcodeScanSheet.isSupported { scanButton }
            }
            if let scanNote { Text(scanNote).font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("barcode-scan-note") }
        }
        formSection
        Section {
            TextField("每份的单位（如：瓶、袋）", text: $edit.unit)
            chips(Self.servingUnitChips, selected: edit.unit) { edit.unit = $0 }
            EditValueRow(title: "1 \(unitName) =", value: servingBinding, unit: amountUnit, placeholder: "未填")
            unitRows($edit.extraServingUnits, markDefault: false)
            addUnitControls($edit.extraServingUnits, chips: Self.servingUnitChips + Self.commonUnitChips, title: "添加其他单位")
            Toggle("也可作为食材", isOn: $edit.usableAsIngredient)
                .id("foodForm.usable")
                .tourAnchor("foodForm.usable")
            Picker("标签数值按", selection: perServingBinding) {
                Text(per100Title).tag(false)
                Text("每\(unitName)").tag(true)
            }
            .pickerStyle(.segmented)
        } header: { Text("份量与标注基准") } footer: {
            Text("按包装上营养成分表的标注基准填写，下面的数字和包装逐行一致；App 会自动换算成\(per100Title)保存。记一餐时默认按「\(unitName)」；其他单位（如 1 片、1 小包）在单位菜单里可选。打开「也可作为食材」后，做菜谱时它也出现在「我的食材」里（如番茄罐头、生抽、豆腐）。")
        }
        Section {
            EditValueRow(title: "能量", value: $edit.kJ, unit: "kJ", decimals: 0, placeholder: "未填")
            EditValueRow(title: "热量", value: $edit.kcal, unit: "千卡", decimals: 0, placeholder: "必填")
            EditValueRow(title: "蛋白质", value: $edit.protein, unit: "g", placeholder: "未填")
            EditValueRow(title: "脂肪", value: $edit.fat, unit: "g", placeholder: "未填")
            EditValueRow(title: "　饱和脂肪", value: $edit.saturatedFat, unit: "g", placeholder: "未填")
            EditValueRow(title: "　反式脂肪", value: $edit.transFat, unit: "g", placeholder: "未填")
            EditValueRow(title: "胆固醇", value: $edit.cholesterolMg, unit: "mg", decimals: 0, placeholder: "未填")
            EditValueRow(title: "碳水化合物", value: $edit.carbs, unit: "g", placeholder: "未填")
            EditValueRow(title: "　糖", value: $edit.sugar, unit: "g", placeholder: "未填")
            EditValueRow(title: "　添加糖", value: $edit.addedSugar, unit: "g", placeholder: "未填")
            EditValueRow(title: "　膳食纤维", value: $edit.fiber, unit: "g", placeholder: "未填")
            EditValueRow(title: "钠", value: $edit.sodiumMg, unit: "mg", decimals: 0, placeholder: "未填")
        } header: { Text("营养成分（\(basisTitle)）") } footer: {
            Text("千焦和千卡填一个即可，另一个自动换算（1 千卡 = 4.184 千焦）。")
        }
        Section {
            DisclosureGroup(microTitle, isExpanded: $showMore) { additionalRows }.id("more")
        } footer: {
            Text("按\(basisTitle)填写（包装上有就填）。都可以不填：空着表示没有数据（营养分析里不按 0 算），不影响保存。")
        }
        if edit.kcal != nil || edit.fat != nil, !edit.perServing || edit.servingGrams > 0 {
            let p = edit.per100Values
            Section("成分分析") {
                LabelAnalysisView(per100: Per100(kcal: p.kcal, protein: p.protein, carbs: p.carbs, fat: p.fat),
                                  extras: p.extras, servingGrams: edit.servingGrams > 0 ? edit.servingGrams * (edit.liquid ? edit.density : 1) : 100,
                                  unit: unitName, liquidDensity: edit.liquid ? edit.density : nil)
            }
        }
        ProductIngredientsSections(edit: $edit)
    }

    // MARK: 其他来源

    /// 不论从哪种方式进来（手动 / 成分表 / 条码），都能再加其他来源：条码（扫或输入）、拍营养成分表
    @ViewBuilder private var otherSourcesSection: some View {
        Section {
            if currentKind == .ingredient {
                // 成品的条码在上面的名称区；食材在这里
                HStack {
                    TextField("条码（可选）", text: $edit.barcode).keyboardType(.numberPad)
                    if BarcodeScanSheet.isSupported { scanButton }
                }
                if let scanNote { Text(scanNote).font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("barcode-scan-note") }
            }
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
            Button { dismissKeyboard(); sheet = .label } label: {
                HStack {
                    Label("拍营养成分表并对比", systemImage: "doc.text.viewfinder")
                    Spacer()
                    if edit.labelScanned { ScanDoneMark() }
                }
            }
                .tourAnchor("foodForm.scanLabel")
            if let sourceNote { Text(sourceNote).font(.footnote).foregroundStyle(.secondary) }
            if edit.barcodeChecked, let d = edit.barcodeCheckedOn {
                Text("条码数据上次核对：\(d.formatted(date: .abbreviated, time: .omitted))")
                    .font(.footnote).foregroundStyle(.secondary)
                    .accessibilityIdentifier("barcode-checked-on")
            }
            if hasBarcodeData {
                Button(role: .destructive) { removeBarcodeData() } label: { Label("删除条码数据", systemImage: "trash") }
                    .accessibilityIdentifier("remove-barcode-data")
            }
            if hasLabelData {
                Button(role: .destructive) { removeLabelData() } label: { Label("删除成分表数据", systemImage: "trash") }
                    .accessibilityIdentifier("remove-label-data")
            }
        } header: {
            Text("其他来源")
        } footer: {
            Text("条码会随食物保存，下次扫码先找到你的这条。查到 / 识别到的数值只补空着的项；和已填的不同时在下面列出，由你选择。扫错了可以删除条码数据 / 成分表数据：去掉条码、对钩和对比，已填的数值保留。条码查询使用 Open Food Facts，需要联网。")
        }
    }

    /// 条码栏旁的扫码按钮：先收起键盘（条码栏正在输入时也能弹出），再弹出扫描页。
    /// 不论条码栏里有没有数字都弹出
    private var scanButton: some View {
        Button {
            dismissKeyboard()
            sheet = .barcode
        } label: {
            Image(systemName: "barcode.viewfinder").frame(minWidth: 44, minHeight: 36)
                .contentShape(Rectangle())
                .overlay(alignment: .topTrailing) { if edit.barcodeChecked { ScanDoneMark(small: true) } }
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("扫条码")
        .accessibilityIdentifier("form-scan-barcode")
    }

    /// 扫到条码：先提示（同号也提示，否则看起来像没反应），再一律查询对比——同一个号云端数据也可能更新了
    private func scanned(_ code: String) {
        let result = BarcodeScanResult.apply(code, to: &edit.barcode)
        scanNote = result.note
        // 对钩看数据库：查到数据才打（lookupBarcode 里）
        Task { await lookupBarcode() }
    }

    private static let labelSourceNames: Set<String> = ["成分表"]
    private var hasBarcodeData: Bool {
        edit.barcodeChecked || sources.contains { SourceCompare.barcodeSourceNames.contains($0.name) }
    }
    private var hasLabelData: Bool { edit.labelScanned || sources.contains { Self.labelSourceNames.contains($0.name) } }

    /// 扫错了条码：去掉条码、对钩、条码来源的对比（已填的数值不动）
    private func removeBarcodeData() {
        edit.barcode = ""
        edit.checkedBarcode = nil
        scanNote = nil
        sourceNote = nil
        SourceCompare.remove(named: SourceCompare.barcodeSourceNames, from: &sources, edit: &edit)
    }

    /// 拍错了成分表：去掉对钩和成分表来源的对比（已填的数值、配料表不动）
    private func removeLabelData() {
        edit.labelScanned = false
        SourceCompare.remove(named: Self.labelSourceNames, from: &sources, edit: &edit)
    }

    private func addSource(_ s: NutritionSource) {
        SourceCompare.add(s, to: &sources, edit: &edit, ownName: isEditing ? "原来的" : (prefillSourceName ?? "手填"))
    }

    /// 从条码 / 成分表进来时，预填的那份数据作为第一个来源
    private var prefillSourceName: String? {
        guard let p = prefill else { return nil }
        return p.source == .barcode ? "条码数据库" : "成分表"
    }

    private func lookupBarcode() async {
        // 使用指南进行中不联网
        guard !TutorialCenter.isActive else { return }
        lookingUp = true
        defer { lookingUp = false }
        let r = await SourceLookup.byBarcode(edit.barcode, foods: allFoods, excluding: existing)
        sourceNote = r.message
        if let s = r.source {
            addSource(s)
            edit.barcodeChecked = true
            edit.barcodeCheckedOn = .now
        }
    }

    // MARK: 共用

    /// 固体 / 液体 + 液体密度
    private var formSection: some View {
        Section {
            Picker("形态", selection: liquidBinding) {
                Text("固体（克）").tag(false)
                Text(VolumeUnit.current == .ml ? "液体（毫升）" : "液体（fl oz）").tag(true)
            }
            .pickerStyle(.segmented)
            if edit.liquid {
                EditValueRow(title: "密度", value: densityBinding, unit: "g/mL", decimals: 2, placeholder: "1")
            }
        } footer: {
            if edit.liquid {
                Text("饮料、牛奶、酱油等选液体，记录时按毫升。密度：水和多数饮料 1.0，食用油约 0.92，蜂蜜约 1.4，不确定就留空（按 1）。")
            }
        }
    }

    private var microTitle: String {
        let n = filledMicroCount
        return n > 0 ? "微量营养素（已填 \(n) 项）" : "微量营养素（可不填）"
    }

    /// 已填的微量营养素项数：只数折叠里的维生素、矿物质和 GI（钠、膳食纤维等在上面的营养成分里，两种表单都一样）
    private var filledMicroCount: Int { edit.filledMicroCount }

    /// 维生素、矿物质（各自可折叠）与 GI（食材、成品表单共用）
    @ViewBuilder private var additionalRows: some View {
        MicroGroupEditor(values: $edit.moreMicros)
        EditValueRow(title: "血糖生成指数 GI", value: giBinding, unit: "", decimals: 0, placeholder: "未填",
                     note: edit.gi != nil && !edit.giReference.isEmpty ? "参考：\(edit.giReference)" : nil)
    }

    /// 单位列表：1 [名称] = [数量] g / mL；第一个标「默认」。拖动排序、左滑删除
    @ViewBuilder private func unitRows(_ list: Binding<[UnitDraft]>, markDefault: Bool) -> some View {
        ForEach(list) { $u in
            HStack(spacing: 6) {
                Text("1")
                TextField("单位", text: $u.name).frame(maxWidth: 80)
                if markDefault, u.id == list.wrappedValue.first?.id, list.wrappedValue.count > 1 { FoodTag(text: "默认", color: .brand) }
                Spacer()
                Text("=").foregroundStyle(.secondary)
                TextField("未填", value: amountBinding($u), format: .number.precision(.fractionLength(0...1)).grouping(.never))
                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit().frame(maxWidth: 80)
                Text(amountUnit).foregroundStyle(.secondary).frame(minWidth: 30, alignment: .leading)
            }
            .tourAnchor(markDefault && u.id == list.wrappedValue.first?.id ? "foodForm.units" : nil)
            .contextMenu {
                if markDefault, u.id != list.wrappedValue.first?.id {
                    Button { moveToFront(list, id: u.id) } label: { Label("设为默认", systemImage: "star") }
                }
                Button(role: .destructive) { list.wrappedValue.removeAll { $0.id == u.id } } label: { Label("删除", systemImage: "trash") }
            }
        }
        .onDelete { list.wrappedValue.remove(atOffsets: $0) }
        .onMove { list.wrappedValue.move(fromOffsets: $0, toOffset: $1) }
    }

    /// 添加单位：点常用名直接加一行（已有同名的不重复加），或加一行空白自己填
    @ViewBuilder private func addUnitControls(_ list: Binding<[UnitDraft]>, chips names: [String], title: String = "添加单位") -> some View {
        let existing = Set(list.wrappedValue.map(\.name))
        chips(names.filter { !existing.contains($0) }, selected: "") { list.wrappedValue.append(UnitDraft(name: $0)) }
        Button { list.wrappedValue.append(UnitDraft()) } label: { Label(title, systemImage: "plus.circle") }
    }

    private func moveToFront(_ list: Binding<[UnitDraft]>, id: UUID) {
        guard let i = list.wrappedValue.firstIndex(where: { $0.id == id }) else { return }
        let u = list.wrappedValue.remove(at: i)
        list.wrappedValue.insert(u, at: 0)
    }

    /// 单位数量：液体按设置显示毫升 / fl oz，内部毫升
    private func amountBinding(_ u: Binding<UnitDraft>) -> Binding<Double?> {
        let v = VolumeUnit.current
        return Binding(get: { u.wrappedValue.amount > 0 ? (edit.liquid ? v.fromML(u.wrappedValue.amount) : u.wrappedValue.amount) : nil },
                       set: { u.wrappedValue.amount = ($0 ?? 0).map { edit.liquid ? v.toML($0) : $0 } })
    }

    private var giBinding: Binding<Double?> {
        Binding(get: { edit.gi }, set: { edit.gi = $0.map { min(max($0, 0), 150) } })
    }

    private func chips(_ list: [String], selected: String, tap: @escaping (String) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(list, id: \.self) { c in
                    Button { tap(c) } label: {
                        Text(c).font(.caption.bold())
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(selected == c ? Color.brand : Color.brand.opacity(0.12), in: Capsule())
                            .foregroundStyle(selected == c ? Color.white : Color.brand)
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    // MARK: 绑定

    /// 切换种类只换表单；食材表单只显示每 100 g，所以从"按每份"的成品切过来时把数值换算成每 100（营养不变）
    private var kindBinding: Binding<FoodKind> {
        Binding(get: { currentKind }, set: { k in
            edit.prepare(for: k)
            currentKind = k
        })
    }

    private var perServingBinding: Binding<Bool> {
        Binding(get: { edit.perServing }, set: { edit.setPerServing($0, keepNutrition: isEditing) })
    }

    /// 份量：液体按设置显示毫升 / fl oz，内部毫升
    private var servingBinding: Binding<Double?> {
        let v = VolumeUnit.current
        return Binding(get: { edit.servingGrams > 0 ? (edit.liquid ? v.fromML(edit.servingGrams) : edit.servingGrams) : nil },
                       set: { edit.setServing(($0 ?? 0).map { edit.liquid ? v.toML($0) : $0 }, keepNutrition: isEditing) })
    }

    /// 密度：标签按体积标注的数不变，换算出的每 100 g 跟着变
    private var densityBinding: Binding<Double?> {
        Binding(get: { edit.density == 1 ? nil : edit.density }, set: { edit.density = max($0 ?? 1, 0.01) })
    }

    private var liquidBinding: Binding<Bool> {
        Binding(get: { edit.liquid }, set: { l in
            edit.liquid = l
            if !l { edit.density = 1 }
        })
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if existing == nil, let f = builtIn, let v = f.variant(builtInVariant) ?? f.variants.first {
            currentKind = .ingredient
            edit = LabelEdit(builtIn: f, variant: v)
            showMore = true
            photo = BuiltInFoodPhoto.find(f.name, in: context)?.photoData
        } else if let e = existing {
            edit = LabelEdit(food: e)
            // 上次没解决的来源差异：继续显示
            if let p = SourceCompare.decodePending(e.pendingSourcesData, liquid: edit.liquid) {
                sources = p.sources
                edit.resolvedFields = p.resolved
            }
            photo = e.photoData
            currentKind = e.kind
            // 有数据时展开（成品的钠、纤维等已在营养成分里，只看维生素 / 矿物质 / GI）
            showMore = !e.moreMicros.isEmpty || e.giValue >= 0
        } else if var r = prefill {
            // 条码库 / 示例数据没有逐项的"识别到"标记：三大营养素和热量都算有
            if r.found.isEmpty { r.found = ["energy", "protein", "fat", "carbs"] }
            edit = LabelEdit(r)
            if edit.name.isEmpty { edit.name = initialName }
            currentKind = .product
            sources = [NutritionSource(name: prefillSourceName ?? "成分表", edit: edit)]
            // 成分表识别到维生素、矿物质时展开，方便核对
            showMore = !edit.moreMicros.isEmpty
        } else {
            edit.name = initialName
            edit.liquid = initialLiquid
            currentKind = kind
        }
        initial = edit
        initialKind = currentKind
    }

    private func save() {
        // 使用指南进行中只演示，不保存
        guard !TutorialCenter.isActive else { return }
        // 内置食物：图片存成这条内置的自选图片；只换了图片时不复制
        if existing == nil, let key = builtInPhotoKey {
            if photoChanged { BuiltInFoodPhoto.set(photo, for: key, in: context) }
            guard BuiltInFoodPhoto.createsCopy(nutritionChanged: nutritionChanged, photoChanged: photoChanged) else {
                dismiss()
                return
            }
        }
        edit.prepare(for: currentKind)
        let pending = SourceCompare.encodePending(current: edit, sources: sources)
        let food: CustomFood
        if let e = existing {
            food = e
            edit.apply(to: e, kind: currentKind)
            if photoChanged { e.photoData = photo }
        } else {
            food = edit.makeFood(kind: currentKind, source: prefill?.source ?? .custom)
            // 复制内置食物时带上它的图片（自选的；没换过就没有，仍按名称显示内置配图）
            food.photoData = photo
            if let f = builtIn { food.basedOnBuiltInKey = CustomFood.builtInKey(f.name, builtInVariant) }
            context.insert(food)
        }
        food.pendingSourcesData = pending
        try? context.save()
        FoodPhotoIndex.shared.reload(context)
        onSave(food)
        dismiss()
    }
}

private extension Double {
    func map(_ f: (Double) -> Double) -> Double { self > 0 ? f(self) : 0 }
}

// MARK: - 列表行

/// 自建食物一行：成品显示品牌和每份份量，食材显示状态和常用单位；热量按每 100 g（液体每 100 mL / 8 fl oz）
struct CustomFoodRow: View {
    let food: CustomFood
    /// 在食材列表里出现的成品：名字旁加「成品」小标签
    var showKindTag = false
    /// 管理食物库里和内置食物排在一起时：自己的食物都标「自定义」（否则只有复制自内置的标）
    var customTag = false

    private var detail: String {
        var parts: [String] = []
        if food.kind == .product {
            parts.append(food.servingText)
            if !food.barcode.isEmpty { parts.append("条码 \(food.barcode)") }
        } else {
            if !food.variant.isEmpty { parts.append(food.variant) }
            if let c = food.effectiveCommonUnit {
                parts.append(food.isLiquid ? "1\(c.unit) ≈ \(VolumeUnit.current.text(c.grams / max(food.density, 0.01)))" : "1\(c.unit) ≈ \(Int(c.grams)) g")
            }
            let more = food.commonUnits.count - 1
            if more > 0 { parts.append("另 \(more) 个单位") }
            if food.isLiquid { parts.append("液体") }
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack {
            FoodThumbnail(foodName: food.name, variant: food.variant, source: food.source, photo: food.photoData, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(food.displayName).foregroundStyle(.primary)
                    // 品牌：食材、成品都显示成小标签
                    let brand = food.brand.trimmingCharacters(in: .whitespaces)
                    if !brand.isEmpty { FoodTag(text: brand, color: .teal) }
                    if food.hasPendingSourceConflict { FoodTag(text: "⚠︎ 来源数值待选", color: .orange) }
                    if showKindTag && food.kind == .product { FoodTag(text: "成品") }
                    if customTag || !food.basedOnBuiltInKey.isEmpty { FoodTag(text: "自定义", color: .brand) }
                    if food.kind == .product { ProductHealthBadge(food: food) }
                }
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer()
            Text(food.liquidDensity.map {
                let v = VolumeUnit.current
                return "\(Int((food.kcal * $0 * v.referenceML / 100).rounded())) 千卡/\(v.referenceText)"
            } ?? "\(Int(food.kcal.rounded())) 千卡/100g").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
}

// MARK: - 选择食材里的「我的成品」「我的食材」

/// 分节见 CustomFood.sections：记一餐时「我的成品」「我的食材」两节；做菜谱时「我的食材」（含可作食材的成品）。左滑 / 长按可编辑、删除
struct CustomFoodSections: View {
    let foods: [CustomFood]
    let use: FoodUse
    var onPick: (CustomFood) -> Void
    @Binding var editing: CustomFood?
    @Environment(\.modelContext) private var context

    var body: some View {
        ForEach(CustomFood.sections(foods, use: use), id: \.kind) { kind, list in
                Section {
                    ForEach(list) { c in
                        FoodPickRow(target: .custom(c)) { onPick(c) } label: { CustomFoodRow(food: c, showKindTag: kind == .ingredient) }
                            .swipeActions {
                                Button("删除", role: .destructive) { c.remove(from: kind, in: context) }
                                Button("编辑") { editing = c }.tint(.brand)
                            }
                            .contextMenu {
                                Button { editing = c } label: { Label("编辑", systemImage: "pencil") }
                                Button(role: .destructive) { c.remove(from: kind, in: context) } label: { Label("删除", systemImage: "trash") }
                            }
                    }
                } header: {
                    HStack {
                        Text("我的\(kind.title)")
                        Spacer()
                        NavigationLink("管理食物库") { MyFoodsView(initialKind: kind) }
                            .font(.caption).textCase(nil)
                    }
                }
        }
    }
}

/// 管理食物库右上角「检查条码更新」：有条码的食物全部到 Open Food Facts 再查一遍，数值变了的标「来源数值待选」
private struct BarcodeUpdateToolbar: ViewModifier {
    let enabled: Bool
    @Environment(\.modelContext) private var context
    @State private var checking = false
    @State private var result: String?

    func body(content: Content) -> some View {
        content
            .toolbar {
                if enabled {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { Task { await check() } } label: {
                            if checking { ProgressView() } else { Image(systemName: "arrow.triangle.2.circlepath") }
                        }
                        .disabled(checking)
                        .accessibilityLabel("检查条码更新")
                        .accessibilityIdentifier("check-barcode-updates")
                    }
                }
            }
            .alert("检查条码更新", isPresented: Binding(get: { result != nil }, set: { if !$0 { result = nil } })) {
                Button("好", role: .cancel) {}
            } message: {
                Text(result ?? "")
            }
    }

    private func check() async {
        checking = true
        defer { checking = false }
        result = await BarcodeUpdateChecker.run(context: context).summary
    }
}

// MARK: - 管理食物库

/// 管理食物库：内置食物 + 自己的食材 / 成品，全部可以编辑。
/// 食材栏 = 自己的食材（含可作食材的成品）+ 内置库（按拼音首字母分节）；成品栏 = 自己的成品（快餐店的菜品不在这里）。
/// 内置食物点开 = 内置模式的表单（改了营养另存一条「自定义」，只换图片不复制）；内置的不删除，只能「隐藏」，在最下面恢复
struct MyFoodsView: View {
    var initialKind: FoodKind = .ingredient
    /// 使用指南：显示这些示例食物（内存里的，不保存），不显示自己的
    var demoFoods: [CustomFood]? = nil
    /// 从「第一次用这里？」开始引导时换成示例（不保存）
    @State private var tourDemoFoods: [CustomFood]?
    private var shownDemo: [CustomFood]? { demoFoods ?? tourDemoFoods }
    @Environment(\.modelContext) private var context
    @Query(sort: \CustomFood.createdAt, order: .reverse) private var foods: [CustomFood]
    @AppStorage(HiddenBuiltInFoods.key) private var hiddenRaw = ""
    @State private var kind: FoodKind?
    @State private var query = ""
    @State private var editing: CustomFood?
    @State private var builtInEdit: BuiltInEditTarget?
    @State private var creating: FoodKind?
    @State private var createLiquid = false
    /// 「常用」排名（打开时算一次，见 FrequentFoods）
    @State private var frequent: [FoodRef] = []
    /// 第三个标签页「菜谱」：自制菜谱
    @State private var showRecipes = false
    @Query(sort: \Recipe.updatedAt, order: .reverse) private var recipes: [Recipe]
    @State private var frequentRecipes: [String] = []
    @State private var creatingRecipe = false
    @State private var openRecipe: Recipe?
    @State private var deletingRecipe: Recipe?
    private var hasBarcodeFoods: Bool { foods.contains { BarcodeUpdateChecker.hasCheckableBarcode($0) } }
    /// 示例 / 使用指南时只显示示例菜
    private var shownRecipes: [Recipe] { shownDemo != nil ? [TourDemo.recipe] : recipes }

    private var current: FoodKind { kind ?? initialKind }
    private var withBuiltIn: Bool { current == .ingredient }

    var body: some View {
        let foods = shownDemo ?? foods
        let hidden = HiddenBuiltInFoods.parse(hiddenRaw)
        let mine = CustomFood.managed(foods, tab: current)
        let search = FoodLibrarySearch(query: query, custom: mine, tab: current, hidden: hidden)
        let copyAnchorID = shownDemo != nil ? mine.first { !$0.basedOnBuiltInKey.isEmpty }?.id : nil
        List {
            Section {
                Picker("种类", selection: Binding(get: { showRecipes ? nil : current },
                                                  set: { if let k = $0 { kind = k; showRecipes = false } else { showRecipes = true } })) {
                    ForEach(FoodKind.allCases) { k in
                        Text("\(k.title)（\(CustomFood.managed(foods, tab: k).count + FoodLibrary.builtInCount(tab: k, hidden: hidden))）").tag(Optional(k))
                    }
                    Text("菜谱（\(shownRecipes.count)）").tag(FoodKind?.none)
                }
                .pickerStyle(.segmented)
                .tourAnchor("myFoods.kind")
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            if showRecipes {
                recipeSections
            } else {
            // 常用：这一类里吃得最多的 5 样（没在搜索时显示；示例 / 使用指南不显示）
            if FrequentRanking.shows(query: query, demo: shownDemo != nil, touring: TutorialCenter.isActive) {
                let top = FrequentFoods.resolve(frequent.filter { !$0.builtIn }, customFoods: CustomFood.managed(foods, tab: current))
                if !top.isEmpty {
                    Section("常用") {
                        ForEach(top) { item in
                            if case .custom(let f) = item {
                                FoodPickRow(target: .custom(f)) { editing = f } label: { CustomFoodRow(food: f, showKindTag: current == .ingredient) }
                            }
                        }
                    }
                }
            }
            IntentChipsRow(chips: search.chips, query: $query)
            if search.isEmptyQuery {
                Section {
                    ForEach(mine) { f in customRow(f, reason: nil, anchor: f.id == copyAnchorID) }
                    if mine.isEmpty {
                        Button { creating = current } label: {
                            Label("还没有自己的\(current.title)，点这里新建", systemImage: "plus.circle")
                        }
                    }
                } header: {
                    if withBuiltIn { Text("我的\(current.title)（\(mine.count)）") }
                } footer: {
                    if !withBuiltIn { Text(Self.footer(builtIn: false)) }
                }
                if withBuiltIn {
                    // 几百条：按首字母分节，List 只画屏幕上的；排序预先算好
                    ForEach(FoodLibrary.visibleSections(hidden: hidden)) { sec in
                        Section(sec.id == FoodLibrary.builtInSections.first?.id ? "内置食物 · \(sec.letter)" : sec.letter) {
                            ForEach(sec.foods) { f in builtInRow(f, reason: nil) }
                        }
                    }
                    Section {
                        NavigationLink { HiddenBuiltInFoodsView() } label: {
                            HStack {
                                Label("已隐藏的内置食物", systemImage: "eye.slash")
                                Spacer()
                                Text("\(hidden.count)").foregroundStyle(.secondary)
                            }
                        }
                    } footer: { Text(Self.footer(builtIn: true)) }
                }
            } else if search.showsSimilar {
                // 没有字面匹配：自己的和内置的放在一起，按相似程度排
                Section(search.headerText) {
                    ForEach(search.custom.hits, id: \.element.persistentModelID) { h in customRow(h.element, reason: h.reason, anchor: false) }
                    ForEach(search.builtIn.hits, id: \.element.id) { h in builtInRow(h.element, reason: h.reason) }
                }
                createSection(search)
            } else {
                if !search.custom.hits.isEmpty {
                    Section {
                        ForEach(search.custom.hits, id: \.element.persistentModelID) { h in
                            customRow(h.element, reason: h.kind == .name ? nil : h.reason, anchor: h.element.id == copyAnchorID)
                        }
                    } header: { if withBuiltIn { Text("我的\(current.title)") } }
                }
                if !search.builtIn.hits.isEmpty {
                    Section("内置食物") {
                        ForEach(search.builtIn.hits, id: \.element.id) { h in builtInRow(h.element, reason: h.kind == .name ? nil : h.reason) }
                    }
                }
                if search.isEmpty && !search.suggestions.isEmpty {
                    Section { SearchSuggestionsRow(suggestions: search.suggestions, query: $query) }
                }
                if search.offersCreate { createSection(search) }
            }
            }
        }
        .searchable(text: $query, prompt: showRecipes ? "搜索菜谱（菜名、食材）" : withBuiltIn ? "搜索食物库" : "搜索我的成品")
        .task(id: foods.count) {
            await SemanticEmbedder.prewarmInBackground(FoodDatabase.all.map(\.name) + foods.map(\.name))
        }
        .navigationTitle("管理食物库")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                if showRecipes {
                    Button { creatingRecipe = true } label: { Label("新建菜谱", systemImage: "frying.pan") }
                }
                ForEach(FoodKind.allCases) { k in
                    Button { createLiquid = false; creating = k } label: { Label("新建\(k.title)", systemImage: k.symbol) }
                }
                if !showRecipes {
                    Button { creatingRecipe = true } label: { Label("新建菜谱", systemImage: "frying.pan") }
                }
            } label: { Image(systemName: "plus") }
            .accessibilityLabel("新建")
        }
        .modifier(BarcodeUpdateToolbar(enabled: shownDemo == nil && !TutorialCenter.isActive && hasBarcodeFoods))
        .navigationDestination(isPresented: $creatingRecipe) {
            BatchEditorView(mode: .newRecipe, meal: MealType.suggested(), date: .now, onDone: {}, initialName: showRecipes ? query : "")
        }
        .navigationDestination(item: $openRecipe) { r in
            RecipeDetailView(recipe: r, meal: MealType.suggested(), date: .now) {}
        }
        .confirmationDialog("删除菜谱「\(deletingRecipe?.name ?? "")」？", isPresented: Binding(get: { deletingRecipe != nil },
                                                                                       set: { if !$0 { deletingRecipe = nil } }),
                            titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let r = deletingRecipe, shownDemo == nil { RecipeLibrary.delete(r, context: context) }
                deletingRecipe = nil
            }
            Button("取消", role: .cancel) { deletingRecipe = nil }
        } message: {
            Text("做过的每一锅一起删除；已经记下的饮食记录保留（营养是记录时存下的）。")
        }
        .sheet(item: $editing) { f in CustomFoodFormView(existing: f) { _ in } }
        .sheet(item: $builtInEdit) { t in CustomFoodFormView(builtIn: t.food, builtInVariant: t.variant) }
        .sheet(item: $creating) { k in
            CustomFoodFormView(initialName: query, kind: k, initialLiquid: createLiquid) { f in kind = f.kind }
        }
        .onAppear {
            if shownDemo == nil && !TutorialCenter.isActive {
                frequent = FrequentFoods.ranked(context: context)
                frequentRecipes = RecipeLibrary.ranked(context: context)
            }
        }
        .tourScreen("myFoods")
        .onTourRequest("myFoods.useDemo") { tourDemoFoods = TourDemo.myFoods }
    }

    /// 「菜谱」标签页：常用、全部（或搜索结果）。点一行打开菜谱（做一锅 / 吃 / 改），ⓘ 看只读详情，左滑删除（要确认）
    @ViewBuilder private var recipeSections: some View {
        let all = shownRecipes
        if FrequentRanking.shows(query: query, demo: shownDemo != nil, touring: TutorialCenter.isActive) {
            let top = RecipeLibrary.resolve(frequentRecipes, recipes: all)
            if !top.isEmpty {
                Section("常用") { ForEach(top) { recipeRow($0, reason: nil) } }
            }
        }
        let search = RecipeLibrary.search(query, recipes: all)
        IntentChipsRow(chips: search.chips, query: $query)
        Section {
            ForEach(search.hits, id: \.element.persistentModelID) { h in
                recipeRow(h.element, reason: h.kind == .name && !search.showsSimilarHeader ? nil : h.reason)
            }
            if all.isEmpty {
                Button { creatingRecipe = true } label: { Label("还没有自制菜谱，点这里新建", systemImage: "plus.circle") }
            } else if search.hits.isEmpty && !search.suggestions.isEmpty {
                SearchSuggestionsRow(suggestions: search.suggestions.map(\.name), query: $query)
            }
        } header: {
            Text(search.showsSimilarHeader ? search.headerText : "我的菜谱（\(all.count)）")
        } footer: {
            Text("点一下打开菜谱（新做一锅、接着吃、修改用量），ⓘ 看营养和三种标准分析，左滑删除。删除菜谱不影响已经记下的饮食。")
        }
    }

    private func recipeRow(_ r: Recipe, reason: String?) -> some View {
        FoodPickRow(target: .recipe(r)) { if shownDemo == nil { openRecipe = r } } label: {
            HStack {
                FoodThumbnail(dishName: r.name, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(r.name).foregroundStyle(.primary)
                        FoodTag(text: "菜谱", color: .brand)
                    }
                    Text(r.ingredients.map(\.displayName).joined(separator: "、"))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                SearchReasonTag(text: reason)
                Text("\(Int(RecipeLibrary.kcalPer100(r).rounded())) 千卡/100g").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .swipeActions {
            Button("删除", role: .destructive) { deletingRecipe = r }
        }
        .accessibilityIdentifier("myFoods.recipe")
    }

    static func footer(builtIn: Bool) -> String {
        let keep = "修改不会改动已经记下的饮食和菜谱：它们保存的是记录当时的营养数据。"
        guard builtIn else { return "点一下编辑，左滑删除。" + keep }
        return "全部都能点开编辑。内置食物改了营养会另存一条「自定义」（内置那条不变），只换图片不会复制；"
            + "内置的不能删除，左滑可「隐藏」，在上面「已隐藏的内置食物」里恢复。"
            + "食材里也列出标了「也可作为食材」的成品（带成品标签），和成品页里是同一条；自己的左滑删除。" + keep
    }

    /// 自己的食物一行：点一下编辑，左滑删除（只从当前一栏移走，规则见 CustomFood.remove）
    private func customRow(_ f: CustomFood, reason: String?, anchor: Bool) -> some View {
        FoodPickRow(target: .custom(f), anchor: anchor ? "myFoods.copy" : nil) { editing = f } label: {
            HStack {
                CustomFoodRow(food: f, showKindTag: current == .ingredient, customTag: withBuiltIn)
                SearchReasonTag(text: reason)
            }
        }
        .swipeActions {
            Button("删除", role: .destructive) { delete(f) }
            Button("编辑") { editing = f }.tint(.brand)
        }
        .contextMenu {
            Button { editing = f } label: { Label("编辑", systemImage: "pencil") }
            Button(role: .destructive) { delete(f) } label: { Label("删除", systemImage: "trash") }
        }
    }

    /// 内置食物一行：点一下按默认状态编辑，长按选状态；左滑「隐藏」（不删除，可恢复）
    private func builtInRow(_ f: FoodItem, reason: String?) -> some View {
        FoodPickRow(target: .builtIn(f, variant: f.defaultVariant.label)) {
            builtInEdit = BuiltInEditTarget(food: f, variant: f.defaultVariant.label)
        } label: {
            HStack { BuiltInFoodRow(food: f); SearchReasonTag(text: reason) }
        }
        .swipeActions {
            Button("隐藏") { HiddenBuiltInFoods.hide(f.name) }.tint(.gray)
            Button("编辑") { builtInEdit = BuiltInEditTarget(food: f, variant: f.defaultVariant.label) }.tint(.brand)
        }
        .contextMenu {
            ForEach(f.variants, id: \.label) { v in
                Button { builtInEdit = BuiltInEditTarget(food: f, variant: v.label) } label: {
                    Label(v.label.isEmpty ? "编辑" : "编辑「\(v.label)」", systemImage: "pencil")
                }
            }
            Button { HiddenBuiltInFoods.hide(f.name) } label: { Label("隐藏", systemImage: "eye.slash") }
        }
    }

    private func delete(_ f: CustomFood) {
        guard shownDemo == nil, !TutorialCenter.isActive else { return }
        f.remove(from: current, in: context)
    }

    /// 「新建『…』」：只带名字和是否液体，营养留空
    private func createSection(_ search: FoodLibrarySearch) -> some View {
        Section {
            if shownDemo == nil {
                SearchCreateRow(query: query, subtitle: "新建\(current.title)，营养数据由你填写") {
                    let p = search.prefill(context: current)
                    createLiquid = p.isLiquid
                    creating = current
                }
            }
        }
    }
}

/// 管理食物库的搜索：自己的（当前一栏）和内置库各搜各的（同一个模糊搜索引擎），成品栏不含内置
struct FoodLibrarySearch {
    let custom: SmartResult<CustomFood>
    let builtIn: SmartResult<FoodItem>
    let query: String

    init(query: String, custom foods: [CustomFood], tab: FoodKind, hidden: Set<String>) {
        self.query = query
        let empty = query.trimmingCharacters(in: .whitespaces).isEmpty
        custom = FoodSearch.run(query, index: FoodSearch.customIndex(foods), facts: FoodFacts.custom, embedText: \.name)
        if tab == .ingredient && !empty {
            builtIn = FoodSearch.builtIn(query).excludingHidden(hidden)
        } else {
            var r = SmartResult<FoodItem>()
            r.query = query
            builtIn = r
        }
    }

    var isEmptyQuery: Bool { custom.isEmptyQuery }
    var chips: [IntentChip] { builtIn.chips.isEmpty ? custom.chips : builtIn.chips }
    var headerText: String { builtIn.chips.isEmpty && !custom.chips.isEmpty ? custom.headerText : builtIn.headerText }
    var showsSimilar: Bool { !isEmptyQuery && !custom.hasLiteral && !builtIn.hasLiteral && !(builtIn.hits.isEmpty && custom.hits.isEmpty) }
    var offersCreate: Bool { !isEmptyQuery && !builtIn.hasExact && !custom.hasExact }
    var isEmpty: Bool { !isEmptyQuery && builtIn.hits.isEmpty && custom.hits.isEmpty }
    var suggestions: [String] { (custom.suggestions.map(\.displayName) + builtIn.suggestions.map(\.name)).prefix(3).map { $0 } }

    func prefill(context: FoodKind) -> FoodSearch.Prefill {
        let similar = custom.hits.first.map { FoodFacts.custom($0.element) } ?? builtIn.hits.first.map { FoodFacts.builtIn($0.element) }
        return FoodSearch.prefill(name: query, similar: similar, intent: FoodIntent.parse(query), context: context)
    }
}

/// 内置食物一行（带「内置」标签）：状态或份量；热量按每 100 g（液体每 100 mL / 8 fl oz）
struct BuiltInFoodRow: View {
    let food: FoodItem

    var body: some View {
        HStack {
            FoodThumbnail(foodName: food.name, source: .database, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(food.name).foregroundStyle(.primary)
                    FoodTag(text: "内置")
                }
                Text(food.hasVariants ? food.variants.map(\.label).joined(separator: " / ") : food.servingText)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(food.density.map {
                let v = VolumeUnit.current
                return "\(Int((food.kcal * $0 * v.referenceML / 100).rounded())) 千卡/\(v.referenceText)"
            } ?? "\(Int(food.kcal)) 千卡/100g").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
}

/// 已隐藏的内置食物：恢复后重新出现在食物库和搜索里
struct HiddenBuiltInFoodsView: View {
    @AppStorage(HiddenBuiltInFoods.key) private var hiddenRaw = ""

    var body: some View {
        let list = FoodLibrary.hiddenFoods(HiddenBuiltInFoods.parse(hiddenRaw))
        List {
            if list.isEmpty {
                Text("没有隐藏的内置食物。在管理食物库里左滑内置食物可以隐藏。").foregroundStyle(.secondary)
            } else {
                Section {
                    ForEach(list) { f in
                        HStack {
                            BuiltInFoodRow(food: f)
                            Button("恢复") { HiddenBuiltInFoods.restore(f.name) }
                                .buttonStyle(.borderless).tint(.brand)
                            FoodInfoButton(target: .builtIn(f, variant: f.defaultVariant.label))
                        }
                    }
                } footer: {
                    Text("隐藏的内置食物不出现在食物库、选择食材和搜索里；已经记下的饮食和菜谱不受影响。")
                }
                Section { Button("全部恢复") { HiddenBuiltInFoods.restore(nil) } }
            }
        }
        .navigationTitle("已隐藏的内置食物")
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension View {
    /// 新建成品保存前问一次：也能当食材用吗
    func usableAsIngredientAlert(isPresented: Binding<Bool>, onAnswer: @escaping (Bool) -> Void) -> some View {
        alert("这个成品也能作为食材用吗？", isPresented: isPresented) {
            Button("能") { onAnswer(true) }
            Button("不能") { onAnswer(false) }
        } message: {
            Text("例如番茄罐头、生抽、豆腐可以；蛋白棒、饮料一般不用。能 = 做菜谱时也出现在「我的食材」里；以后可在编辑页改。")
        }
    }
}

// MARK: - 编辑内置食物 = 复制一份自定义食材

/// 要编辑的内置食物（名称 + 状态）
struct BuiltInEditTarget: Identifiable {
    let food: FoodItem
    let variant: String
    var id: String { CustomFood.builtInKey(food.name, variant) }
}

/// 列表里的小标签：成品 / 自定义 / 内置
struct FoodTag: View {
    let text: String
    var color: Color = .secondary
    var body: some View {
        Text(text).font(.caption2.bold())
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

extension View {
    /// 食物库一行：左滑「编辑」（默认状态），长按按状态选。编辑会复制成一条自定义食材，内置那条不动
    func builtInFoodEditActions(_ f: FoodItem, edit: @escaping (BuiltInEditTarget) -> Void) -> some View {
        swipeActions {
            Button("编辑") { edit(BuiltInEditTarget(food: f, variant: f.defaultVariant.label)) }.tint(.brand)
        }
        .contextMenu {
            ForEach(f.variants, id: \.label) { v in
                Button {
                    edit(BuiltInEditTarget(food: f, variant: v.label))
                } label: {
                    Label(v.label.isEmpty ? "复制为自定义并编辑" : "复制「\(v.label)」为自定义并编辑", systemImage: "square.on.square")
                }
            }
        }
    }
}

// MARK: - 调试截图（-debugScreen myfoods|myproducts|ingredientform|productform|builtinfood）

struct MyFoodsDebugScreen: View {
    let screen: String
    @State private var container: ModelContainer = {
        let c = try! ModelContainer(for: CustomFood.self, UserProfile.self, BuiltInFoodPhoto.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = c.mainContext
        let egg = CustomFood(name: "土鸡蛋", variant: "水煮", per100: Per100(kcal: 151, protein: 12.8, carbs: 1.3, fat: 10.5))
        egg.kind = .ingredient; egg.fiber = 0; egg.sodiumMg = 131
        egg.commonUnits = [FoodUnit(name: "个", grams: 50), FoodUnit(name: "盒", grams: 600), FoodUnit(name: "碗", grams: 200)]
        let oil = CustomFood(name: "山茶油", per100: Per100(kcal: 899, protein: 0, carbs: 0, fat: 99.9))
        oil.kind = .ingredient; oil.isLiquid = true; oil.density = 0.92; oil.commonUnit = "勺"; oil.commonUnitGrams = 13.8
        let bar = CustomFood(name: "蛋白棒", brand: "示例", barcode: "6901234567892",
                             per100: Per100(kcal: 380, protein: 33, carbs: 38, fat: 12), sodiumMg: 300, sugar: 4,
                             unit: "根", unitGrams: 60, source: .label)
        bar.labelPerServing = true; bar.usableAsIngredient = false; bar.kind = .product
        let tomato = CustomFood(name: "去皮番茄罐头", brand: "示例", per100: Per100(kcal: 22, protein: 1, carbs: 4, fat: 0.2),
                                sodiumMg: 180, sugar: 3, unit: "罐", unitGrams: 400, source: .barcode)
        tomato.kind = .product
        let milk = CustomFood(name: "燕麦奶", brand: "示例", per100: Per100(kcal: 46, protein: 1, carbs: 6.6, fat: 1.5),
                              sodiumMg: 40, sugar: 3.2, unit: "瓶", unitGrams: 250, source: .label)
        milk.isLiquid = true; milk.labelPerServing = true; milk.usableAsIngredient = false
        // 从内置「鸡蛋·水煮」复制的自定义食材
        let copy = CustomFood(name: "鸡蛋", variant: "水煮", per100: Per100(kcal: 143, protein: 13, carbs: 1, fat: 9.5))
        copy.kind = .ingredient; copy.basedOnBuiltInKey = "鸡蛋|水煮"; copy.commonUnit = "颗"; copy.commonUnitGrams = 55
        // 多个常用单位（液体按毫升显示）
        let soy = CustomFood(name: "自酿酱油", per100: Per100(kcal: 63, protein: 5.6, carbs: 10, fat: 0.1))
        soy.kind = .ingredient; soy.isLiquid = true; soy.density = 1.15
        soy.commonUnits = [FoodUnit(name: "勺", grams: 15 * 1.15), FoodUnit(name: "茶匙", grams: 5 * 1.15), FoodUnit(name: "碗", grams: 200 * 1.15)]
        [egg, oil, bar, tomato, milk, copy, soy].forEach(ctx.insert)
        // -debugFoodPhoto YES：示例图片（程序画的，不是真实照片）
        if UserDefaults.standard.bool(forKey: "debugFoodPhoto") {
            egg.photoData = FoodPhotoProcessor.process(Self.demoImage(.systemOrange))
            bar.photoData = FoodPhotoProcessor.process(Self.demoImage(.systemBrown))
            ctx.insert(BuiltInFoodPhoto(key: "鸡蛋", photoData: FoodPhotoProcessor.process(Self.demoImage(.systemTeal))))
        }
        return c
    }()

    var body: some View {
        Group {
            switch screen {
            case "ingredientform":
                CustomFoodFormView(existing: fetch("土鸡蛋"))
            case "unitsform":
                CustomFoodFormView(existing: fetch("自酿酱油"))
            case "productform":
                CustomFoodFormView(existing: fetch("蛋白棒"))
            case "picker":
                FoodPickerView(use: .recipe) { _ in }
            case "builtinfood":
                CustomFoodFormView(builtIn: FoodDatabase.named("鸡蛋")!, builtInVariant: "水煮")
            default:
                NavigationStack { MyFoodsView(initialKind: screen == "myproducts" ? .product : .ingredient) }
            }
        }
        .modelContainer(container)
    }

    /// 示例图片：彩色底 + 盘子 + 蛋黄（1200×900，处理后长边 400）
    static func demoImage(_ color: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 900), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }()).image { ctx in
            color.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 1200, height: 900))
            UIColor.white.setFill(); ctx.cgContext.fillEllipse(in: CGRect(x: 250, y: 100, width: 700, height: 700))
            UIColor.systemYellow.setFill(); ctx.cgContext.fillEllipse(in: CGRect(x: 480, y: 330, width: 240, height: 240))
        }
    }

    private func fetch(_ name: String) -> CustomFood? {
        (try? container.mainContext.fetch(FetchDescriptor<CustomFood>()))?.first { $0.name == name }
    }
}
