# 使用指南（引导气泡）

在真实页面上一步步指着控件讲。**只演示，绝不产生数据**：保存 / 开始之类的按钮在引导中被拦下，示例数据从不保存，不联网、不弹权限。

## 文件

| 文件 | 内容 |
|---|---|
| `TutorialState.swift` | 「看过」版本与章节 ✓（UserDefaults）、`TourStep` / `TourChapter` / `TourProgress`（纯数据，有单元测试）、`TutorialCenter`（共享状态） |
| `TourViews.swift` | 页面接入的修饰符、浮层窗口（亮洞、气泡、点击区域）、启动询问、示例页、设置里的章节列表 |
| `TourChapters.swift` | 章节目录 `registry`、通用常量 |
| `Chapters/*.swift` | 每章一个文件（步骤 + 这一章用的示例数据） |

## 运行方式

- 引导画在一个单独的透明窗口里（`TourWindow`），盖住标签栏、导航栏和弹出页。
- 窗口只拦下气泡、压暗处和「被拦下的亮洞」；其余触摸交给 App（`TourHitRegion`）。
- 第一次使用（及指南版本升级）先问「要不要跟着引导走一遍」，选「开始引导」才走「快速上手」。快速上手**只讲主要入口**（首页、饮食 ＋、训练、日历、我的 → 设置、返回 / 关闭），不深入具体功能。
- **进入新功能时再引导**：章节声明了 `trigger` 的，用户第一次进入那个功能时，顶部弹一个不挡操作的小气泡「第一次用这里？跟着走一遍」——「开始」（从当前页面开始这一章）/「以后再说」（下次进来再问，最多 `TutorialState.maxPromptLater` = 2 次）/「不再提示」（所有章节都不再提示）。第一次启动选了「跳过」也照样提示。
  - 不提示：这一章学过、从提示开始过（走完或中途退出）、关了提示、另一章引导正在进行、训练 / 户外记录进行中（`.tourBusy`）、页面打开后 0.8 秒内又关了；同一次进入最多提示一次；提示所在的页面关了提示一起收起。
  - 界面测试 / 调试截图（`-skipTutorial` / `-seedDemo` / `-resetData` / `-debugScreen`）不提示，`-tourPrompts YES` 强制打开。
- 设置 → 使用指南 列出全部章节（已学打 ✓，可重看任意一章），上面有「进入新功能时提示引导」开关。
- 不在这一步的标签时，先指向标签栏「先点「饮食」」。

## 步骤类型（`TourStep.Kind`）

| 类型 | 点亮洞 | 气泡按钮 | 用在 |
|---|---|---|---|
| `.tap(action?)` | 引导拦下，不触发控件；进入下一步，并让页面执行 `action`（如打开示例识别结果） | 跳过这步 | 会产生数据的入口（＋、随时练、开始训练…） |
| `.go(event)` | 交给真实控件；页面变成 `event` 后进入下一步 | 跳过这步 | 只换页面的控件：标签栏、进入设置、取消、‹ 返回、关闭 |
| `.blocked` | 没反应 | 下一步 | 保存 / 记录 / 开始 / 完成 / 下载 / 同意… **后面必须紧跟一步 `.go(.close(...))` 引导退出**（单元测试会检查） |
| `.info` | 进入下一步 | 下一步 | 说明；`anchor: nil` 时居中显示；找不到控件时自动跳过 |
| `.explore` | 交给真实控件（可以试着改，不会保存） | 下一步 | 让用户试着改一个识别错的数之类 |
| `.explore` | 交给真实控件 | 下一步 | 试一试：只改界面、不产生数据、不弹菜单的控件（步进器、变体胶囊、休息倒计时 ±15）；找不到控件时自动跳过 |

其他参数：`tab`（这一步在哪个标签）、`onEnter`（进入这一步时让页面做的事，如滚到某一行；请求按顺序排队，`.tap(action)` 的请求和紧接着下一步的 `onEnter` 都会送到，各页面只取走发给自己的，引导结束时清空）、`retreat`（页面提前关了退回哪一步，如用户下滑关掉了弹出页）。用户提前做了下一步要的操作（如在说明步骤就点了返回）会自动跟上。

