import Foundation
import SwiftData

extension TourChapter {
    /// 自制菜谱：＋ → 自制菜谱 → 新建菜谱（加食材、填数量、整锅熟重，保存被拦下）→ 示例菜的一锅（进度条、吃了几克，记录被拦下）→ 退出
    static func recipe(_ c: Context) -> TourChapter? {
        let list = "recipeList", editor = "batchEditor", picker = "foodPicker", eat = "eatBatch"
        let inEditor: [TourEvent: String] = [.close(editor): "new", .close(list): "add"]
        let inEat: [TourEvent: String] = [.close(eat): "demo", .close(list): "add"]
        return TourChapter(id: "recipe", title: "自制菜谱", symbol: "frying.pan", steps: [
            TourStep("add", tab: 2, anchor: "diet.add", "点＋，选自制菜谱", "一锅菜分几顿吃也行",
                     .tap("diet.openRecipeDemo")),
            TourStep("new", anchor: "recipe.new", "点「新建菜谱」", nil,
                     .go(.open(editor)), retreat: [.close(list): "add"]),
            TourStep("addIngredient", anchor: "recipe.addIngredient", "点「添加食材」", "菜名先不用填",
                     .go(.open(picker)), retreat: inEditor),
            TourStep("pick", anchor: "food.first", "点一个食材", "上面的搜索框也能搜",
                     .go(.close(picker)), retreat: [.close(editor): "new", .close(list): "add"]),
            TourStep("amount", anchor: "recipe.firstIngredient", "填数量，点单位切换", "克、个、勺都可以",
                     retreat: inEditor),
            TourStep("weight", anchor: "batch.weight", "做好后称整锅熟重", "每顿按吃了几克算",
                     onEnter: "batch.scroll.weight", retreat: inEditor),
            TourStep("save", anchor: "batch.save", "这里保存菜谱", "引导中先不保存", .blocked,
                     retreat: inEditor),
            TourStep("back", anchor: .navBack, "点这里返回", "填的不会留下",
                     .go(.close(editor))),
            TourStep("demo", anchor: "recipe.demo", "点这道示例菜", "上一锅还没吃完",
                     .go(.open(eat)), retreat: [.close(list): "add"]),
            TourStep("progress", anchor: "eat.progress", "进度条：已吃和还剩", "紫色是这一顿",
                     retreat: inEat),
            TourStep("grams", anchor: "eat.grams", "填这顿吃了几克", "进度条跟着变",
                     retreat: inEat),
            TourStep("finish", anchor: "eat.finish", "剩下的一次吃完点这", "这一锅就算吃完了",
                     retreat: inEat),
            TourStep("record", anchor: "eat.record", "这里记录这一顿", "引导中先不记录", .blocked,
                     retreat: inEat),
            TourStep("eatBack", anchor: .navBack, "点这里返回", nil,
                     .go(.close(eat))),
            TourStep("close", anchor: "recipeList.cancel", "点这里关闭", "也可以向下滑关闭",
                     .go(.close(list))),
        ])
            // 第一次打开这个功能时提示，从当前页面开始
            .triggered(by: .open(list), startingAt: "new", prepare: "recipe.useDemo")
    }
}

extension TourDemo {
    /// 示例菜谱：昨天做的一锅（整锅 1200 克，已吃 400 克），只在内存里，不保存
    @MainActor static let recipe: Recipe = {
        let ctx = store.mainContext
        func ing(_ name: String, _ amount: Double, grams: Bool = false) -> Ingredient? {
            FoodDatabase.named(name)?.ingredient(amount: amount, inGrams: grams)
        }
        let items = [ing("牛肉（瘦）", 500, grams: true), ing("番茄", 3), ing("土豆", 1)].compactMap { $0 }
        let r = Recipe(name: "示例番茄炖牛肉", ingredients: items, servings: 1200)
        let b = RecipeBatch(ingredients: items, cookedWeight: 1200, cookedAt: .now.addingTimeInterval(-86_400))
        let e = FoodEntry(date: b.cookedAt, meal: .dinner, name: r.name, ingredients: items.map { $0.scaled(400 / 1200) },
                          source: .recipe, note: "")
        e.grams = 400
        e.portion = 400
        ctx.insert(r); ctx.insert(b); ctx.insert(e)
        b.recipe = r
        e.batch = b
        return r
    }()
}
