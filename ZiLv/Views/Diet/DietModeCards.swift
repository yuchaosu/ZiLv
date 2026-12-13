import SwiftUI
import SwiftData

/// 首页预算卡顶部：当前饮食模式与今天的状态（进食窗口倒计时、轻断食日、高碳 / 低碳日、碳水剩余）
struct DietModeStatusRow: View {
    @Bindable var profile: UserProfile
    let date: Date
    let day: DietPlanner.Day
    let intake: Nutrition

    var body: some View {
        let isToday = Calendar.current.isDateInToday(date)
        NavigationLink { DietModeSettingsView(profile: profile) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: day.mode.symbol).foregroundStyle(day.mode == .vlcd ? .red : Color.brand)
                    Text(title).font(.subheadline.bold())
                    Spacer()
                    if day.mode == .timeRestricted && isToday {
                        TimelineView(.periodic(from: .now, by: 30)) { ctx in
                            windowStatus(now: ctx.date)
                        }
                    } else if day.kind == .low {
                        Text("轻断食日 · \(Int(day.targets.calories)) 千卡").font(.caption.bold())
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color.orange.opacity(0.18), in: Capsule()).foregroundStyle(.orange)
                    } else if day.kind == .highCarb || day.kind == .lowCarb {
                        Text(day.kind.title).font(.caption.bold())
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color.carbsColor.opacity(0.18), in: Capsule()).foregroundStyle(Color.carbsColor)
                    }
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
                if day.mode == .lowCarb || day.mode == .keto {
                    let left = day.targets.carbs - intake.carbs
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(left >= 0 ? "碳水还剩" : "碳水已超出").font(.caption).foregroundStyle(.secondary)
                        Text("\(Int(abs(left)))").font(.title2.bold().monospacedDigit())
                            .foregroundStyle(left >= 0 ? Color.carbsColor : .orange)
                        Text("/ \(Int(day.targets.carbs)) g").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var title: String {
        switch day.mode {
        case .timeRestricted: return "限时进食 \(profile.fastingSchedule.title)"
        default: return day.mode.title + (profile.dietHighProtein && day.mode != .highProtein ? " + 高蛋白" : "")
        }
    }

    @ViewBuilder
    private func windowStatus(now: Date) -> some View {
        let state = profile.dietSettings.window.state(at: now)
        let eating: Bool = { if case .eating = state { return true } else { return false } }()
        Text(EatingWindow.statusText(state, now: now))
            .font(.caption.bold().monospacedDigit())
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background((eating ? Color.green : Color.brand).opacity(0.18), in: Capsule())
            .foregroundStyle(eating ? Color.green : Color.brand)
            .accessibilityIdentifier("fasting-status")
    }
}

/// 首页：安全提醒（减重过快、长期低于下限）+ 保肌提醒
struct DietSafetyCard: View {
    let warnings: [String]
    /// 首页的智能建议（排在规则提醒前面）
    var coach: [CoachLine] = []
    var body: some View {
        let lines = CoachAdvice.merged(rules: warnings, coach: coach)
        if !lines.isEmpty {
            Card {
                AdviceLinesView(lines: lines, font: .footnote) { w in
                    Label(w, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
                }
            }
        }
    }
}

// MARK: - 211 餐盘

enum PlateGroup: String, CaseIterable {
    case veg, protein, staple, other
    var title: String {
        switch self {
        case .veg: return "蔬菜"
        case .protein: return "蛋白质"
        case .staple: return "主食"
        case .other: return "其他"
        }
    }
    var color: Color {
        switch self {
        case .veg: return .green
        case .protein: return .proteinColor
        case .staple: return .carbsColor
        case .other: return .gray
        }
    }
}

/// 按食材的营养构成粗略归类（没有食物分类数据时的估算）
enum Plate211 {
    static func group(per100 p: Per100) -> PlateGroup {
        let kcal = max(p.kcal, 1)
        if p.kcal <= 60 && p.carbs >= p.protein { return .veg }
        if p.protein * 4 / kcal >= 0.3 { return .protein }
        if p.carbs * 4 / kcal >= 0.45 { return .staple }   // 水果也算主食
        return .other
    }

