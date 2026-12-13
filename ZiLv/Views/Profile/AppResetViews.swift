import SwiftUI

/// 存储管理底部的「初始化紫律」：两步确认后删除全部数据
struct AppResetSection: View {
    /// 不能初始化的原因（训练中、户外记录中、引导中）
    let blocker: String?
    @State private var showSheet = false

    var body: some View {
        Section {
            Button(role: .destructive) { showSheet = true } label: {
                Label("初始化紫律", systemImage: "arrow.counterclockwise.circle")
                    .foregroundStyle(blocker == nil ? .red : .secondary)
                    .bold()
            }
            .disabled(blocker != nil)
            if let blocker {
                Text(blocker).font(.caption).foregroundStyle(.orange)
            }
        } header: {
            Text("初始化")
        } footer: {
            Text("删除紫律在本机和手表上的全部记录、设置、缓存和 AI 密钥，回到刚安装时的状态。「健康」App 里的数据和已导出的备份不会删除。")
        }
        .sheet(isPresented: $showSheet) {
            AppResetSheet()
        }
    }
}

/// 两步确认的弹出页
struct AppResetSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            AppResetIntroView {
                dismiss()
                AppResetCenter.shared.start()
            }
        }
    }
}

/// 第一步：会删除什么、不会删除什么
struct AppResetIntroView: View {
    var onConfirm: () -> Void
    @Environment(\.dismiss) private var dismiss

    static let deleted: [(String, String)] = [
        ("fork.knife", "饮食记录、自制菜谱"),
        ("dumbbell", "训练记录、训练计划、动作组"),
        ("square.and.pencil", "自定义动作、自建食材和成品"),
        ("scalemass", "体重、体脂和体态照片"),
        ("drop", "经期记录"),
        ("map", "户外路线和轨迹、离线地图"),
        ("video", "轨迹分析视频"),
        ("internaldrive", "各种缓存"),
        ("gearshape", "全部设置与偏好"),
        ("sparkles", "AI 设置、接口密钥和记忆"),
        ("questionmark.circle", "使用指南的进度"),
        ("applewatch", "手表上的计划、路线和未同步的训练"),
    ]

    var body: some View {
        List {
            Section {
                ForEach(Self.deleted, id: \.1) { icon, text in
                    Label(text, systemImage: icon)
                }
            } header: {
                Text("会永久删除").foregroundStyle(.red)
            } footer: {
                Text("删除后无法撤销，紫律会回到刚安装时的状态。")
            }

            Section {
                Label("「健康」App 里的数据（体重、训练、活动能量等）", systemImage: "heart")
                Label("已经导出的备份文件和导出的数据", systemImage: "archivebox")
            } header: {
                Text("不会删除")
            }

            Section {
                Label("「健康」的读写授权，以及定位、相机、照片、通知、运动与健身权限", systemImage: "lock.shield")
            } header: {
                Text("需要你自己关闭")
            } footer: {
                Text("iOS 不允许 App 自己撤销这些权限。初始化后紫律会停止读写「健康」，并一步步告诉你在哪里关闭。")
            }

            Section {
                NavigationLink {
                    BackupView()
                } label: {
                    Label("先备份", systemImage: "square.and.arrow.up")
                }
            } footer: {
                Text("以后想恢复，可以在「备份与导出」里用备份文件恢复。")
            }
        }
        .navigationTitle("初始化紫律")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
        }
        .safeAreaInset(edge: .bottom) {
            NavigationLink {
                AppResetConfirmView(onConfirm: onConfirm)
            } label: {
                Text("继续").frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.bordered)
            .tint(.red)
            .padding()
            .background(.bar)
        }
    }
}

/// 第二步：输入「初始化」后才能点红色按钮
struct AppResetConfirmView: View {
    var onConfirm: () -> Void
    @State var text = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    private var matches: Bool { AppReset.confirmationMatches(text) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 44)).foregroundStyle(.red)
                    .frame(maxWidth: .infinity)
                Text("最后确认").font(.title2.bold()).frame(maxWidth: .infinity)
                Text("紫律在这台 iPhone 和手表上的所有记录、设置和缓存都会被永久删除，无法恢复。")
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 8) {
                    Text("请输入「\(AppReset.confirmPhrase)」确认").font(.subheadline).foregroundStyle(.secondary)
                    TextField(AppReset.confirmPhrase, text: $text)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focused)
                        .submitLabel(.done)
                }
                Button(role: .destructive) {
                    guard matches, !TutorialCenter.isActive else { return }
                    onConfirm()
                } label: {
                    Text("确定删除全部数据")
                        .font(.headline.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(!matches)

                Button { dismiss() } label: {
                    Text("取消").frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .navigationTitle("确认初始化")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 初始化进行中（根视图显示，旧页面都已收起）
struct AppResetProgressView: View {
    var body: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large)
            Text("正在初始化…").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 初始化完成：系统权限要用户自己关闭
struct AppResetPermissionsView: View {
    var onDone: () -> Void
    @Environment(\.openURL) private var openURL
    @State private var healthOpenFailed = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label("紫律的数据已全部删除，已停止读写「健康」", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } footer: {
                    Text("iOS 不允许 App 自己撤销权限。想彻底断开，请按下面的步骤关闭；不关也没关系，重新使用时会沿用。")
                }

                Section {
                    Text("1. 打开「健康」App，点右上角头像\n2. 在「隐私」下点「App」\n3. 选「紫律」，点「关闭所有」")
                    Text("也可以在 设置 → 健康 → 数据访问与设备 → 紫律 → 关闭所有。").font(.footnote).foregroundStyle(.secondary)
                    Button {
                        guard let url = URL(string: "x-apple-health://") else { return }
                        openURL(url) { accepted in healthOpenFailed = !accepted }
                    } label: {
                        Label("打开「健康」App", systemImage: "heart.fill")
                    }
                    if healthOpenFailed {
                        Text("无法直接打开「健康」，请在主屏幕上找到「健康」App 按上面的步骤操作。")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                } header: {
                    Text("「健康」读写授权")
                }

                Section {
                    Text("在紫律的系统设置页里分别关闭：定位、相机、照片、通知、运动与健身。")
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } label: {
                        Label("打开紫律的系统设置", systemImage: "gear")
                    }
                } header: {
                    Text("其他权限")
                }

                Section {
                    Text("手表上紫律的计划、路线和未同步的训练会在手表连接后清空。")
                } header: {
                    Text("Apple Watch")
                }
            }
            .navigationTitle("还需要你手动关闭的权限")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                Button(action: onDone) {
                    Text("开始使用").frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .padding()
                .background(.bar)
            }
        }
    }
}
