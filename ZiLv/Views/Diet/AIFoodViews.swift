import SwiftUI
import SwiftData
import PhotosUI

/// 拍照识别（可选的 Kimi 功能）：结果拆成规则化食材，可逐项修改状态和用量
struct PhotoFoodView: View {
    @State var meal: MealType
    let date: Date
    /// 使用指南：点拍照 / 相册直接给示例识别结果（不拍照、不联网、不保存）
    var demo = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(HealthKitManager.self) private var health
    @State private var image: UIImage?
    @State private var pickerItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var hint = ""
    @State private var ingredients: [Ingredient] = []
    @State private var dishName = ""
    @State private var notes = ""
    @State private var recognized = false
    @State private var loading = false
    @State private var combine = true
    @State private var saveAsRecipe = false
    @State private var error: String?
    @State private var consent = AIConsentPrompter()
    /// 已保存（防止连点「保存」记两次）
    @State private var saved = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            Form {
                Section {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFit()
                            .frame(maxHeight: 240).frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    HStack {
                        if demo || UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button { showCamera = true } label: { Label("拍照", systemImage: "camera") }.buttonStyle(.bordered)
                        }
                        PhotosPicker(selection: $pickerItem, matching: .images) { Label("相册", systemImage: "photo") }
                            .buttonStyle(.bordered)
                    }
                    .tourAnchor(demo ? "photo.pick" : nil)
                    TextField("补充说明（可选），如：鸡腿去皮、少油", text: $hint)
                    if image != nil {
                        Button { Task { await analyze() } } label: {
                            HStack {
                                if loading { ProgressView(); Text("识别中…") }
                                else { Label(recognized ? "重新识别" : "开始识别", systemImage: "sparkles") }
                            }
                        }
                        .disabled(loading)
                    }
                } footer: {
                    Text("照片会发送给\(AIProvider.current.shortName)识别；结果拆成食材，并尽量对应到本地食物库。把餐具一起拍进去，估算更准。")
                }

                if recognized {
                    Section {
                        TextField("这餐叫什么", text: $dishName)
                            .tourAnchor(demo ? "photo.name" : nil)
                        if !notes.isEmpty { Text(notes).font(.footnote).foregroundStyle(.secondary) }
                    }
                    IngredientListEditor(ingredients: $ingredients, title: "识别出的食材（可修改）", scrollProxy: proxy)
                    Section {
                        NutritionLine(n: ingredients.totalNutrition)
                        Picker("餐次", selection: $meal) {
                            ForEach(MealType.allCases) { Text($0.title).tag($0) }
                        }
                        Toggle("合并为一条记录", isOn: $combine)
                        Toggle("同时存为自制菜谱", isOn: $saveAsRecipe)
                        Button("保存") { save() }.disabled(ingredients.isEmpty || !ingredients.allHaveAmounts || saved)
                            .tourAnchor(demo ? "photo.save" : nil)
                            .id("photo.save")
                    }
                    if ingredients.allHaveAmounts, let input = FoodAnalysisInput.meal(name: dishName.isEmpty ? "一餐" : dishName, ingredients: ingredients) {
                        FoodNutritionAnalysisSection(input: input)
                    }
                }
            }
            .onTourRequest("photo.demoResult") { showDemoResult() }
            .onTourRequest("photo.scroll.save") { proxy.scrollTo("photo.save", anchor: .center) }
            }
            // 识别结果改过或还没保存时不允许下滑关闭（重新识别要再调用一次服务）
            .interactiveDismissDisabled(recognized && !saved)
            .navigationTitle("拍照识别")
            .keyboardDoneButton()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.tourAnchor(demo ? "photo.cancel" : nil) } }
            .fullScreenCover(isPresented: $showCamera) { CameraPicker(image: $image).ignoresSafeArea() }
            .onChange(of: pickerItem) { _, item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self), let ui = UIImage(data: data) { image = ui }
                }
            }
            .onChange(of: image) { _, _ in recognized = false }
            .errorAlert($error)
            .aiConsentSheet(consent)
        }
        .tourScreen("photoFood")
    }

    /// 使用指南：示例识别结果（内置数据，不调用任何服务）
    private func showDemoResult() {
        guard demo else { return }
        let r = TourDemo.photoResult
        ingredients = FoodAIAnalyzer.toIngredients(r.ingredients)
        dishName = r.dishName
        notes = r.notes
        recognized = true
    }

    private func analyze() async {
        guard !demo, !TutorialCenter.isActive, let image else { return }
        guard await consent.ensure(.photo, provider: AIProvider.current) else { return }
        loading = true
        defer { loading = false }
        do {
            let r = try await FoodAIAnalyzer().analyze(image: image, hint: hint)
            ingredients = FoodAIAnalyzer.toIngredients(r.ingredients)
            dishName = r.dishName
            notes = r.notes + "（可信度：\(["high": "高", "medium": "中"][r.confidence] ?? "低")）"
            recognized = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func save() {
        guard !demo, !TutorialCenter.isActive, !saved else { return }
        saved = true
        let name = dishName.isEmpty ? "一餐" : dishName
        if combine {
            RecordStore.addFood(FoodEntry(date: date, meal: meal, name: name, ingredients: ingredients, source: .photo),
                                context: context, health: health)
        } else {
            for i in ingredients {
                RecordStore.addFood(FoodEntry(date: date, meal: meal, name: i.displayName, ingredients: [i], source: .photo),
                                    context: context, health: health)
            }
        }
        if saveAsRecipe {
            let recipe = Recipe(name: name, ingredients: ingredients, servings: 1)
            context.insert(recipe)
        }
        dismiss()
    }
}

// MARK: - 相机

struct CameraPicker: UIViewControllerRepresentable {
    @Binding var image: UIImage?
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            parent.image = info[.originalImage] as? UIImage
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
