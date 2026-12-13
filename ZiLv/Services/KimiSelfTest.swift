#if DEBUG
import Foundation
import UIKit
import os

/// 调试：启动参数 `-kimiSelfTest YES` 用钥匙串里的 Key 做一轮真实调用，结果写入系统日志（不含 Key）。
/// 查看：xcrun simctl spawn <设备> log show --predicate 'category == "KimiSelfTest"'
@MainActor
enum KimiSelfTest {
    private static let log = Logger(subsystem: "com.ycsu.ZiLv", category: "KimiSelfTest")

    static func runIfRequested() async {
        guard UserDefaults.standard.bool(forKey: "kimiSelfTest") else { return }
        func say(_ s: String) { log.notice("\(s, privacy: .public)") }
        guard let key = KeychainStore.get(FoodAIAnalyzer.kimiKeyAccount), !key.isEmpty else {
            say("没有找到 Key（钥匙串为空）"); return
        }
        UserDefaults.standard.set(AIProvider.kimi.rawValue, forKey: AIProvider.defaultsKey)
        say("开始自检，Key 长度 \(key.count)")
        // 开发者用启动参数明确要求自检（只发内置示例数据和内置图片）：视为同意发送给 Kimi，记录在「已同意的数据共享」里，可撤销
        for c in [AIConsent.Category.photo, .statistics, .exerciseText] where !AIConsent.isGranted(c, provider: .kimi) {
            AIConsent.grant(c, provider: .kimi)
        }

        // 1. 平台与模型列表
        guard let region = await FoodAIAnalyzer.detectRegion(apiKey: key) else {
            say("1 平台验证失败：两个平台都没有通过"); return
        }
        UserDefaults.standard.set(region.rawValue, forKey: FoodAIAnalyzer.regionDefaultsKey)
        let models = UserDefaults.standard.stringArray(forKey: FoodAIAnalyzer.modelListKey) ?? []
        say("1 平台：\(region.title)；模型 \(models.count) 个：\(models.joined(separator: ", "))")
        say("  当前模型：\(FoodAIAnalyzer().model)")

        func lastUsage() -> String {
            guard let u = KimiUsage.records.first else { return "（无用量数据）" }
            return "输入 \(u.promptTokens)，输出 \(u.completionTokens)（思考 \(u.reasoningTokens)），合计 \(u.totalTokens)，\(String(format: "%.1f", u.seconds)) 秒"
        }

        // 2. 建议优化：思考强度低 / 高
        let original = UserDefaults.standard.string(forKey: FoodAIAnalyzer.effortKey)
        defer { UserDefaults.standard.set(original, forKey: FoodAIAnalyzer.effortKey) }
        let context = """
        用户：男，30 岁，身高 176 cm，体重 77 kg，目标体重 70 kg，目的：减脂，计划每周训练 4 天。
        时段：本周（7 天，其中 6 天有饮食记录）。下一阶段：下周。
        每日目标：热量 1735 千卡，蛋白质 139 g，碳水 178 g，脂肪 52 g。
        日均摄入：热量 2050 千卡，蛋白质 95 g，碳水 240 g，脂肪 78 g。
        三餐占比：早餐 12%，午餐 35%，晚餐 45%，加餐 8%
        主要热量来源：米饭 3200 千卡，红烧肉 1900 千卡，奶茶 1100 千卡，鸡胸肉 800 千卡
        规则建议：下周每天少吃约 315 千卡 / 蛋白质每天还差约 44 g / 脂肪偏多约 26 g / 晚餐占比 45% 偏高 / 早餐吃得太少
        """
        let efforts: [ReasoningEffort] = UserDefaults.standard.bool(forKey: "kimiSelfTestQuick") ? [.low] : [.low, .high]
        for effort in efforts {
            UserDefaults.standard.set(effort.rawValue, forKey: FoodAIAnalyzer.effortKey)
            do {
                let list = try await SuggestionOptimizer.optimize(context: context + "\n（自检 \(effort.rawValue)）", topic: .diet)
                say("2 建议优化（思考 \(effort.rawValue)）：\(lastUsage())")
                for (i, s) in list.enumerated() { say("   \(i + 1). \(s)") }
            } catch {
                say("2 建议优化（思考 \(effort.rawValue)）失败：\(error.localizedDescription)")
            }
        }

        // 3. 拍照识别（内置图片，思考强度低）
        UserDefaults.standard.set(ReasoningEffort.low.rawValue, forKey: FoodAIAnalyzer.effortKey)
        for (name, file) in [("西红柿炒鸡蛋", "food_tomato_egg_stir_fry.jpg"), ("宫保鸡丁", "food_kung_pao_chicken.jpg")] {
            guard let img = FoodImages.image(file: file) else { say("3 找不到图片 \(file)"); continue }
            do {
                let r = try await FoodAIAnalyzer().analyze(image: img, hint: "")
                let ing = FoodAIAnalyzer.toIngredients(r.ingredients)
                let kcal = ing.reduce(0) { $0 + $1.nutrition.calories }
                say("3 拍照识别【\(name)】→ \(r.dishName)，\(r.ingredients.count) 种食材，约 \(Int(kcal)) 千卡，置信度 \(r.confidence)：\(lastUsage())")
                say("   " + ing.map { "\($0.name)\($0.variant.isEmpty ? "" : "·\($0.variant)") \($0.amount.cleanString)\($0.unit)" }.joined(separator: "，"))
            } catch {
                say("3 拍照识别【\(name)】失败：\(error.localizedDescription)")
            }
        }
        // 4. 动作分析（新动作）
        do {
            let r = try await ExerciseAIAnalyzer.analyze(name: "保加利亚分腿蹲", existing: nil)
            say("4 动作分析【保加利亚分腿蹲】→ \(r.bodyPart.title) · \(r.equipment.title) · \(r.recordType.title) · MET \(r.met.cleanString) · 肌群 \(r.muscles.map(\.title).joined(separator: "、"))：\(lastUsage())")
            say("   要领：" + r.steps.joined(separator: " / "))
            say("   注意：" + r.cautions.joined(separator: " / "))
        } catch {
            say("4 动作分析失败：\(error.localizedDescription)")
        }
        let m = KimiUsage.thisMonth()
        say("完成。本月累计 \(m.calls) 次，输入 \(m.prompt)，输出 \(m.completion)（思考 \(m.reasoning)）")
    }
}
#endif
