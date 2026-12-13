import SwiftUI
import UIKit
import SwiftData

// MARK: - 页面接入：登记控件、报告页面、响应请求

extension View {
    /// 引导要指向的控件：登记它在窗口里的位置（nil = 不登记）
    func tourAnchor(_ anchor: TourAnchor?) -> some View {
        modifier(TourAnchorModifier(anchor: anchor))
    }

    /// 报告这个页面打开 / 关闭（放在弹出页最外层、或推入的页面上）
    func tourScreen(_ name: String) -> some View {
        onAppear { TutorialCenter.shared.screen(name, open: true) }
            .onDisappear { TutorialCenter.shared.screen(name, open: false) }
    }

    /// 这个页面开着时用户正忙（训练中、户外记录中）：不弹「第一次用这里？」提示
    func tourBusy(_ name: String) -> some View {
        onAppear { TutorialCenter.shared.setBusy(name, true) }
            .onDisappear { TutorialCenter.shared.setBusy(name, false) }
    }

    /// 引导让这个页面做某件事（打开某个页面、滚到某一行、换成示例数据）
    func onTourRequest(_ action: TourAction, perform: @escaping () -> Void) -> some View {
        modifier(TourRequestModifier(action: action, perform: perform))
    }
}

private struct TourRequestModifier: ViewModifier {
    let action: TourAction
    let perform: () -> Void
    @State private var center = TutorialCenter.shared

    func body(content: Content) -> some View {
        content
            .onAppear { take() }
            .onChange(of: center.requests) { take() }
    }

    private func take() {
        guard center.take(action) else { return }
        // 等页面这一轮布局完成
        DispatchQueue.main.async { perform() }
    }
}

/// 位置用 UIKit 换算到窗口坐标：工具栏按钮、弹出页都在各自的宿主视图里，SwiftUI 的 .global 不一定是窗口坐标
private struct TourAnchorModifier: ViewModifier {
    let anchor: TourAnchor?
    @State private var probe = ProbeHolder()

    func body(content: Content) -> some View {
        if let anchor {
            content
                .background {
                    GeometryReader { g in
                        Color.clear
                            .onAppear { report(anchor) }
                            .onChange(of: g.frame(in: .global)) { report(anchor) }
                    }
                    .overlay { AnchorProbe(holder: probe) }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                .onDisappear {
                    // 同一个锚点换到了另一个视图上（如逐边时勾选框移到左侧一行）：新视图已经登记过，不要清掉
                    let center = TutorialCenter.shared
                    if let v = center.anchorProbes[anchor]?.view, v !== probe.view, v.window != nil { return }
                    center.anchors[anchor] = nil
                    center.anchorProbes[anchor] = nil
                }
        } else {
            content
        }
    }

    /// 限流：滚动（尤其是带动画的长距离滚动）时每帧都会变，最多每 0.1 秒读一次；停下后的最后位置一定会读到
    private func report(_ anchor: TourAnchor) {
        guard !probe.pending else { return }
        probe.pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            probe.pending = false
            guard let v = probe.view, v.window != nil else { return }
            let r = v.convert(v.bounds, to: nil).integral
            let center = TutorialCenter.shared
            if center.anchorProbes[anchor]?.view !== v { center.anchorProbes[anchor] = TourProbeRef(v) }
            if center.anchors[anchor] != r { center.anchors[anchor] = r }
        }
    }
}

private final class ProbeHolder {
    weak var view: UIView?
    /// 已经排了一次读取
    var pending = false
}

private struct AnchorProbe: UIViewRepresentable {
    let holder: ProbeHolder
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        holder.view = v
        return v
    }
    func updateUIView(_ uiView: UIView, context: Context) { holder.view = uiView }
}

// MARK: - 标签栏、返回按钮的位置（SwiftUI 不提供，在 UIKit 视图里找）

