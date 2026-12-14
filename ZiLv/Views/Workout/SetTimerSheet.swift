import SwiftUI
import UserNotifications

/// 一组的计时：正计时（做完点结束）或倒计时（到点自动结束），结束后把时长记入这组并完成。
/// 计时状态放在 PhoneSessionBridge（按开始时间计算），和手表同步：两边显示同一个计时，哪边暂停 / 继续 / 结束都跟着变
struct SetTimerSheet: View {
    let title: String
    let unit: DurationUnit
    /// 这组的 id（同步给手表；nil = 只在 iPhone 上计时）
    var setID: UUID?
    var onFinish: (Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("set_timer_mode") private var modeRaw = SetTimerMode.countUp.rawValue
    @State private var local: SetTimerState
    @State private var targetValue: Double
    @State private var finishedFired = false
    @State private var wasStarted = false
    private var bridge: PhoneSessionBridge { PhoneSessionBridge.shared }

    init(title: String, target: Double, unit: DurationUnit, setID: UUID? = nil, onFinish: @escaping (Double) -> Void) {
        self.title = title
        self.unit = unit
        self.setID = setID
        self.onFinish = onFinish
        let t = target > 0 ? target : (unit == .second ? 60 : 1800)
        _local = State(initialValue: SetTimerState(mode: .countUp, target: t))
        _targetValue = State(initialValue: unit.value(fromSeconds: t))
    }

    /// 同步中的这组计时
    private var synced: SetTimerSync? {
        guard let setID, let t = bridge.setTimer, t.setID == setID else { return nil }
        return t
    }
    private var timer: SetTimerState { synced?.state ?? local }
    private var mode: SetTimerMode { synced?.mode ?? SetTimerMode(rawValue: modeRaw) ?? .countUp }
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
                    Button("取消") {
                        cancelNotification()
                        if synced != nil { bridge.updateSetTimer(nil) }
                        dismiss()
                    }
                }
            }
        }
        .interactiveDismissDisabled(started)
        .onAppear { wasStarted = started }
        .onChange(of: started) { _, now in
            // 手表上结束 / 取消了这个计时（手表那边已经记录）：关掉，不重复记录
            if wasStarted && !now && !finishedFired { cancelNotification(); UIApplication.shared.isIdleTimerDisabled = false; dismiss() }
            wasStarted = now
        }
    }

    private func set(_ st: SetTimerState) {
        local = st
        if let setID { bridge.updateSetTimer(SetTimerSync(exercise: -1, set: -1, setID: setID, state: st)) }
    }

    private func start() {
        var st = timer
        st.mode = mode
        if !started { st.target = unit.toSeconds(targetValue) }
        st.start()
        set(st)
        UIApplication.shared.isIdleTimerDisabled = true
        if mode == .countDown { scheduleNotification(after: st.remaining()) }
    }

    private func pause() {
        var st = timer
        st.pause()
        set(st)
        cancelNotification()
    }

    private func complete() {
        finishedFired = true
        let s = timer.recordedSeconds()
        var st = timer
        st.pause()
        local = st
        if synced != nil { bridge.updateSetTimer(nil) }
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
