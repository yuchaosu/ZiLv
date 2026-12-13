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
    @Environment(HealthKitManager.self) private var health
    @Query(sort: \FoodEntry.date) private var foods: [FoodEntry]
    @State private var date = Date.now
    @State private var mode: AddFoodMode?
    /// 扫成分表 / 条码存好的食物：扫描页关掉后再弹出数量页（数量留空，填了才记录）
    @State private var pendingAmount: PendingAmount?
    @State private var amountToLog: PendingAmount?
    @State private var meal = MealType.suggested()
    @State private var showMyFoods = false
    /// 使用指南：管理页显示示例食材（不保存）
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
                    DaySwitcher(date: $date).listRowInsets(EdgeInsets())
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
                                Text("\(Int(abs(left))) g").font(.title.bold().monospacedDigit())
                                    .foregroundStyle(left >= 0 ? Color.carbsColor : .orange)
                                Text("/ \(Int(dietDay.targets.carbs)) g").foregroundStyle(.secondary)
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
                        DayMicroCard(entries: dayFoods, profile: profile)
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
                                Text("蛋白 \(Int(p))/\(Int(goal)) g").foregroundStyle(p >= goal ? Color.green : Color.orange)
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
            .toolbar {
                Menu {
                    addButtons(for: MealType.suggested())
                    Divider()
                    Button { showMyFoods = true } label: { Label("管理我的食材 / 成品", systemImage: "list.bullet.rectangle") }
                } label: {
                    Image(systemName: "plus")
                }
                .tourAnchor("diet.add")
            }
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
    }

    /// 扫描存好的食物不直接记 1 份：先弹数量页（单位菜单列出它的全部单位，数量留空）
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
            FoodThumbnail(foodName: entry.ingredients.first?.name ?? entry.name,
                          dishName: entry.name.contains("Popeyes") || entry.name.contains("Five Guys") || entry.name.contains("Cane") || entry.name.contains("McDonald") ? entry.name : nil,
                          size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                HStack(spacing: 4) {
                    Text((entry.grams > 0 ? "\(Int(entry.grams)) g · " : "") + entry.source.title).font(.caption).foregroundStyle(.secondary)
                    if outsideWindow { Text("窗口外").font(.caption2).foregroundStyle(.orange) }
                }
            }
            Spacer()
            Text("\(Int(entry.calories)) 千卡").monospacedDigit()
        }
    }
}

struct FoodEntryEditView: View {
    @Bindable var entry: FoodEntry

    var body: some View {
        Form {
            Section {
                TextField("名称", text: $entry.name)
                Picker("餐次", selection: Binding(get: { entry.meal }, set: { entry.meal = $0 })) {
                    ForEach(MealType.allCases) { Text($0.title).tag($0) }
                }
                DatePicker("时间", selection: $entry.date)
            }
            Section {
                if let b = entry.batch {
                    // 改这一顿的克数：最多到"这顿原来的 + 锅里还剩的"
                    let limit = entry.portion + b.gramsLeft
                    BatchProgress(weight: b.weight, eaten: b.gramsEaten - entry.portion, now: entry.portion)
                    GramsInput(title: "吃了", grams: Binding(get: { entry.portion },
                                                           set: { setPortion(min(max($0, 1), max(limit, 1)), batch: b) }),
                               whole: b.weight)
                    Text("最多 \(Int(limit)) 克（这一锅剩下的都算上）").font(.caption).foregroundStyle(.secondary)
                } else {
                    Stepper(value: Binding(get: { entry.grams }, set: { scale(to: $0) }), in: 1...5000, step: 10) {
                        LabeledContent("份量", value: "\(Int(entry.grams)) g")
                    }
                }
            } header: {
                Text("份量")
            } footer: {
                Text("改份量会按比例换算热量和营养素。")
            }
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
            } else if entry.ingredientsData != nil, !entry.ingredients.isEmpty {
                Section {
                    NavigationLink {
                        EntryIngredientsView(entry: entry)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("食材成分")
                            Text(entry.ingredients.map { "\($0.displayName) \($0.amountText)" }.joined(separator: "、"))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                }
            }
            Section("营养") {
                LabeledContent("热量", value: "\(Int(entry.calories)) 千卡")
                LabeledContent("蛋白质", value: String(format: "%.1f g", entry.protein))
                LabeledContent("碳水", value: String(format: "%.1f g", entry.carbs))
                LabeledContent("脂肪", value: String(format: "%.1f g", entry.fat))
            }
            Section("营养素") {
                GlycemicRows(ingredients: entry.analysisIngredients)
                MicroNutrientRows(micros: entry.micros)
            }
            if !entry.note.isEmpty {
                Section("备注") { Text(entry.note).font(.footnote) }
            }
        }
        .navigationTitle("编辑")
        .navigationBarTitleDisplayMode(.inline)
        // 子页面（这一锅的食材、食材成分）自带键盘「完成」，这里用下滑收起键盘，避免按钮重复
        .scrollDismissesKeyboard(.interactively)
    }

    /// 从一锅里吃的克数：按这一锅的食材重新换算
    private func setPortion(_ g: Double, batch b: RecipeBatch) {
        entry.portion = g
        entry.grams = g
        entry.ingredients = b.ingredients.map { $0.scaled(g / b.weight) }
    }

    private func scale(to grams: Double) {
        guard entry.grams > 0 else { entry.grams = grams; return }
        let k = grams / entry.grams
        let list = entry.ingredients
        if !list.isEmpty {
            // 有食材明细：每样食材按比例换算，营养素也跟着变
            entry.ingredients = list.map { var i = $0; i.amount = i.amount * k; return i }
            entry.grams = grams
        } else {
            entry.grams = grams
            entry.calories *= k; entry.protein *= k; entry.carbs *= k; entry.fat *= k
        }
    }
}

/// 等待填数量的一条食物
struct PendingAmount: Identifiable {
    let id = UUID()
    let ingredient: Ingredient
    let date: Date
}