文字：每行最多 15 个字，一句指令，不写功能清单（单元测试检查长度）。

## 加一章

1. 在 `Chapters/` 新建 `XxxChapter.swift`：
   ```swift
   extension TourChapter {
       static func xxx(_ c: Context) -> TourChapter? {   // 当前环境不适用返回 nil（不显示这一章）
           TourChapter(id: "xxx", title: "章节名", symbol: "sf.symbol", steps: [
               TourStep("open", tab: 3, anchor: "training.quick", "点「随时练」", nil, .tap("training.openQuick")),
               TourStep("pick", anchor: "exercise.first", "选一个动作", nil, .go(.open("quickSetup")),
                        retreat: [.close("quickStart"): "open"]),
               TourStep("start", anchor: "quick.start", "这里开始训练", "引导中先不开始", .blocked),
               TourStep("back", anchor: .navBack, "点这里返回", "也可从左边缘向右滑", .go(.close("quickSetup"))),
           ])
       }
   }
   ```
2. 把 `xxx` 加进 `TourChapters.swift` 的 `registry`（顺序 = 列表顺序）。
   **进入功能时提示**：在 `TourChapter(...)` 后面接 `.triggered(by: .open("页面名"), startingAt: "步骤 id")`：
   ```swift
   TourChapter(id: "labelScan", title: "拍营养成分表", symbol: "doc.text.viewfinder", steps: [ ... ])
       .triggered(by: .open("labelScan"), startingAt: "capture")
   ```
   - `by`：触发的页面变化，通常是这个功能首页的 `.open("xxx")`（页面上要有 `.tourScreen("xxx")`）；也可以是 `.tab(i)`。每个入口最多一章（单元测试检查）。
   - 现有章节的入口：

     | 章节 | 入口（`by`） | 从哪步开始 | `prepare` |
     |---|---|---|---|
     | 记一餐 | `.open("foodSearch")` | pick | |
     | 拍营养成分表 | `.open("labelScan")` | capture | |
     | 扫条码 | `.open("barcode")` | scan | （扫描页的 `barcode.showDemo` 没有示例时用内置示例） |
     | 自制菜谱 | `.open("recipeList")` | new | `recipe.useDemo` |
     | 管理食物库 | `.open("myFoods")` | kind | `myFoods.useDemo` |
     | 快餐店菜单 | `.open("restaurantList")` | pick | |
     | 开始训练与记组 | `.tab(3)` | start | |
     | 随时练 | `.open("quickStart")` | pick | |
     | 动作库 | `.open("exerciseLibrary")` | part | |
     | 训练记录与统计 | `.open("bodyPartStats")` | statsWeek | |
     | 轨迹分析 | `.open("barPathHome")` | add | |
     | 户外模式 | `.open("outdoorHome")` | demo | |
     | 体重与身体数据 | `.open("weightData")` | range | |
     | 经期 | `.open("cycleHome")` | record | |
     | Apple 健康与通知 | `.open("healthSettings")` | autoSync | |
     | 日历与统计 | `.tab(1)` | kind | |
     | 数据与设置 | `.open("units")` | body | |
     | AI 功能 | `.open("aiSettings")` | provider | |
     | 饮食模式 | `.open("dietMode")` | list | |
     | 动作组 | `.open("groupList")` | new | |
     | 滚动计划 | `.open("rollingPlanPage")` | preview | |
     | 快速上手、小组件与表盘 | 无（只在列表里） | | |
   - `prepare`（可选）：从提示开始时先发给当前页面的请求，用于把真实页面换成示例数据（如 `"myFoods.useDemo"`、`"recipe.useDemo"`），页面上用 `.onTourRequest` 响应。
   - `startingAt`：用户已经在这一页了，从哪一步开始（跳过「点＋」「点「户外」」这些走到这里的步骤）；省略 = 第一步。这一步之前的步骤只在从使用指南列表开始时出现。
   - 入口页面若是推入的、会被它自己推出的子页面盖住，`.tourScreen` 放在入口页上即可（子页面推入时入口会发 close，提示会收起，这是预期的）。
