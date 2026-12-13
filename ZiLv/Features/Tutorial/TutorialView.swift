import SwiftUI

/// 指南里的一页：一个大图标 + 标题 + 几条要点（只用 SF Symbols，不放截图）
struct TutorialPage: Identifiable {
    struct Point: Identifiable {
        let symbol: String
        let text: String
        var id: String { text }
    }
    let symbol: String
    let title: String
    let subtitle: String
    let points: [Point]
    var id: String { title }
}

enum TutorialContent {
    private typealias P = TutorialPage.Point

    /// 完整指南（内容版本 `TutorialState.contentVersion`）
    static let pages: [TutorialPage] = [
        TutorialPage(symbol: "house.fill", title: "首页：今天一眼看完",
                     subtitle: "打开就知道今天还能吃多少、要练什么。",
                     points: [P(symbol: "flame", text: "今日预算：按你的身体数据和目标算出的每日热量"),
                              P(symbol: "fork.knife.circle", text: "还可以吃：减去已记录的饮食，剩下的热量和三大营养素"),
                              P(symbol: "figure.strengthtraining.traditional", text: "训练卡片：今天按计划练什么，点一下开始"),
                              P(symbol: "bolt.fill", text: "随时练：计划外练一两个动作，几组就走")]),
        TutorialPage(symbol: "fork.knife", title: "记饮食",
                     subtitle: "在「饮食」页点右上角 ＋。",
                     points: [P(symbol: "magnifyingglass", text: "搜索食物库"),
                              P(symbol: "barcode.viewfinder", text: "扫条码、拍营养成分表，存成自己的食物"),
                              P(symbol: "frying.pan", text: "自制菜谱 / 一锅：填整锅熟重，每顿按克记"),
                              P(symbol: "list.bullet.rectangle", text: "管理我的食材 / 成品"),
                              P(symbol: "pencil", text: "数量由你自己填，不会替你猜")]),
        TutorialPage(symbol: "figure.run", title: "训练",
                     subtitle: "滚动计划按顺序往下排，不怕哪天没练。",
                     points: [P(symbol: "calendar.badge.clock", text: "今天休息、跳过、换成别的训练日，后面自动顺延"),
                              P(symbol: "airplane", text: "出差：循环暂停、不占休息预算，也能记出差训练"),
                              P(symbol: "bolt.fill", text: "随时练：不打乱计划，照常记进历史"),
                              P(symbol: "scalemass", text: "单位与步长：公斤 / 磅、每次加减多少，可按器械设置"),
                              P(symbol: "point.topleft.down.to.point.bottomright.curvepath", text: "轨迹分析：录一段视频看杠铃轨迹和速度")]),
        TutorialPage(symbol: "applewatch", title: "Apple Watch",
                     subtitle: "手机放一边，用手表练。",
                     points: [P(symbol: "play.circle", text: "在手表上直接开始今天的训练"),
                              P(symbol: "checkmark.circle", text: "自动识别一组做完，帮你记组"),
                              P(symbol: "point.topleft.down.to.point.bottomright.curvepath", text: "腕部轨迹：练的时候记下动作轨迹，同步回手机查看"),
                              P(symbol: "mountain.2", text: "户外：徒步、跑步、骑行记录路线和海拔")]),
        TutorialPage(symbol: "calendar", title: "日历与统计",
                     subtitle: "每天一个圆环，坚持一目了然。",
                     points: [P(symbol: "circle.circle", text: "圆环显示每天的饮食和训练完成情况"),
                              P(symbol: "chart.xyaxis.line", text: "体重趋势、部位训练量、个人纪录"),
                              P(symbol: "hand.tap", text: "点某一天查看当天的详细记录")]),
        TutorialPage(symbol: "person.crop.circle", title: "我的",
                     subtitle: "身体数据、体重记录和所有设置。",
                     points: [P(symbol: "gearshape", text: "设置：通知、健康、单位、AI 设置等都在二级菜单里"),
                              P(symbol: "sparkles", text: "智能分析：配置服务商后一键分析，结果写进各页建议（可选）"),
                              P(symbol: "lock.iphone", text: "数据只保存在本机"),
                              P(symbol: "externaldrive.badge.timemachine", text: "设置 → 备份与导出，换手机前记得备份"),
                              P(symbol: "questionmark.circle", text: "想再看一遍：设置 → 使用指南")]),
    ]

    /// 各内容版本的新功能。以后 `contentVersion` 增加时在这里加上新版本的页面
    static let whatsNew: [Int: [TutorialPage]] = [
        1: [TutorialPage(symbol: "sparkles", title: "使用指南",
                         subtitle: "第一次使用时的简短介绍，随时可以重看。",
                         points: [P(symbol: "questionmark.circle", text: "设置 → 使用指南"),
                                  P(symbol: "text.bubble", text: "第一次进入某些页面时会有小提示，可以「不再提示」")])],
    ]

    static func whatsNewPages(_ versions: [Int]) -> [TutorialPage] { versions.flatMap { whatsNew[$0] ?? [] } }
}

/// 分页指南：左右滑或点「下一步」，右上角「跳过」，底部进度点
struct TutorialView: View {
    let pages: [TutorialPage]
    var header: String?
    var finishTitle: String
    let onFinish: () -> Void

    @State private var index: Int

