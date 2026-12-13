import SwiftUI

/// 存储管理：占用总览、杠铃轨迹视频、照片缓存、地图缓存、备份
struct StorageManagementView: View {
    @State private var photoBytes = 0
    @State private var usage: StorageUsage?
    @State private var packs: [MapTileStore.Pack] = []
    @State private var browse: (count: Int, bytes: Int) = (0, 0)
    @State private var selection = Set<String>()
    @State private var confirmPhotos = false
    @State private var confirmMaps = false
    @State private var editMode: EditMode = .inactive

    private static let browseID = "__browse__"

    var body: some View {
        List(selection: $selection) {
            Section {
                if let usage {
                    LabeledContent("记录数据", value: usage.database.byteText)
                    LabeledContent("体态照片", value: usage.bodyPhotos.byteText)
                    LabeledContent("杠铃轨迹视频", value: usage.barPathVideos.byteText)
                    LabeledContent("照片缓存", value: photoBytes.byteText)
                    LabeledContent("地图缓存", value: usage.maps.byteText)
                    LabeledContent("合计", value: (usage.total + photoBytes).byteText).bold()
                } else {
                    HStack { ProgressView(); Text("正在统计…").foregroundStyle(.secondary) }
                }
            } header: {
                Text("占用空间")
            } footer: {
                Text("记录数据、体态照片和杠铃轨迹视频是你自己的数据，只能在对应记录里删除；缓存可以随时清理，需要时会重新下载。")
            }
            .selectionDisabled()

            BarPathVideoSettingsSection()
                .selectionDisabled()

            Section {
                LabeledContent("照片缓存", value: photoBytes.byteText)
                Button("一键删除照片缓存", role: .destructive) { confirmPhotos = true }
                    .disabled(photoBytes == 0)
            } footer: {
                Text("快餐店官方图片等联网加载后缓存在本机的照片。删除后需要时会重新下载；你拍的食物照片和记录不受影响。")
            }
            .selectionDisabled()

            Section {
                if packs.isEmpty && browse.count == 0 {
                    Text("没有地图缓存").foregroundStyle(.secondary).selectionDisabled()
                }
                ForEach(packs) { p in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.name)
                        Text("离线地图 · \(p.tiles.count) 块 · \(p.bytes.byteText) · 上次使用 \(p.lastActive.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption).foregroundStyle(.secondary)
                        if p.isStale() { Text("超过 60 天没用，可以清理").font(.caption2).foregroundStyle(.orange) }
                    }
                    .tag(p.id)
                }
                if browse.count > 0 {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("浏览时缓存的地图")
                        Text("\(browse.count) 块 · \(browse.bytes.byteText)").font(.caption).foregroundStyle(.secondary)
                    }
                    .tag(Self.browseID)
                }
            } header: {
                HStack {
                    Text("地图缓存")
                    Spacer()
                    if packs.contains(where: { $0.isStale() }) {
                        Button("选中过期的") {
                            withAnimation { editMode = .active }
                            selection = Set(packs.filter { $0.isStale() }.map(\.id))
                        }
                        .font(.subheadline).textCase(nil)
                    }
                    if !(packs.isEmpty && browse.count == 0) {
                        Button(editMode.isEditing ? "完成" : "选择") {
                            withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                            if !editMode.isEditing { selection.removeAll() }
                        }
                        .font(.subheadline).textCase(nil)
                    }
                }
            } footer: {
                Text("点「选择」勾选要删除的项目，没勾选的保留。多条路线共用的图块只在都删除后才会清除。")
            }

            Section {
                NavigationLink("备份与导出") { BackupView() }
            } footer: {
                Text("数据只保存在本机。换手机或重装前先备份。")
            }
            .selectionDisabled()
        }
        .environment(\.editMode, $editMode)
        .navigationTitle("存储管理")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if editMode.isEditing {
                Button(role: .destructive) { confirmMaps = true } label: {
                    Text(selection.isEmpty ? "选择要删除的地图" : "删除所选（\(selection.count) 项）").frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent).tint(.red).disabled(selection.isEmpty).padding()
            }
        }
        .confirmationDialog("删除照片缓存？", isPresented: $confirmPhotos, titleVisibility: .visible) {
            Button("删除", role: .destructive) { RemoteImageCache.clear(); reload() }
        }
        .confirmationDialog("删除所选的 \(selection.count) 项地图缓存？", isPresented: $confirmMaps, titleVisibility: .visible) {
            Button("删除", role: .destructive) { deleteSelected() }
        } message: {
            Text("删除后离线时将无法显示这些地图，联网后可重新下载。")
        }
        .onAppear(perform: reload)
    }

    private func reload() {
        photoBytes = RemoteImageCache.cachedBytes
        packs = MapTileStore.shared.packs
        browse = MapTileStore.shared.browseCacheBytes()
        let mapBytes = packs.reduce(0) { $0 + $1.bytes } + browse.bytes
        Task {
            let u = await Task.detached(priority: .utility) { StorageUsage.measure(maps: mapBytes) }.value
            usage = u
        }
    }

    private func deleteSelected() {
        if selection.contains(Self.browseID) { MapTileStore.shared.clearBrowseCache() }
        MapTileStore.shared.delete(packIDs: selection.subtracting([Self.browseID]))
        selection.removeAll()
        editMode = .inactive
        reload()
    }
}

/// 各类数据在本机的占用
struct StorageUsage: Sendable {
    var database = 0
    var bodyPhotos = 0
    var barPathVideos = 0
    var maps = 0
    var total: Int { database + bodyPhotos + barPathVideos + maps }

    static func measure(maps: Int) -> StorageUsage {
        let support = URL.applicationSupportDirectory
        let fm = FileManager.default
        // SwiftData 主库及其 -wal / -shm 文件
        let db = ((try? fm.contentsOfDirectory(at: support, includingPropertiesForKeys: [.fileSizeKey])) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("default.store") }
            .reduce(0) { $0 + size(of: $1) }
        return StorageUsage(database: db,
                            bodyPhotos: directorySize(BodyMeasurement.photoDir),
                            barPathVideos: directorySize(BarPathStorage.directory),
                            maps: maps)
    }

    private static func size(of url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    static func directorySize(_ dir: URL) -> Int {
        guard let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total = 0
        for case let url as URL in e { total += size(of: url) }
        return total
    }
}