@MainActor
enum BarLocator {
    /// App 自己的窗口（不是引导浮层）
    static func appWindow() -> UIWindow? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).filter { !($0 is TourWindow) }
        return windows.first { $0.isKeyWindow } ?? windows.first
    }

    static var safeArea: UIEdgeInsets { appWindow()?.safeAreaInsets ?? .zero }

    static func tabFrames(count: Int) -> [CGRect] {
        guard let window = appWindow(), let bar = all(UITabBar.self, in: window).last(where: visible) else { return [] }
        var buttons: [CGRect] = []
        visit(bar) { v in
            let name = NSStringFromClass(type(of: v))
            guard name.contains("TabButton") || name.contains("TabBarButton"), !v.isHidden else { return false }
            let r = v.convert(v.bounds, to: nil)
            if r.width > 1, r.height > 1 { buttons.append(r) }
            return true
        }
        buttons.sort { $0.minX < $1.minX }
        if buttons.count == count { return buttons }
        let r = bar.convert(bar.bounds, to: nil)
        let w = r.width / CGFloat(count)
        return (0..<count).map { CGRect(x: r.minX + CGFloat($0) * w, y: r.minY, width: w, height: min(r.height, 60)) }
    }

    /// 最上层页面导航栏左上角的返回按钮
    static func backButton() -> CGRect? {
        guard let window = appWindow() else { return nil }
        let bars = all(UINavigationBar.self, in: window).filter(visible)
        guard let bar = bars.last else { return nil }
        let barRect = bar.convert(bar.bounds, to: nil)
        var found: CGRect?
        visit(bar) { v in
            guard found == nil, !v.isHidden, v.alpha > 0.01 else { return true }
            let name = NSStringFromClass(type(of: v))
            if name.contains("BackButton") || v.accessibilityIdentifier == "BackButton" {
                let r = v.convert(v.bounds, to: nil)
                if r.width > 1, r.minX < barRect.midX { found = r; return true }
            }
            return false
        }
        return found
    }

    private static func visible(_ v: UIView) -> Bool {
        guard v.window != nil, !v.isHidden, v.alpha > 0.01 else { return false }
        var p = v.superview
        while let s = p { if s.isHidden || s.alpha < 0.01 { return false }; p = s.superview }
        let r = v.convert(v.bounds, to: nil)
        return r.width > 1 && r.height > 1 && (v.window?.bounds.intersects(r) ?? false)
    }

    private static func all<T: UIView>(_ type: T.Type, in view: UIView) -> [T] {
        var out: [T] = []
        func walk(_ v: UIView) {
            if let t = v as? T { out.append(t) }
            v.subviews.forEach(walk)
        }
        walk(view)
        return out
    }

    /// 深度优先；`body` 返回 true 时不再看它的子视图
    private static func visit(_ view: UIView, _ body: (UIView) -> Bool) {
        for s in view.subviews where !body(s) { visit(s, body) }
    }
}

// MARK: - 浮层窗口：盖在所有页面（包括弹出页）上面；只拦下气泡、压暗处和被拦下的亮洞，其余触摸交给 App

final class TourWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let blocks = MainActor.assumeIsolated { TutorialCenter.shared.hitRegion.blocks(point) }
        return blocks ? super.hitTest(point, with: event) : nil
    }
}

@MainActor
private enum TourWindowHost {
    static var window: TourWindow?

    static func update(active: Bool) {
        if !active {
            window?.isHidden = true
            window = nil
            return
        }
        guard window == nil, let scene = BarLocator.appWindow()?.windowScene else { return }
        let w = TourWindow(windowScene: scene)
        w.windowLevel = .normal + 1
        let host = UIHostingController(rootView: TourOverlayRoot())
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.backgroundColor = .clear
        w.isHidden = false
        window = w
    }
}

/// 挂在主界面 TabView 上：同步当前标签、启动时询问、管理浮层窗口和演示页
struct TourHost: ViewModifier {
    @Binding var tab: Int
    @State private var center = TutorialCenter.shared

    func body(content: Content) -> some View {
        content
            .onAppear {
                center.tabChanged(tab)
                center.onLaunch()
                TourWindowHost.update(active: center.phase != .idle)
            }
            .onChange(of: tab) { _, t in center.tabChanged(t) }
            .onChange(of: center.phase == .idle) { _, idle in TourWindowHost.update(active: !idle) }
            .onTourRequest(TourChapter.switchTab(0)) { tab = 0 }
            .sheet(isPresented: $center.demoSheet) { TourDemoSheet() }
            #if DEBUG
            .overlay(alignment: .topLeading) {
                if UserDefaults.standard.bool(forKey: "tourDataProbe") { TourDataProbe() }
            }
            #endif
    }
}

private struct TourOverlayRoot: View {
    @State private var center = TutorialCenter.shared

