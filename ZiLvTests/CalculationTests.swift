import XCTest
@testable import ZiLv

final class CalculationTests: XCTestCase {
    let male = BodyMetrics(sex: .male, age: 30, heightCm: 175, weightKg: 70)

    func testBMR() {
        // 10*70 + 6.25*175 - 5*30 + 5 = 1648.75
        XCTAssertEqual(CalorieCalculator.bmr(male), 1648.75, accuracy: 0.01)
        let female = BodyMetrics(sex: .female, age: 30, heightCm: 160, weightKg: 55)
        XCTAssertEqual(CalorieCalculator.bmr(female), 550 + 1000 - 150 - 161, accuracy: 0.01)
    }

    func testExerciseCaloriesScalesWithBody() {
        let kcal = CalorieCalculator.exerciseCalories(met: 8, minutes: 30, body: male)
        XCTAssertEqual(kcal, 8 * 1648.75 / 24 * 0.5, accuracy: 0.01)
        let heavier = BodyMetrics(sex: .male, age: 30, heightCm: 175, weightKg: 90)
        XCTAssertGreaterThan(CalorieCalculator.exerciseCalories(met: 8, minutes: 30, body: heavier), kcal)
    }

    func testRunningMETFromPace() {
        let run = ExerciseLibrary.named("跑步")!
        // 10 km/h → 166.7 m/min → (0.2*166.7+3.5)/3.5 ≈ 10.5
        XCTAssertEqual(CalorieCalculator.adjustedMET(for: run, minutes: 60, distanceKm: 10), 10.52, accuracy: 0.05)
    }

    // MARK: - 食材（规则化）

    func testIngredientUnitsAndVariants() {
        let egg = FoodDatabase.named("鸡蛋")!
        var i = egg.ingredient(variant: egg.variant("水煮"), amount: 3)
        XCTAssertEqual(i.unit, "颗")
        XCTAssertEqual(i.grams, 150, accuracy: 0.01)
        XCTAssertEqual(i.nutrition.calories, 155 * 1.5, accuracy: 0.1)
        i.switchUnit(to: "g")
        XCTAssertEqual(i.amount, 150)
        i.switchUnit(to: "颗")
        XCTAssertEqual(i.amount, 3)

        let leg = FoodDatabase.named("鸡腿")!
        let skinless = leg.variant("去皮·生")!.per100.kcal
        let skin = leg.variant("带皮·生")!.per100.kcal
        XCTAssertLessThan(skinless, skin)
        XCTAssertEqual(FoodDatabase.bestVariant(of: leg, state: "去皮 熟").label, "去皮·熟")
        XCTAssertEqual(FoodDatabase.bestVariant(of: egg, state: "煮").label, "水煮")
        XCTAssertEqual(FoodDatabase.bestVariant(of: FoodDatabase.named("米饭")!, state: "生米").label, "生米")
    }

    func testAIIngredientMapping() {
        let items = [
            AIIngredient(name: "鸡蛋", state: "水煮", amount: 2, unit: "颗", grams: 100,
                         kcalPer100: 999, proteinPer100: 0, carbsPer100: 0, fatPer100: 0),
            AIIngredient(name: "神秘酱料", state: "", amount: 30, unit: "g", grams: 30,
                         kcalPer100: 200, proteinPer100: 1, carbsPer100: 20, fatPer100: 12)
        ]
        let mapped = FoodAIAnalyzer.toIngredients(items)
        // 能匹配本地库时使用本地营养数据，而不是 AI 给的数
        XCTAssertEqual(mapped[0].per100.kcal, 155)
        XCTAssertEqual(mapped[0].amountText, "2 颗")
        XCTAssertEqual(mapped[1].source, .photoAI)
        XCTAssertEqual(mapped[1].nutrition.calories, 60, accuracy: 0.1)
    }

    // MARK: - 营养成分表

