import SwiftUI

extension TourChapter {
    static let aiChapterID = "ai"

    /// AI 功能：AI 设置（选服务商、填 Key、同意页）→ 拍照识别（示例结果）→ 智能分析（示例结果、建议框、反馈、详情与记忆）→ 日历的「用…优化建议」。
    /// 全程示例模式：没配置服务商也能走；不联网、不保存 Key、不记同意、不写教练记忆
    static func aiFeatures(_ c: Context) -> TourChapter? {
        let consent = "aiConsent", photo = "photoFood", demo = "coachDemo"
        let photoBack: [TourEvent: String] = [.close(photo): "photoAdd"]
        let demoBack: [TourEvent: String] = [.close(demo): "coachRun"]
        return TourChapter(id: aiChapterID, title: "AI 功能", symbol: "wand.and.stars", steps: [
            // AI 设置
            TourStep("settings", tab: 4, anchor: "profile.settings", "点「设置」", "AI 设置在里面",
                     .go(.open("settings")), onEnter: "profile.scroll.settings"),
            TourStep("aiSettings", tab: 4, anchor: "settings.ai", "点「AI 设置」", nil, .go(.open("aiSettings"))),
            TourStep("provider", tab: 4, anchor: "ai.provider", "选你用的服务商", "点一家试试",
                     .go(.open(TourDemo.aiProviderPicked))),
            TourStep("key", tab: 4, anchor: "ai.key", "点这里填你自己的 Key", "引导中输入不会保存",
                     .go(.open(TourDemo.aiKeyFocused))),
            TourStep("multi", tab: 4, anchor: "ai.provider", "每家的 Key 分开存", "可以同时保存好几家"),
            TourStep("consent", tab: 4, anchor: "ai.consents", "发送前先征得你同意", "点这里看同意页",
                     .tap("ai.openConsentDemo"), onEnter: "ai.scroll.consents"),
            TourStep("agree", tab: 4, anchor: "aiConsent.agree", "同意后才会发送", "引导中先不同意", .blocked,
                     retreat: [.close(consent): "consent"]),
            TourStep("decline", tab: 4, anchor: "aiConsent.cancel", "点「取消」关闭", "不同意就什么都不发",
                     .go(.close(consent))),
            TourStep("saveKey", tab: 4, anchor: "ai.saveKey", "填好后点这里保存", "引导中先不保存", .blocked,
                     onEnter: "ai.scroll.key"),
            TourStep("backAI", tab: 4, anchor: .navBack, "点这里返回", nil, .go(.close("aiSettings"))),
            TourStep("backSettings", tab: 4, anchor: .navBack, "再返回「我的」", nil, .go(.close("settings"))),
            // 拍照识别
            TourStep("photoAdd", tab: 2, anchor: "diet.add", "＋里有「拍照识别」", "点这里试试",
                     .tap("diet.openPhotoDemo")),
            TourStep("photoPick", anchor: "photo.pick", "拍照或从相册选", "引导里直接给示例结果",
                     .tap("photo.demoResult"), retreat: photoBack),
            TourStep("photoName", anchor: "photo.name", "认错了就改菜名", retreat: photoBack),
            TourStep("photoAmount", anchor: "ingredients.first", "份量逐项改", "点克数直接改",
                     retreat: photoBack),
            TourStep("photoSave", anchor: "photo.save", "核对好点这里记录", "引导中先不记录", .blocked,
                     onEnter: "photo.scroll.save", retreat: photoBack),
            TourStep("photoCancel", anchor: "photo.cancel", "点这里退出", "示例不会留下", .go(.close(photo))),
            // 智能分析
            TourStep("coachProvider", tab: 4, anchor: "coach.provider", "这里选用哪家分析", "只列出存了 Key 的",
                     onEnter: "profile.scroll.settings"),
            TourStep("coachRun", tab: 4, anchor: "coach.run", "点「智能分析」", "引导里看示例结果",
                     .tap("coach.openDemo")),
            TourStep("coachBox", anchor: "coachDemo.box", "建议写进原有建议框", "带星光的就是",
                     retreat: demoBack),
            TourStep("coachFeedback", anchor: "coachDemo.line", "长按反馈有用或不适用", "引导中先不反馈", .blocked,
                     retreat: demoBack),
            TourStep("coachDetail", anchor: "coachDemo.detail", "点这里看详情", "AI 设置里也能进",
                     .go(.open("coachDetail")), retreat: demoBack),
            TourStep("coachSummary", anchor: "coach.summary", "每条建议都有依据", "可按时段重新分析"),
            TourStep("coachMemory", anchor: "coach.memory", "点「教练记忆」", nil, .go(.open("coachMemory"))),
            TourStep("memoryInfo", "模型记下的长期规律", "只存在本机，可改可删"),
            TourStep("memoryBack", anchor: .navBack, "点这里返回", nil, .go(.close("coachMemory"))),
            TourStep("detailBack", anchor: .navBack, "再点返回", nil, .go(.close("coachDetail"))),
            TourStep("demoClose", anchor: "coachDemo.close", "点这里关闭示例", nil, .go(.close(demo))),
            // 日历
            TourStep("optimize", tab: 1, anchor: "calendar.optimize", "日历建议也能用 AI 优化", "引导中先不发送",
                     .blocked, onEnter: "calendar.showOptimize"),
            TourStep("done", anchor: .tab(0), "点「首页」结束", "在 AI 设置里打开这项", .go(.tab(0))),
        ])
            // 第一次打开这个功能时提示，从当前页面开始
            .triggered(by: .open("aiSettings"), startingAt: "provider")
    }
}