    /// 一餐各类的克数
    static func grams(_ entries: [FoodEntry]) -> [PlateGroup: Double] {
        var out: [PlateGroup: Double] = [:]
        for e in entries {
            let list = e.ingredients
            if !list.isEmpty {
                for i in list { out[group(per100: i.per100), default: 0] += i.grams }
            } else if e.grams > 0 {
                let k = 100 / e.grams
                out[group(per100: Per100(kcal: e.calories * k, protein: e.protein * k, carbs: e.carbs * k, fat: e.fat * k)), default: 0] += e.grams
            }
        }
        return out
    }

    /// 是否接近 2 : 1 : 1，给出一句话建议
    static func verdict(_ g: [PlateGroup: Double]) -> (ok: Bool, text: String) {
        let total = PlateGroup.allCases.filter { $0 != .other }.reduce(0) { $0 + (g[$1] ?? 0) }
        guard total > 0 else { return (false, "还没有记录") }
        let veg = (g[.veg] ?? 0) / total, pro = (g[.protein] ?? 0) / total, sta = (g[.staple] ?? 0) / total
        var tips: [String] = []
        if veg < 0.4 { tips.append("蔬菜再多一些") }
        if pro < 0.15 { tips.append("加一份蛋白质") }
        if sta > 0.35 { tips.append("主食少一点") }
        return tips.isEmpty ? (true, "接近 2:1:1，很好") : (false, tips.joined(separator: "，"))
    }
}

/// 一餐的餐盘比例条
struct PlateRatioRow: View {
    let entries: [FoodEntry]
    var body: some View {
        let g = Plate211.grams(entries)
        let total = max(PlateGroup.allCases.reduce(0) { $0 + (g[$1] ?? 0) }, 1)
        let v = Plate211.verdict(g)
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                HStack(spacing: 1) {
                    ForEach(PlateGroup.allCases, id: \.self) { k in
                        let w = (g[k] ?? 0) / total
                        if w > 0 { k.color.frame(width: max(2, geo.size.width * w - 1)) }
                    }
                }
            }
            .frame(height: 8).clipShape(Capsule())
            HStack(spacing: 8) {
                ForEach(PlateGroup.allCases.filter { (g[$0] ?? 0) > 0 }, id: \.self) { k in
                    Text("\(k.title) \(Int(((g[k] ?? 0) / total * 100).rounded()))%").font(.caption2).foregroundStyle(k.color)
                }
                Spacer()
                Label(v.text, systemImage: v.ok ? "checkmark.circle.fill" : "lightbulb")
                    .font(.caption2).foregroundStyle(v.ok ? Color.green : .orange)
            }
        }
    }
}

// MARK: - 代餐快捷记录

struct MealReplacementQuickLog: View {
    @Bindable var profile: UserProfile
    let date: Date
    let dayTotal: Double
    @Environment(\.modelContext) private var context
    @Environment(HealthKitManager.self) private var health

    var body: some View {
        if let m = profile.mealReplacement {
            let floor = CalorieCalculator.sexFloor(profile.sex)
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    let e = FoodEntry(date: date.withCurrentTime(), meal: MealType.suggested(for: date.withCurrentTime()), name: m.name, grams: m.grams,
                                      calories: m.calories, protein: m.protein, carbs: m.carbs, fat: m.fat, source: .manual, note: "代餐")
                    RecordStore.addFood(e, context: context, health: health)
                } label: {
                    Label("记一份代餐：\(m.name) \(Int(m.calories)) 千卡", systemImage: "plus.circle.fill")
                }
                Text(dayTotal < floor
                     ? "代餐替代 \(profile.mealReplacementCount) 餐；其余餐正常吃，全天至少 \(Int(floor)) 千卡（还差 \(Int(floor - dayTotal))）。"
                     : "代餐替代 \(profile.mealReplacementCount) 餐，全天已达到建议下限 \(Int(floor)) 千卡。")
                    .font(.caption).foregroundStyle(dayTotal < floor ? .orange : .secondary)
            }
        } else {
            NavigationLink("设置我的代餐") { DietModeSettingsView(profile: profile) }
        }
    }
}

/// 进食窗口外记录的温和提醒（浮层，几秒后自动消失）
struct DietNoticeOverlay: ViewModifier {
    @State private var notice = DietNotice.shared
    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let m = notice.message {
                Label(m, systemImage: "clock.badge.exclamationmark")
                    .font(.footnote)
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                    .padding(.horizontal)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { notice.message = nil }
                    .task(id: m) {
                        try? await Task.sleep(for: .seconds(5))
                        withAnimation { notice.message = nil }
                    }
            }
        }
        .animation(.default, value: notice.message)
    }
}
