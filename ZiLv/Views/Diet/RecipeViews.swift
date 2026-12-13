import SwiftUI
import SwiftData

/// 自制菜谱入口：选已有菜谱（自动带出上次的食材）或新建
struct RecipeListView: View {
    @State var meal: MealType
    let date: Date
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Recipe.updatedAt, order: .reverse) private var recipes: [Recipe]
    @State private var query = ""
    /// 使用指南：只显示这道示例菜（内存里的，不保存），不显示自己的菜谱
    var demo: Recipe? = nil
    /// 从「第一次用这里？」开始引导时换成示例菜（不保存）
    @State private var tourDemo: Recipe?
    private var shownDemo: Recipe? { demo ?? tourDemo }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        BatchEditorView(mode: .newRecipe, meal: meal, date: date) { dismiss() }
                    } label: {
                        Label("新建菜谱", systemImage: "plus.circle.fill").foregroundStyle(Color.brand)
                    }
                    .tourAnchor("recipe.new")
                }
                if let demo = shownDemo, let b = demo.openBatch() {
                    Section("我的菜谱") {
                        NavigationLink {
                            EatFromBatchView(batch: b, meal: meal, date: date, inNavigation: true) { dismiss() }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(demo.name)
                                Text(demo.ingredients.map(\.displayName).joined(separator: "、"))
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                Text("上一锅还剩 \(Int(b.gramsLeft)) 克，点开接着吃")
                                    .font(.caption2).foregroundStyle(Color.brand)
                            }
                        }
                        .tourAnchor("recipe.demo")
                    }
                }
                let search = FoodSearch.run(query, index: FuzzyIndex(shownDemo != nil ? [] : recipes, synonyms: FoodSynonyms.expansions) { r in
                    [.name(r.name)] + r.ingredients.map { .alias($0.name) }
                }, facts: FoodFacts.recipe, embedText: \.name)
                let list = search.elements
                IntentChipsRow(chips: search.chips, query: $query)
                if !list.isEmpty {
                    Section(search.showsSimilarHeader ? search.headerText : "我的菜谱") {
                        ForEach(list) { r in
                            // 点菜谱直接进入「这次做饭」：各食材克重带出上次的，按这次实际用量改
                            // 最近一锅还没吃完：默认接着吃剩下的；吃完了就新做一锅
                            NavigationLink {
                                if let b = r.openBatch() {
                                    EatFromBatchView(batch: b, meal: meal, date: date, inNavigation: true) { dismiss() }
                                } else {
                                    BatchEditorView(mode: .newBatch(r), meal: meal, date: date) { dismiss() }
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.name)
                                    Text(r.ingredients.map(\.displayName).joined(separator: "、"))
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    if let b = r.openBatch() {
                                        Text("上一锅还剩 \(Int(b.gramsLeft)) 克，点开接着吃")
                                            .font(.caption2).foregroundStyle(Color.brand)
                                    }
                                }
                            }
                        }
                        .onDelete { idx in for i in idx { context.delete(list[i]) } }
                    }
                }
                if shownDemo == nil && !query.isEmpty {
                    if list.isEmpty && !search.suggestions.isEmpty {
                        SearchSuggestionsRow(suggestions: search.suggestions.map(\.name), query: $query)
                    }
                    if search.offersCreate {
                        NavigationLink {
                            BatchEditorView(mode: .newRecipe, meal: meal, date: date, onDone: { dismiss() }, initialName: query)
                        } label: {
                            Label("新建菜谱「\(query.trimmingCharacters(in: .whitespaces))」", systemImage: "plus.circle.fill")
                                .foregroundStyle(Color.brand)
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "搜索菜谱")
            .task(id: recipes.count) { await SemanticEmbedder.prewarmInBackground(recipes.map(\.name)) }
            .navigationTitle("自制菜谱")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.tourAnchor("recipeList.cancel") } }
        }
        .tourScreen("recipeList")
        .onTourRequest("recipe.useDemo") { tourDemo = TourDemo.recipe }
    }
}

struct RecipeDetailView: View {
    @Bindable var recipe: Recipe
    @State var meal: MealType
    let date: Date
    var onDone: () -> Void
    @Environment(\.modelContext) private var context
    @State private var eatingBatch: RecipeBatch?