3. 在相关页面上接入：
   - `.tourAnchor("id")`：要指的控件（工具栏按钮、列表行都可以；`nil` 不登记，可用来只给第一行登记）
   - `.tourScreen("name")`：页面打开 / 关闭时发 `.open("name")` / `.close("name")`（放在弹出页最外层，或推入的页面上；不要放在会被推走的根页面上，否则推入时会发 close）
   - `.onTourRequest("action") { ... }`：响应 `.tap(action)` / `onEnter`（打开页面、`proxy.scrollTo`、换成示例数据）
     - 行在屏幕外时 List 还没创建它，挂在行上的 `.onTourRequest` 收不到：滚动请求挂在 List 上、用 `ScrollViewReader` 按 `.id` 滚（或用 `.tourRevealOnRequest`）。要点的控件可能被滚出屏幕的步骤（比如从推入页返回后）加 `onEnter` 滚过去。
     - 引导进行中会每 0.2 秒直接从 UIKit 读一次要指的控件位置，页面推入 / 返回后 SwiftUI 漏掉的位置变化也能跟上。
     - 滚动请求**不要包 `withAnimation`**：`proxy.scrollTo("id", anchor: .center)` 直接跳过去。控件位置已经限流（每 0.1 秒最多更新一次），但长距离动画滚动时亮洞会一路追着跑，没有必要。
     - `.tap(action)` 后面紧跟的一步可以用 `onEnter`：请求按顺序排队，两个都会送到（早先版本后一个会覆盖前一个，已修）。
   - 标签栏按钮用 `.tab(i)`、最上层导航栏的返回按钮用 `.navBack`，不用登记。
4. **保险**：这一章经过的每个保存 / 开始的实际动作开头加 `guard !TutorialCenter.isActive else { return }`。
5. 示例数据：写在这一章的文件里（`enum TourDemo` 的扩展），名字带「示例」，不出现真实品牌。注入方式：拍照 / 扫码之类的按钮用 `.tap("xxx.demoResult")` 拦下（不开相机、不联网、不弹权限），页面 `.onTourRequest("xxx.demoResult") { reading = TourDemo.xxx }` 把示例结果填进真实的结果页（参考 `LabelScanViews.swift`）；从不 `context.insert`。
6. 单元测试 `TutorialStateTests.testChaptersWellFormed` 自动检查新章节；在 `ZiLvUITests/TourUITests` 里走一遍并断言 `tour-data-probe` 的条数不变。

## 已定义的控件 id

