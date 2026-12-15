import SwiftUI
import SwiftData

enum AddFoodMode: String, Identifiable {
    case search, photo, recipe, label, barcode, restaurant, manual
    /// 使用指南：示例条码结果 / 示例菜谱（不扫码、不联网、不保存）
    case barcodeDemo, recipeDemo
    /// 使用指南：拍照识别的示例结果（不拍照、不联网、不保存）
    case photoDemo
    var id: String { rawValue }
}

struct DietView: View {
    @Bindable var profile: UserProfile
    @Environment(\.modelContext) private var context
    /// 每次点底部这个标签时加 1（MainTabView 给）：回到今天
    var resetToToday: Int = 0
    @Environment(HealthKitManager.self) private var health
    @Query(sort: \FoodEntry.date) private var foods: [FoodEntry]
    @State private var date = Date.now
    @State private var mode: AddFoodMode?
    /// 扫成分表 / 条码存好的食物：扫描页关掉后再弹出数量页（数量留空，填了才记录）
    @State private var pendingAmount: PendingAmount?
    @State private var amountToLog: PendingAmount?
    @State private var meal = MealType.suggested()
    @State private var showMyFoods = false
    /// 使用指南：管理食物库显示示例食材（不保存）
    @State private var myFoodsDemo = false

    private var dayFoods: [FoodEntry] { foods.filter { Calendar.current.isDate($0.date, inSameDayAs: date) } }

