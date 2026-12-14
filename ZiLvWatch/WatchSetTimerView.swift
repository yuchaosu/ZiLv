import SwiftUI
import WatchKit

/// 手表上一组的计时：正计时或倒计时，结束后记入这组并完成。
/// 计时状态放在 WatchStore（按开始时间计算），和 iPhone 同步：两边显示同一个计时，哪边暂停 / 继续 / 结束都跟着变
struct WatchSetTimerView: View {
    let store: WatchStore
    let exercise: Int
    let set: Int
    let setID: UUID
    let title: String
    let unit: DurationUnit
    @Environment(\.dismiss) private var dismiss
    @AppStorage("set_timer_mode") private var modeRaw = SetTimerMode.countUp.rawValue
    @State private var targetValue: Double
    @State private var wasStarted = false
    @FocusState private var crownFocused: Bool

    init(store: WatchStore, exercise: Int, set: Int, setID: UUID, title: String, target: Double, unit: DurationUnit) {
        self.store = store
        self.exercise = exercise
        self.set = set
        self.setID = setID
        self.title = title
        self.unit = unit
        let t = target > 0 ? target : (unit == .second ? 60 : 1800)
        _targetValue = State(initialValue: unit.value(fromSeconds: t))
    }

    /// 这组正在进行的计时（另一组的计时不算）
    private var synced: SetTimerSync? {
        guard let t = store.setTimer, t.matches(exercise: exercise, set: set, setID: setID) else { return nil }
        return t
    }
    private var timer: SetTimerState { synced?.state ?? SetTimerState(mode: mode, target: unit.toSeconds(targetValue)) }
    private var mode: SetTimerMode { synced?.mode ?? SetTimerMode(rawValue: modeRaw) ?? .countUp }
    private var started: Bool { synced?.started ?? false }

    var body: some View {
        ScrollView {
        VStack(spacing: 6) {
            if !started {
                // 两个紧凑按钮代替导航式选择器，49mm 以下屏幕也放得下
                HStack(spacing: 4) {
                    ForEach(SetTimerMode.allCases) { m in
                        Button { modeRaw = m.rawValue } label: {
                            Text(m.title).font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(mode == m ? .brand : .gray)
                        .controlSize(.mini)
                    }
                }
                if mode == .countDown {
                    Text("目标 \(targetValue.trimmedNumber) \(unit.symbol)")
                        .font(.system(size: 14, weight: .semibold)).monospacedDigit()
                        .focusable()
                        .focused($crownFocused)
                        .digitalCrownRotation($targetValue, from: unit.step, through: unit.maxValue, by: unit.step,
                                              sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
                }
            }
            TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                // 开始前倒计时显示表冠调好的目标；开始后显示剩余，到点后显示 +超出
                let over = started && timer.finished(at: ctx.date)
                VStack(spacing: 4) {
                    Text(started ? timer.display(at: ctx.date)
                                 : SetTimerState.clock(mode == .countDown ? unit.toSeconds(targetValue) : 0))
                        .font(.system(size: started ? 40 : 30, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(over ? Color.orange : timer.isRunning ? Color.brand : .primary)
                    if over {
                        // 到点：不丢数据，继续记超出的时间，等用户点完成或加时
                        Text("时间到").font(.caption2.bold()).foregroundStyle(.orange)
                        HStack(spacing: 4) {
                            Button("完成") { store.completeSetTimer(); dismiss() }.tint(.brand)
                            Button("+5 分") { store.adjustSetTimer(by: 300) }
                        }
                        .controlSize(.mini)
                    } else if started && timer.nearEnd(at: ctx.date, warn: TimerPrefs.warnSeconds) {
                        Text("快到了，要加时吗？").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            if mode == .countDown && started {
                // 加 / 减时间：全程可用，和 iPhone 同步
                HStack(spacing: 3) {
                    adjustButton("−1", -60)
                    adjustButton("+1", 60)
                    adjustButton("+5", 300)
                    adjustButton("+10", 600)
                }
            }
            HStack(spacing: 6) {
                Button {
                    var st = timer
                    if st.isRunning { st.pause() } else {
                        if !started { st.mode = mode; st.target = unit.toSeconds(targetValue) }
                        st.start()
                    }
                    store.updateSetTimer(SetTimerSync(exercise: exercise, set: set, setID: setID, state: st))
                    WKInterfaceDevice.current().play(.click)
                } label: {
                    Image(systemName: timer.isRunning ? "pause.fill" : "play.fill")
                }
                .tint(.brand)
                Button { store.completeSetTimer(); dismiss() } label: { Image(systemName: "checkmark") }
                    .disabled(!started)
            }
            if started {
                Button("取消计时", role: .destructive) { store.updateSetTimer(nil); dismiss() }
                    .font(.footnote).buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        }
        .navigationTitle(title)
        .onAppear { wasStarted = started; if mode == .countDown { crownFocused = true } }
        .onChange(of: modeRaw) { if mode == .countDown { crownFocused = true } }
        .onChange(of: started) { _, now in
            // 计时结束了（到点自动记录 / iPhone 上结束或取消）：关掉界面
            if wasStarted && !now { dismiss() }
            wasStarted = now
        }
    }

    private func adjustButton(_ title: String, _ seconds: Double) -> some View {
        Button(title) { store.adjustSetTimer(by: seconds); WKInterfaceDevice.current().play(.click) }
            .font(.system(size: 13, weight: .semibold)).buttonStyle(.bordered).controlSize(.mini)
            .accessibilityLabel(seconds > 0 ? "加 \(Int(seconds / 60)) 分钟" : "减 \(Int(-seconds / 60)) 分钟")
    }
}