    var body: some View {
        Group {
            switch center.phase {
            case .idle:
                Color.clear
            case .offer:
                TourOfferView(start: { center.acceptOffer() }, skip: { center.declineOffer() })
                    .onAppear { center.hitRegion = TourHitRegion(dimmed: true) }
            case .running(let p):
                TourStepOverlay(progress: p)
            case .prompt:
                if let c = center.promptChapter {
                    TourPromptView(chapter: c)
                }
            }
        }
        .ignoresSafeArea()
    }
}

/// 进入新功能时的提示：顶部一个小气泡，不压暗、不挡操作
private struct TourPromptView: View {
    let chapter: TourChapter
    @State private var center = TutorialCenter.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        VStack {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: chapter.symbol)
                        .font(.title3)
                        .foregroundStyle(Color.brand)
                        .frame(width: 36, height: 36)
                        .background(Color.brand.opacity(0.12), in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("第一次用这里？跟着走一遍").font(.headline)
                        Text("「\(chapter.title)」，只演示，不会记录").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                }
                HStack(spacing: 8) {
                    Button("不再提示") { center.neverPrompt() }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("tour-prompt-never")
                    Spacer()
                    Button("以后再说") { center.laterPrompt() }
                        .font(.subheadline)
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("tour-prompt-later")
                    Button("开始") { center.acceptPrompt() }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.borderedProminent)
                        .tint(Color.brand)
                        .accessibilityIdentifier("tour-prompt-start")
                }
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.brand.opacity(0.35), lineWidth: 1))
            .shadow(color: .black.opacity(0.2), radius: 14, y: 6)
            .frame(maxWidth: 420)
            .padding(.horizontal, 16)
            .padding(.top, BarLocator.safeArea.top + 52)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                // 只有气泡接住触摸，页面其余部分照常可用
                center.hitRegion = TourHitRegion(bubble: $0)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("tour-prompt")
            .offset(y: shown || reduceMotion ? 0 : -40)
            .opacity(shown || reduceMotion ? 1 : 0)
            Spacer()
        }
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.35)) { shown = true }
            AccessibilityNotification.Announcement("第一次用这里？可以跟着引导走一遍「\(chapter.title)」").post()
        }
    }
}

/// 开始前问一句：要不要跟着引导走一遍
struct TourOfferView: View {
    let start: () -> Void
    let skip: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            VStack(spacing: 16) {
                Image(systemName: "hand.point.up.left.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Color.brand)
                    .frame(width: 72, height: 72)
                    .background(Color.brand.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)
                VStack(spacing: 6) {
                    Text("要不要跟着引导走一遍？").font(.title3.bold())
                    Text("大约 1 分钟，只演示，不会记录").font(.subheadline).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 10) {
                    Button(action: start) {
                        Text("开始引导").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.brand)
                    .accessibilityIdentifier("tour-start")
                    Button(action: skip) {
                        Text("跳过，以后在设置里可以再看")
                            .font(.subheadline)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("tour-decline")
                }
            }
            .padding(24)
            .frame(maxWidth: 360)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24))
            .shadow(color: .black.opacity(0.2), radius: 20, y: 8)
            .padding(24)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
    }
}

/// 引导的一步：压暗屏幕、在真实控件上挖一个亮洞，旁边一个带箭头的气泡
private struct TourStepOverlay: View {
    let progress: TourProgress
    @State private var center = TutorialCenter.shared
    @State private var bubbleFrame = CGRect(x: 0, y: 0, width: 300, height: 120)
    /// 等了一会儿还是找不到要指向的控件
    @State private var missing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Mode: Equatable {
        case spotlight(CGRect)
        case centered
        case floating
        case waiting
    }