// MARK: - 示例数据（只在引导里显示，从不保存、不联网）

extension TourDemo {
    /// 示例服务商的名字（同意页、智能分析）
    static let providerName = "示例服务商"

    /// 选了服务商 / 点了 Key 输入框：供 `.go(.open(...))` 的步骤前进（只是信号，不是页面）
    static let aiProviderPicked = "ai.providerPicked"
    static let aiKeyFocused = "ai.keyFocused"

    /// 页面上的一个动作完成：发一次 open / close，让等这一步的引导前进
    @MainActor static func signal(_ name: String) {
        let c = TutorialCenter.shared
        guard c.progress != nil else { return }
        c.screen(name, open: true)
        c.screen(name, open: false)
    }

    /// 正在走「AI 功能」这一章（页面据此换成示例模式）
    @MainActor static var aiActive: Bool { TutorialCenter.shared.progress?.chapter == TourChapter.aiChapterID }

    /// 示例同意页
    static var consentRequest: AIConsentRequest {
        AIConsentRequest(category: .photo, provider: .kimi, providerName: providerName)
    }

    /// 示例拍照识别结果
    static var photoResult: AIPhotoResult {
        AIPhotoResult(dishName: "示例番茄炒蛋盖饭", ingredients: [
            AIIngredient(name: "米饭", state: "熟", amount: 1, unit: "碗", grams: 200,
                         kcalPer100: 116, proteinPer100: 2.6, carbsPer100: 25.9, fatPer100: 0.3),
            AIIngredient(name: "鸡蛋", state: "炒", amount: 2, unit: "个", grams: 100,
                         kcalPer100: 144, proteinPer100: 13.3, carbsPer100: 2.8, fatPer100: 8.8),
            AIIngredient(name: "番茄", state: "炒", amount: 1, unit: "个", grams: 150,
                         kcalPer100: 20, proteinPer100: 0.9, carbsPer100: 4, fatPer100: 0.2),
            AIIngredient(name: "植物油", state: "", amount: 1, unit: "勺", grams: 10,
                         kcalPer100: 899, proteinPer100: 0, carbsPer100: 0, fatPer100: 99.9),
        ], confidence: "medium", notes: "示例结果：油量看不出来，按 1 勺估算")
    }