    init(pages: [TutorialPage], header: String? = nil, finishTitle: String = "开始使用",
         initialIndex: Int = 0, onFinish: @escaping () -> Void) {
        self.pages = pages
        self.header = header
        self.finishTitle = finishTitle
        self.onFinish = onFinish
        _index = State(initialValue: min(max(0, initialIndex), max(0, pages.count - 1)))
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if let header {
                    Text(header).font(.subheadline.weight(.semibold)).foregroundStyle(Color.brand)
                }
                Spacer()
                Button("跳过") { onFinish() }
                    .accessibilityIdentifier("tutorial-skip")
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .frame(height: 44)

            TabView(selection: $index) {
                ForEach(Array(pages.enumerated()), id: \.offset) { i, page in
                    pageView(page).tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            dots.padding(.bottom, 16)

            Button {
                if index < pages.count - 1 { go(index + 1) } else { onFinish() }
            } label: {
                Text(index < pages.count - 1 ? "下一步" : finishTitle)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.brand)
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
            .accessibilityIdentifier("tutorial-next")
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .onAppear { if pages.isEmpty { onFinish() } }
    }

    private func go(_ i: Int) {
        if reduceMotion { index = i } else { withAnimation(.easeInOut) { index = i } }
    }

    private var dots: some View {
        HStack(spacing: 8) {
            ForEach(pages.indices, id: \.self) { i in
                Capsule()
                    .fill(i == index ? Color.brand : Color.secondary.opacity(0.3))
                    .frame(width: i == index ? 18 : 7, height: 7)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: index)
        .accessibilityElement()
        .accessibilityLabel("第 \(index + 1) 页，共 \(pages.count) 页")
    }

    private func pageView(_ page: TutorialPage) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: page.symbol)
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(Color.brand)
                    .frame(width: 96, height: 96)
                    .background(Color.brand.opacity(0.12), in: Circle())
                    .padding(.top, 24)
                    .accessibilityHidden(true)
                VStack(spacing: 6) {
                    Text(page.title).font(.title2.bold())
                    Text(page.subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(page.points) { p in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Image(systemName: p.symbol)
                                .foregroundStyle(Color.brand)
                                .frame(width: 24)
                                .accessibilityHidden(true)
                            Text(p.text).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(18)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// 主界面上的指南 / 新功能弹出（第一次使用、指南内容有新版本时）
struct TutorialLaunchModifier: ViewModifier {
    @State private var center = TutorialCenter.shared

    func body(content: Content) -> some View {
        content
            .onAppear { center.onLaunch() }
            .fullScreenCover(item: $center.presenting) { p in
                switch p {
                case .full:
                    TutorialView(pages: TutorialContent.pages) { center.finish() }
                case .whatsNew(let versions):
                    TutorialView(pages: TutorialContent.whatsNewPages(versions), header: "新功能", finishTitle: "知道了") { center.finish() }
                }
            }
    }
}

/// 设置里的「使用指南」：重看指南、重新显示页面提示
struct TutorialSettingsRows: View {
    @State private var showGuide = false
    @State private var tipsReset = false

    var body: some View {
        Button { showGuide = true } label: {
            Label("使用指南", systemImage: "questionmark.circle")
        }
        .accessibilityIdentifier("tutorial-replay")
        .fullScreenCover(isPresented: $showGuide) {
            TutorialView(pages: TutorialContent.pages, finishTitle: "完成") {
                TutorialCenter.shared.state.markSeen()
                showGuide = false
            }
        }
        Button {
            TutorialCenter.shared.resetTips()
            tipsReset = true
        } label: {
            LabeledContent {
                if tipsReset { Text("已恢复").foregroundStyle(.secondary) }
            } label: {
                Label("重新显示页面提示", systemImage: "text.bubble")
            }
        }
        .disabled(tipsReset)
    }
}

// MARK: - 页面提示

extension View {
    /// 第一次进入页面时在这个控件旁边弹出小提示（每个只显示一次）
    func coachMark(_ tip: TipID, enabled: Bool = true, arrowEdge: Edge = .top) -> some View {
        modifier(CoachMarkModifier(tip: tip, enabled: enabled, arrowEdge: arrowEdge))
    }
}

private struct CoachMarkModifier: ViewModifier {
    let tip: TipID
    let enabled: Bool
    let arrowEdge: Edge
    @State private var center = TutorialCenter.shared
    @State private var shown = false
    @State private var visible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .onAppear { visible = true }
            .onDisappear { visible = false }
            .task(id: "\(visible)-\(center.revision)-\(center.presenting?.id ?? "")-\(enabled)") {
                guard visible, enabled, !shown else { return }
                // 等页面和切换动画稳定后再弹出
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled, visible, center.canShow(tip) else { return }
                center.activeTip = tip
                var t = Transaction()
                t.disablesAnimations = reduceMotion
                withTransaction(t) { shown = true }
            }
            .popover(isPresented: $shown, arrowEdge: arrowEdge) {
                CoachMarkBubble(tip: tip) {
                    shown = false
                } disableAll: {
                    center.disableTips()
                    shown = false
                }
                .presentationCompactAdaptation(.popover)
            }
            .onChange(of: shown) { _, now in
                // 点「知道了」、点空白处、离开页面：都算显示过
                if !now, center.activeTip == tip { center.dismissTip(tip) }
            }
    }
}

struct CoachMarkBubble: View {
    let tip: TipID
    let dismiss: () -> Void
    let disableAll: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: tip.symbol)
                    .font(.title3)
                    .foregroundStyle(Color.brand)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(tip.title).font(.headline)
                    Text(tip.message).font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Button("不再提示", action: disableAll)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("知道了", action: dismiss)
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .tint(Color.brand)
                    .accessibilityIdentifier("tip-dismiss")
            }
        }
        .padding(16)
        .frame(width: 300)
    }
}