    var body: some View {
        List {
            Section {
                NavigationLink {
                    BatchEditorView(mode: .newBatch(recipe), meal: meal, date: date, onDone: onDone)
                } label: {
                    Label("新做一锅（带出上次的食材）", systemImage: "frying.pan")
                }
            } footer: {
                Text("每次做饭的克数可能不同：新做一锅时调整克数即可，菜谱会更新为这次的用量，之前的每一锅都保留。整锅按熟重计，每顿记吃了多少克。")
            }

            Section("做过的每一锅") {
                ForEach(recipe.sortedBatches) { b in
                    Button { eatingBatch = b } label: { BatchRow(batch: b) }
                        .swipeActions {
                            Button(role: .destructive) { context.delete(b) } label: { Label("删除", systemImage: "trash") }
                            NavigationLink {
                                BatchEditorView(mode: .editBatch(b), meal: meal, date: date) {}
                            } label: { Label("修改", systemImage: "pencil") }
                            .tint(.orange)
                        }
                }
            }

            if let input = FoodAnalysisInput.dish(name: recipe.name, ingredients: recipe.ingredients,
                                                  cookedWeight: recipe.sortedBatches.first?.cookedWeight) {
                FoodNutritionAnalysisSection(input: input)
            }

            Section("当前菜谱用量（最近一次）") {
                ForEach(recipe.ingredients) { i in
                    HStack {
                        Text(i.displayName)
                        Spacer()
                        Text(i.amountText).foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                }
            }
        }
        .navigationTitle(recipe.name)
        .sheet(item: $eatingBatch) { b in
            EatFromBatchView(batch: b, meal: meal, date: date) { onDone() }
                .presentationDetents([.medium, .large])
        }
    }
}

struct BatchRow: View {
    let batch: RecipeBatch
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(batch.cookedAt.formatted(.dateTime.month().day().hour().minute().locale(.zhCN)))
                Spacer()
                Text("每 100 克 \(Int(batch.per100g.calories)) 千卡").monospacedDigit()
            }
            .foregroundStyle(.primary)
            HStack {
                Text("整锅 \(Int(batch.weight)) 克\(batch.isWeighed ? "" : "（按生重估）") · 已吃 \(Int(batch.gramsEaten)) 克")
                if batch.isOpen {
                    Text("剩 \(Int(batch.gramsLeft)) 克").foregroundStyle(Color.brand)
                } else {
                    Text("已吃完")
                }
            }
            .font(.caption).foregroundStyle(.secondary)
            Text(batch.ingredients.map { "\($0.displayName) \($0.amountText)" }.joined(separator: "、"))
                .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
        }
    }
}

/// 新建菜谱 / 新做一锅 / 修改某一锅
struct BatchEditorView: View {
    enum Mode {
        case newRecipe
        case newBatch(Recipe)
        case editBatch(RecipeBatch)
    }

    let mode: Mode
    @State var meal: MealType
    let date: Date
    var onDone: () -> Void
    /// 从搜索新建菜谱时带上输入的名字
    var initialName = ""
    @Environment(\.modelContext) private var context
    @Environment(HealthKitManager.self) private var health
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var ingredients: [Ingredient] = []
    @State private var cookedWeight: Double = 0
    /// 这顿吃多少克，0 = 只保存不记录
    @State private var eatNow: Double = 0
    @State private var loaded = false
    @State private var eatingLeftover: RecipeBatch?

    private var isEdit: Bool { if case .editBatch = mode { return true } else { return false } }

    /// 整锅重量：称了熟重用熟重，没称按生食材合计
    private var weight: Double { cookedWeight > 0 ? cookedWeight : max(ingredients.totalGrams, 1) }

