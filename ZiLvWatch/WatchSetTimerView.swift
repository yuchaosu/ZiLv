import SwiftUI
import WatchKit

/// 手表上一组的计时：正计时或倒计时，结束后记入这组并完成
struct WatchSetTimerView: View {
    let title: String
    let unit: DurationUnit
    var onFinish: (Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("set_timer_mode") private var modeRaw = SetTimerMode.countUp.rawValue
    @State private var timer: SetTimerState
    @State private var targetValue: Double
    @State private var fired = false
    @FocusState private var crownFocused: Bool

    init(title: String, target: Double, unit: DurationUnit, onFinish: @escaping (Double) -> Void) {
        self.title = title
        self.unit = unit
        self.onFinish = onFinish
        let t = target > 0 ? target : (unit == .second ? 60 : 1800)
        _timer = State(initialValue: SetTimerState(mode: .countUp, target: t))
        _targetValue = State(initialValue: unit.value(fromSeconds: t))
    }

    private var mode: SetTimerMode { SetTimerMode(rawValue: modeRaw) ?? .countUp }
    private var started: Bool { timer.isRunning || timer.accumulated > 0 }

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
                // 开始前倒计时显示表冠调好的目标，开始后显示剩余
                let shown = mode == .countDown
                    ? (started ? timer.remaining(at: ctx.date) : unit.toSeconds(targetValue))
                    : timer.elapsed(at: ctx.date)
                Text(SetTimerState.clock(shown))
                    .font(.system(size: started ? 40 : 30, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(timer.isRunning ? Color.brand : .primary)
                    .onChange(of: timer.finished(at: ctx.date)) { _, done in
                        if done && !fired {
                            fired = true
                            WKInterfaceDevice.current().play(.notification)
                            complete()
                        }
                    }
            }
            HStack(spacing: 6) {
                Button {
                    if timer.isRunning { timer.pause() } else {
                        if !started { timer.mode = mode; timer.target = unit.toSeconds(targetValue) }
                        timer.start()
                    }
                    WKInterfaceDevice.current().play(.click)
                } label: {
                    Image(systemName: timer.isRunning ? "pause.fill" : "play.fill")
                }
                .tint(.brand)
                Button { complete() } label: { Image(systemName: "checkmark") }
                    .disabled(!started)
            }
        }
        }
        .navigationTitle(title)
        .onAppear { if mode == .countDown { crownFocused = true } }
        .onChange(of: modeRaw) { if mode == .countDown { crownFocused = true } }
    }

    private func complete() {
        let s = timer.recordedSeconds()
        timer.pause()
        if s > 0 { onFinish(s) }
        dismiss()
    }
}
