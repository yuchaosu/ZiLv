---
title: 紫律 隐私政策 / ZiLv Privacy Policy
---

# 紫律 隐私政策

生效日期：2026 年 12 月（草稿）

紫律（以下称「本 App」）是一款饮食、训练和户外记录 App。本 App **没有服务器、没有账号体系**，不包含任何广告、统计分析、崩溃上报或其他第三方 SDK，也不跟踪你。本政策说明本 App 会接触哪些信息、存放在哪里，以及在什么情况下会发送到第三方服务。

## 1. 数据存放在你的设备上

- 你记录的饮食、训练、体重、围度、经期、训练计划、菜谱、户外路线与轨迹、体态照片、食物图片、轨迹分析视频，以及个人资料（性别、年龄、身高、体重、目标），都只保存在你的 iPhone（以及你使用的 Apple Watch）上的 App 沙盒内。
- 给食材 / 成品或内置食物设的图片只保存一张缩小后的小图（长边 400 像素），保存前去掉拍摄位置、时间、相机型号等全部元数据。
- 本 App 的开发者**无法访问**这些数据，也不会收到任何副本。
- 你自己在「AI 设置」中填写的大模型 API Key 保存在 iOS 钥匙串中，仅本机可用，不随 iCloud 同步，也不包含在备份文件中。
- iPhone 与 Apple Watch 之间通过 Apple 的 WatchConnectivity 直接传输训练计划、训练结果和户外记录。

## 2. Apple「健康」（HealthKit）

在你授权后，本 App：

- **读取**：步数、活动能量、心率、体重、身高、体脂率、去脂体重、步行 / 跑步 / 骑行 / 游泳距离、体能训练（含户外路线）、经期、点滴出血、基础体温和排卵测试结果。用途：计算每日热量收支和饮食目标、显示训练中的实时数据、导入以前的户外轨迹、预测生理周期。
- **写入**：你在本 App 中记录的体能训练（含户外 GPS 路线）、活动能量、距离、饮食热量与蛋白质 / 碳水 / 脂肪、体重和经期。

从「健康」读取的数据只在本机使用，**不会用于广告、营销或数据挖掘，也不会出售或提供给任何第三方**。唯一的例外是你主动使用可选的 AI 功能并明确同意后，其统计摘要中可能包含源自「健康」的汇总数字（见第 5 节）。你可以随时在 iPhone「设置 → 健康 → 数据访问与设备 → 紫律」中修改授权。

## 3. 设备权限及用途

| 权限 | 用途 |
|---|---|
| 相机 | 拍摄食物照片（识别饮食，或作为食材 / 成品的图片）、营养成分表、条码；录制训练视频以分析动作轨迹 |
| 照片 | 从相册选择食物照片、营养成分表照片或训练视频（使用系统选择器时只读取你选中的内容） |
| 麦克风 | 录制训练视频时同时录音（轨迹分析只使用画面） |
| 位置 | 户外模式记录轨迹、显示你在地图上的位置和路线进度、偏离路线提醒，并查询当地天气；锁屏时继续记录户外轨迹 |
| 运动与健身 | iPhone / Apple Watch 的气压计测量海拔变化和累计爬升；Apple Watch 的加速度计和陀螺仪测量手腕（杠铃）运动轨迹并自动记组；录制视频时用 iPhone 的陀螺仪 / 加速度计显示水平仪 |
| 通知 | 生理周期提醒、断食窗口和饮食模式提醒、户外超时提醒（全部在本机排定） |

未授权的功能会停用，其他功能照常使用。

## 4. 会联网的功能

除下列情况外，本 App 不发起任何网络请求。所有请求都从你的设备直接发往对应服务，不经过本 App 开发者的服务器（本 App 没有服务器）。和访问任何网站一样，这些服务能看到你的 IP 地址。

| 功能 | 发送的内容 | 接收方 |
|---|---|---|
| 条码查询 | 仅条码号 | Open Food Facts（world.openfoodfacts.org） |
| 户外天气 | 保留两位小数（约 1 公里精度）的大致坐标 | Open-Meteo（api.open-meteo.com） |
| 路线海拔补全（导入或规划的路线没有海拔时） | 路线上最多 300 个抽样点的坐标 | Open-Meteo |
| 户外地形图、下载沿线离线地图 | 地图图块请求（图块编号对应你正在查看的地图区域，或你下载的路线沿线区域） | OpenTopoMap（tile.opentopomap.org） |
| 标准 / 卫星 / 3D 地图、地点搜索、沿步道连线 | 地图区域、搜索关键词及附近区域、相邻途经点的坐标 | Apple 地图（MapKit） |
| 可选的 AI 功能 | 见第 5 节 | 你自己选择的 AI 服务商 |