    var body: some View {
        let total = ingredients.totalNutrition
        let per100 = 100 / weight
        ScrollViewReader { proxy in
        Form {
            if case .newRecipe = mode {
                Section { TextField("菜名（如：番茄牛腩）", text: $name) }
            }
            if case .newBatch(let r) = mode {
                Section {
                    if let last = r.sortedBatches.first, last.isOpen {
                        Button { eatingLeftover = last } label: {
                            Label("吃上一锅剩下的（还剩 \(Int(last.gramsLeft)) 克）", systemImage: "takeoutbag.and.cup.and.straw")
                        }
                    }
                    NavigationLink {
                        RecipeDetailView(recipe: r, meal: meal, date: date, onDone: onDone)
                    } label: {
                        Label("做过的每一锅（\(r.batches.count)）", systemImage: "clock.arrow.circlepath")
                    }
                } footer: {
                    Text("下面是这次做饭的食材，克重带出上次的用量；按这次实际用量改，保存后菜谱更新为这次的用量。")
                }
            }
            IngredientListEditor(ingredients: $ingredients, title: isEdit ? "这一锅的食材" : "这次做饭的食材", scrollProxy: proxy)
            Section {
                LabeledContent("整锅熟重（克）") {
                    TextField("\(Int(ingredients.totalGrams))", value: Binding(get: { cookedWeight > 0 ? cookedWeight : nil },
                                                                           set: { cookedWeight = $0 ?? 0 }), format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
            } footer: {
                Text(cookedWeight > 0 ? "整锅按 \(Int(cookedWeight)) 克计，每顿按吃的克数记录。"
                     : "没称时按生食材合计 \(Int(ingredients.totalGrams)) 克估算。做好后连锅称一下（减去锅重）更准：炖煮会损失水分，米饭面条会吸水。")
            }
            .id("weight")
            .tourAnchor("batch.weight")
            Section("营养") {
                LabeledContent("整锅", value: "\(Int(total.calories)) 千卡")
                LabeledContent("每 100 克", value: "\(Int(total.calories * per100)) 千卡")
                NutritionLine(n: total.scaled(per100))
            }
            Section("每 100 克营养素") {
                GlycemicRows(ingredients: ingredients.map { $0.scaled(per100) })
                MicroNutrientRows(micros: ingredients.totalMicros.scaled(per100))
            }
            if !isEdit {
                Section {
                    GramsInput(title: "这顿吃", grams: $eatNow, placeholder: "不吃就留空（只保存）", whole: weight)
                    if eatNow > weight + 1 {
                        Text("超过整锅的 \(Int(weight)) 克，请检查").font(.caption).foregroundStyle(.red)
                    }
                    if eatNow > 0 {
                        LabeledContent("这顿热量", value: "\(Int(total.calories * eatNow / weight)) 千卡")
                        Picker("餐次", selection: $meal) {
                            ForEach(MealType.allCases) { Text($0.title).tag($0) }
                        }
                    }
                }
            }
        }
        #if DEBUG
        .onAppear {
            // 截图：`-debugScrollTo weight` 滚到整锅熟重，`-debugEatGrams 350` 预填这顿吃的克数
            if UserDefaults.standard.string(forKey: "debugScrollTo") == "weight" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { proxy.scrollTo("weight", anchor: .top) }
            }
            let g = UserDefaults.standard.double(forKey: "debugEatGrams")
            if g > 0 { eatNow = g }
        }
        #endif
        .onTourRequest("batch.scroll.weight") { proxy.scrollTo("weight", anchor: .center) }
        }
        .navigationTitle(title)
        .keyboardDoneButton()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("保存") { save() }
                .disabled(ingredients.isEmpty || !ingredients.allHaveAmounts || (isNew && name.trimmingCharacters(in: .whitespaces).isEmpty)
                          || (!isEdit && eatNow > weight + 1))
                .tourAnchor("batch.save")
        }
        .onAppear(perform: load)
        .tourScreen("batchEditor")
        .sheet(item: $eatingLeftover) { b in
            EatFromBatchView(batch: b, meal: meal, date: date) { onDone() }
                .presentationDetents([.medium, .large])
        }
    }

    private var isNew: Bool { if case .newRecipe = mode { return true } else { return false } }