    func testLabelParsingPer100g() {
        let lines = ["营养成分表", "项目 每100克 营养素参考值%", "能量 1520千焦 18%", "蛋白质 6.5克 11%",
                     "脂肪 20.1克 34%", "—饱和脂肪 9.0克", "碳水化合物 55.0克 18%", "—糖 22.0克", "钠 400毫克 20%"]
        let r = NutritionLabelParser.parse(lines: lines)
        XCTAssertEqual(r.per100.kcal, 1520 / 4.184, accuracy: 0.5)
        XCTAssertEqual(r.per100.protein, 6.5)
        XCTAssertEqual(r.per100.fat, 20.1)
        XCTAssertEqual(r.per100.carbs, 55.0)
        XCTAssertEqual(r.sugar, 22.0)
        XCTAssertEqual(r.sodiumMg, 400)
        XCTAssertTrue(r.warnings.isEmpty, "\(r.warnings)")
    }

    func testLabelParsingPerServing() {
        let lines = ["营养成分表", "项目 每份(25g) NRV%", "能量 500kJ 6%", "蛋白质 3.0g 5%",
                     "脂肪 6,0g 10%", "碳水化合物 15.5g 5%", "钠 100mg 5%"]
        let r = NutritionLabelParser.parse(lines: lines)
        XCTAssertEqual(r.servingGrams, 25)
        XCTAssertEqual(r.per100.protein, 12, accuracy: 0.01)
        XCTAssertEqual(r.per100.fat, 24, accuracy: 0.01)
        XCTAssertEqual(r.sodiumMg ?? 0, 400, accuracy: 0.01)
        // 显示时换回标签上印的数，方便核对
        XCTAssertTrue(r.isPerServing)
        XCTAssertEqual(r.energyKJ, 500)
        XCTAssertEqual(r.printed(r.per100.protein), 3, accuracy: 0.001)
        XCTAssertEqual(r.printed(r.per100.carbs), 15.5, accuracy: 0.001)
        XCTAssertEqual(r.printed(r.sodiumMg ?? 0), 100, accuracy: 0.001)
    }

    func testLabelPer100IsPrintedAsIs() {
        let r = NutritionLabelParser.parse(lines: ["营养成分表", "项目 每100克 NRV%", "能量 1500kJ 18%",
                                                   "蛋白质 10.0g 17%", "脂肪 5.0g 8%", "碳水化合物 60.0g 20%", "钠 300mg 15%"])
        XCTAssertFalse(r.isPerServing)
        XCTAssertEqual(r.printed(r.per100.protein), 10, accuracy: 0.001)
    }

    func testUSNutritionFactsParsing() {
        let lines = ["Nutrition Facts", "8 servings per container", "Serving size 2/3 cup (55g)",
                     "Amount per serving", "Calories 230", "% Daily Value*", "Total Fat 8g 10%",
                     "Saturated Fat 1g 5%", "Trans Fat Og", "Cholesterol Omg 0%", "Sodium 160mg 7%",
                     "Total Carbohydrate 37g 13%", "Dietary Fiber 4g 14%", "Total Sugars 12g",
                     "Includes 10g Added Sugars 20%", "Protein 3g"]
        let r = NutritionLabelParser.parse(lines: lines)
        XCTAssertEqual(r.format, "美国 Nutrition Facts")
        XCTAssertEqual(r.servingGrams, 55)
        let k = 100.0 / 55
        XCTAssertEqual(r.per100.kcal, 230 * k, accuracy: 0.5)
        XCTAssertEqual(r.per100.fat, 8 * k, accuracy: 0.01)
        XCTAssertEqual(r.per100.carbs, 37 * k, accuracy: 0.01)
        XCTAssertEqual(r.per100.protein, 3 * k, accuracy: 0.01)
        XCTAssertEqual(r.saturatedFat ?? -1, 1 * k, accuracy: 0.01)
        XCTAssertEqual(r.transFat ?? -1, 0, accuracy: 0.01)
        XCTAssertEqual(r.cholesterolMg ?? -1, 0, accuracy: 0.01)
        XCTAssertEqual(r.sodiumMg ?? -1, 160 * k, accuracy: 0.01)
        XCTAssertEqual(r.fiber ?? -1, 4 * k, accuracy: 0.01)
        XCTAssertEqual(r.sugar ?? -1, 12 * k, accuracy: 0.01)
        XCTAssertEqual(r.addedSugar ?? -1, 10 * k, accuracy: 0.01)
    }