| id | 位置 |
|---|---|
| `today.ring` | 首页预算圆环 |
| `diet.add` | 饮食页右上角 ＋ |
| `food.first` | 选择食材页「食物库」第一行 |
| `foodSearch.cancel` | 选择食材页「取消」 |
| `foodAmount.amount` / `.save` / `.cancel` | 记录单个食物页：单位数量行 / 保存 / 取消 |
| `label.capture` | 营养成分表页「拍照 / 相册」按钮 |
| `label.warnings` / `.energy` / `.kcal` / `.fat` / `.save` / `.cancel` | 营养成分表识别结果：核对提示 / 能量 kJ / 热量 / 脂肪 / 保存为我的成品 / 取消 |
| `training.segment` | 训练页「记录｜计划」切换 |
| `training.quick` | 训练页「随时练」 |
| `coach.run` | 我的 → 智能分析按钮 |
| `profile.settings` | 我的 → 设置 |
| `settings.guide` | 设置 → 使用指南 |
| `demo.close` | 引导自带示例弹出页的「关闭」 |
| `training.start` / `.tools` / `.weekly` / `.addCardio` / `.demoRecord` | 训练页：开始训练（或继续训练）/ 训练工具 / 本周训练量卡片 / 右上角 ＋ / 示例记录行（只在「训练记录与统计」里显示） |
| `session.variant` / `.more` / `.unit` / `.addSet` / `.firstSet` / `.setDone` / `.card` / `.rest` / `.finish` / `.close` | 训练界面（只在示例训练上登记）：变体 / ⋯ 菜单 / kg·lb / 加一组 / 第一组 / 第一组勾选框 / 第一个动作卡片 / 休息倒计时 / 完成·保存 / 收起·取消 |
| `exercise.first` | 动作库（含选择动作模式）列表里的第一个动作 |
| `picker.cancel` | 选择动作模式（随时练等）的「取消」 |
| `library.parts` / `.equipment` / `.new` | 动作库：部位胶囊 / 器械筛选 / 新建动作 |
| `detail.variants` / `.edit` | 动作详情：变体胶囊 / 编辑 |
| `exerciseForm.name` / `.save` / `.cancel` | 新建 / 编辑动作表单 |
| `quickSetup.variant` / `.sets` / `.start` | 随时练设置页 |
| `stats.week` / `.trend` | 部位统计：本周组数 / 近 8 周部位选择 |
| `prs.first` | 个人纪录第一行 |
| `cardio.first` / `cardioPicker.cancel` | 快速记录有氧：第一个运动 / 取消 |
| `workoutLog.duration` / `.save` | 补记运动：时长 / 保存 |
| `.tab(0…4)` / `.navBack` | 标签栏按钮 / 最上层返回按钮（自动查找） |
| `training.tools` | 训练页「训练工具」行（推入 `TrainingToolsView`，页面 `.tourScreen("trainingTools")` = `TourChapter.toolsScreen`） |
| `training.library` / `.groups` / `.prs` / `.barPath` / `.outdoor` | 训练工具页：动作库 / 动作组 / 个人纪录 / 轨迹分析 / 户外。走到这些行的章节先有一步 `TourChapter.toolsStep`（指 `training.tools`，`.go(.open(toolsScreen))`；已在训练工具页时自动跳过）；从子页面返回后回到训练工具页，「训练记录与统计」再加一步 `toolsBack` 返回训练页 |
| `barPath.add` / `.implement` / `.angle` / `.video` / `.cancel` | 轨迹分析首页 ＋；新的分析：器械 / 拍摄角度 / 拍摄·相册行 / 取消 |
| `barPathMock.level` / `.record` / `.close` | 录像界面示意（引导自带，不开相机）：水平仪 / 录制按钮 / 关闭 |
| `barPath.summary` / `.path` / `.horizontal` / `.balance` / `.adjust` / `.save` | 结果页：总结卡 / 轨迹图 / 水平位移曲线 / 正面左右平衡 / 调整按钮 / 保存 |
| `outdoor.plan` / `.import` / `.importCancel` | 户外首页：规划路线 / 导入路线文件 / 导入预览的取消 |
| `route.map` / `.mode` / `.activity` / `.distance` / `.elevation` / `.weather` / `.download` / `.start` | 路线详情：地图 / 走法 / 运动 / 距离 / 海拔剖面 / 天气 / 下载离线地图 / 开始 |
| `routeImport.activity` / `.save` | 导入预览：运动 / 保存路线 |

