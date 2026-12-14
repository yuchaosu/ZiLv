import XCTest

/// 功能展示录屏：用示例数据把主要功能自动走一遍（每个画面停 1.5–3 秒，慢速滚动），配合 simctl recordVideo 录屏。
/// 每一幕重新启动 App（`-resetData -seedDemo`，示例数据，不碰真实数据；调试页用内存里的示例结果）。
///
/// 环境变量（xcodebuild 用 TEST_RUNNER_ 前缀传入）：
/// - `SHOWCASE_MARKS=<文件>`：每行「unix 时间<TAB>类型<TAB>字幕」，类型 seg（一段开始）/ cut（启动等空白开始）/ resume（空白结束）/ end，
///   由 tools/ShowcaseEdit.swift 剪掉空白、烧入字幕
/// - `SHOWCASE_SHOTS=<目录>`：每段开始时存一张截图，方便检查
/// - `SHOWCASE_ONLY=<序号,序号>`：只跑这几幕（调试用）
///
/// 运行：xcodebuild test -scheme ZiLvUITests -only-testing:ZiLvUITests/ShowcaseUITests/test1HomeAndDiet（四个方法各录一段）
final class ShowcaseUITests: XCTestCase {
    private var app = XCUIApplication()
    private let env = ProcessInfo.processInfo.environment
    private var shotIndex = 0

    // MARK: - 标记 / 截图

    private func mark(_ kind: String, _ text: String = "", at date: Date = Date()) {
        guard let path = env["SHOWCASE_MARKS"] else { return }
        let line = String(format: "%.3f\t%@\t%@\n", date.timeIntervalSince1970, kind, text)
        if let h = FileHandle(forWritingAtPath: path) {
            h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
        } else {
            try? line.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }

    /// 新的一段：字幕 + 检查截图
    private func seg(_ caption: String) {
        mark("seg", caption)
        print("SHOWCASE 段落：\(caption)")
        if let dir = env["SHOWCASE_SHOTS"] {
            shotIndex += 1
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? XCUIScreen.main.screenshot().pngRepresentation
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent(String(format: "%03d-%@.png", shotIndex, caption.prefix(12) as CVarArg)))
        }
    }

    private func pause(_ s: Double = 2) { Thread.sleep(forTimeInterval: s) }

    // MARK: - 启动

    private var sceneIndex = 0