    func testUSUnitsAndEnglishSearch() {
        var steak = FoodDatabase.named("牛排")!.ingredient(amount: 8, inGrams: true)
        steak.switchUnit(to: "g")
        steak.amount = 226.8
        steak.switchUnit(to: "oz")
        XCTAssertEqual(steak.amount, 8, accuracy: 0.05)
        XCTAssertEqual(FoodDatabase.search("Greek Yogurt").first?.name, "希腊酸奶")
        XCTAssertEqual(FoodDatabase.bestMatch(for: "bagel")?.name, "贝果")
        XCTAssertEqual(FoodDatabase.bestMatch(for: "chicken breast")?.name, "鸡胸肉")
    }

    func testMacroShareStandards() {
        // 脂肪供能 45%：中美标准都偏高；蛋白质 25%：中国偏高（>20%），美国正常（10–35%）
        let avg = Nutrition(calories: 2000, protein: 125, carbs: 75, fat: 100)
        let china = DietAnalyzer.macroShareFindings(avg, standard: .china).map(\.title)
        let us = DietAnalyzer.macroShareFindings(avg, standard: .fda).map(\.title)
        XCTAssertTrue(china.contains { $0.contains("脂肪") && $0.contains("偏高") })
        XCTAssertTrue(china.contains { $0.contains("蛋白质") && $0.contains("偏高") })
        XCTAssertTrue(us.contains { $0.contains("脂肪") && $0.contains("偏高") })
        XCTAssertFalse(us.contains { $0.contains("蛋白质") })
    }

    func testBundledRestaurantMenus() throws {
        XCTAssertEqual(Set(RestaurantMenus.all.map(\.id)), ["mcdonalds", "fiveguys", "popeyes", "canes"], "餐厅数据未全部打包")
        let mcd = try XCTUnwrap(RestaurantMenus.all.first { $0.id == "mcdonalds" })
        XCTAssertGreaterThan(mcd.items.count, 200)
        let bigMac = try XCTUnwrap(mcd.items.first { $0.name == "Big Mac®" })
        XCTAssertEqual(bigMac.calories, 580)
        XCTAssertEqual(bigMac.protein, 25)
        // 不再加载餐厅官网图片：打包的数据里不能有图片地址
        for name in RestaurantMenus.fileNames {
            let url = try XCTUnwrap(Bundle.main.url(forResource: name, withExtension: "json"))
            let text = try String(contentsOf: url, encoding: .utf8)
            XCTAssertFalse(text.contains("imageURL"), name)
        }
        for menu in RestaurantMenus.all {
            XCTAssertEqual(Set(menu.items.map(\.name)).count, menu.items.count, "\(menu.name) 菜品重名")
            XCTAssertFalse(menu.items.isEmpty, menu.name)
        }
        let five = try XCTUnwrap(RestaurantMenus.all.first { $0.id == "fiveguys" }, "Five Guys 数据未打包")
        XCTAssertGreaterThan(five.items.count, 50)
        XCTAssertEqual(Set(five.items.map(\.name)).count, five.items.count, "菜品重名")
        for item in five.items {
            XCTAssertGreaterThanOrEqual(item.calories, 0, item.name)
            let ing = item.ingredient(restaurant: five, servings: 2)
            XCTAssertEqual(ing.nutrition.calories, item.calories * 2, accuracy: 0.5, item.name)
        }
    }