    private var title: String {
        switch mode {
        case .newRecipe: return "新建菜谱"
        case .newBatch(let r): return "新做一锅 · \(r.name)"
        case .editBatch: return "修改这一锅"
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        switch mode {
        case .newRecipe: name = initialName.trimmingCharacters(in: .whitespaces)
        case .newBatch(let r):
            // 食材种类与上次一致，克数沿用上次作为起点，按这次实际情况修改
            ingredients = r.ingredients.map { var i = $0; i.id = UUID(); return i }
        case .editBatch(let b):
            ingredients = b.ingredients
            cookedWeight = b.cookedWeight
        }
    }

    private func save() {
        // 使用指南进行中只演示，不保存
        guard !TutorialCenter.isActive else { return }
        switch mode {
        case .editBatch(let b):
            b.ingredients = ingredients
            // 同步更新已经从这一锅记下的饮食（吃的克数不变，按新的整锅重新换算）
            b.setWeight(cooked: cookedWeight)
            if let r = b.recipe, r.sortedBatches.first === b {
                r.ingredients = ingredients
                r.servings = b.weight
            }
            dismiss()
            return
        case .newRecipe, .newBatch:
            let recipe: Recipe
            if case .newBatch(let r) = mode {
                recipe = r
                r.ingredients = ingredients
                r.servings = weight
                r.updatedAt = .now
            } else {
                recipe = Recipe(name: name.trimmingCharacters(in: .whitespaces), ingredients: ingredients, servings: weight)
                context.insert(recipe)
            }
            let batch = RecipeBatch(ingredients: ingredients, cookedWeight: cookedWeight, cookedAt: date)
            context.insert(batch)
            batch.recipe = recipe
            if eatNow > 0 {
                RecipeLogger.eat(batch: batch, grams: eatNow, meal: meal, date: date, context: context, health: health)
            }
            onDone()
        }
    }
}

/// 从已有的一锅里吃一部分（一锅可以分多顿），按克记录。默认填好剩下的克数
struct EatFromBatchView: View {
    let batch: RecipeBatch
    @State var meal: MealType
    let date: Date
    /// 从菜谱列表推入（已在导航里）时为 true；作为 sheet 弹出时自带导航栏
    var inNavigation = false
    var onDone: () -> Void
    @Environment(\.modelContext) private var context
    @Environment(HealthKitManager.self) private var health
    @Environment(\.dismiss) private var dismiss
    @State private var grams: Double = 0
    @State private var loaded = false

    var body: some View {
        if inNavigation { content } else { NavigationStack { content } }
    }

    private var content: some View {
        let n = batch.total.scaled(grams / batch.weight)
        return Form {
            Section {
                BatchRow(batch: batch)
            }
            Section {
                BatchProgress(weight: batch.weight, eaten: batch.gramsEaten, now: grams)
                    .tourAnchor("eat.progress")
            }
            Section {
                GramsInput(title: "吃了", grams: $grams, placeholder: "称一下盛出来的克数", whole: batch.weight)
                    .tourAnchor("eat.grams")
                if tooMuch {
                    Text("超过这一锅剩下的 \(Int(batch.gramsLeft)) 克，请检查").font(.caption).foregroundStyle(.red)
                }
                Picker("餐次", selection: $meal) {
                    ForEach(MealType.allCases) { Text($0.title).tag($0) }
                }
            }
            if grams > 0 {
                Section {
                    LabeledContent("热量", value: "\(Int(n.calories)) 千卡")
                    NutritionLine(n: n)
                }
            }
            if batch.isOpen {
                Section {
                    Button {
                        record(grams: batch.gramsLeft.rounded(), finish: true)
                    } label: {
                        Label("剩下的 \(Int(batch.gramsLeft)) 克全吃了", systemImage: "checkmark.circle.fill")
                    }
                    .tourAnchor("eat.finish")
                } footer: {
                    Text("记下这一顿并把这一锅标记为吃完；下次再点这道菜就是新做一锅。")
                }
            }
            if let input = FoodAnalysisInput.dish(name: batch.recipe?.name ?? "这一锅", ingredients: batch.ingredients,
                                                  cookedWeight: batch.isWeighed ? batch.cookedWeight : nil, serving: grams > 0 ? grams : nil) {
                FoodNutritionAnalysisSection(input: input)
            }
            if inNavigation, let r = batch.recipe {
                Section {
                    NavigationLink {
                        BatchEditorView(mode: .newBatch(r), meal: meal, date: date, onDone: onDone)
                    } label: {
                        Label("不吃这锅了，新做一锅", systemImage: "frying.pan")
                    }
                }
            }
        }
        .navigationTitle(inNavigation ? (batch.recipe?.name ?? "吃这一锅") : "吃这一锅")
        .keyboardDoneButton()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !inNavigation {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("记录") { record(grams: grams, finish: false) }
                    .disabled(grams <= 0 || tooMuch)
                    .tourAnchor("eat.record")
            }
        }
        .tourScreen("eatBatch")
        .onAppear {
            guard !loaded else { return }
            loaded = true
            #if DEBUG
            let g = UserDefaults.standard.double(forKey: "debugEatGrams"); if g > 0 { grams = g }
            #endif
        }
    }

