import SwiftUI
import SwiftData

extension SideMode {
    /// 这类记录方式可选的（自重 / 计时动作没有「双手各一个」）
    static func options(for recordType: RecordType) -> [SideMode] {
        switch recordType {
        case .weightReps: return allCases
        case .reps, .time: return [.bilateral, .alternating, .sideBySide]
        case .distanceTime: return [.bilateral]
        }
    }
}

/// 计划 / 动作组 / 自建动作里选左右记录方式
struct SideModePicker: View {
    let title: String
    @Binding var mode: SideMode
    var recordType: RecordType = .weightReps

    var body: some View {
        Picker(title, selection: $mode) {
            ForEach(SideMode.options(for: recordType)) { m in
                Label(m.title, systemImage: m.symbol).tag(m)
            }
        }
    }
}

/// 设置 → 训练：换边时间，按动作记住的左右记录方式
struct TrainingSettingsView: View {
    @Environment(\.modelContext) private var context
    @AppStorage(SideSwitchPrefs.key) private var switchSeconds = SideSwitch.defaultSeconds
    @Query private var profiles: [UserProfile]
    @State private var tick = 0

    var body: some View {
        List {
            HeartRateZoneSettingsSection(profile: profiles.first)
            Section {
                Picker("换边时间", selection: $switchSeconds) {
                    ForEach(SideSwitchPrefs.options, id: \.self) { s in
                        Text(s == 0 ? "不计时" : "\(s) 秒").tag(s)
                    }
                }
                .onChange(of: switchSeconds) { WatchSync.shared.pushPlan(context: context) }
            } header: {
                Text("逐边动作")
            } footer: {
                Text("逐边（单臂划船、保加利亚分腿蹲等先做完一侧再做另一侧）：左侧做完后先倒计时换边，两侧都做完才开始组间休息。不计时 = 直接换到右侧。手表同步。")
            }
            Section {
                let _ = tick
                let list = SideModePrefs.all.sorted { $0.key < $1.key }
                if list.isEmpty {
                    Text("还没有改过。训练中在动作的「⋯」菜单，或在计划 / 动作组里改记录方式，会按动作记住并列在这里。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(list, id: \.key) { key, _ in
                    Picker(key, selection: Binding(get: { SideModePrefs.all[key] ?? .bilateral },
                                                   set: { SideModePrefs.set($0, displayKey: key); tick += 1; push() })) {
                        ForEach(SideMode.allCases) { Text($0.shortTitle).tag($0) }
                    }
                    .swipeActions {
                        Button("恢复") { SideModePrefs.remove(displayKey: key); tick += 1; push() }.tint(.orange)
                    }
                }
            } header: {
                Text("按动作的左右记录方式")
            } footer: {
                Text(SideMode.allCases.map { "\($0.shortTitle)：\($0.detail)" }.joined(separator: "\n") + "\n左滑恢复动作库默认。")
            }
        }
        .navigationTitle("训练")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func push() {
        guard !TutorialCenter.isActive else { return }
        WatchSync.shared.pushPlan(context: context)
    }
}