    var body: some View {
        GeometryReader { geo in
            let bounds = CGRect(origin: .zero, size: geo.size)
            let target = progress.target(currentTab: center.tab)
            let hole = holeRect(target, bounds: bounds)
            let mode: Mode = target == nil ? .centered : hole.map { .spotlight($0) } ?? (missing ? .floating : .waiting)
            let passes = progress.passesThrough(currentTab: center.tab)
            ZStack(alignment: .topLeading) {
                dim(mode)
                if case .spotlight(let h) = mode, !passes {
                    // 被引导拦下的控件：点了只进入下一步（保存 / 开始之类的点了没反应）
                    // 无障碍元素放在 .position 之前：否则它的范围是整屏（VoiceOver / 界面测试点到屏幕中间）
                    Color.clear
                        .contentShape(Rectangle())
                        .frame(width: h.width, height: h.height)
                        .onTapGesture { center.tapTarget() }
                        .accessibilityElement()
                        .accessibilityLabel(title)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityHint(progress.current?.kind == .blocked ? "引导中不可用" : "进入下一步")
                        .accessibilityAction { center.tapTarget() }
                        .position(x: h.midX, y: h.midY)
                }
                switch mode {
                case .spotlight(let h):
                    pointedBubble(hole: h, bounds: bounds)
                case .centered:
                    bubble(arrow: nil).position(x: bounds.midX, y: bounds.midY)
                case .floating:
                    bubble(arrow: nil)
                        .position(x: bounds.midX, y: BarLocator.safeArea.top + 60 + bubbleFrame.height / 2)
                case .waiting:
                    EmptyView()
                }
            }
            .frame(width: bounds.width, height: bounds.height)
            .animation(reduceMotion ? nil : .spring(duration: 0.35), value: mode)
            .onChange(of: region(mode, passes: passes), initial: true) { _, r in center.hitRegion = r }
            .task(id: "\(progress.chapter)-\(progress.index)-\(String(describing: target))-\(hole == nil)") {
                missing = false
                refreshBars(target)
                guard target != nil else { return }
                // 页面切换、弹出页动画期间控件还没登记好：多找几次；找到后也继续跟着（滚动、弹出页拖动）
                var tries = 0
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(200))
                    if Task.isCancelled { return }
                    refreshBars(target)
                    if hole == nil {
                        tries += 1
                        if tries == 8 {
                            center.anchorMissing()
                            missing = true
                        }
                    }
                }
            }
        }
        .ignoresSafeArea()
        .onChange(of: announcement, initial: true) { _, text in
            AccessibilityNotification.Announcement(text).post()
        }
    }

    private var title: String { progress.title(currentTab: center.tab) }
    private var detail: String? { progress.detail(currentTab: center.tab) }
    private var announcement: String {
        "引导第 \(progress.counter.replacingOccurrences(of: "/", with: " 步，共 ")) 步：" + title + (detail.map { "，" + $0 } ?? "")
    }

    private func region(_ mode: Mode, passes: Bool) -> TourHitRegion {
        switch mode {
        case .spotlight(let h): TourHitRegion(dimmed: true, hole: h, holePassesThrough: passes, bubble: bubbleFrame)
        case .centered: TourHitRegion(dimmed: true, bubble: bubbleFrame)
        case .floating: TourHitRegion(bubble: bubbleFrame)
        case .waiting: TourHitRegion()
        }
    }

    /// 标签栏、返回按钮由 UIKit 找，随时更新
    private func refreshBars(_ target: TourAnchor?) {
        guard let target else { return }
        if target.tabIndex != nil {
            for (i, r) in BarLocator.tabFrames(count: TourChapter.tabNames.count).enumerated()
            where center.anchors[.tab(i)] != r { center.anchors[.tab(i)] = r }
        } else if target == .navBack {
            let r = BarLocator.backButton()
            if center.anchors[.navBack] != r { center.anchors[.navBack] = r }
        } else if let v = center.anchorProbes[target]?.view {
            // 直接读探针的位置：页面返回后 SwiftUI 可能不再回调变化
            let r: CGRect? = v.window == nil ? nil : v.convert(v.bounds, to: nil).integral
            if let r, center.anchors[target] != r { center.anchors[target] = r }
        }
    }

    /// 控件在浮层里的位置（加一点边距）；不在屏幕上返回 nil
    private func holeRect(_ target: TourAnchor?, bounds: CGRect) -> CGRect? {
        guard let target, let r = center.anchors[target] else { return nil }
        guard r.width > 1, r.height > 1, bounds.contains(CGPoint(x: r.midX, y: r.midY)) else { return nil }
        let pad: CGFloat = target.tabIndex != nil ? 2 : 6
        return r.insetBy(dx: -pad, dy: -pad).intersection(bounds)
    }

    @ViewBuilder
    private func dim(_ mode: Mode) -> some View {
        switch mode {
        case .floating, .waiting:
            Color.clear.allowsHitTesting(false)
        case .centered, .spotlight:
            let hole: CGRect = if case .spotlight(let h) = mode { h } else { .zero }
            SpotlightShape(hole: hole)
                .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
                // 压暗的地方点了没反应
                .contentShape(SpotlightShape(hole: hole), eoFill: true)
                .onTapGesture {}
                .accessibilityHidden(true)
        }
    }

    private func pointedBubble(hole: CGRect, bounds: CGRect) -> some View {
        let safe = BarLocator.safeArea
        let gap: CGFloat = 12
        let h = bubbleFrame.height
        let spaceBelow = bounds.maxY - safe.bottom - hole.maxY
        let spaceAbove = hole.minY - safe.top
        let below = spaceBelow >= h + gap + 8 || spaceBelow > spaceAbove
        let half = bubbleFrame.width / 2
        let x = min(max(hole.midX, bounds.minX + 16 + half), bounds.maxX - 16 - half)
        let rawY = below ? hole.maxY + gap + h / 2 : hole.minY - gap - h / 2
        let y = min(max(rawY, safe.top + h / 2 + 4), bounds.maxY - safe.bottom - h / 2 - 4)
        let arrowX = min(max(hole.midX - x, -half + 24), half - 24)
        return bubble(arrow: (below ? .top : .bottom, arrowX)).position(x: x, y: y)
    }

    private func bubble(arrow: (Edge, CGFloat)?) -> some View {
        TourBubble(counter: progress.counter, title: title, detail: detail,
                   showsNext: progress.showsNext(currentTab: center.tab),
                   isLast: progress.isLast, arrow: arrow,
                   next: { center.next() }, exit: { center.finish() })
            .frame(width: min(UIScreen.main.bounds.width - 32, 340))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { f in
                // 位置由高度算出：浮点误差会让位置和高度来回差 0.00001，无限重新布局；变化不到半点就不更新
                let d = bubbleFrame
                if abs(f.minX - d.minX) > 0.5 || abs(f.minY - d.minY) > 0.5
                    || abs(f.width - d.width) > 0.5 || abs(f.height - d.height) > 0.5 { bubbleFrame = f }
            }
    }
}

