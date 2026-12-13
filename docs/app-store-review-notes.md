# App Review Notes (draft)

Paste into App Store Connect → App Review Information → Notes. Distribution: **Unlisted**.

---

Thank you for reviewing ZiLv (紫律). The app's interface is in Simplified Chinese; this note gives the English names of the screens.

**No login required.** The app has no accounts and no server. All data is stored on the device. There is nothing to sign in to and no demo account is needed.

**Getting started**
1. On first launch, fill in the short profile (sex, age, height, weight, goal) and tap the bottom button to finish. It is used only to calculate daily calorie targets on the device.
2. The app asks for Apple Health permission (see below). You may allow or deny; the app works either way (Health sync is simply unavailable when denied).
3. Tabs: 首页 Home · 日历 Calendar · 饮食 Diet · 训练 Training · 我的 Profile.

**Trying the main features (no AI key needed)**
- Diet: 饮食 → "+" → search the built-in food database (e.g. 鸡蛋 egg, 米饭 rice), scan a barcode (Open Food Facts lookup), photograph a nutrition label (on-device text recognition), or 快餐店 Restaurants (bundled nutrition data with source and date shown at the bottom of each menu; dishes show generic, openly licensed illustrations — not restaurant photos).
- Training: 训练 → 计划 Plan → 生成计划 Generate plan, then start a session and log sets.
- Diet modes: 我的 → 饮食模式 Diet modes. Each mode has an info page with evidence and the notice "仅供参考，不构成医疗建议" (for reference only, not medical advice). The very-low-calorie mode (液断/VLCD) requires reading a full warning page, confirming medical supervision, and shows stop symptoms; it is intended only under a doctor's supervision.
- Outdoor: 训练 → 记录 Records → 户外 Outdoor → plan a route on the map or import a GPX file, then start recording. In the Simulator, use Features → Location → City Run/Freeway Drive. Topographic tiles come from OpenTopoMap (attribution shown on the map); a route can optionally be saved for offline viewing from its detail page.
- Menstrual cycle (shown for female profiles): 我的 → 经期功能 Cycle. Predictions are labeled as estimates for reference only and not for contraception.

**AI features are optional and use the user's own API key**
- Dish photo recognition, Smart analysis (智能分析), suggestion refinement and exercise AI analysis are hidden or disabled until the user enters **their own** API key for an AI provider in 我的 → AI 设置 (AI Settings). The app is fully functional without any key, and we do not provide one.
- Before the first time any feature would send data to an AI provider, the app shows a consent screen (发送数据给 AI 服务商) stating exactly what is sent (e.g. the food photo, or an aggregated statistics summary without names, photos, notes or locations), which provider receives it, and that the provider's own privacy policy applies. Buttons: 同意并继续 (Agree and Continue) / 取消 (Cancel).
- Consent is stored per provider and per data category; switching provider asks again. Users can revoke consent in AI Settings → 已同意的数据共享 (Approved data sharing). Without consent, the networking layer refuses to send any request (enforced in code, not just in the UI).
- If you would like to see the consent flow, you can enter any API key for a provider (an invalid key is fine) and tap 饮食 → "+" → 拍照识别 (photo recognition), choose a photo and tap 开始识别. The consent screen appears before any request is made. With an invalid key the request then simply fails with an error.

**HealthKit usage**
- Reads: steps, active energy, heart rate, body mass, height, body-fat %, lean body mass, walking/running/cycling/swimming distance, workouts and workout routes, menstrual flow and related cycle data — to compute the daily energy balance and targets, show live workout data, import past outdoor tracks and predict the menstrual cycle.
- Writes: workouts logged in the app (with GPS routes for outdoor workouts), active energy, distance, dietary energy and macronutrients, body mass and menstrual flow.
- Health data stays on the device and is never used for advertising or shared with third parties. The only way any Health-derived figure leaves the device is inside the aggregated statistics summary of the optional AI features, and only after the user's explicit consent described above.

**Apple Watch app**
- The watch app installs automatically with the iPhone app (or via the Watch app on iPhone → Available Apps → 紫律 → Install).
- On iPhone, generate a training plan (训练 → 计划 → 生成计划); it syncs to the watch. On the watch, open 紫律, pick today's workout and log sets; heart rate is shown from the workout session. Wrist motion (accelerometer/gyroscope) estimates bar path and can detect sets automatically.
- Outdoor on the watch: on iPhone open a route → 发送到手表 (Send to Watch), then start it on the watch; or start a free outdoor workout directly on the watch. The watch shows the route line on Apple Maps with your track; results sync back to the iPhone and are saved to Health.

**Network use summary**: Open Food Facts (barcode only), Open-Meteo (rounded coordinates for weather; sampled route coordinates for elevation), OpenTopoMap tiles (viewing, and optional offline download along a route), Apple MapKit, and — only with the user's own key and consent — the AI provider the user selected. No analytics, ads, tracking or third-party SDKs.

**Encryption**: the app uses only HTTPS and standard OS cryptography (ITSAppUsesNonExemptEncryption = NO).

Privacy policy: `<隐私政策 URL>` · Contact: `<联系邮箱>`
