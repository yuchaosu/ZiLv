import SwiftUI
import AVFoundation
import CoreLocation
import CoreMotion
import Photos
import UserNotifications

/// 关于：版本号、数据与图片来源、权限
struct AboutView: View {
    @Environment(\.openURL) private var openURL
    @State private var notificationStatus: UNAuthorizationStatus?
    @State private var refresh = 0

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "—"
        return short
    }

    var body: some View {
        ScrollViewReader { proxy in
        List {
            Section {
                VStack(spacing: 6) {
                    Text("紫律").font(.title2.bold()).foregroundStyle(.tint)
                    VStack(spacing: 2) {
                        Text("献给紫涵")
                            .font(.subheadline.weight(.medium))
                        Text("紫涵所想即所得")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 2)
                    Text("饮食 · 训练 · 户外").font(.caption).foregroundStyle(.tertiary)
                        .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                // 分隔线画满整行（内容居中时系统默认从文字左缘开始画）
                .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                LabeledContent("版本", value: Self.version)
                    .tourAnchor("about.version")
                NavigationLink { CopyrightView() } label: {
                    LabeledContent("版权", value: CopyrightView.line)
                }
                .tourAnchor("about.copyright")
                LabeledContent("数据存储", value: "只在本机")
            }

            Section {
                NavigationLink("营养数据与食物配图") { ImageCreditsView() }
                    .tourAnchor("about.sources")
                    .id("about.sources")
                source("动作库与动作说明", "动作名称和分类参考了常见训练叫法；动作要点、注意事项为本 App 自己编写，不含第三方配图。")
                source("轨迹分析 · 人体重心", "身体各节段质量与重心位置采用 de Leva (1996) 对 Zatsiorsky-Seluyanov 人体惯性参数的修正值。")
                source("快餐菜单", "营养数据来自各餐厅官网公开的营养信息（每家菜单页底部注明来源与获取日期），版权归各餐厅所有。菜品配图为内置的通用开放许可图片，不是餐厅实物照片。")
                source("条码查询", "Open Food Facts（ODbL 开放数据库许可）：营养成分、配料表和添加剂编号。只在扫条码或查询条码时发送条码号；包装上拍的配料表优先。",
                       link: "https://world.openfoodfacts.org")
                source("营养成分表与配料表识别", "用 iPhone 本机的文字识别（Apple Vision），照片不上传、不使用 AI。只印了百分比的微量营养素按标签本身的格式换算：中国 \(ChinaNRV.fullName)的营养素参考值（NRV）、美国食品药品监督管理局（FDA, U.S. Food and Drug Administration）的每日参考值（Daily Value）、欧盟食品信息法规（Regulation (EU) No 1169/2011 on the provision of food information to consumers）附录 XIII 的参考摄入量（Reference Intakes）。")
                source("营养标准", "全 App 统一按设置里选的一种标准。\(HealthStandard.allCases.map(\.fullTitle).joined(separator: "。"))。")
                source("每日营养素参考摄入量", "中国：《中国居民膳食营养素参考摄入量（2023 版）》。美国：膳食营养素参考摄入量（Dietary Reference Intakes, DRI）。欧盟：欧洲食品安全局膳食参考值（EFSA Dietary Reference Values）。")
                source("成分健康度", "按上面的营养标准判断。另参考 NOVA 加工分类、WHO 游离糖与非糖甜味剂指南、国际癌症研究机构（IARC）分类、JECFA 与欧洲食品安全局（EFSA）评估。全部在本机按规则计算。")
                source("天气与海拔", "Open-Meteo（CC BY 4.0）。只在户外模式查询时发送大致位置。",
                       link: "https://open-meteo.com")
                source("离线地形图", "OpenTopoMap（CC BY-SA），地图数据 © OpenStreetMap 贡献者。",
                       link: "https://opentopomap.org")
                source("实时地图", "Apple 地图（MapKit）。")
                source("AI 功能（可选）", "默认不使用。只有在「AI 设置」里填了你自己的 API 密钥，并在第一次使用时同意后，才会把对应数据（拍照识别：照片；智能分析 / 建议优化：统计摘要；动作分析：动作名称）发送给你选择的服务商，适用该服务商的隐私政策。可在「AI 设置 → 已同意的数据共享」里撤销。")
            } header: {
                Text("数据与图片来源")
            }

            Section {
                permission("相机", "camera", camera, "拍食物、营养成分表、配料表、条码，或录训练视频分析动作轨迹。")
                permission("麦克风", "mic", microphone, "录训练视频时同时录音；轨迹分析只用画面。")
                permission("照片", "photo.on.rectangle", photos, "从相册选食物照片、营养成分表、配料表或训练视频。使用系统选择器时，只读取你选中的那几张。")
                permission("位置", "location", location, "户外模式记录轨迹、显示位置和路线进度、查询当地天气（只发送大致位置）。轨迹只保存在本机。")
                permission("运动与健身", "figure.walk.motion", motion, "用气压计测户外海拔变化和累计爬升；录轨迹分析视频时用陀螺仪 / 加速度计显示水平仪。")
                permission("通知", "bell", notifications, "生理周期提醒、断食窗口和饮食模式提醒。")
                permission("健康", "heart", nil, "读取步数、活动能量、心率、体重、身高、体能训练、运动距离（用来自动填写跑步、骑行等的距离）和经期；写入你记录的运动、饮食、体重和经期。具体读写哪些项目在「健康」App →「共享」→「App」→「紫律」里查看和修改。")
                Button("打开系统设置修改权限") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            } header: {
                Text("iPhone 权限")
            } footer: {
                Text("没有授权的功能会停用，其他功能照常使用。")
            }

            Section {
                watchPermission("健康", "heart", "读取训练中的心率和活动能量；把手表上完成的力量训练和户外运动（含路线）存入「健康」。")
                watchPermission("位置", "location", "户外运动记录轨迹、显示地图和路线进度、偏离路线提醒。")
                watchPermission("运动与健身", "figure.walk.motion", "加速度计和陀螺仪测量手腕（杠铃）轨迹与速度、自动记组；气压计测量海拔和爬升。")
            } header: {
                Text("Apple Watch 权限")
            } footer: {
                Text("在手表的「设置」→「隐私与安全性」里修改。")
            }
        }
        // 使用指南「数据与设置」：滚到数据来源
        .onTourRequest("about.scroll.sources") { proxy.scrollTo("about.sources", anchor: .center) }
        }
        .navigationTitle("关于")
        .navigationBarTitleDisplayMode(.inline)
        .tourScreen("about")
        .task(id: refresh) {
            notificationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            refresh += 1
        }
    }

    // MARK: - 行

    private func source(_ title: String, _ detail: String, link: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline)
            Text(detail).font(.caption).foregroundStyle(.secondary)
            if let link, let url = URL(string: link) {
                Link(link.replacingOccurrences(of: "https://", with: ""), destination: url).font(.caption2)
            }
        }
        .padding(.vertical, 2)
    }

    private func permission(_ title: String, _ icon: String, _ status: PermissionState?, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(title, systemImage: icon).font(.subheadline)
                Spacer()
                if let status {
                    Text(status.title).font(.caption).foregroundStyle(status.color)
                }
            }
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private func watchPermission(_ title: String, _ icon: String, _ detail: String) -> some View {
        permission(title, icon, nil, detail)
    }

    // MARK: - 授权状态

    enum PermissionState {
        case granted, limited, denied, notAsked
        var title: String {
            switch self {
            case .granted: "已允许"
            case .limited: "部分允许"
            case .denied: "未允许"
            case .notAsked: "未请求"
            }
        }
        var color: Color {
            switch self {
            case .granted: .green
            case .limited: .orange
            case .denied: .red
            case .notAsked: .secondary
            }
        }
    }

    private var camera: PermissionState {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: .granted
        case .denied, .restricted: .denied
        default: .notAsked
        }
    }

    private var microphone: PermissionState {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: .granted
        case .denied: .denied
        default: .notAsked
        }
    }

    private var photos: PermissionState {
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized: .granted
        case .limited: .limited
        case .denied, .restricted: .denied
        default: .notAsked
        }
    }

    private var location: PermissionState {
        switch CLLocationManager().authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: .granted
        case .denied, .restricted: .denied
        default: .notAsked
        }
    }

    private var motion: PermissionState {
        switch CMAltimeter.authorizationStatus() {
        case .authorized: .granted
        case .denied, .restricted: .denied
        default: .notAsked
        }
    }

    private var notifications: PermissionState? {
        guard let notificationStatus else { return nil }
        switch notificationStatus {
        case .authorized, .ephemeral: return .granted
        case .provisional: return .limited
        case .denied: return .denied
        default: return .notAsked
        }
    }
}