/// 整屏压暗，挖掉一个圆角矩形
private struct SpotlightShape: Shape {
    var hole: CGRect

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(.init(hole.origin.x, hole.origin.y), .init(hole.size.width, hole.size.height)) }
        set { hole = CGRect(x: newValue.first.first, y: newValue.first.second, width: newValue.second.first, height: newValue.second.second) }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path(rect.insetBy(dx: -200, dy: -200))
        if hole.width > 0, hole.height > 0 {
            let r = min(hole.height / 2, 14)
            p.addRoundedRect(in: hole, cornerSize: CGSize(width: r, height: r))
        }
        return p
    }
}

/// 气泡：步数、一句指令、按钮
struct TourBubble: View {
    let counter: String
    let title: String
    let detail: String?
    /// 显示「下一步」（说明、被拦下的保存 / 开始）；否则显示「跳过这步」，等用户去点
    let showsNext: Bool
    let isLast: Bool
    var arrow: (Edge, CGFloat)?
    let next: () -> Void
    let exit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(counter)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.brand)
                    .accessibilityLabel("第 \(counter.replacingOccurrences(of: "/", with: " 步，共 ")) 步")
                Spacer()
                Button("退出引导", action: exit)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("tour-exit")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                if let detail {
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilitySortPriority(1)
            HStack {
                Spacer()
                if showsNext {
                    Button(isLast ? "完成" : "下一步", action: next)
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.borderedProminent)
                        .tint(Color.brand)
                        .accessibilityIdentifier("tour-next")
                } else {
                    Button("跳过这步", action: next)
                        .font(.subheadline)
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("tour-skip-step")
                }
            }
        }
        .padding(16)
        .background {
            BubbleShape(arrow: arrow)
                .fill(Color(.secondarySystemGroupedBackground))
                .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tour-bubble")
    }
}

/// 圆角矩形 + 指向控件的小三角
private struct BubbleShape: Shape {
    var arrow: (Edge, CGFloat)?

