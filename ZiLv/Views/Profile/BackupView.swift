import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// 备份与导出
struct BackupView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkoutSession.startedAt) private var sessions: [WorkoutSession]
    @Query(sort: \WorkoutRecord.date) private var records: [WorkoutRecord]
    @Query(sort: \FoodEntry.date) private var foods: [FoodEntry]
    @State private var backupURL: URL?
    @State private var error: String?
    @State private var importing = false
    @State private var pendingFile: URL?
    @State private var staged: BackupService.Info?

    var body: some View {
        Form {
            Section {
                if let backupURL {
                    ShareLink(item: backupURL) { Label("保存 / 分享备份文件", systemImage: "square.and.arrow.up") }
                        .tourAnchor("backup.make")
                    Text(backupURL.lastPathComponent).font(.caption).foregroundStyle(.secondary)
                } else {
                    Button { makeBackup() } label: { Label("生成备份", systemImage: "externaldrive.badge.plus") }
                        .tourAnchor("backup.make")
                }
            } header: {
                Text("备份")
            } footer: {
                Text("包含全部记录、计划、自定义食物和动作、体态照片和设置；可以存到「文件」或 iCloud 云盘，换手机时恢复。大模型 Key 存在钥匙串里，不在备份中，恢复后需重新填写。")
            }
            Section {
                Button {
                    guard !TutorialCenter.isActive else { return }
                    importing = true
                } label: { Label("从备份恢复…", systemImage: "arrow.counterclockwise") }
                    .tourAnchor("backup.restore")
                if let staged {
                    Label("已准备好恢复 \(staged.createdAt.formatted(date: .abbreviated, time: .shortened)) 的备份。请从多任务界面完全关闭紫律，再重新打开即可完成。",
                          systemImage: "checkmark.circle")
                        .font(.footnote).foregroundStyle(.green)
                }
            } footer: {
                Text("恢复会用备份替换这台设备上现在的全部数据。")
            }
            Section {
                ShareLink(item: csvFile("紫律-训练记录.csv", BackupService.workoutsCSV(sessions, records: records))) {
                    Label("导出训练记录（CSV）", systemImage: "tablecells")
                }
                .tourAnchor("backup.export")
                ShareLink(item: csvFile("紫律-饮食记录.csv", BackupService.foodsCSV(foods))) {
                    Label("导出饮食记录（CSV）", systemImage: "tablecells")
                }
            } header: {
                Text("导出表格")
            } footer: {
                Text("可以用 Numbers、Excel 打开。")
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("备份与导出")
        .tourScreen("backup")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.zip, .data]) { r in
            if case .success(let url) = r { pendingFile = url }
        }
        .confirmationDialog("用这个备份替换现在的全部数据？", isPresented: Binding(get: { pendingFile != nil }, set: { if !$0 { pendingFile = nil } }),
                            titleVisibility: .visible) {
            Button("替换并恢复", role: .destructive) {
                guard !TutorialCenter.isActive else { return }
                guard let url = pendingFile else { return }
                do { staged = try BackupService.stageRestore(from: url); error = nil } catch { self.error = error.localizedDescription }
                pendingFile = nil
            }
        } message: {
            Text("建议先生成一份当前数据的备份。")
        }
    }

    private func makeBackup() {
        guard !TutorialCenter.isActive else { return }
        do { backupURL = try BackupService.makeBackup(container: context.container); error = nil }
        catch { self.error = "备份失败：\(error.localizedDescription)" }
    }

    private func csvFile(_ name: String, _ text: String) -> URL {
        let u = FileManager.default.temporaryDirectory.appending(path: name)
        try? text.data(using: .utf8)?.write(to: u, options: .atomic)
        return u
    }
}
