import SwiftUI
import SwiftData
import UIKit

// 「训练中」悬浮气泡：不管训练在 iPhone 还是手表上开始，悬浮在所有页面（包括 sheet / 全屏页）最上层，
// 点一下回到训练。用一个额外的透明窗口实现：只有气泡本身接收点按，其余点按穿透到下面的 App。

/// 气泡的状态：训练页 / 手表实时页打开时不显示
@MainActor
@Observable
final class TrainingBubbleState {
    static let shared = TrainingBubbleState()
    /// 打开着的训练页（进行中的 iPhone 训练）
    var sessionOpen = 0
    /// 打开着的手表训练实时页
    var watchLiveOpen = 0
    /// 气泡在屏幕上的位置（窗口只在这里接收点按）
    @ObservationIgnored var bubbleFrame: CGRect = .null
    /// 气泡打开了训练页：整个窗口接收点按
    @ObservationIgnored var presenting = false

    var trainingPageOpen: Bool { sessionOpen > 0 || watchLiveOpen > 0 }
}

/// 透明窗口：气泡以外的点按穿透
final class TrainingBubbleWindow: UIWindow {
    private static var shared: TrainingBubbleWindow?

    /// App 启动后装上（每个场景一次）
    @MainActor
    static func install(container: ModelContainer) {
        guard shared == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let w = TrainingBubbleWindow(windowScene: scene)
        w.windowLevel = .normal + 1
        w.backgroundColor = .clear
        let host = UIHostingController(rootView: AnyView(
            TrainingBubbleHost()
                .modelContainer(container)
                .environment(HealthKitManager.shared)
                .environment(\.locale, Locale(identifier: "zh_CN"))))
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.isHidden = false
        shared = w
    }

    /// 气泡打开训练页时让这个窗口成为主窗口（输入框可以弹出键盘），关掉后交还给 App 的窗口
    @MainActor
    static func setPresenting(_ on: Bool) {
        TrainingBubbleState.shared.presenting = on
        guard let w = shared else { return }
        if on {
            w.makeKey()
        } else {
            w.windowScene?.windows.first { $0 !== w && !$0.isHidden && $0.windowLevel == .normal }?.makeKey()
        }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let state = TrainingBubbleState.shared
        guard state.presenting || state.bubbleFrame.contains(point) else { return nil }
        return super.hitTest(point, with: event)
    }
}

/// 气泡要显示的内容（纯逻辑，便于测试）
struct TrainingBubbleInfo: Equatable {
    var title: String
    var line: String

    /// iPhone 上的训练
    static func phone(title: String, elapsed: TimeInterval, done: Int, total: Int, restEnd: Date?, now: Date) -> TrainingBubbleInfo {
        if let end = restEnd, end > now {
            return TrainingBubbleInfo(title: title, line: "休息 \(liveClock(end.timeIntervalSince(now))) · \(done)/\(total) 组")
        }
        return TrainingBubbleInfo(title: title, line: "\(liveClock(elapsed)) · \(done)/\(total) 组")
    }

    /// 手表上的训练 / 户外
    static func watch(_ s: WatchLiveState, now: Date) -> TrainingBubbleInfo {
        let elapsed = liveClock(s.elapsed(at: now))
        if let o = s.outdoor {
            var parts = [elapsed]
            if o.indoor != true || o.distanceSource != nil { parts.append(String(format: "%.2f km", o.distanceM / 1000)) }
            return TrainingBubbleInfo(title: s.displayTitle, line: parts.joined(separator: " · "))
        }
        if let end = s.restEnd, end > now {
            return TrainingBubbleInfo(title: s.displayTitle,
                                      line: (s.restIsSideSwitch == true ? "换边 " : "休息 ") + "\(liveClock(end.timeIntervalSince(now))) · \(s.doneSetCount)/\(s.totalSetCount) 组")
        }
        return TrainingBubbleInfo(title: s.displayTitle, line: "\(elapsed) · \(s.doneSetCount)/\(s.totalSetCount) 组")
    }
}

/// 透明窗口里的内容：底部（标签栏上方）的气泡；点一下打开训练页
private struct TrainingBubbleHost: View {
    @Query(filter: #Predicate<WorkoutSession> { $0.endedAt == nil }) private var active: [WorkoutSession]
    @Query private var profiles: [UserProfile]
    @State private var openSession: WorkoutSession?
    @State private var showWatch = false
    private var state: TrainingBubbleState { .shared }
    private var sync: WatchSync { WatchSync.shared }

    private var phoneSession: WorkoutSession? { active.first }
    private var visible: Bool {
        guard !state.trainingPageOpen, !TutorialCenter.isActive, openSession == nil, !showWatch else { return false }
        return phoneSession != nil || sync.liveFromWatch != nil
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear
            if visible {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    if let info = info(now: ctx.date) { bubble(info) }
                }
                .padding(.bottom, 58)   // 标签栏上方
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .ignoresSafeArea(.keyboard)
        .animation(.spring(duration: 0.3), value: visible)
        .onChange(of: visible) { _, v in if !v { state.bubbleFrame = .null } }
        .fullScreenCover(item: $openSession) { s in
            if let p = profiles.first { SessionView(session: s, profile: p) }
        }
        .sheet(isPresented: $showWatch) { NavigationStack { WatchLiveSessionView() } }
        .onChange(of: openSession != nil || showWatch) { _, on in TrainingBubbleWindow.setPresenting(on) }
    }

    private func info(now: Date) -> TrainingBubbleInfo? {
        if let s = phoneSession {
            let bridge = PhoneSessionBridge.shared
            return .phone(title: s.displayTitle, elapsed: s.duration, done: s.doneSetCount,
                          total: s.exercises.reduce(0) { $0 + $1.sets.count }, restEnd: bridge.restEnd, now: now)
        }
        return sync.liveFromWatch.map { .watch($0, now: now) }
    }

    private func bubble(_ info: TrainingBubbleInfo) -> some View {
        Button {
            if let s = phoneSession { openSession = s } else { showWatch = true }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: sync.liveFromWatch != nil && phoneSession == nil ? "applewatch" : "figure.strengthtraining.traditional")
                    .font(.subheadline.bold())
                    .symbolEffect(.pulse, options: .repeating)
                Text("训练中 · \(info.title) · \(info.line)")
                    .font(.subheadline.bold().monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Image(systemName: "chevron.up").font(.caption.bold())
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(Color.brand.gradient, in: Capsule())
            .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 24)
        .accessibilityIdentifier("trainingBubble")
        .accessibilityLabel("训练中 \(info.title)，\(info.line)，点按回到训练")
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { state.bubbleFrame = $0 }
    }
}
