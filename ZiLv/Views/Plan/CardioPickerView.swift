import SwiftUI
import SwiftData

/// 这次做什么有氧：最近做过的在前，再是动作库里的有氧（可搜索），「其他…」从整个动作库选或新建。
/// 只用于这一次，不改计划
struct CardioPickerList: View {
    var kind: AddOnKind = .cardio
    @Bindable var profile: UserProfile
    let onPick: (Exercise) -> Void
    @Query(sort: \WorkoutRecord.date, order: .reverse) private var records: [WorkoutRecord]
    @Query(sort: \WorkoutSession.startedAt, order: .reverse) private var sessions: [WorkoutSession]
    @State private var query = ""
    @State private var showLibrary = false

    var body: some View {
        let recent = CardioPick.recent(records: Array(records.prefix(300)), sessions: Array(sessions.prefix(100)))
        let recentNames = Set(recent.map(\.name))
        let list = CardioPick.options(recent: recent, query: query)
        let top = list.filter { recentNames.contains($0.name) }
        let rest = list.filter { !recentNames.contains($0.name) }
        List {
            if !top.isEmpty {
                Section("最近做过") { ForEach(top) { row($0) } }
            }
            Section(top.isEmpty ? "有氧" : "全部有氧") {
                ForEach(rest) { row($0) }
                Button { showLibrary = true } label: {
                    Label("其他…（从动作库选或新建）", systemImage: "ellipsis.circle")
                }
            }
        }
        .searchable(text: $query, prompt: "搜索有氧项目")
        .navigationTitle(kind == .hiit ? "这次做什么 HIIT" : "这次做什么有氧")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showLibrary) {
            ExerciseLibraryView(profile: profile, initialPart: .cardio, onPick: { e in onPick(e.withVariant(nil)) },
                                pickTitle: "选一个项目")
        }
    }

    private func row(_ e: Exercise) -> some View {
        Button { onPick(e) } label: {
            HStack {
                Text(e.name).foregroundStyle(.primary)
                Spacer()
                Text("MET \(e.met.formatted(.number.precision(.fractionLength(0...1))))")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 弹出式：开始有氧日 / 力量后的有氧前选这次的项目
struct CardioPickerSheet: View {
    var kind: AddOnKind = .cardio
    @Bindable var profile: UserProfile
    let onPick: (Exercise) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            CardioPickerList(kind: kind, profile: profile) { e in
                dismiss()
                onPick(e)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
        }
    }
}
