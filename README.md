<div align="center">

<img src="docs/images/icon.png" width="112" alt="紫律图标">

# 紫律

**你的自律我来记录，你的每一天我都在意**

个人自用的 iOS 饮食 + 训练 + 户外记录 App，附带 Apple Watch 训练和户外模式。所有记录只保存在手机上。

[![Tests](https://github.com/yuchaosu/ZiLv/actions/workflows/tests.yml/badge.svg)](https://github.com/yuchaosu/ZiLv/actions/workflows/tests.yml)
[![Release](https://img.shields.io/github/v/release/yuchaosu/ZiLv?color=7354E8&label=release)](https://github.com/yuchaosu/ZiLv/releases)
[![iOS](https://img.shields.io/badge/iOS-18%2B-7354E8?logo=apple)](https://developer.apple.com/ios/)
[![watchOS](https://img.shields.io/badge/watchOS-11%2B-7354E8?logo=apple)](https://developer.apple.com/watchos/)
[![Swift](https://img.shields.io/badge/Swift-SwiftUI%20%2B%20SwiftData-F05138?logo=swift&logoColor=white)](https://developer.apple.com/xcode/swiftui/)
[![Privacy](https://img.shields.io/badge/data-on--device%20only-34C759)](SECURITY.md)
[![License](https://img.shields.io/badge/license-All%20rights%20reserved-red)](LICENSE)

[功能一览](#功能一览) · [截图](#截图) · [使用说明书](docs/USER_GUIDE.md) · [隐私](#隐私) · [信息使用说明](SECURITY.md) · [开发](#开发)

</div>

<p align="center"><img src="docs/images/hero.png" alt="紫律：iPhone 与 Apple Watch 界面"></p>

## 功能一览

<table>
<tr>
<td width="50%" valign="top">

**🥗 食材粒度的饮食记录**<br>
鸡蛋·水煮 3 颗、鸡腿·去皮·熟 1 个、米饭·生米 100 g——生熟、带皮去皮、煎炒煮分开计算；内置约 180 种常见食物和家常菜，加上《中国食物成分表》第 6 版的全部条目，共 1,600 多种（谷薯、豆、蔬菜、菌藻、水果、坚果、肉、蛋奶、水产、油脂…），按类别浏览。记录后可以只改份量和时间，食材点进菜里改。

</td>
<td width="50%" valign="top">

**🍳 自制菜谱按「一锅」记**<br>
选菜即带出上次每种食材的克重，按这次实际称的改；整锅按熟重计，不分「份」，每顿记吃了多少克，剩多少克一目了然；之前每一锅都保留。

</td>
</tr>
<tr>
<td valign="top">

**🏷️ 成分表与条码，中美两套标准**<br>
拍营养成分表在本机识别（中国 GB 28050 / 美国 FDA / 台湾繁体），按关键词提取，表格式、文字式、罐身曲面错行都能读；结果按标签原样（每份）显示，方便核对。扫条码查 Open Food Facts。

</td>
<td valign="top">

**🍔 快餐官方营养数据**<br>
McDonald's、Popeyes、Five Guys、Raising Cane's 共 515 个菜品，按份量点选即可记录。

</td>
</tr>
<tr>
<td valign="top">

**🏋️ 训练模式 + 约 140 个动作**<br>
自动带出上次的重量、次数和组数；递增组、递减组、力竭递减、休息暂停、超级组按历史预测每组重量；一键改剩余组；公斤 / 磅可切换。有氧时长、距离单位可选，每组可正计时或倒计时。训练页只放开始训练、随时练、本周汇总和记录；动作库、动作组、个人纪录、部位统计、户外、轨迹分析都在「训练工具」里。

</td>
<td valign="top">

**⌚ Apple Watch 训练，两边实时同步**<br>
手机或手表任一侧开始，另一侧自动进入同一场训练；完成一组、休息、换动作、调顺序马上同步。表冠调休息（±5 秒）和重量，右上角实时心率。

</td>
</tr>
<tr>
<td valign="top">

**📅 日历圆环与总结**<br>
日 / 周 / 月 / 年视图，外圈是运动、内部饼图是饮食（可超过 100%）；对比上一周期，给出下一阶段建议。6 套配色可选。

</td>
<td valign="top">

**📋 训练计划：自动生成或自定义**<br>
按目的、经验、每周天数生成一周计划；每一天、每个动作都可以自己改，改完同步到手表。

</td>
</tr>
<tr>
<td valign="top">

**📈 杠铃轨迹分析**<br>
在本机逐帧跟踪训练视频，输出轨迹、自动计次、平均与峰值速度。训练中，杠铃 / 史密斯 / 哑铃 / 壶铃动作下有「录制轨迹」开关：默认不录（只用手表加速度计），打开进入拍摄页（预填动作和器械，不自动开相机），结果挂在这次训练的这个动作下。

</td>
<td valign="top">

**🌸 经期与阶段预测**<br>
预测各阶段并给出训练与饮食建议；经期前两天提醒带卫生巾 / 棉条，经期结束、易孕期开始和结束也会提醒，四个提醒各自开关。

</td>
</tr>
<tr>
<td valign="top">

**❤️ 与 Apple「健康」自动同步**<br>
双向同步训练、能量、饮食、体重、体脂率（体脂秤）、经期；也可以手动「立即同步」。

</td>
<td valign="top">

**✨ 可选的大模型**<br>
菜品拍照识别、「用大模型优化建议」；可选 Kimi、通义千问、DeepSeek、智谱、豆包、OpenAI、Claude 或自定义接口。默认关闭，自己填 Key。

</td>
</tr>
<tr>
<td valign="top">

**📊 力量增长建议与训练分析**<br>
同一重量做稳后，按减脂 / 增肌 / 减脂增肌 / 维持给出加重、加次数或加组建议（只是建议）；每周各部位组数、个人纪录墙、减量周、余力（RIR）。

</td>
<td valign="top">

**⚖️ 体重趋势与身体数据**<br>
每餐蛋白质目标与提醒；体重趋势线，按实测体重变化校准每日消耗；围度与体态照片。

</td>
</tr>
<tr>
<td valign="top">

**🔔 锁屏实时活动与表盘**<br>
训练进行中在锁屏和灵动岛显示当前动作、组数和休息倒计时；手表表盘复杂功能显示今天还可以吃多少。

</td>
<td valign="top">

**💾 备份与导出**<br>
一键把全部数据和体态照片打包成一个文件，可从备份恢复；训练和饮食可导出为 CSV。

</td>
</tr>
<tr>
<td valign="top">

**🏔️ 户外模式：地图、路线、海拔、天气**<br>
默认等高线地形图，另有标准、卫星、3D 地形；提前规划路线（地图点选、搜索地标或输入 GPS 坐标，自动换算高德 / 百度坐标），单程 / 往返 / 环线，显示完成进度、剩余距离、预计到达、海拔剖面和体感温度；偏离路线和折返时提醒，显示卫星定位信号。

</td>
<td valign="top">

**🧭 路线导入、离线地图与安全**<br>
导入 AllTrails、Strava、两步路、六只脚、Garmin 等导出的 GPX / KML / KMZ / TCX / GeoJSON，或从「健康」导入以前的轨迹；按个人配速预测用时；离线地图包；出发报备由你自己选择发给谁，超时提醒。手表可独立记录，也与 iPhone 实时同步。

</td>
</tr>
<tr>
<td valign="top">

**🧪 营养素与血糖负荷**<br>
膳食纤维、钠、钾、钙、铁、维生素等 16 项对照每日参考值（中国 DRIs 2023 / 美国 DRI）；主食水果标 GI，计算每份和全天血糖负荷。数据以《中国食物成分表》为主、USDA 补充。

</td>
<td valign="top">

**🚶 活动能量分来源**<br>
「健康」活动能量里，本 App 和其他设备记录的训练不重复计算；步行等日常活动超出你设定活动量的部分，计入当天可吃的预算。

</td>
</tr>
</table>

## 截图

### 首页与日历

首页圆环：紫色是饮食目标以内已吃的，浅橙色是运动换来的额外额度，深橙色是已经用掉的运动额度，超出预算时红色绕第二圈。

| 首页 | 日历 · 周 | 日历 · 月 | 日历 · 年 |
|:-:|:-:|:-:|:-:|
| <img src="docs/screenshots/01-home.png" width="200"> | <img src="docs/screenshots/02-calendar-week.png" width="200"> | <img src="docs/screenshots/03-calendar-month.png" width="200"> | <img src="docs/screenshots/04-calendar-year.png" width="200"> |
| **饮食分析** | **日视图** | **圆环配色** | **活动能量分来源** |
| <img src="docs/screenshots/05-calendar-diet.png" width="200"> | <img src="docs/screenshots/06-calendar-day.png" width="200"> | <img src="docs/screenshots/20-palette.png" width="200"> | <img src="docs/screenshots/29-home-activity.png" width="200"> |

### 饮食

| 饮食记录 | 新做一锅 | 选择状态 | 成分表分析 | 快餐店 |
|:-:|:-:|:-:|:-:|:-:|
| <img src="docs/screenshots/07-diet.png" width="160"> | <img src="docs/screenshots/08-recipe.png" width="160"> | <img src="docs/screenshots/09-food-variant.png" width="160"> | <img src="docs/screenshots/10-label.png" width="160"> | <img src="docs/screenshots/16-restaurant.png" width="160"> |
| **营养素** | **按标签每份录入** | **整锅熟重** | **吃这一锅（按克）** | |
| <img src="docs/screenshots/30-diet-nutrients.png" width="160"> | <img src="docs/screenshots/32-label-serving.png" width="160"> | <img src="docs/screenshots/34-recipe-weight.png" width="160"> | <img src="docs/screenshots/35-eat-batch.png" width="160"> | |

### 训练

| 运动 | 训练模式 | 动作详情 | 训练计划 |
|:-:|:-:|:-:|:-:|
| <img src="docs/screenshots/11-workout.png" width="200"> | <img src="docs/screenshots/12-session.png" width="200"> | <img src="docs/screenshots/13-exercise-detail.png" width="200"> | <img src="docs/screenshots/14-plan.png" width="200"> |
| **训练分析** | **有氧单位与计时** | | |
| <img src="docs/screenshots/26-training-insights.png" width="200"> | <img src="docs/screenshots/31-cardio-timer.png" width="200"> | | |

### 户外

| 户外首页 | 路线详情 | 规划路线 | 记录中 | 缓存管理 |
|:-:|:-:|:-:|:-:|:-:|
| <img src="docs/screenshots/21-outdoor.png" width="160"> | <img src="docs/screenshots/22-outdoor-route.png" width="160"> | <img src="docs/screenshots/23-outdoor-planner.png" width="160"> | <img src="docs/screenshots/24-outdoor-session.png" width="160"> | <img src="docs/screenshots/25-cache.png" width="160"> |

| 输入坐标 | 手表户外记录 | 手表同步 iPhone 的户外记录 |
|:-:|:-:|:-:|
| <img src="docs/screenshots/33-waypoint-coordinate.png" width="200"> | <img src="docs/screenshots/27-watch-outdoor.png" width="200"> | <img src="docs/screenshots/28-watch-outdoor-mirror.png" width="200"> |

地图图块来自 [OpenTopoMap](https://opentopomap.org)（CC-BY-SA），数据 © OpenStreetMap 贡献者。「记录中」截图使用模拟定位，配速不代表真实行走。

### Apple Watch 与经期

| 本周计划 | 逐组记录 | 组间休息 | 经期 |
|:-:|:-:|:-:|:-:|
| <img src="docs/screenshots/17-watch-plan.png" width="200"> | <img src="docs/screenshots/18-watch-training.png" width="200"> | <img src="docs/screenshots/19-watch-rest.png" width="200"> | <img src="docs/screenshots/15-cycle.png" width="200"> |

> 截图使用演示数据，在 iPhone 17 与 Apple Watch Ultra 模拟器上生成。快餐菜品显示内置的开放许可通用配图（不是餐厅实物照片）。部分截图摄于旧版本，可能仍显示已移除的餐厅图片。

## 隐私

所有记录都保存在手机上，**没有服务器、没有账号、没有统计分析或广告 SDK**。只有你主动使用以下功能时才会联网：

| 功能 | 发送的内容 | 发送给 |
|---|---|---|
| 菜品拍照识别（可选） | 照片和补充说明 | 你在「AI 设置」中选择的大模型服务商（第一次发送前需同意） |
| 智能分析、用大模型优化建议（可选，默认关闭） | 该时段的统计摘要（不含姓名、照片、备注和位置） | 同上 |
| 动作 AI 分析（可选） | 动作名称和已填的说明 | 同上 |
| 条码查询 | 条码号 | Open Food Facts |
| 户外地形图 | 地图图块请求（图块编号对应你在看的区域） | OpenTopoMap；标准 / 卫星地图由 Apple 地图提供 |
| 户外天气 | 约 1 公里精度的坐标（保留两位小数） | Open-Meteo |
| 路线海拔补全 | 路线上抽样点的坐标（路线文件没有海拔时） | Open-Meteo |
| 规划路线搜索地标 | 搜索关键词和大致区域 | Apple 地图 |
| 规划路线沿步道连线 | 相邻两个途经点的坐标 | Apple 地图 |

完整说明（存储位置、权限用途、与「健康」和 Apple Watch 之间的数据）见 **[信息使用说明](SECURITY.md)** 和 **[隐私政策](docs/privacy-policy.md)**。

<details>
<summary><b>计算方法</b></summary>

| 项目 | 方法 |
|---|---|
| 基础代谢 BMR | Mifflin-St Jeor 公式；已知体脂率时参考 Katch-McArdle |
| 日常消耗（不含运动） | BMR × 活动系数（1.2–1.6）；运动另外累加，避免重复计算 |
| 运动消耗 | MET × (个人 BMR / 24) × 小时；MET 取自 Compendium of Physical Activities；跑步、步行用 ACSM 方程按速度计算 |
| 实时记录 | iPhone 或 Apple Watch 记录了消耗（基于心率）时优先使用设备数值 |
| 饮食目标 | 减脂 −500 千卡（不低于 BMR，且男性 ≥ 1500、女性 ≥ 1200）、增肌 +300、耐力 +100；蛋白质 1.4–1.8 g/kg，脂肪供能 22–27%，其余为碳水 |
| 饮食判断 | 摄入 >110% 偏多、<90% 偏少；供能比按中国膳食营养素参考摄入量或美国膳食指南（DGA）；美国标签按 FDA %DV（≤5% 低、≥20% 高） |
| 1RM | Epley：重量 × (1 + 次数 / 30) |
| 心率区间 | Tanaka：最大心率 = 208 − 0.7 × 年龄 |
| 减重周数 | 体重差 × 7700 千卡/kg ÷ 每周热量缺口 |
| 周期预测 | 最近最多 6 个周期的平均值（排除 21–45 天以外）；排卵日 = 下次月经前 14 天 |
| 力量增长建议 | 渐进超负荷（ACSM 2009）与「2-for-2」：连续两次训练做满目标次数上限才加重，上肢约 2.5%、下肢约 5%；同一重量先加次数再加重量；增肌停滞时可加 1 组（每部位每周 10–20 组，Schoenfeld）；减脂期不加组，力量连续下滑时减量；维持期只小幅加重（Spiering 2021） |
| 训练方式的重量预测 | 由历史最好成绩估算 1RM（Epley），目标重量 = 1RM ÷ (1 + 次数 / 30) × 0.95，按器械最小增量取整 |
| 体重趋势 | 指数加权移动平均（α = 0.1），减少每天喝水、饮食造成的波动 |
| 实测消耗校准 | 日均摄入 − 趋势体重变化 × 7700 ÷ 天数 − 运动消耗；开启后替代公式估算的日常消耗 |
| 每餐蛋白质 | 0.4 g/kg 体重 |
| 自制菜谱 | 一顿 = 整锅营养 × 吃的克数 ÷ 整锅熟重；没称熟重时整锅按生食材合计 |
| 户外预计用时 | 默认：距离 ÷ 4.5 km/h + 爬升每 600 米加 1 小时 + 下降每 1000 米加 0.5 小时；有 3 次以上户外记录后，用最小二乘拟合你自己的平路速度和爬升速度 |
| 路线进度 | 把当前位置投影到路线上（优先向前匹配，往返路线的折返段不会混淆），按路线距离计算完成比例 |
| 日常活动加成 | 「健康」活动能量按来源拆分：与训练记录时间重叠的、本 App 写入的不重复计；加成 = max(0, 日常活动 − (活动系数 − 1) × BMR)；开启实测校准时不加成 |
| 营养素参考值 | 中国居民膳食营养素参考摄入量（2023）或美国 DRI，按性别、年龄、热量目标；钠、糖、饱和脂肪、胆固醇为上限 |
| 血糖负荷 | GL = GI × 可利用碳水（碳水 − 膳食纤维）÷ 100；单份 ≤10 低、≥20 高；全天 <80 低、>120 高 |

</details>

## 开发

<details>
<summary><b>构建与运行</b></summary>

| 项目 | 说明 |
|---|---|
| 开发工具 | Xcode 27.2 |
| 最低系统 | iOS 18.0（iPhone）、watchOS 11.0 |
| 技术栈 | SwiftUI · SwiftData · Swift Charts · HealthKit · WatchConnectivity · ActivityKit · WidgetKit · CoreLocation · MapKit · CoreMotion · Vision · VisionKit · AVFoundation |
| 工程生成 | [XcodeGen](https://github.com/yonaskolb/XcodeGen)，配置在 `project.yml`；`ZiLv.xcodeproj` 不在仓库中 |
| 第三方依赖 | 无 |

```bash
brew install xcodegen      # 仅首次
xcodegen generate          # 生成 ZiLv.xcodeproj（修改 project.yml 或增删源文件后也要重新运行）
open ZiLv.xcodeproj
```

- **真机**：在 ZiLv、ZiLvWatch、ZiLvWidgets、ZiLvWatchWidgets 四个 target 的 Signing & Capabilities 中选择你的 Team（实时活动和表盘使用 App Group `group.com.ycsu.ZiLv`），连上 iPhone 后按 ⌘R，手表 App 会一起安装。免费 Apple ID 签名 7 天后需要重新安装。
- **不用 Xcode**：[Releases](https://github.com/yuchaosu/ZiLv/releases) 中有未签名的 IPA，可用 AltStore、Sideloadly 等工具以自己的 Apple ID 重新签名后安装。
- **模拟器**：选 iPhone 模拟器按 ⌘R；「健康」和实时扫码需要真机。户外记录可在模拟器的 Features → Location 中模拟移动。

</details>

<details>
<summary><b>测试</b></summary>

每次推送到 `main` 和每个 Pull Request，[GitHub Actions](.github/workflows/tests.yml) 都会先用 XcodeGen 生成工程，再在 iPhone 18 Pro 模拟器（iOS 27.2）上运行全部测试。本地运行：

```bash
xcodebuild test -project ZiLv.xcodeproj -scheme ZiLv \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

共 218 个单元测试和 9 个界面测试，覆盖：

- 热量计算、食材状态与单位换算、快餐数据完整性、食物配图与许可信息；
- 营养成分表解析（中、美、台湾繁体；表格式、文字式、按列读出、罐身错行），用 Apple Vision 识别渲染出的标签图片（含倾斜、噪点和 10 个随机种子的鲁棒性测试），以及真实标签照片识别出的文字；
- 营养素表与 GI（每个食物状态都有数据、GI 对应库内食物、GL 计算）、活动能量按来源拆分与加成、计时单位换算与正 / 倒计时、锁屏实时活动结束；
- 条码数据解析（联网查询测试默认跳过，`TEST_RUNNER_OFF_LIVE=1` 时运行）；
- 发送数据给大模型服务商前的同意（按服务商和数据类别，未同意时不发请求）、大模型请求构造与响应解析（Kimi 及其他服务商）、思考强度参数、建议优化发送的数据、拍照识别结果映射（含不重复计油）；
- 训练容量与 1RM、训练计划生成与编辑、手表同步载荷与去重；
- 杠铃轨迹指标与合成视频端到端跟踪、周期预测与四个经期提醒、人体图渲染、「健康」同步结果；
- 公斤 / 磅换算与取整、训练方式的每组重量、力量增长建议、每周训练量、个人纪录、减量周、体重趋势与实测消耗、每餐蛋白质；
- 手机与手表实时同步的指令（完成组、调顺序、换动作、改剩余组）、备份打包与损坏检测、表盘数据；
- 户外：GPX / KML / KMZ / TCX / GeoJSON 解析、距离与爬升、路线进度（含往返折返）、偏离判断、预计用时与个人配速拟合、图块编号、离线地图包与过期清理、出发报备文字；
- 压力测试（大量数据、极端输入）；界面测试走完首页、日历、饮食、训练、计划编辑、菜谱和「我的」，并包括 400 步随机操作不闪退。

界面测试：`xcodebuild test -project ZiLv.xcodeproj -scheme ZiLvUITests -destination ...`，每个测试都从空数据开始（`-resetData`）。

</details>

<details>
<summary><b>调试用启动参数（仅 Debug 构建）</b></summary>

在 Scheme → Run → Arguments 中添加：

| 参数 | 作用 |
|---|---|
| `-seedDemo YES` | 数据库为空时生成约 14 个月的演示数据（不写入「健康」） |
| `-startTab N` | 启动后打开第 N 个标签（0 首页、1 日历、2 饮食、3 训练、4 我的）；`-training_segment 0\|1` 训练页显示记录或计划 |
| `-calendarKind day\|week\|month\|year`、`-calendarScrollTo exercise\|diet` | 日历默认视图与滚动位置 |
| `-debugScreen …` | 直接打开某个界面（`-debugScrollTo weight`、`-debugEatGrams N` 用于菜谱截图）（户外另有 `waypoint`，可配合 `-waypoint_add_tab 1 -debugCoordinate "…"`）：`session` `library` `recipe` `food` `label` `cycle` `restaurant` `credits` `palette` `planday` `profile` `aisettings` `exerciseedit` `outdoor` `route` `planner` `outdoorsession` `cache` `watchlive` |
| `-outdoorAutoStart YES` | 配合 `-debugScreen outdoorsession`，打开即开始户外记录 |
| `-resetData YES` | 启动时清空本地数据库（界面测试用） |
| `-watchLiveDemo YES` | 模拟一场手表正在进行的训练，查看 iPhone 上的实时同步界面 |
| `-debugRestaurant mcdonalds\|popeyes\|fiveguys\|canes` | 配合 `-debugScreen restaurant` 选择餐厅 |
| `-skipHealthAuth YES` | 跳过「健康」授权弹窗（iPhone 和手表） |
| `-sampleCardioFirst YES` | 配合 `-debugScreen session`：示例训练把椭圆机、划船机放在最前面 |
| `-screenshotMode YES` | 截图用：隐藏调试关闭按钮 |
| `-kimiSelfTest YES`（`-kimiSelfTestQuick YES`） | 用钥匙串中的 Key 真实调用 Kimi，结果和 token 用量写入系统日志 |
| `-autoWatchSync YES` | 出现「手表有未同步训练」提示时自动点「立即同步」 |
| 手表：`-watchSamplePlan YES`、`-watchScreen training\|rest\|summary` | 示例计划、直达训练 / 组间休息 / 总结界面 |
| 手表：`-watchSendTest YES`、`-watchHoldOutbox YES` | 生成一条训练发回 iPhone；不自动发送（模拟只在手表上） |

README 截图与展示图由 `tools/readme_images.py` 生成，App 图标由 `tools/make_icon.py` 生成。

</details>

<details>
<summary><b>目录结构</b></summary>

```
ZiLv/
├── App/            入口、标签页、调试界面直达
├── Models/         SwiftData 模型：个人资料、饮食、运动、训练、菜谱、自建食物和动作
├── Data/           内置数据：食物库、营养素表、GI、动作库、动作指导、快餐官方数据、食物配图
├── Services/       热量与统计、训练计划、成分表解析、条码、HealthKit、手表同步、大模型、训练建议与分析、备份、户外（地图、天气、海拔、记录、导入）
├── Views/          首页 / 日历 / 饮食 / 运动 / 计划 / 户外 / 我的
└── Features/
    ├── BarPath/    杠铃轨迹：跟踪、指标计算、界面
    └── Cycle/      经期记录与周期预测
ZiLvWatch/          Apple Watch 训练模式 App
Widgets/            锁屏 / 灵动岛实时活动
WatchWidgets/       手表表盘复杂功能
Shared/             iPhone 与手表共用的同步数据结构、单位、训练方式、户外路线计算
ZiLvTests/          单元测试与渲染测试
ZiLvUITests/        界面测试
docs/               使用说明书、截图、展示图
tools/              App 图标与 README 图片生成脚本；nutrition/ 营养素表生成脚本与数据核对报告
project.yml         XcodeGen 工程配置（权限说明、HealthKit 能力等）
```

</details>

## 许可证

版权所有，保留所有权利（见 [LICENSE](LICENSE)）：代码仅供查看，未经书面许可不得复制、修改、分发或商用。营养素数据来自《中国食物成分表》标准版第 6 版（经 [Sanotsu/china-food-composition-data](https://github.com/Sanotsu/china-food-composition-data) 整理）与 USDA FoodData Central（公有领域）；内置食物配图来自 Wikimedia Commons（CC0 / 公有领域 / CC BY / CC BY-SA，作者与许可见 App 内「数据与图片来源」）；快餐营养数据来自各餐厅官网，版权归各餐厅所有。