这些第三方服务适用其各自的隐私政策。

## 5. 可选的 AI 功能（需要你自己的 API Key 和明确同意）

本 App 默认**不使用**任何 AI 服务。只有当你在「AI 设置」中填写了**你自己在某个 AI 服务商处申请的 API Key**，并且在第一次使用某项功能时，在同意页面上点了「同意并继续」后，才会把以下数据发送给**你选择的那一家**服务商：

| 功能 | 发送的内容 |
|---|---|
| 拍照识别菜品 | 你拍摄或选择的那张食物照片（缩小后的 JPEG）和你填写的补充说明 |
| 智能分析、用大模型优化建议 | 所选时段在本机算好的统计摘要：性别、年龄（或年龄段）、身高、体重与目标、目的、训练经验，训练次数 / 组数 / 容量与主要动作的估算力量趋势、有氧时长，日均热量与营养素及执行率，常吃食物和常做动作的名称，体重 / 体脂 / 围度趋势；智能分析还会发送本机保存的「教练记忆」，开启相关选项时包括经期阶段统计。部分数字可能源自「健康」。**不发送**姓名、照片、备注、具体日期或位置 |
| 动作 AI 分析 | 你输入的动作名称及已填写的动作要领和注意事项 |

可选的服务商包括 Kimi（月之暗面）、通义千问（阿里云）、DeepSeek、智谱 GLM、豆包（火山方舟）、OpenAI、Claude（Anthropic），或你自己填写地址的兼容接口。

- 同意页会说明发送什么、发给哪家服务商，以及数据到达后适用该服务商自己的隐私政策和服务条款（包括是否保存、保存多久、是否用于训练模型）。
- 同意按「服务商 + 数据类别」分别记录；更换服务商（或自定义接口地址）会再次询问。
- 你可以随时在「我的 → AI 设置 → 已同意的数据共享」中撤销。没有同意时，App 在发送请求的代码层直接拒绝，不会发出任何请求。
- 数据通过你自己的 API Key 直接发送给服务商，本 App 开发者无法看到这些数据，也无法看到 AI 的回答。

## 6. 我们不做的事

- 不收集、不上传、不出售你的个人数据；
- 没有账号、登录或注册；
- 没有广告，没有统计分析或崩溃上报 SDK；
- 不跟踪你，不与数据经纪商共享数据，不使用广告标识符（IDFA）。

## 7. 数据删除与备份

- 删除某条记录：在 App 内删除即可；本 App 写入「健康」的对应数据也会一并删除。
- 删除全部数据：删除本 App。iOS 会同时删除 App 沙盒内的全部数据；本 App 曾写入「健康」的数据可在「健康」App 中管理或删除。
- 备份：「我的 → 备份与导出」可由你自己生成备份文件（.zip，不加密）并选择保存位置；本 App 不会自动上传备份。
- 缓存：地图缓存和离线地图包可在「我的 → 设置 → 存储管理」中删除。

## 8. 儿童

本 App 不面向 13 岁以下儿童，也不会有意收集儿童的个人信息。

## 9. 本政策的变更

如本政策有更新，会在此页面发布新版本并更新生效日期。

## 10. 联系方式