页面（`.tourScreen`）：`settings`、`foodSearch`、`foodAmount`、`labelScan`、`tourList`、`tourDemo`。
请求（`.onTourRequest`）：`profile.scroll.settings`、`diet.openSearch`、`diet.openLabel`、`label.demoResult`（换成示例识别结果）、`label.scroll.fat|energy|save`、`tour.openDemoSheet`。
页面（`.tourScreen`）：`settings`、`foodSearch`、`foodAmount`、`labelScan`、`tourList`、`tourDemo`、`trainingTools`、`barPathHome`、`barPathNew`、`barPathCamera`、`barPathResult`、`outdoorHome`、`routeDetail`、`routeImport`。
请求（`.onTourRequest`）：`profile.scroll.settings`、`diet.openSearch`、`diet.openLabelDemo`、`label.scroll.fat|energy|save`、`tour.openDemoSheet`、`barPath.openCameraMock|openDemo|demoFront`、`barPath.scroll.horizontal|balance|adjust`、`outdoor.openDemo|openImportDemo`、`route.scroll.elevation|weather|download`。
页面（`.tourScreen`）：`settings`、`foodSearch`、`foodAmount`、`labelScan`、`tourList`、`tourDemo`、`session`、`quickStart`、`quickSetup`、`exerciseLibrary`（选择动作模式为 `exercisePicker`）、`exerciseDetail`、`exerciseForm`、`bodyPartStats`、`personalRecords`、`cardioPicker`、`workoutLog`。
请求（`.onTourRequest`）：`profile.scroll.settings`、`diet.openSearch`、`diet.openLabelDemo`、`label.scroll.fat|energy|save`、`tour.openDemoSheet`、`training.showRecords`（切到「记录」）、`training.openDemoSession|openDemoRecord`、`session.demo.variant|unilateral|addSet|setDone`、`library.demo.part|search`。

示例训练（`TourDemo.liftSession()` 等）是没插入数据库的 `WorkoutSession`，uid 以 `tour-demo-` 开头：训练界面据此不连手表、不发通知、不开始实时记录、不保存。注意 kg / lb 会按动作记到 UserDefaults，所以引导里只指不切。
| `barcode.scan` / `.result` / `.review` / `.cancel` | 扫条码（示例）：取景框 / 查到的能量行 / 核对并保存 / 取消 |
| `foodForm.basedOn` / `.kind` / `.usable` / `.units` / `.save` / `.cancel` | 新建 / 编辑食材成品：基于内置 / 种类切换 / 也可作为食材 / 第一个常用单位 / 保存 / 取消 |
| `myFoods.kind` / `myFoods.copy` | 管理食物库：种类切换 / （示例）第一条自定义副本 |
| `recipe.new` / `.demo` / `.addIngredient` / `.firstIngredient`、`recipeList.cancel` | 自制菜谱：新建菜谱 / 示例菜 / 添加食材 / 第一行食材、列表「取消」 |
| `batch.weight` / `batch.save`、`eat.progress` / `.grams` / `.finish` / `.record` | 菜谱编辑页：整锅熟重 / 保存；吃这一锅：进度条 / 吃了几克 / 全吃了 / 记录 |
| `restaurant.first`、`restaurantMenu.first`、`restaurantItem.servings` / `.record` / `.cancel`、`restaurantList.cancel` | 快餐店：第一家 / 第一个菜品 / 份数 / 记录 / 取消、列表「取消」 |
页面（`.tourScreen`）：`settings`、`foodSearch`、`foodAmount`、`labelScan`、`tourList`、`tourDemo`、`barcode`、`foodForm`、`myFoods`、`recipeList`、`batchEditor`、`foodPicker`、`eatBatch`、`restaurantList`、`restaurantMenu`、`restaurantItem`。
请求（`.onTourRequest`）：`profile.scroll.settings`、`diet.openSearch`、`diet.openLabelDemo`、`label.scroll.fat|energy|save`、`tour.openDemoSheet`、`diet.openBarcodeDemo|openRecipeDemo|openRestaurant|openMyFoodsDemo`、`barcode.showDemo`、`foodForm.scroll.usable|units`、`batch.scroll.weight`。
示例数据库：`TourDemo.store`（内存，`MyFoodsChapter.swift`）放示例菜谱和示例食物，页面里的删除 / 保存都有 `TutorialCenter.isActive` 保险。

## 调试

- `-debugScreen touroffer`：显示启动询问
- `-debugScreen tour -debugTourChapter <id> -debugTourStep N`：直接从某章第 N 步开始（配 `-startTab N`）
- `-resetTutorial YES`：回到从没看过；`-skipTutorial YES`（以及 `-seedDemo` / `-resetData`）：不询问
- `-tourDataProbe YES`：界面测试读各类记录条数
- `-tourPrompts YES`：界面测试里也弹「第一次用这里？」提示（配 `-resetTutorial YES`）
