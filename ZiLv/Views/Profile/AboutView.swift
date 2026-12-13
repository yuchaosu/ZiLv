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
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(short)（\(build)）"
    }

    var body: some View {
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
                LabeledContent("版本", value: Self.version)
                LabeledContent("数据存储", value: "只在本机")
            }

            Section {
                NavigationLink("营养数据与食物配图") { ImageCreditsView() }
                source("动作库与动作说明", "动作名称和分类参考了常见训练叫法；动作要点、注意事项为本 App 自己编写，不含第三方配图。")
                source("轨迹分析 · 人体重心", "身体各节段质量与重心位置采用 de Leva (1996) 对 Zatsiorsky-Seluyanov 人体惯性参数的修正值。")
                source("快餐菜单", "营养数据来自各餐厅官网公开的营养信息，版权归各餐厅所有；菜品图片使用时才从官网加载，只缓存在本机。")
                source("条码查询", "Open Food Facts（ODbL 开放数据库许可）。只在扫条码时发送条码号。",
                       link: "https://world.openfoodfacts.org")
                source("天气与海拔", "Open-Meteo（CC BY 4.0）。只在户外模式查询时发送大致位置。",
                       link: "https://open-meteo.com")
                source("离线地形图", "OpenTopoMap（CC BY-SA），地图数据 © OpenStreetMap 贡献者。",
                       link: "https://opentopomap.org")
                source("实时地图", "Apple 地图（MapKit）。")
                source("AI 识别（可选）", "只有在「AI 设置」里填了自己的 API 密钥后，拍菜品识别时才会把照片发送给你选择的服务商。默认不使用。")
            } header: {
                Text("数据与图片来源")
            }

            Section {
                permission("相机", "camera", camera, "拍食物、营养成分表、条码，或录训练视频分析动作轨迹。")
                permission("麦克风", "mic", microphone, "录训练视频时同时录音；轨迹分析只用画面。")
                permission("照片", "photo.on.rectangle", photos, "从相册选食物照片、成分表或训练视频。使用系统选择器时，只读取你选中的那几张。")
                permission("位置", "location", location, "户外模式记录轨迹、显示位置和路线进度、查询当地天气。位置只保存在本机。")
                permission("运动与健身", "figure.walk.motion", motion, "用气压计测户外海拔变化和累计爬升。")
                permission("通知", "bell", notifications, "生理周期提醒、断食窗口和饮食模式提醒。")
                permission("健康", "heart", nil, "读取步数、活动能量、心率、体重、身高、体能训练和经期；写入你记录的运动、饮食、体重和经期。具体读写哪些项目在「健康」App →「共享」→「App」→「紫律」里查看和修改。")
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
        .navigationTitle("关于")
        .navigationBarTitleDisplayMode(.inline)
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