    func path(in rect: CGRect) -> Path {
        var p = Path(roundedRect: rect, cornerRadius: 16)
        guard let (edge, dx) = arrow else { return p }
        let x = rect.midX + dx
        let w: CGFloat = 10, h: CGFloat = 9
        if edge == .top {
            p.move(to: CGPoint(x: x - w, y: rect.minY + 1))
            p.addLine(to: CGPoint(x: x, y: rect.minY - h))
            p.addLine(to: CGPoint(x: x + w, y: rect.minY + 1))
        } else {
            p.move(to: CGPoint(x: x - w, y: rect.maxY - 1))
            p.addLine(to: CGPoint(x: x, y: rect.maxY + h))
            p.addLine(to: CGPoint(x: x + w, y: rect.maxY - 1))
        }
        p.closeSubpath()
        return p
    }
}

// MARK: - 演示页（教怎么关闭弹出的页面）

private struct TourDemoSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label("这是一个示例页面", systemImage: "rectangle.on.rectangle")
                    Text("弹出的页面都可以点左上角关闭，也可以向下滑关闭。")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("示例")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }.tourAnchor("demo.close")
                }
            }
        }
        .presentationDetents([.medium])
        .tourScreen(TourChapter.demoSheetScreen)
    }
}

// MARK: - 设置 → 使用指南：章节列表

/// 设置里的「使用指南」入口
struct TutorialSettingsRows: View {
    var body: some View {
        NavigationLink { TutorialChaptersView() } label: {
            Label("使用指南", systemImage: "questionmark.circle")
        }
        .accessibilityIdentifier("tutorial-replay")
        .tourAnchor("settings.guide")
    }
}

/// 全部章节：已学的打 ✓，点一章开始这一章的引导
struct TutorialChaptersView: View {
    @State private var center = TutorialCenter.shared
    /// 开关存在 UserDefaults，不在观察范围里：改了以后刷新
    @State private var promptsRevision = 0

    var body: some View {
        let chapters = TourChapter.all(TutorialCenter.context)
        let done = chapters.filter { center.state.isDone($0.id) }.count
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("已学 \(done)/\(chapters.count) 章").font(.headline)
                    ProgressView(value: Double(done), total: Double(max(chapters.count, 1))).tint(Color.brand)
                }
                .padding(.vertical, 4)
            } footer: {
                Text("每一章跟着气泡点一遍真实的页面。只是演示：保存、开始之类的按钮在引导中不会生效，示例数据不会保存。")
            }
            Section {
                Toggle("进入新功能时提示引导", isOn: Binding(get: { !center.state.promptsDisabled },
                                                     set: { center.state.promptsDisabled = !$0; promptsRevision += 1 }))
                    .tint(Color.brand)
                    .accessibilityIdentifier("tour-prompts-toggle")
                    .id(promptsRevision)
            } footer: {
                Text("第一次打开某个功能时，在顶部问一句要不要跟着走一遍。")
            }
            Section {
                ForEach(chapters) { c in
                    Button { center.startChapter(c.id) } label: {
                        HStack {
                            Label(c.title, systemImage: c.symbol).foregroundStyle(.primary)
                            Spacer()
                            if center.state.isDone(c.id) {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.brand)
                                    .accessibilityLabel("已学")
                            } else {
                                Text("\(c.steps.count) 步").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityIdentifier("tour-chapter-\(c.id)")
                }
            }
        }
        .navigationTitle("使用指南")
        .navigationBarTitleDisplayMode(.inline)
        .tourScreen("tourList")
        // 刷新 ✓（章节走完后回到这一页）
        .id(center.phase == .idle)
    }
}

#if DEBUG

/// 界面测试用（`-tourDataProbe YES`）：把各类记录的条数放在一个隐藏的无障碍元素里，检查引导没有产生数据
struct TourDataProbe: View {
    @Query private var foods: [FoodEntry]
    @Query private var sessions: [WorkoutSession]
    @Query private var records: [WorkoutRecord]
    @Query private var customFoods: [CustomFood]
    @Query private var weights: [WeightRecord]

    var body: some View {
        let text = "food:\(foods.count) session:\(sessions.count) active:\(sessions.filter(\.isActive).count) record:\(records.count) custom:\(customFoods.count) weight:\(weights.count)"
        Color.clear
            .frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityLabel(text)
            .accessibilityIdentifier("tour-data-probe")
            .allowsHitTesting(false)
    }
}
#endif