    /// 重新启动 App 开始新的一幕；返回 false 表示这一幕被 SHOWCASE_ONLY 跳过
    @discardableResult
    private func scene(_ caption: String, _ args: [String] = [], tab: Int = 0, waitFor: String? = nil, settle: Double = 1.5) -> Bool {
        sceneIndex += 1
        if let only = env["SHOWCASE_ONLY"], !only.isEmpty, !only.split(separator: ",").contains(Substring(String(sceneIndex))) { return false }
        mark("cut")
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-skipHealthAuth", "YES", "-skipTutorial", "YES", "-resetData", "YES", "-seedDemo", "YES",
                               "-screenshotMode", "YES", "-startTab", "\(tab)"] + args
        app.launch()
        _ = app.tabBars.firstMatch.waitForExistence(timeout: 20)
        if let w = waitFor { _ = find(w, timeout: 30) }
        pause(settle)
        mark("resume")
        seg(caption)
        return true
    }

    private func debugScene(_ caption: String, _ screen: String, _ extra: [String] = [], waitFor: String? = nil, settle: Double = 2) -> Bool {
        scene(caption, ["-debugScreen", screen] + extra, waitFor: waitFor, settle: settle)
    }

    // MARK: - 查找 / 点按

    private func find(_ label: String, contains: Bool = true, timeout: Double = 4) -> XCUIElement? {
        let pred = contains ? NSPredicate(format: "label CONTAINS %@", label) : NSPredicate(format: "label == %@", label)
        let q = app.descendants(matching: .any).matching(pred)
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let all = q.allElementsBoundByIndex
            if let e = all.first(where: { $0.isHittable }) ?? all.first { return e }
            Thread.sleep(forTimeInterval: 0.3)
        } while Date() < deadline
        return nil
    }

    /// 找到并点按；看不到就慢慢往下滚着找（找不到就跳过，不让录屏中断）
    @discardableResult
    private func tap(_ label: String, contains: Bool = true, scrolls: Int = 5, timeout: Double = 4, after: Double = 1.5) -> Bool {
        var found = find(label, contains: contains, timeout: timeout)
        var n = 0
        // 列表是懒加载的：没找到就往下滚着找
        while found == nil && n < scrolls { scroll(0.35); n += 1; found = find(label, contains: contains, timeout: 1) }
        guard let e = found else { print("SHOWCASE 找不到：\(label)"); return false }
        while !e.isHittable && n < scrolls { scroll(0.35); n += 1 }
        guard e.isHittable else { print("SHOWCASE 点不到：\(label)"); return false }
        e.tap()
        pause(after)
        return true
    }

    private func tapButton(_ id: String, after: Double = 1.5) -> Bool {
        let e = app.buttons[id].firstMatch
        guard e.waitForExistence(timeout: 4) else { print("SHOWCASE 找不到按钮：\(id)"); return false }
        for _ in 0..<5 where !e.isHittable { scroll(0.35) }
        guard e.isHittable else { return false }
        e.tap(); pause(after); return true
    }

    /// 导航栏最右边的按钮（＋ / 添加）
    private func navPlus(after: Double = 1.5) {
        let bar = app.navigationBars.firstMatch
        guard bar.waitForExistence(timeout: 5) else { return }
        let b = bar.buttons.allElementsBoundByIndex.filter(\.isHittable)
        b.last?.tap()
        pause(after)
    }

    /// 平滑滚动：向上拖动屏幕的 fraction（负数往回滚）
    private func scroll(_ fraction: Double = 0.4, x: Double = 0.5, hold: Double = 0.25) {
        let win = app.windows.firstMatch
        let startY = fraction > 0 ? 0.72 : 0.30
        let endY = startY - fraction
        let from = win.coordinate(withNormalizedOffset: CGVector(dx: x, dy: startY))
        let to = win.coordinate(withNormalizedOffset: CGVector(dx: x, dy: endY))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: 450, thenHoldForDuration: hold)
    }

    /// 慢慢往下看 n 屏，每屏停 s 秒
    private func browse(_ n: Int, each s: Double = 1.8, fraction: Double = 0.4) {
        for _ in 0..<n { scroll(fraction); pause(s) }
    }

    private func scrollToTop() {
        for _ in 0..<4 { scroll(-0.55, hold: 0.05) }
        pause(1)
    }

    private func back(after: Double = 1.5) {
        let b = app.navigationBars.buttons.element(boundBy: 0)
        if b.exists, b.isHittable { b.tap() }
        pause(after)
    }

    /// 关掉最上面的弹出页
    private func close(after: Double = 1.5) {
        for name in ["取消", "关闭", "完成"] {
            let hits = app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex.filter(\.isHittable)
            if let b = hits.last { b.tap(); pause(after); return }
        }
        app.swipeDown(velocity: .slow); pause(after)
    }

    private func typeInto(_ field: XCUIElement?, _ text: String, clear: Bool = false, after: Double = 1) {
        guard let f = field, f.exists else { return }
        f.tap()
        if clear, let v = f.value as? String, !v.isEmpty {
            f.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: v.count))
        }
        f.typeText(text)
        pause(after)
    }

    private func segment(_ name: String, after: Double = 2) {
        let s = app.segmentedControls.buttons[name].firstMatch
        if s.waitForExistence(timeout: 3), s.isHittable { s.tap(); pause(after) } else { _ = tap(name, contains: false, scrolls: 0, after: after) }
    }

    private func tab(_ name: String, after: Double = 2) {
        app.tabBars.buttons[name].tap(); pause(after)
    }

    // MARK: - 录屏

    // 分成四段，可以在几台模拟器上同时录，再按顺序拼接（tools/ShowcaseEdit.swift）
    func test1HomeAndDiet() { run { home(); diet() } }
    func test2Training() { run { training() } }
    func test3MoreTrainingOutdoor() { run { training2(); barPathAndOutdoor() } }
    func test4CalendarProfile() { run { calendar(); profile() } }

    private func run(_ body: () -> Void) {
        continueAfterFailure = true
        body()
        mark("cut")
        app.terminate()
        pause(1)
        mark("end")
    }

    // MARK: 1 首页

    private func home() {
        if scene("首页：今日预算圆环，还可以吃多少一眼看到") {
            pause(2.5)
            segment("不计运动", after: 1.5); segment("计入运动", after: 1.5)
            seg("今日训练卡、随时练卡")
            browse(2, each: 2.2, fraction: 0.38)
            browse(1, each: 2)
            scrollToTop()
        }
        if scene("限时进食：首页显示进食窗口倒计时", ["-debugDietMode", "tre"]) { pause(3); browse(1, each: 2) }
    }

    // MARK: 2 饮食

    private func diet() {
        if scene("饮食：按餐记录，营养素一目了然", tab: 2) {
            pause(2)
            if tap("营养素", scrolls: 0, after: 2.5) {
                seg("营养分析：微量营养素、GI")
                browse(2, each: 2)
                back()
            }
            browse(2, each: 1.8)
        }
        if scene("＋ 菜单：所有记录方式都在这里", tab: 2) {
            navPlus(after: 3)
            if tap("搜索食物库", after: 1.5) {
                seg("记一餐：搜索、选单位、自己填数量")
                let s = app.searchFields.firstMatch
                if s.waitForExistence(timeout: 4) { s.tap(); s.typeText("米饭"); pause(2) }
                if let rice = app.staticTexts.matching(NSPredicate(format: "label == '米饭'")).allElementsBoundByIndex.first(where: \.isHittable) {
                    rice.tap(); pause(2)
                }
                // 单位菜单
                if let unit = find("碗", contains: false, timeout: 2) {
                    unit.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); pause(2)
                    if let g = find("克 (g)", contains: false, timeout: 2) { g.tap(); pause(1.5) }
                }
                let qty = app.textFields.matching(NSPredicate(format: "identifier == 'ingredient.amount'")).firstMatch
                typeInto(qty.exists ? qty : nil, "150", after: 1.5)
                let plus = app.buttons.matching(identifier: "plus.circle").allElementsBoundByIndex.first(where: \.isHittable)
                plus?.tap(); pause(1); plus?.tap(); pause(1.5)
                tap("保存", contains: false, scrolls: 0, after: 2.5)
                close(after: 2)
            }
        }
        if scene("点记录可修改份量，左滑可删除", tab: 2) {
            pause(1)
            if tap("全麦面包", after: 2.5) { browse(1, each: 1.5); close() }
            if let row = find("牛奶、", timeout: 2) { row.swipeLeft(); pause(2.5); app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.15)).tap(); pause(1) }
        }
        if scene("手动输入：自己填名称和热量", tab: 2) {
            navPlus(after: 1.5)
            if tap("手动输入", after: 2) {
                typeInto(app.textFields.firstMatch, "公司食堂套餐", after: 1)
                let fields = app.textFields.allElementsBoundByIndex.filter(\.isHittable)
                if fields.count > 1 { typeInto(fields[1], "650", after: 1.5) }
                pause(1.5)
                close()
            }
        }
        if scene("快餐店：官方营养数据", tab: 2) {
            navPlus(after: 1.5)
            if tap("快餐店", after: 2.5) {
                let cells = app.buttons.allElementsBoundByIndex.filter { $0.isHittable && $0.frame.minY > 150 && $0.frame.height > 40 }
                cells.first?.tap(); pause(2.5)
                browse(2, each: 1.8)
                close(); close()
            }
        }
        if debugScene("拍营养成分表：示例识别结果，有疑问的项会标出来", "labelscan", settle: 2.5) {
            pause(2.5)
            browse(1, each: 2)
            // 改一项：第一个可编辑的数字
            let fields = app.textFields.allElementsBoundByIndex.filter(\.isHittable)
            if let f = fields.first(where: { ($0.value as? String).map { Double($0) != nil } ?? false }) {
                seg("识别不准的直接改")
                typeInto(f, "12", clear: true, after: 2)
            }
            browse(1, each: 2)
            if tap("保存", scrolls: 3, after: 2.5) { pause(1) }
        }
        if scene("自制菜谱：一锅菜做好后按克分顿吃", tab: 2) {
            navPlus(after: 1.5)
            if tap("自制菜谱", after: 2.5) { browse(1, each: 2); close() }
        }
        if debugScene("新做一锅：填整锅熟重", "recipe", ["-debugScrollTo", "weight"]) { pause(2.5); browse(1, each: 2) }
        if debugScene("吃一锅：每顿记吃了多少克，剩余按克显示", "eatbatch") {
            pause(2)
            typeInto(app.textFields.firstMatch, "350", after: 2.5)
        }
        if scene("管理食物库：内置 + 自己的，全部可编辑", tab: 2) {
            navPlus(after: 1.5)
            if tap("管理食物库", after: 2.5) {
                seg("食材 / 成品分开管理")
                segment("成品", after: 2); segment("食材", after: 2)
                close()
            }
        }
        if debugScene("食材支持多个常用单位", "unitsform", ["-debugScrollTo", "units"]) { pause(3); browse(1, each: 2) }
        if debugScene("内置食物可复制成自己的食材再修改", "builtinfood") { pause(3); browse(1, each: 2) }
    }

    // MARK: 3 训练

    private func training() {
        if scene("训练：本周训练量、减量周建议", tab: 3) {
            pause(2.5); browse(2, each: 2); scrollToTop()
        }
        if scene("计划列表：可以有多个计划，一个使用中", ["-training_segment", "1"], tab: 3) {
            pause(2)
            if tap("使用中", after: 2.5) {
                seg("计划页：本周预览")
                browse(1, each: 2)
                if tap("周一", after: 2.5) { seg("训练日：动作、组数、预计用时"); browse(1, each: 2); back() }
                browse(1, each: 2)
                back()
            }
            if tap("新建计划", contains: false, scrolls: 0, after: 2) {
                seg("新建计划：按目标生成或自定义")
                pause(1.5)
                if tap("按目标自动生成", scrolls: 0, after: 3) { browse(1, each: 2); close() }
            }
        }
        if debugScene("滚动计划：按循环依次练，错过不跳过", "rollingplan") { pause(2.5); browse(2, each: 2) }
        if debugScene("今天练什么：从这天继续", "rollingtoday") { pause(3); browse(1, each: 2) }
        if debugScene("调整过去的日子：补记或改成休息", "rollingpast") { pause(3) }
        if debugScene("接入现在的进度", "rollingjoin") { pause(3) }
        if debugScene("出行模式：临时换成能练的动作", "rollingtravel") { pause(3); browse(1, each: 2) }
        if debugScene("安排：按星期固定或按循环", "rollingsettings") { pause(3); browse(1, each: 2) }
        if debugScene("自定义计划编辑：训练日、模板", "customplan") { pause(3); browse(1, each: 2) }
        if scene("开始训练：选训练方式", tab: 3) {
            if tap("开始训练", after: 3) { close() }
        }
        if debugScene("训练中：热身组、组间休息计时、每组重量和次数", "session") {
            pause(4)
            browse(1, each: 2.5)
        }
        if debugScene("动作变体：V 把、单臂…", "variantsession") { pause(3); browse(1, each: 1.8) }
        if debugScene("单侧动作：左右分开记录", "unilateral") { pause(3) }
        if debugScene("kg / lb：哑铃按磅、杠铃按公斤", "unitsession") { pause(3) }
    }

    private func training2() {
        if debugScene("随时练：单个动作，练几组就走", "quickpick") { pause(3) }
        if debugScene("随时练：设好重量和组数", "quicksetup") { pause(3) }
        if debugScene("随时练：一组一组记", "quicksession") { pause(3) }
        if debugScene("随时练：完成", "quickdone") { pause(3) }
        if debugScene("动作库：按部位筛选", "librarybrowse") { pause(2.5); browse(1, each: 2) }
        if debugScene("动作库：搜索变体", "librarysearch") { pause(3) }
        if debugScene("动作详情：变体历史、1RM", "variantdetail") { pause(2.5); browse(2, each: 2) }
        if debugScene("动作详情：个人纪录、估算 1RM", "library") { pause(2.5); browse(2, each: 2) }
        if debugScene("新建动作", "exerciseedit") { pause(3) }
        if debugScene("编辑内置动作：变体、别名、单侧", "variantedit") { pause(2.5); browse(1, each: 2) }
        if scene("个人纪录", tab: 3) {
            if tap("训练工具", after: 1), tap("个人纪录", after: 3) { browse(1, each: 2) }
        }
        if scene("部位训练统计", tab: 3) {
            if tap("训练工具", after: 1), tap("部位训练统计", after: 3) { browse(2, each: 2) }
        }
        if scene("补记有氧 / 运动", tab: 3) {
            if tap("快速记录有氧", scrolls: 0, after: 2.5) {
                if tap("跑步", scrolls: 2, after: 2.5) { close() }
                close()
            }
        }
        if debugScene("手表训练时，手机实时同步", "watchlive", ["-watchLiveDemo", "YES"]) { pause(3.5) }
    }

    // MARK: 4–5 轨迹分析 / 户外

    private func barPathAndOutdoor() {
        if debugScene("轨迹分析：新建分析，选器械和拍摄角度", "barpathnew") { pause(3) }
        if debugScene("录像时看水平仪，保持手机端正", "barpathlevel") { pause(3) }
        if debugScene("轨迹分析结果：侧面深蹲总结", "barpath", waitFor: "深蹲", settle: 3) {
            pause(2.5)
            seg("杠铃轨迹、速度")
            browse(2, each: 2.2)
            seg("水平位移曲线")
            browse(2, each: 2.2)
        }
        if debugScene("正面拍：左右平衡、膝盖内扣", "barpathfront", waitFor: "深蹲", settle: 3) {
            pause(2.5); browse(3, each: 2.2)
        }
        if debugScene("户外：我的路线、导入、规划", "outdoor") { pause(3); browse(1, each: 2) }
        if debugScene("路线详情：地图", "route", settle: 3) {
            pause(3)
            seg("距离、爬升、预计用时、海拔剖面")
            browse(2, each: 2.5)
            seg("沿途天气、离线地图")
            browse(2, each: 2)
        }
        if debugScene("导入路线：GPX / KML / TCX…，先预览再保存", "routeimport", settle: 2.5) { pause(3); browse(1, each: 2) }
        if debugScene("规划路线：在地图上点", "planner", settle: 3) { pause(3) }
    }

    // MARK: 6–7 日历 / 我的

    private func calendar() {
        if scene("日历：按周看，每天的圆环和训练部位", tab: 1) {
            pause(2.5); browse(2, each: 2); scrollToTop()
            seg("按日看：当天的收支和训练"); segment("日", after: 2.5); browse(1, each: 2); scrollToTop()
            seg("按月看"); segment("月", after: 3); browse(1, each: 2); scrollToTop()
            seg("按年看"); segment("年", after: 3); browse(1, each: 2)
        }
    }

    private func profile() {
        if scene("我的：体重、体脂合在一张图", tab: 4) {
            pause(2)
            browse(1, each: 2.5)
            if tap("体重 / 体脂数据", after: 2.5) { browse(1, each: 2); back() }
            if tap("围度与体态照片", after: 2.5) { back() }
        }
        if debugScene("体重数据：体脂断档处虚线连接", "weightdata") { pause(3) }
        if debugScene("饮食模式：限时进食、5:2、低碳…", "dietmodes") { pause(2.5); browse(1, each: 2) }
        if debugScene("答几个问题，推荐适合的饮食模式", "dietrecommend", ["-debugQuiz", "YES"]) { pause(3); browse(1, each: 2) }
        if debugScene("智能分析：一个按钮，建议写进各页（示例）", "coachprofile", ["-coachAutoRun", "YES"], settle: 2) { pause(4) }
        if debugScene("智能建议详情（示例回答）", "coach") { pause(3); browse(1, each: 2) }
        if scene("设置", tab: 4) {
            if tap("设置", contains: false, scrolls: 8, after: 2.5) {
                for (item, cap) in [("通知提醒", "通知提醒：喝水、记饮食、训练、蛋白质…"),
                                    ("Apple 健康", "Apple 健康：读写哪些数据"),
                                    ("单位与营养标准", "单位：按器械 / 按动作设 kg 或 lb，液体单位"),
                                    ("日历圆环配色", "日历圆环配色"),
                                    ("AI 设置", "AI 设置（拍照识别和智能建议可选）"),
                                    ("存储管理", "存储管理：视频、离线地图占用"),
                                    ("备份与导出", "备份与导出")] {
                    if tap(item, contains: false, scrolls: 2, after: 2.5) {
                        seg(cap)
                        browse(1, each: 2)
                        back()
                    }
                }
            }
        }
        if debugScene("经期：记录与预测（女性资料）", "cycle", ["-demoFemale", "YES"]) { pause(3); browse(1, each: 2) }
    }
}