    /// 这顿填的克数超过剩余（留 1 克余量，避免四舍五入误判）
    private var tooMuch: Bool { batch.isOpen ? grams > batch.gramsLeft + 1 : grams > batch.weight + 1 }

    private func record(grams: Double, finish: Bool) {
        // 使用指南进行中只演示（示例的一锅），不记录
        guard grams > 0, !TutorialCenter.isActive else { return }
        RecipeLogger.eat(batch: batch, grams: grams, meal: meal, date: date, context: context, health: health)
        // 点了"全吃了"，或者这顿吃完已经不剩了：这一锅结束
        if finish || batch.gramsLeft < 1 { batch.finished = true }
        if !inNavigation { dismiss() }
        onDone()
    }
}

/// 一锅的进度条：已吃 / 这顿 / 还剩
struct BatchProgress: View {
    let weight: Double
    let eaten: Double
    /// 这顿正在填的克数
    var now: Double = 0

    var body: some View {
        let w = max(weight, 1)
        let e = min(eaten, w), n = min(max(now, 0), w - e)
        let left = max(w - e - now, 0)
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { g in
                HStack(spacing: 0) {
                    Rectangle().fill(Color.secondary.opacity(0.45)).frame(width: g.size.width * e / w)
                    Rectangle().fill(Color.brand).frame(width: g.size.width * n / w)
                    Rectangle().fill(Color.secondary.opacity(0.12))
                }
                .clipShape(Capsule())
            }
            .frame(height: 12)
            HStack(spacing: 10) {
                legend(Color.secondary.opacity(0.45), "已吃 \(Int(eaten.rounded())) 克")
                if now > 0 { legend(.brand, "这顿 \(Int(now.rounded())) 克") }
                Spacer()
                let over = now - (w - e)
                Text(over > 1 ? "超出 \(Int(over.rounded())) 克"
                     : now > 0 ? "吃完还剩 \(Int(left.rounded())) 克" : "还剩 \(Int(max(w - eaten, 0).rounded())) 克")
                    .foregroundStyle(over > 1 ? .red : .primary)
            }
            .font(.caption.monospacedDigit())
        }
        .padding(.vertical, 4)
    }

    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(c).frame(width: 8, height: 8)
            Text(t).foregroundStyle(.secondary)
        }
    }
}

/// 克数输入：直接输入，或 ±10 克微调；可显示占整锅的比例
struct GramsInput: View {
    let title: String
    @Binding var grams: Double
    var placeholder = ""
    /// 整锅克数（显示"约占整锅 x%"）
    var whole: Double = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                TextField(placeholder, value: Binding(get: { grams > 0 ? grams : nil }, set: { grams = max(0, $0 ?? 0) }),
                          format: .number.precision(.fractionLength(0...1)).grouping(.never))
                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                Text("克").foregroundStyle(.secondary)
                Stepper("", value: $grams, in: 0...100_000, step: 10).labelsHidden()
            }
            if whole > 0, grams > 0 {
                Text("约占整锅 \(Int((grams / whole * 100).rounded()))%").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

@MainActor
enum RecipeLogger {
    static func eat(batch: RecipeBatch, grams: Double, meal: MealType, date: Date,
                    context: ModelContext, health: HealthKitManager) {
        let k = grams / batch.weight
        let eaten = batch.ingredients.map { $0.scaled(k) }
        let name = batch.recipe?.name ?? "自制菜"
        let entry = FoodEntry(date: date, meal: meal, name: name, ingredients: eaten, source: .recipe, note: "")
        entry.grams = grams
        entry.portion = grams
        RecordStore.addFood(entry, context: context, health: health)
        entry.batch = batch
    }
}
