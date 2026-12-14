import SwiftUI

/// 手表上有训练还没同步到 iPhone 时，弹出提示框请用户同步
struct WatchSyncPrompt: ViewModifier {
    private var sync: WatchSync { .shared }
    /// 本次运行中用户选了"稍后"的训练，不再重复提示（下次打开 App 仍会提示）
    @State private var dismissedUIDs = Set<String>()

    private var unseen: [WatchPendingItem] {
        sync.pendingFromWatch.filter { !dismissedUIDs.contains($0.uid) }
    }

    func body(content: Content) -> some View {
        content
            .alert("Apple Watch 上有 \(unseen.count) 条训练还没同步", isPresented: Binding(
                get: { !unseen.isEmpty && sync.syncHint == nil },
                set: { if !$0 { dismissedUIDs.formUnion(unseen.map(\.uid)) } }
            )) {
                Button("立即同步") {
                    dismissedUIDs.formUnion(unseen.map(\.uid))
                    sync.requestWatchSync()
                }
                Button("稍后", role: .cancel) {}
            } message: {
                Text(message)
            }
            .alert("同步提示", isPresented: Binding(
                get: { sync.syncHint != nil },
                set: { if !$0 { sync.syncHint = nil } }
            )) {
                Button("好") {}
            } message: {
                Text(sync.syncHint ?? "")
            }
            #if DEBUG
            // 调试：`-autoWatchSync YES` 出现提示后自动点"立即同步"（模拟器里无法点按时用于测试）
            .task(id: unseen.map(\.uid)) {
                guard UserDefaults.standard.bool(forKey: "autoWatchSync"), !unseen.isEmpty else { return }
                try? await Task.sleep(for: .seconds(4))
                dismissedUIDs.formUnion(unseen.map(\.uid))
                sync.requestWatchSync()
            }
            #endif
    }

    private var message: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 HH:mm"
        let lines = unseen.prefix(5).map { "· \(WorkoutTitles.isGeneric($0.title) ? "手表训练" : $0.title)（\(f.string(from: $0.endedAt))）" }
        let more = unseen.count > 5 ? "\n…等 \(unseen.count) 条" : ""
        return lines.joined(separator: "\n") + more + "\n\n同步后会记入运动记录。同步时请保持手表上的紫律打开。"
    }
}

extension View {
    func watchSyncPrompt() -> some View { modifier(WatchSyncPrompt()) }
}
