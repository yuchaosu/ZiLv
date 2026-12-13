import SwiftUI
import SwiftData

struct FoodSearchView: View {
    @State var meal: MealType
    let date: Date
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Ingredient?
    @State private var saved = false

    var body: some View {
        FoodPickerView(dismissOnPick: false, use: .meal) { picked = $0 }
            .tourScreen("foodSearch")
            .sheet(item: $picked, onDismiss: { if saved { dismiss() } }) { i in
                FoodAmountView(ingredient: i, meal: meal, date: date) { saved = true }
                    .presentationDetents([.medium, .large])
            }
    }
}

/// 记录单个食物：选状态、数量和单位
struct FoodAmountView: View {
    @State var ingredient: Ingredient
    @State var meal: MealType
    let date: Date
    var onSaved: () -> Void = {}
    @Environment(\.modelContext) private var context
    @Environment(HealthKitManager.self) private var health
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Picker("餐次", selection: $meal) {
                    ForEach(MealType.allCases) { Text($0.title).tag($0) }
                }
                Section { IngredientRow(item: $ingredient) }
                    .tourAnchor("foodAmount.amount")
                Section {
                    LabeledContent("热量", value: "\(Int(ingredient.nutrition.calories)) 千卡")
                    NutritionLine(n: ingredient.nutrition)
                }
                Section("营养素") {
                    GlycemicRows(ingredients: [ingredient])
                    MicroNutrientRows(micros: ingredient.micros, only: Micro.highlights)
                }
                FoodNutritionAnalysisSection(input: FoodAnalysisInput.of(ingredient))
            }
            .navigationTitle(ingredient.name)
            .keyboardDoneButton()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } .tourAnchor("foodAmount.cancel") }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        // 使用指南进行中只演示，不记录
                        guard !TutorialCenter.isActive,
                              let entry = FoodEntry.logging(ingredient, date: date, meal: meal) else { return }
                        RecordStore.addFood(entry, context: context, health: health)
                        onSaved()
                        dismiss()
                    }
                    .disabled(!ingredient.hasAmount)
                    .tourAnchor("foodAmount.save")
                }
            }
        }
        .tourScreen("foodAmount")
    }
}

struct ManualFoodView: View {
    @State var meal: MealType
    let date: Date
    @Environment(\.modelContext) private var context
    @Environment(HealthKitManager.self) private var health
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    /// 不预填建议值，空着由用户填
    @State private var grams: Double = 0
    @State private var calories: Double = 0
    @State private var protein: Double = 0
    @State private var carbs: Double = 0
    @State private var fat: Double = 0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("食物名称", text: $name)
                    Picker("餐次", selection: $meal) {
                        ForEach(MealType.allCases) { Text($0.title).tag($0) }
                    }
                }
                Section {
                    numberRow("重量（g）", $grams)
                    numberRow("热量（千卡）", $calories)
                    numberRow("蛋白质（g）", $protein)
                    numberRow("碳水（g）", $carbs)
                    numberRow("脂肪（g）", $fat)
                } footer: {
                    Text("可参照包装上的营养成分表；注意 1 千卡 = 4.184 千焦。")
                }
            }
            .navigationTitle("手动输入")
            .keyboardDoneButton()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let entry = FoodEntry(date: date, meal: meal, name: name.trimmingCharacters(in: .whitespaces), grams: grams, calories: calories,
                                              protein: protein, carbs: carbs, fat: fat, source: .manual)
                        RecordStore.addFood(entry, context: context, health: health)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || calories <= 0)
                }
            }
        }
    }

    private func numberRow(_ title: String, _ value: Binding<Double>) -> some View {
        LabeledContent(title) {
            TextField("0", value: value.emptyWhenZero, format: .number)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
        }
    }
}
