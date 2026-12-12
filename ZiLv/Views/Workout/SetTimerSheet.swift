import SwiftUI
import UserNotifications

/// 一组的计时：正计时（做完点结束）或倒计时（到点自动结束），结束后把时长记入这组并完成
struct SetTimerSheet: View {
    let title: String
    let unit: DurationUnit
    var onFinish: (Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("set_timer_mode") private var modeRaw = SetTimerMode.countUp.rawValue
    @State private var timer: SetTimerState
    @State private var targetValue: Double
    @State private var finishedFired = false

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
        NavigationStack {
            VStack(spacing: 18) {
                Picker("计时方式", selection: $modeRaw) {
                    ForEach(SetTimerMode.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .disabled(started)

                if mode == .countDown && !started {
                    Stepper(value: $targetValue, in: unit.step...unit.maxValue, step: unit.step) {
                        LabeledContent("目标", value: "\(targetValue.cleanString) \(unit.symbol)")
                    }
                }

                TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
                    let shown = mode == .countDown ? timer.remaining(at: ctx.date) : timer.elapsed(at: ctx.date)
                    Text(SetTimerState.clock(shown))
                        .font(.system(size: 64, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(timer.isRunning ? Color.brand : .primary)
                        .onChange(of: timer.finished(at: ctx.date)) { _, done in
                            if done && !finishedFired { finishedFired = true; complete() }
                        }
                }

                HStack(spacing: 14) {
                    Button {
                        if timer.isRunning { pause() } else { start() }
                    } label: {
                        Label(timer.isRunning ? "暂停" : (started ? "继续" : "开始"),
                              systemImage: timer.isRunning ? "pause.fill" : "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.brand)

                    Button { complete() } label: {
                        Label("结束并记录", systemImage: "checkmark").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!started)
                }
                .controlSize(.large)

                Text(mode == .countDown ? "到点会震动提醒并自动记入这组；锁屏或切到别的 App 也会按时提醒。" : "做完点「结束并记录」，用时记入这组。")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Spacer(minLength: 0)
            }
            .padding()
            .navigationTitle(title.isEmpty ? "计时" : title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { cancelNotification(); dismiss() }
                }
            }
        }
        .interactiveDismissDisabled(started)
    }

    private func start() {
        timer.mode = mode
        if !started { timer.target = unit.toSeconds(targetValue) }
        timer.start()
        UIApplication.shared.isIdleTimerDisabled = true
        if mode == .countDown { scheduleNotification(after: timer.remaining()) }
    }

    private func pause() {
        timer.pause()
        cancelNotification()
    }

    private func complete() {
        let s = timer.recordedSeconds()
        timer.pause()
        cancelNotification()
        UIApplication.shared.isIdleTimerDisabled = false
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if s > 0 { onFinish(s) }
        dismiss()
    }

    private static let notificationID = "set-timer"

    private func scheduleNotification(after seconds: Double) {
        guard seconds > 0 else { return }
        let c = UNMutableNotificationContent()
        c.title = title.isEmpty ? "计时结束" : "\(title) 计时结束"
        c.body = "已记入这一组。"
        c.sound = .default
        let req = UNNotificationRequest(identifier: Self.notificationID, content: c,
                                        trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false))
        UNUserNotificationCenter.current().add(req)
    }

    private func cancelNotification() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
    }
}