如对本政策有任何疑问，请联系：[GitHub Issues](https://github.com/yuchaosu/ZiLv/issues)

---

# ZiLv Privacy Policy (English)

Effective: December 2026 (draft)

ZiLv ("the app") is a diet, training and outdoor logging app. The app has **no servers and no accounts**. It contains no advertising, analytics, crash-reporting or other third-party SDKs, and it does not track you.

## 1. Your data stays on your device

All records you create (meals, workouts, body weight and measurements, menstrual cycle, training plans, recipes, outdoor routes and tracks, body photos, lift-path videos) and your profile (sex, age, height, weight, goal) are stored only in the app's sandbox on your iPhone and Apple Watch. The developer cannot access this data and never receives a copy. AI API keys you enter are stored in the iOS Keychain (this device only, not synced, not included in backups). iPhone and Apple Watch exchange plans and workout results directly via Apple's WatchConnectivity.

## 2. Apple Health (HealthKit)

With your permission the app **reads** steps, active energy, heart rate, body mass, height, body-fat percentage, lean body mass, walking/running, cycling and swimming distance, workouts (including routes), menstrual flow, intermenstrual bleeding, basal body temperature and ovulation test results — to calculate your daily energy balance and targets, show live workout data, import past outdoor tracks and predict your cycle. It **writes** the workouts (including GPS routes), active energy, distance, dietary energy and macronutrients, body mass and menstrual data you log in the app.

HealthKit data is used on device only. It is never used for advertising, marketing or data mining, and never sold or given to third parties. The only exception is the optional AI feature described in section 5: if you explicitly consent, the statistical summary sent to the AI provider you chose may include aggregated figures derived from Health data. You can change Health permissions at any time in Settings → Health → Data Access & Devices → ZiLv.

## 3. Device permissions

Camera (photograph food, nutrition labels and barcodes; record training videos for lift-path analysis), Photos (pick food/label photos or training videos), Microphone (audio while recording training videos), Location (record outdoor tracks, show your position and route progress, off-route alerts, local weather; continue recording while locked), Motion & Fitness (barometer for elevation gain; Apple Watch accelerometer/gyroscope for wrist/bar path and automatic set detection; iPhone level indicator while recording), Notifications (cycle, fasting and diet-mode reminders, outdoor overdue reminder — all scheduled locally).

## 4. Network services

The app only connects to the network for the following. Requests go directly from your device to the service (the app has no server); like any website, these services can see your IP address.

- **Barcode lookup** — sends only the barcode number to Open Food Facts.
- **Outdoor weather** — sends coordinates rounded to two decimals (≈1 km) to Open-Meteo.
- **Route elevation** — for routes without elevation, sends up to 300 sampled route coordinates to Open-Meteo.
- **Topographic map and offline route maps** — map tile requests for the area you are viewing, or along a route when you download an offline map, sent to OpenTopoMap.
- **Apple Maps (MapKit)** — standard/satellite/3D maps, place search (search term and nearby area) and trail routing between adjacent waypoints.
- **Optional AI features** — see section 5.

## 5. Optional AI features (your own API key and explicit consent)

AI features are **off by default**. They only work after you enter **your own API key** for an AI provider in AI Settings, and only after you tap **"Agree and Continue"** on a consent screen the first time a feature would send data. Data is then sent directly to the **one provider you chose** (Kimi/Moonshot AI, Qwen/Alibaba Cloud, DeepSeek, Zhipu GLM, Doubao/Volcano Engine, OpenAI, Claude/Anthropic, or a compatible endpoint you configure):

- **Dish photo recognition** — the selected food photo (downscaled JPEG) and your optional note.
- **Smart analysis / suggestion refinement** — an on-device statistical summary for the selected period (sex, age or age range, height, weight and target, goal, training experience; workout counts, sets, volume and estimated strength trends, cardio time; average calories and macros and adherence; names of frequent foods and exercises; weight/body-fat/measurement trends; for smart analysis also the locally stored coach memory and, if you enable it, aggregated cycle-phase statistics). Some figures may derive from Health data. **No** names, photos, notes, specific dates or locations are sent.
- **Exercise AI analysis** — the exercise name and the cues/cautions text already filled in.

The consent screen explains what is sent, to which provider, and that the provider's own privacy policy and terms apply once data reaches it. Consent is stored per provider and per data category; switching provider (or custom endpoint) asks again. You can revoke consent at any time in My → AI Settings → Approved Data Sharing. Without consent, the app's networking layer refuses to send the request. The developer never sees the data or the AI responses.

## 6. What we do not do

No collection, upload or sale of personal data; no accounts; no ads; no analytics or crash-reporting SDKs; no tracking; no data brokers; no advertising identifier.

## 7. Deleting your data

Delete individual records in the app (Health samples written by the app are removed too). Deleting the app removes all of its data from your device; data previously written to Health can be managed in the Health app. Backups are only created when you choose to export one (unencrypted .zip saved where you choose). Map cache and offline map packs can be deleted in My → Cache management.

## 8. Children

The app is not directed to children under 13 and does not knowingly collect their personal information.

## 9. Changes

Updates to this policy will be posted on this page with a new effective date.

## 10. Contact

Questions about this policy: [GitHub Issues](https://github.com/yuchaosu/ZiLv/issues)