    var body: some View {
        let total = dayFoods.reduce(Nutrition()) {
            $0 + Nutrition(calories: $1.calories, protein: $1.protein, carbs: $1.carbs, fat: $1.fat)
        }
        let dietDay = DietPlanner.day(for: profile, on: date)
        let target = dietDay.targets.calories
        let mode = dietDay.mode
        let settings = DietPlanner.settings(for: profile)

        NavigationStack {
            List {
                Section {
                    HStack(spacing: 0) {
                        DaySwitcher(date: $date)
                        // 原来在标题栏上的＋（加一餐 / 管理食物库），标题栏去掉后放在日期条右边
                        addMenu.padding(.trailing)
                    }
                    // 放在 List 行里：不设 borderless 时点行里任何一处会同时触发行里所有按钮（← 和＋一起响应）
                    .buttonStyle(.borderless)
                    .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        if mode != .standard {
                            HStack {
                                Label(mode.title + (dietDay.kind == .normal ? "" : " · " + dietDay.kind.title), systemImage: mode.symbol)
                                    .font(.caption.bold()).foregroundStyle(mode == .vlcd ? .red : Color.brand)
                                Spacer()
                                if mode == .timeRestricted {
                                    Text("窗口 \(settings.window.startText)–\(settings.window.endText)").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        if mode == .lowCarb || mode == .keto {
                            // 低碳 / 生酮：碳水剩余放在最显眼的位置
                            let left = dietDay.targets.carbs - total.carbs
                            HStack(alignment: .firstTextBaseline) {
                                Text(left >= 0 ? "碳水还剩" : "碳水已超出").font(.subheadline).foregroundStyle(.secondary)
                                Text("\(Int(abs(left))) 克").font(.title.bold().monospacedDigit())
                                    .foregroundStyle(left >= 0 ? Color.carbsColor : .orange)
                                Text("/ \(Int(dietDay.targets.carbs)) 克").foregroundStyle(.secondary)
                            }
                            ProgressView(value: min(total.carbs, dietDay.targets.carbs), total: max(dietDay.targets.carbs, 1)).tint(Color.carbsColor)
                            HStack(spacing: 12) {
                                MacroBar(title: "蛋白质", value: total.protein, target: dietDay.targets.protein, color: .proteinColor)
                                MacroBar(title: "脂肪", value: total.fat, target: dietDay.targets.fat, color: .fatColor)
                            }
                            Text("热量 \(Int(total.calories)) / \(Int(target)) 千卡").font(.caption).foregroundStyle(.secondary)
                        } else if mode == .plate211 {
                            // 211 餐盘：热量仍然统计，但不作为重点
                            Text("每餐：蔬菜 2 : 蛋白质 1 : 主食 1（水果算主食）").font(.subheadline.bold())
                            Text("热量 \(Int(total.calories)) / \(Int(target)) 千卡").font(.caption).foregroundStyle(.secondary)
                        } else {
                            HStack(alignment: .firstTextBaseline) {
                                Text("\(Int(total.calories))").font(.title.bold().monospacedDigit())
                                Text("/ \(Int(target)) 千卡").foregroundStyle(.secondary)
                            }
                            ProgressView(value: min(total.calories, target), total: max(target, 1)).tint(.brand)
                            NutritionLine(n: total)
                        }
                    }
                    if mode == .mealReplacement {
                        MealReplacementQuickLog(profile: profile, date: date, dayTotal: total.calories)
                    }
                    if !dayFoods.isEmpty {
                        DayMicroCard(entries: dayFoods, profile: profile, macroTargets: dietDay.targets)
                    }
                }
                ForEach(MealType.allCases) { m in
                    let items = dayFoods.filter { $0.meal == m }
                    Section {
                        ForEach(items) { entry in
                            NavigationLink {
                                FoodEntryEditView(entry: entry)
                            } label: {
                                FoodEntryRow(entry: entry, outsideWindow: DietPlanner.isOutsideWindow(settings, date: entry.date))
                            }
                        }
                        .onDelete { idx in
                            for i in idx { RecordStore.deleteFood(items[i], context: context, health: health) }
                        }
                        if mode == .plate211 && !items.isEmpty && m != .snack {
                            PlateRatioRow(entries: items)
                        }
                        Menu {
                            addButtons(for: m)
                        } label: {
                            Label("添加\(m.title)", systemImage: "plus.circle").font(.subheadline)
                        }
                    } header: {
                        HStack {
                            Label(m.title, systemImage: m.symbol)
                            Spacer()
                            if ProteinPlan.countsPerMeal(m) && !items.isEmpty {
                                let p = items.reduce(0) { $0 + $1.protein }
                                let goal = ProteinPlan.perMeal(weightKg: profile.weightKg)
                                Text("蛋白 \(Int(p))/\(Int(goal)) 克").foregroundStyle(p >= goal ? Color.green : Color.orange)
                            }
                            if !items.isEmpty { Text("\(Int(items.reduce(0) { $0 + $1.calories })) 千卡") }
                        }
                    }
                }
            }
            // 分组列表默认在第一个分区上方留一大段空白；收窄，让内容紧贴标题（与首页、日历一致）
            .contentMargins(.top, 4, for: .scrollContent)
            // 日期条和卡片之间的间距与首页一致
            .listSectionSpacing(16)
            .navigationTitle("饮食")
            .navigationBarTitleDisplayMode(.inline)
            .tabRootChrome()
            .navigationDestination(isPresented: $showMyFoods) { MyFoodsView(demoFoods: myFoodsDemo ? TourDemo.myFoods : nil) }
            .onChange(of: showMyFoods) { _, shown in if !shown { myFoodsDemo = false } }
            // 使用指南让这一页打开某个记录方式
            .onTourRequest("diet.openSearch") { meal = MealType.suggested(); self.mode = .search }
            .onTourRequest("diet.openLabel") { meal = MealType.suggested(); self.mode = .label }
            .onTourRequest("diet.openBarcodeDemo") { self.mode = .barcodeDemo }
            .onTourRequest("diet.openRecipeDemo") { meal = MealType.suggested(); self.mode = .recipeDemo }
            .onTourRequest("diet.openRestaurant") { meal = MealType.suggested(); self.mode = .restaurant }
            .onTourRequest("diet.openMyFoodsDemo") { myFoodsDemo = true; showMyFoods = true }
            .onTourRequest("diet.openPhotoDemo") { meal = MealType.suggested(); self.mode = .photoDemo }
            .sheet(item: $amountToLog) { p in
                FoodAmountView(ingredient: p.ingredient, meal: meal, date: p.date)
                    .presentationDetents([.medium, .large])
            }
            .sheet(item: $mode, onDismiss: {
                if let p = pendingAmount { pendingAmount = nil; amountToLog = p }
            }) { mode in
                let logDate = date.withCurrentTime()
                switch mode {
                case .search: FoodSearchView(meal: meal, date: logDate)
                case .photo: PhotoFoodView(meal: meal, date: logDate)
                case .recipe: RecipeListView(meal: meal, date: logDate)
                case .label: NutritionLabelScanView { food in addCustom(food, logDate) }
                case .photoDemo: PhotoFoodView(meal: meal, date: logDate, demo: true)
                case .barcode: BarcodeLookupView { food in addCustom(food, logDate) }
                case .barcodeDemo: BarcodeLookupView(onSave: { _ in }, demo: TourDemo.barcodeReading)
                case .recipeDemo: RecipeListView(meal: meal, date: logDate, demo: TourDemo.recipe)
                case .restaurant: RestaurantListView(meal: meal, date: logDate)
                case .manual: ManualFoodView(meal: meal, date: logDate)
                }
            }
        }
        // 跨天回到今天；每次点这个标签也回到今天
        .followsToday($date)
        .onChange(of: resetToToday) { date = .now }
    }

    /// 扫描存好的食物不直接记 1 份：先弹数量页（单位菜单列出它的全部单位，数量留空）
    private var addMenu: some View {
        Menu {
            addButtons(for: MealType.suggested())
            Divider()
            Button { showMyFoods = true } label: { Label("管理食物库", systemImage: "list.bullet.rectangle") }
        } label: {
            Image(systemName: "plus.circle.fill").font(.title2)
        }
        .accessibilityLabel("添加")
        .tourAnchor("diet.add")
    }

    private func addCustom(_ food: CustomFood, _ date: Date) {
        pendingAmount = PendingAmount(ingredient: food.ingredient(for: .meal), date: date)
    }

    @ViewBuilder
    private func addButtons(for m: MealType) -> some View {
        Button { meal = m; mode = .search } label: { Label("搜索食物库", systemImage: "magnifyingglass") }
        Button { meal = m; mode = .recipe } label: { Label("自制菜谱", systemImage: "frying.pan") }
        Button { meal = m; mode = .label } label: { Label("成品（拍营养成分表）", systemImage: "doc.text.viewfinder") }
        Button { meal = m; mode = .barcode } label: { Label("扫条码", systemImage: "barcode.viewfinder") }
        Button { meal = m; mode = .restaurant } label: { Label("快餐店（官方数据）", systemImage: "takeoutbag.and.cup.and.straw") }
        if FoodAIAnalyzer.canRecognizePhotos {
            Button { meal = m; mode = .photo } label: { Label("拍照识别（AI）", systemImage: "camera") }
        }
        Button { meal = m; mode = .manual } label: { Label("手动输入", systemImage: "square.and.pencil") }
    }
}

struct FoodEntryRow: View {
    let entry: FoodEntry
    /// 限时进食时在进食窗口外
    var outsideWindow = false
    var body: some View {
        HStack {
            let first = entry.ingredients.first
            FoodThumbnail(foodName: first?.name ?? entry.name,
                          dishName: entry.name.contains("Popeyes") || entry.name.contains("Five Guys") || entry.name.contains("Cane") || entry.name.contains("McDonald") ? entry.name : nil,
                          variant: first?.variant ?? "", source: first?.source, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                HStack(spacing: 4) {
                    Text((entry.grams > 0 ? "\(Int(entry.grams)) 克 · " : "") + entry.source.title).font(.caption).foregroundStyle(.secondary)
                    if outsideWindow { Text("窗口外").font(.caption2).foregroundStyle(.orange) }
                }
            }
            Spacer()
            Text("\(Int(entry.calories)) 千卡").monospacedDigit()
        }
    }
}

/// 一条饮食记录的详情页：成品只有份量和营养；菜另有「食材」
struct FoodEntryEditView: View {
    @Bindable var entry: FoodEntry
    @State private var renaming = false
    @State private var newName = ""

    /// 标题就是这条记录的名称（太长时导航栏自动截断）；名称空着时退回「成品 / 菜」
    static func title(for entry: FoodEntry) -> String {
        let n = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? (entry.detailKind == .dish ? "菜" : "成品") : n
    }

    /// 改名：去掉首尾空白，空名不改。返回是否改了
    @discardableResult
    static func rename(_ entry: FoodEntry, to name: String) -> Bool {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, n != entry.name else { return false }
        entry.name = n
        return true
    }

    var body: some View {
        let kind = entry.detailKind
        Form {
            EntryFoodLibrarySection(entry: entry)
            Section {
                Picker("餐次", selection: Binding(get: { entry.meal }, set: { entry.meal = $0 })) {
                    ForEach(MealType.allCases) { Text($0.title).tag($0) }
                }
                DatePicker("时间", selection: $entry.date)
            }
            EntryAmountSection(entry: entry)
            if kind == .dish {
                if let b = entry.batch, let r = b.recipe {
                    Section {
                        NavigationLink {
                            BatchEditorView(mode: .editBatch(b), meal: entry.meal, date: entry.date) {}
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(r.name) · 这一锅的食材")
                                Text(b.ingredients.map { "\($0.displayName) \($0.amountText)" }.joined(separator: "、"))
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    } footer: {
                        Text("\(b.cookedAt.formatted(.dateTime.month().day().locale(.zhCN)))做的那一锅；改食材会同步到从这一锅记下的每一顿。")
                    }
                } else if !entry.ingredients.isEmpty {
                    Section {
                        NavigationLink {
                            EntryIngredientsView(entry: entry)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("食材")
                                Text(entry.ingredients.map { "\($0.displayName) \($0.amountText)" }.joined(separator: "、"))
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }
                }
            }
            Section("营养") {
                MicroNutrientRows(micros: entry.micros,
                                  macros: Nutrition(calories: entry.calories, protein: entry.protein, carbs: entry.carbs, fat: entry.fat))
                GlycemicRows(ingredients: entry.analysisIngredients)
            }
            EntryAnalysisSection(entry: entry)
            if !entry.note.isEmpty {
                Section("备注") { Text(entry.note).font(.footnote) }
            }
        }
        .navigationTitle(Self.title(for: entry))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { newName = entry.name; renaming = true } label: { Label("改名", systemImage: "pencil") }
                    .accessibilityIdentifier("entry.rename")
            }
        }
        .alert("改名", isPresented: $renaming) {
            TextField("名称", text: $newName)
            Button("取消", role: .cancel) {}
            Button("保存") { Self.rename(entry, to: newName) }
        } message: {
            Text(kind == .dish ? "这道菜在饮食记录里显示的名称" : "这条记录在饮食记录里显示的名称")
        }
        // 子页面（这一锅的食材、食材）自带键盘「完成」，这里用下滑收起键盘，避免按钮重复
        .scrollDismissesKeyboard(.interactively)
    }
}

/// 份量：份数 / 固体（克）/ 液体（毫升）三选一，改了营养跟着按比例换算。成品和菜共用
struct EntryAmountSection: View {
    @Bindable var entry: FoodEntry

    var body: some View {
        let modes = entry.availableAmountModes
        let mode = entry.amountMode
        let unit = entry.currentServingUnit
        Section {
            if modes.count > 1 {
                Picker("计量", selection: Binding(get: { entry.amountMode }, set: { entry.amountMode = $0 })) {
                    ForEach(modes) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            if let b = entry.batch {
                BatchProgress(weight: b.weight, eaten: b.gramsEaten - entry.portion, now: entry.portion)
            }
            HStack {
                Text(mode == .servings ? "份数" : "份量")
                TextField("", value: Binding(get: { let v = entry.amount(in: mode); return v > 0 ? v : nil },
                                             set: { if let v = $0 { entry.setAmount(v, in: mode) } }),
                          format: .number.precision(.fractionLength(0...(mode == .servings ? 2 : 0))).grouping(.never))
                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit()
                unitLabel(mode: mode, unit: unit)
                if mode == .servings {
                    // 份数：按整份加减（1.3 按 + 变 2、按 − 变 1），最少到 1；小于 1 或小数在框里手动输入
                    Stepper("", onIncrement: { entry.setAmount(min(100, FoodMeasure.countUp(entry.amount(in: mode))), in: mode) },
                            onDecrement: { entry.setAmount(FoodMeasure.countDown(entry.amount(in: mode)), in: mode) })
                        .labelsHidden()
                } else {
                    Stepper("", value: Binding(get: { entry.amount(in: mode) },
                                               set: { entry.setAmount($0, in: mode) }),
                            in: 1...100_000, step: 10)
                        .labelsHidden()
                }
            }
        } header: {
            Text("份量")
        } footer: {
            Text(footer(modes: modes, mode: mode, unit: unit))
        }
    }

    @ViewBuilder
    private func unitLabel(mode: EntryAmountMode, unit: FoodUnit?) -> some View {
        switch mode {
        case .grams: Text("克").foregroundStyle(.secondary)
        case .milliliters: Text("毫升").foregroundStyle(.secondary)
        case .servings:
            let units = entry.servingUnits
            if units.count > 1, let unit {
                // 成品的多种份量单位（1 瓶 / 1 片…）：换单位时克数不变
                Menu {
                    ForEach(units, id: \.name) { u in
                        Button("\(u.name)（≈\(u.grams.cleanString) 克）") {
                            entry.setAmount(entry.grams / max(u.grams, 0.01), in: .servings, unit: u)
                        }
                    }
                } label: {
                    HStack(spacing: 2) { Text(unit.name); Image(systemName: "chevron.up.chevron.down").font(.caption2) }
                }
            } else {
                Text(unit?.name ?? "份").foregroundStyle(.secondary)
            }
        }
    }

    private func footer(modes: [EntryAmountMode], mode: EntryAmountMode, unit: FoodUnit?) -> String {
        var parts: [String] = []
        if mode == .servings, let unit, unit.grams > 0, entry.grams > 0 {
            parts.append(entry.detailKind == .dish && entry.batch == nil && entry.servingGrams <= 0
                         ? "1 份 = 记录时的份量（约 \(Int(unit.grams.rounded())) 克）"
                         : "1 \(unit.name) ≈ \(unit.grams.cleanString) 克，共约 \(Int(entry.grams.rounded())) 克")
        }
        if mode == .milliliters, entry.detailKind == .dish { parts.append("菜按 1 克 ≈ 1 毫升估算。") }
        if let max = entry.maxGrams { parts.append("最多 \(Int(max)) 克（这一锅剩下的都算上）。") }
        if !modes.contains(.milliliters), entry.detailKind == .product, entry.ingredients.count == 1 {
            parts.append("固体没有密度数据，不提供毫升。")
        }
        if !modes.contains(.grams) { parts.append("这条记录没有重量，只能按份数改。") }
        if !modes.contains(.servings) { parts.append("没有份量单位，只能按克 / 毫升改。") }
        parts.append("改份量会按比例换算热量和营养素。")
        return parts.joined(separator: "\n")
    }
}

/// 等待填数量的一条食物
struct PendingAmount: Identifiable {
    let id = UUID()
    let ingredient: Ingredient
    let date: Date
}

#if DEBUG
/// 调试截图：饮食记录详情页（-debugScreen entryproduct | entrydish）
struct EntryDetailDebugScreen: View {
    let dish: Bool
    @State private var container = try! ModelContainer(for: FoodEntry.self, Recipe.self, RecipeBatch.self, CustomFood.self,
                                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    @State private var entry: FoodEntry?

    var body: some View {
        NavigationStack {
            if let entry { FoodEntryEditView(entry: entry) }
        }
        .modelContainer(container)
        .onAppear {
            guard entry == nil else { return }
            let e: FoodEntry
            if dish {
                let items = [FoodDatabase.named("牛肉（瘦）")?.ingredient(amount: 300, inGrams: true),
                             FoodDatabase.named("番茄")?.ingredient(amount: 2)].compactMap { $0 }
                e = FoodEntry(date: .now, meal: .dinner, name: "番茄炖牛肉", ingredients: items, source: .photo)
            } else {
                var i = Ingredient(name: "示例 燕麦奶", variant: "", amount: 1, unit: "瓶", unitGrams: 258,
                                   per100: Per100(kcal: 60, protein: 1, carbs: 7, fat: 3), source: .label, density: 1.03)
                i.unitOptions = [FoodUnit(name: "瓶", grams: 258), FoodUnit(name: "杯", grams: 206)]
                i.ingredientsText = "配料：水、燕麦（≥10%）、低芥酸菜籽油、碳酸钙、磷酸氢二钾、食用盐、维生素D2"
                e = FoodEntry(date: .now, meal: .breakfast, name: i.name, ingredients: [i], source: .database)
            }
            container.mainContext.insert(e)
            entry = e
        }
    }
}
#endif