    func testOpenFoodFactsParsing() throws {
        let json = #"{"status":1,"product":{"product_name":"Oat Milk","brands":"Oatly, X","serving_quantity":250,"nutriments":{"energy-kcal_100g":46,"proteins_100g":1,"carbohydrates_100g":6.6,"fat_100g":1.5,"sugars_100g":4,"sodium_100g":0.04}}}"#
        let r = try OpenFoodFacts.parse(Data(json.utf8), barcode: "123")
        XCTAssertEqual(r.brand, "Oatly")
        XCTAssertEqual(r.per100.kcal, 46)
        XCTAssertEqual(r.sodiumMg ?? 0, 40, accuracy: 0.01)
        XCTAssertEqual(r.servingGrams, 250)
        XCTAssertThrowsError(try OpenFoodFacts.parse(Data(#"{"status":0}"#.utf8), barcode: "1"))
    }

    // MARK: - 训练记录

    func testSetVolumeAnd1RM() {
        let warm = WorkoutSet(kind: .warmup, weight: 40, reps: 10, done: true)
        let work = WorkoutSet(kind: .working, weight: 100, reps: 5, done: true)
        let notDone = WorkoutSet(kind: .working, weight: 100, reps: 5, done: false)
        XCTAssertEqual(warm.volume, 0)
        XCTAssertEqual(work.volume, 500)
        XCTAssertEqual(notDone.volume, 0)
        XCTAssertEqual(work.estimated1RM, 100 * (1 + 5.0 / 30), accuracy: 0.01)
        XCTAssertEqual(WorkoutSet(weight: 120, reps: 1, done: true).estimated1RM, 120)
    }

    func testExerciseLibraryIntegrity() {
        XCTAssertEqual(Set(ExerciseLibrary.all.map(\.name)).count, ExerciseLibrary.all.count, "动作名重复")
        for e in ExerciseLibrary.all {
            XCTAssertNotNil(ExerciseGuides.guide(for: e.name), "缺少注意事项：\(e.name)")
            if e.isStrength && e.name != "力量训练（综合）" { XCTAssertFalse(e.muscles.isEmpty, "缺少肌群：\(e.name)") }
        }
    }

    func testPlanGeneration() {
        let profile = UserProfile(sex: .male, heightCm: 175, weightKg: 80, targetWeightKg: 72, goal: .loseFat)
        for goal in FitnessGoal.allCases {
            for days in 2...6 {
                let plan = PlanGenerator.generate(
                    options: PlanOptions(goal: goal, experience: .intermediate, daysPerWeek: days,
                                         minutesPerSession: 45, hasGym: days % 2 == 0),
                    profile: profile)
                XCTAssertEqual(plan.days.count, 7)
                XCTAssertEqual(plan.days.filter { !$0.isRest }.count, days, "\(goal) \(days)")
                for d in plan.days where !d.isRest {
                    XCTAssertGreaterThanOrEqual(d.exercises.count, 2, "\(goal) \(days) \(d.title)")
                }
            }
        }
    }

    func testFatLossTargetNeverBelowFloor() {
        let small = UserProfile(sex: .female, heightCm: 150, weightKg: 45, goal: .loseFat)
        let t = CalorieCalculator.targets(for: small)
        XCTAssertGreaterThanOrEqual(t.calories, 1200)
    }
}

/// 每日饮食目标按每周速度计算
final class WeeklyRateTargetTests: XCTestCase {
    private func profile(_ goal: FitnessGoal, weight: Double, target: Double, rate: Double, sex: Sex = .male,
                         activity: ActivityLevel = .moderate) -> UserProfile {
        let p = UserProfile(sex: sex, heightCm: 176, weightKg: weight, targetWeightKg: target, goal: goal, activity: activity)
        p.weeklyRateKg = rate
        return p
    }

    func testLoseFatDeficitFollowsRate() {
        let p = profile(.loseFat, weight: 80, target: 72, rate: 0.5)
        let plan = CalorieCalculator.targetPlan(for: p)
        XCTAssertEqual(plan.requested, -550, accuracy: 0.5)
        XCTAssertEqual(plan.calories, plan.baseline - 550, accuracy: 0.5)
        XCTAssertFalse(plan.capped)
        // 8 kg × 7700 ÷ (550 × 7) ≈ 16 周
        XCTAssertEqual(plan.weeksToGoal ?? 0, 16, accuracy: 0.1)
        p.weeklyRateKg = 1.0
        XCTAssertLessThan(CalorieCalculator.targetPlan(for: p).calories, plan.calories)
    }

    func testSafetyFloorCaps() {
        let p = profile(.loseFat, weight: 50, target: 45, rate: 1.0, sex: .female, activity: .sedentary)
        let plan = CalorieCalculator.targetPlan(for: p)
        XCTAssertTrue(plan.capped)
        XCTAssertGreaterThanOrEqual(plan.calories, 1200)
        XCTAssertTrue(CalorieCalculator.explanation(for: p).contains("封顶"))
    }

    func testAtGoalMaintains() {
        let p = profile(.loseFat, weight: 70, target: 72, rate: 0.5)
        let plan = CalorieCalculator.targetPlan(for: p)
        XCTAssertTrue(plan.atGoal)
        XCTAssertEqual(plan.calories, plan.baseline, accuracy: 0.5)
    }

    func testRecompSmallDeficitHighProtein() {
        let p = profile(.recomp, weight: 80, target: 76, rate: 0.25)
        XCTAssertEqual(CalorieCalculator.targetPlan(for: p).requested, -275, accuracy: 0.5)
        XCTAssertEqual(CalorieCalculator.targets(for: p).protein, 160, accuracy: 0.5)   // 2.0 g/kg
        p.weeklyRateKg = 0
        XCTAssertEqual(CalorieCalculator.targetPlan(for: p).requested, 0)
    }

    func testGainSurplus() {
        let p = profile(.gainMuscle, weight: 65, target: 70, rate: 0.25)
        XCTAssertEqual(CalorieCalculator.targetPlan(for: p).requested, 275, accuracy: 0.5)
    }

    func testCustomRateHonouredWithoutGoalCap() {
        // 自定义速度不再按目的封顶：增肌 0.75、3 kg/周都照常使用
        let p = profile(.gainMuscle, weight: 65, target: 70, rate: 0.75)
        XCTAssertEqual(CalorieCalculator.targetPlan(for: p).requested, 0.75 * 1100, accuracy: 0.5)
        p.weeklyRateKg = 3
        XCTAssertEqual(CalorieCalculator.targetPlan(for: p).requested, 3 * 1100, accuracy: 0.5)
        // 只有防误输入的界限（10 kg/周）
        p.weeklyRateKg = 50
        XCTAssertEqual(CalorieCalculator.targetPlan(for: p).requested, FitnessGoal.rateInputMaxKg * 1100, accuracy: 0.5)
        let l = profile(.loseFat, weight: 90, target: 80, rate: 0.6)
        XCTAssertEqual(CalorieCalculator.targetPlan(for: l).requested, -0.6 * 1100, accuracy: 0.5)
        // 减脂 5 kg/周：缺口照算，但每日目标仍有建议下限保护
        l.weeklyRateKg = 5
        let plan = CalorieCalculator.targetPlan(for: l)
        XCTAssertEqual(plan.requested, -5 * 1100, accuracy: 0.5)
        XCTAssertTrue(plan.capped)
        XCTAssertGreaterThanOrEqual(plan.calories, 1500)
        XCTAssertTrue(plan.calories.isFinite)
        // 减脂增肌 1 kg/周也照常计算
        let r = profile(.recomp, weight: 80, target: 75, rate: 1.0)
        XCTAssertEqual(CalorieCalculator.targetPlan(for: r).requested, -1100, accuracy: 0.5)
        l.weeklyRateKg = -1
        XCTAssertEqual(CalorieCalculator.targetPlan(for: l).requested, 0, accuracy: 0.5)
        l.weeklyRateKg = .nan
        XCTAssertEqual(CalorieCalculator.targetPlan(for: l).requested, -FitnessGoal.loseFat.defaultRate * 1100, accuracy: 0.5)
    }
}

/// 每周体重变化：按目的和方向给出不同提醒
final class WeightRateAdviceTests: XCTestCase {
    private func kinds(_ g: FitnessGoal, rate: Double, weight: Double = 80, target: Double? = nil,
                       belowFloor: Bool = false) -> [WeightRateAdvice.Warning.Kind] {
        let t = target ?? (g == .gainMuscle ? weight + 5 : weight - 5)
        return WeightRateAdvice.warnings(goal: g, rateKg: rate, weightKg: weight, targetWeightKg: t, belowFloor: belowFloor).map(\.kind)
    }

    func testRecomp() {
        XCTAssertEqual(kinds(.recomp, rate: 0.25), [])
        XCTAssertEqual(kinds(.recomp, rate: 0.4), [], "80 kg 的 0.5% = 0.4 kg")
        XCTAssertEqual(kinds(.recomp, rate: 0.45), [.recompTooFast], "超过体重的 0.5%")
        XCTAssertEqual(kinds(.recomp, rate: 0.6, weight: 150), [.recompTooFast], "超过 0.5 kg（虽然 < 0.5%）")
        // 减太多时同时出现减脂的速度提醒
        XCTAssertEqual(kinds(.recomp, rate: 1.0), [.recompTooFast, .lossFast])
    }

    func testGain() {
        XCTAssertEqual(kinds(.gainMuscle, rate: 0.25), [])
        XCTAssertEqual(kinds(.gainMuscle, rate: 0.4), [], "80 kg 的 0.5%")
        XCTAssertEqual(kinds(.gainMuscle, rate: 0.5), [.gainFast])
        XCTAssertEqual(kinds(.gainMuscle, rate: 1.0), [.gainTooFast])
        let w = WeightRateAdvice.warnings(goal: .gainMuscle, rateKg: 1, weightKg: 80, targetWeightKg: 85)
        XCTAssertEqual(w.first?.level, .danger)
        XCTAssertTrue(w.first?.text.contains("脂肪") == true)
    }

    func testLoss() {
        XCTAssertEqual(kinds(.loseFat, rate: 0.8), [], "1%")
        XCTAssertEqual(kinds(.loseFat, rate: 1.0), [.lossFast])
        XCTAssertEqual(kinds(.loseFat, rate: 1.5), [.lossTooFast], "> 1.5%")
        XCTAssertEqual(kinds(.loseFat, rate: 5), [.lossTooFast])
        XCTAssertEqual(kinds(.loseFat, rate: 0.5, belowFloor: true), [.belowFloor])
        let w = WeightRateAdvice.warnings(goal: .loseFat, rateKg: 1.5, weightKg: 80, targetWeightKg: 70, belowFloor: true, floorKcal: 1200)
        XCTAssertEqual(w.first?.level, .danger)
        XCTAssertTrue(w.first?.text.contains("1200 千卡") == true)
    }

    func testDirectionMismatch() {
        XCTAssertEqual(kinds(.gainMuscle, rate: 0.25, target: 75), [.direction])
        XCTAssertEqual(kinds(.loseFat, rate: 0.5, target: 85), [.direction])
        XCTAssertEqual(kinds(.recomp, rate: 0.25, target: 85), [.direction])
        XCTAssertEqual(kinds(.loseFat, rate: 0.5, target: 80), [], "已到目标不算方向不一致")
        XCTAssertEqual(kinds(.keepFit, rate: 0, target: 60), [])
        XCTAssertFalse(WeightRateAdvice.directionMismatch(goal: .endurance, weightKg: 80, targetWeightKg: 90))
    }

    func testNoGoalCap() {
        XCTAssertEqual(FitnessGoal.recomp.clampedRate(1.2), 1.2)
        XCTAssertEqual(FitnessGoal.gainMuscle.clampedRate(2), 2)
        XCTAssertEqual(FitnessGoal.loseFat.clampedRate(3), 3)
        XCTAssertEqual(FitnessGoal.loseFat.clampedRate(-1), 0)
        XCTAssertNil(FitnessGoal.keepFit.rateRange)
        // 草稿：减脂增肌 1 kg/周照常保存
        var d = ProfileDraft()
        d.goal = .recomp; d.weightKg = 80; d.targetWeightKg = 75; d.weeklyRate = 1
        let p = UserProfile()
        d.apply(to: p)
        XCTAssertEqual(p.weeklyRateKg, 1)
        XCTAssertTrue(d.rateWarnings.map(\.kind).contains(.recompTooFast))
    }
}