/// 版权
struct CopyrightView: View {
    static let holder = "YUCHAO SU"
    static let year = "2026"
    static var line: String { "© \(year) \(holder)" }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("版权所有 \(Self.line)，保留所有权利。").font(.subheadline.weight(.medium))
                    Text("紫律 App 及其全部内容，包括源代码、界面设计、图标、动作要点与说明、饮食模式说明，以及作者整理的数据，均受著作权保护。未经版权所有者事先书面许可，任何人不得以任何目的复制、修改、发布、分发、再许可、销售本 App 的全部或部分内容，也不得据此制作衍生作品。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } header: {
                Text("版权声明")
            }

            Section {
                Text("本 App 中的第三方数据和图片仍适用其各自的许可，详见「关于 → 数据与图片来源」；本声明不限制这些许可授予的权利。快餐营养数据版权归各餐厅所有。")
                    .font(.footnote).foregroundStyle(.secondary)
            } header: {
                Text("第三方内容")
            }

            Section {
                Text("本 App 提供的热量、营养、训练、饮食模式和生理周期等信息仅供参考，不构成医疗建议。如有疾病、怀孕或特殊健康情况，请先咨询医生或注册营养师。")
                    .font(.footnote).foregroundStyle(.secondary)
            } header: {
                Text("免责声明")
            }

            Section {
                Text("""
                Copyright © \(Self.year) \(Self.holder). All rights reserved.

                This app and its contents (source code, design, icons, exercise and diet guidance, and data compiled by the author) are proprietary. No license or other right is granted to use, copy, modify, publish, distribute, sublicense, sell, or create derivative works from any part of it without the prior written permission of the copyright holder. Third-party materials remain under their own licenses.
                """)
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                Text("English")
            }
        }
        .navigationTitle("版权")
        .navigationBarTitleDisplayMode(.inline)
    }
}
