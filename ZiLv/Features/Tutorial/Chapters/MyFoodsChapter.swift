import Foundation
import SwiftData

extension TourChapter {
    /// 管理我的食材 / 成品：＋ → 管理页（示例食物）→ 食材｜成品 → 打开一条复制自内置的自定义食材 → 种类、多个单位 → 保存（被拦下）→ 退出
    static func myFoods(_ c: Context) -> TourChapter? {
        let screen = "myFoods", form = "foodForm"
        let inForm: [TourEvent: String] = [.close(form): "open", .close(screen): "add"]
        return TourChapter(id: "myFoods", title: "管理我的食材 / 成品", symbol: "list.bullet.rectangle", steps: [
            TourStep("add", tab: 2, anchor: "diet.add", "点＋，管理我的食材", "在菜单最下面",
                     .tap("diet.openMyFoodsDemo")),
            TourStep("kind", anchor: "myFoods.kind", "食材｜成品在这切换", "下面是几条示例",
                     retreat: [.close(screen): "add"]),
            TourStep("open", anchor: "myFoods.copy", "点开这条自定义食材", nil,
                     .go(.open(form)), retreat: [.close(screen): "add"]),
            TourStep("basedOn", anchor: "foodForm.basedOn", "它复制自内置食物", "食物库里长按就能复制",
                     retreat: inForm),
            TourStep("formKind", anchor: "foodForm.kind", "顶部切换食材/成品", "填的内容都保留",
                     retreat: inForm),
            TourStep("units", anchor: "foodForm.units", "一个食材可有多个单位", "如 1 颗、1 盒、1 碗",
                     onEnter: "foodForm.scroll.units", retreat: inForm),
            TourStep("save", anchor: "foodForm.save", "这里保存", "引导中先不保存", .blocked,
                     retreat: inForm),
            TourStep("cancel", anchor: "foodForm.cancel", "点这里退出", "改的不会留下",
                     .go(.close(form))),
            TourStep("back", anchor: .navBack, "点这里返回", "也可从左边缘向右滑",
                     .go(.close(screen))),
        ])
            // 第一次打开这个功能时提示，从当前页面开始
            .triggered(by: .open(screen), startingAt: "kind", prepare: "myFoods.useDemo")
    }
}

extension TourDemo {
    /// 引导示例数据的内存数据库（示例食物、示例菜谱），从不写入真实数据
    @MainActor static let store: ModelContainer = {
        do {
            return try ModelContainer(for: CustomFood.self, Recipe.self, RecipeBatch.self, FoodEntry.self, BuiltInFoodPhoto.self,
                                      configurations: ModelConfiguration("tourDemo", isStoredInMemoryOnly: true))
        } catch { fatalError("示例数据库：\(error)") }
    }()

    /// 管理页的示例食物：一条复制自内置「鸡蛋·水煮」的自定义食材（多个单位）、一种液体食材、两个成品
    @MainActor static let myFoods: [CustomFood] = {
        let egg = CustomFood(name: "示例鸡蛋", variant: "水煮", per100: Per100(kcal: 143, protein: 13, carbs: 1, fat: 9.5))
        egg.kind = .ingredient
        egg.basedOnBuiltInKey = "鸡蛋|水煮"
        egg.commonUnits = [FoodUnit(name: "颗", grams: 55), FoodUnit(name: "盒", grams: 660), FoodUnit(name: "碗", grams: 200)]
        let oil = CustomFood(name: "示例山茶油", per100: Per100(kcal: 899, protein: 0, carbs: 0, fat: 99.9))
        oil.kind = .ingredient; oil.isLiquid = true; oil.density = 0.92
        oil.commonUnits = [FoodUnit(name: "勺", grams: 13.8)]
        let can = CustomFood(name: "示例番茄罐头", brand: "示例", per100: Per100(kcal: 22, protein: 1, carbs: 4, fat: 0.2),
                             sodiumMg: 180, sugar: 3, unit: "罐", unitGrams: 400, source: .barcode)
        can.kind = .product; can.usableAsIngredient = true
        let bar = CustomFood(name: "示例蛋白棒", brand: "示例", per100: Per100(kcal: 380, protein: 33, carbs: 38, fat: 12),
                             sodiumMg: 300, sugar: 4, unit: "根", unitGrams: 60, source: .label)
        bar.kind = .product; bar.labelPerServing = true; bar.usableAsIngredient = false
        bar.ingredientsText = "配料：大豆分离蛋白、麦芽糖醇、可可液块、乳清蛋白粉、可可粉、食用盐、食品添加剂（单,双甘油脂肪酸酯、三氯蔗糖）"
        let list = [egg, oil, can, bar]
        list.forEach(store.mainContext.insert)
        return list
    }()
}