    /// 示例智能分析结果（只在内存里）
    static let coachResponse = #"""
    {"summary": "示例：近一月每周练 3 天，深蹲 4 周没有提高；蛋白质只有目标的八成。",
     "training": [
       {"area": "腿", "title": "深蹲停滞，换个刺激", "advice": "接下来两周深蹲改为 5×5、每组留 2 次余力，第三周再测一次。", "evidence": "深蹲估算 1RM 连续 4 周没变", "priority": "high", "horizon": "short", "targets": ["plan"]},
       {"area": "背", "title": "背部组数偏少", "advice": "推日后加 3 组划船或引体。", "evidence": "背 6 组/周，胸 13 组/周", "priority": "medium", "horizon": "long", "targets": ["plan"]}
     ],
     "diet": [
       {"area": "蛋白质", "title": "蛋白质再多一点", "advice": "早餐加两个鸡蛋或一杯牛奶。", "evidence": "蛋白质 1.3 g/kg，目标 1.6 g/kg", "priority": "high", "horizon": "short", "targets": ["diet", "today"]}
     ],
     "surfaces": {"today": "今天记得把蛋白质吃够，早餐加个蛋。", "plan": "深蹲改 5×5 两周，再测一次。", "diet": "蛋白质比目标少约 20%，优先补足。"},
     "memory_ops": [
       {"op": "add", "kind": "training", "text": "示例：深蹲估算 1RM 停在 100 kg 已 4 周", "surfaces": ["plan"], "evidence": "近一月 6 次深蹲", "confidence": "high", "expires_in_days": 45},
       {"op": "add", "kind": "diet", "text": "示例：蛋白质长期偏低（约 1.3 g/kg）", "surfaces": ["diet", "today"], "evidence": "近一月日均", "confidence": "medium"}
     ]}
    """#

    /// 示例智能分析的存储：只在内存里（`url: nil`），关掉就没了
    static func coachStore() -> CoachStore {
        let s = CoachStore(url: nil)
        // 每个时段都放一份（详情页显示用户上次选的时段）
        if let r = try? CoachParser.parse(coachResponse) {
            for p in CoachPeriod.allCases {
                s.apply(r, period: p, provider: providerName, model: "", snapshotHash: "")
            }
        }
        return s
    }

    /// 引导里不发送任何请求
    static let noSend: CoachService.Sender = { _, _ in throw CancellationError() }
}

/// 智能分析的示例结果：原有建议框里的星光建议 + 详情与教练记忆（都用内存里的示例存储）
struct TourCoachDemoSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var store = TourDemo.coachStore()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("今日训练（示例）").font(.caption).foregroundStyle(.secondary)
                        Text("推日").font(.headline)
                        ForEach(Array(lines.enumerated()), id: \.element.id) { i, l in
                            CoachLineView(line: l, store: store)
                                .tourAnchor(i == 0 ? "coachDemo.line" : nil)
                        }
                    }
                    .padding(.vertical, 4)
                    .tourAnchor("coachDemo.box")
                } header: {
                    Text("首页的建议框")
                } footer: {
                    Text("分析后，首页、训练、日历、体重等页面原有的建议框里会多一句带星光的建议。")
                }
                Section {
                    NavigationLink {
                        CoachView(store: store, forceConfigured: true, send: TourDemo.noSend)
                            .tourScreen("coachDetail")
                    } label: {
                        Label("智能建议详情与教练记忆", systemImage: "wand.and.stars")
                    }
                    .tourAnchor("coachDemo.detail")
                }
            }
            .navigationTitle("示例：分析结果")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }.tourAnchor("coachDemo.close")
                }
            }
        }
        .tourScreen("coachDemo")
    }

    private var lines: [CoachLine] {
        [CoachSurface.today, .plan].compactMap { s in
            store.state.surfaces[s]?.text.map { CoachLine(source: .surface(s), text: $0, feedback: nil) }
        }
    }
}
