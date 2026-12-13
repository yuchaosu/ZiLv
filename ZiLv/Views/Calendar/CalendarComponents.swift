import SwiftUI

/// 日历圆环配色：外圈（运动）、饼图（饮食达标）、饼图（吃得偏少）、超出部分
enum RingPalette: String, CaseIterable, Identifiable {
    case zilv, ocean, sunset, morandi, accessible, classic
    static let storageKey = "ring_palette"
    static var current: RingPalette {
        RingPalette(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .zilv
    }

    var id: String { rawValue }
    var title: String {
        switch self {
        case .zilv: return "紫律"
        case .ocean: return "海盐"
        case .sunset: return "暖阳"
        case .morandi: return "莫兰迪"
        case .accessible: return "色弱友好"
        case .classic: return "经典"
        }
    }
    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }

    var exercise: Color {
        switch self {
        case .zilv: return Self.rgb(0.48, 0.33, 0.94)
        case .ocean: return Self.rgb(0.18, 0.42, 1.00)
        case .sunset: return Self.rgb(1.00, 0.42, 0.24)
        case .morandi: return Self.rgb(0.78, 0.47, 0.49)
        case .accessible: return Self.rgb(0.00, 0.45, 0.70)
        case .classic: return Self.rgb(0.98, 0.24, 0.40)
        }
    }
    var diet: Color {
        switch self {
        case .zilv: return Self.rgb(0.78, 0.62, 1.00)
        case .ocean: return Self.rgb(0.12, 0.71, 0.66)
        case .sunset: return Self.rgb(0.96, 0.71, 0.25)
        case .morandi: return Self.rgb(0.55, 0.67, 0.57)
        case .accessible: return Self.rgb(0.00, 0.62, 0.45)
        case .classic: return Self.rgb(0.18, 0.78, 0.60)
        }
    }
    /// 吃得偏少（低于目标 90%）
    var dietLow: Color {
        switch self {
        case .zilv: return Self.rgb(0.86, 0.82, 0.97)
        case .ocean: return Self.rgb(0.58, 0.74, 0.84)
        case .sunset: return Self.rgb(0.97, 0.83, 0.60)
        case .morandi: return Self.rgb(0.66, 0.72, 0.79)
        case .accessible: return Self.rgb(0.34, 0.71, 0.91)
        case .classic: return Self.rgb(0.35, 0.62, 0.95)
        }
    }
    var overflow: Color {
        switch self {
        case .zilv: return Self.rgb(1.00, 0.62, 0.11)
        case .ocean: return Self.rgb(1.00, 0.62, 0.11)
        case .sunset: return Self.rgb(0.61, 0.24, 0.84)
        case .morandi: return Self.rgb(0.82, 0.55, 0.31)
        case .accessible: return Self.rgb(0.84, 0.37, 0.00)
        case .classic: return Self.rgb(0.92, 0.25, 0.20)
        }
    }
}

extension Color {
    static var exerciseRing: Color { RingPalette.current.exercise }
    static var dietRing: Color { RingPalette.current.diet }
    static var overflow: Color { RingPalette.current.overflow }
}

/// 饼图进度：超过 100% 时，超出部分以橙色从 12 点方向重新叠加，并标出百分比
struct OverflowPie: View {
    var progress: Double
    var color: Color = .dietRing
    var showLabel = true
    var label: String? = nil

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            ZStack {
                Circle().fill(color.opacity(0.15))
                PieSlice(fraction: min(progress, 1)).fill(color)
                if progress > 1 {
                    PieSlice(fraction: min(progress - 1, 1))
                        .fill(Color.overflow.gradient)
                        .shadow(color: .black.opacity(0.25), radius: 2)
                }
                if showLabel {
                    VStack(spacing: 0) {
                        Text(Comparator.pct(progress))
                            .font(.system(size: size * 0.2, weight: .bold).monospacedDigit())
                        if let label {
                            Text(label).font(.system(size: size * 0.12))
                        }
                    }
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.35), radius: 1.5)
                }
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

struct PieSlice: Shape {
    var fraction: Double
    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard fraction > 0 else { return p }
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        if fraction >= 0.9999 { p.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)); return p }
        p.move(to: c)
        p.addArc(center: c, radius: r, startAngle: .degrees(-90),
                 endAngle: .degrees(-90 + 360 * fraction), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// 圆环进度：超过 100% 时继续绕第二圈（与"健身"App 的圆环一致）
struct OverflowRing: View {
    var progress: Double
    var color: Color
    var lineWidth: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: lineWidth)
            Circle().trim(from: 0, to: min(progress, 1))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if progress > 1 {
                Circle().trim(from: 0, to: min(progress - 1, 1))
                    .stroke(color.mix(with: .black, by: 0.25), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: .black.opacity(0.3), radius: 1)
            }
        }
        .padding(lineWidth / 2)
    }
}

/// 日历中的一天：外圈 = 运动消耗 / 运动目标，内部饼图 = 饮食摄入 / 饮食目标
struct DayRingCell: View {
    var exercise: Double
    var diet: Double
    var lineWidth: CGFloat = 4

    var body: some View {
        ZStack {
            OverflowRing(progress: exercise, color: .exerciseRing, lineWidth: lineWidth)
            OverflowPie(progress: diet, color: dietColor(diet), showLabel: false)
                .padding(lineWidth * 1.9)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

func dietColor(_ progress: Double) -> Color {
    switch progress {
    case 0: return .dietRing
    case ..<0.9: return RingPalette.current.dietLow
    default: return .dietRing
    }
}

struct RingLegend: View {
    var body: some View {
        HStack(spacing: 14) {
            Label { Text("运动消耗") } icon: { Circle().stroke(Color.exerciseRing, lineWidth: 3).frame(width: 10) }
            Label { Text("饮食摄入") } icon: { Circle().fill(Color.dietRing).frame(width: 10) }
            Label { Text("超出") } icon: { Circle().fill(Color.overflow).frame(width: 10) }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }
}

struct CompareTable: View {
    var rows: [CompareRow]
    var currentLabel: String
    var previousLabel: String

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("").frame(maxWidth: .infinity, alignment: .leading)
                Text(currentLabel).frame(width: 92, alignment: .trailing)
                Text(previousLabel).frame(width: 92, alignment: .trailing)
                Text("").frame(width: 18)
            }
            .font(.caption).foregroundStyle(.secondary)
            ForEach(rows) { r in
                HStack {
                    Text(r.title).frame(maxWidth: .infinity, alignment: .leading)
                    Text(r.current).frame(width: 92, alignment: .trailing).monospacedDigit()
                    Text(r.previous).frame(width: 92, alignment: .trailing).monospacedDigit().foregroundStyle(.secondary)
                    Image(systemName: r.better == nil ? "equal" : (r.better! ? "arrow.up.circle.fill" : "arrow.down.circle.fill"))
                        .foregroundStyle(r.better == nil ? Color.secondary : (r.better! ? Color.brand : Color.orange))
                        .frame(width: 18)
                }
                .font(.subheadline)
            }
        }
    }
}

struct FindingRow: View {
    let finding: Finding
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(finding.title).font(.subheadline.weight(.medium))
                Text(finding.detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private var icon: String {
        switch finding.level {
        case .over: return "arrow.up.circle.fill"
        case .under: return "arrow.down.circle.fill"
        case .ok: return "checkmark.circle.fill"
        case .info: return "info.circle.fill"
        }
    }
    private var color: Color {
        switch finding.level {
        case .over: return .orange
        case .under: return Color(red: 0.35, green: 0.62, blue: 0.95)
        case .ok: return .brand
        case .info: return .secondary
        }
    }
}

struct SuggestionList: View {
    var title: String
    var items: [String]
    /// 智能建议（排在规则建议前面，星光标记）
    var coach: [CoachLine] = []
    var body: some View {
        let lines = CoachAdvice.merged(rules: items, coach: coach)
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label(title, systemImage: "lightbulb").font(.subheadline.bold()).foregroundStyle(Color.brand)
                AdviceLinesView(lines: lines, font: .subheadline) { s in
                    HStack(alignment: .top, spacing: 6) {
                        Text("•")
                        Text(s).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.subheadline)
                }
            }
        }
    }
}

struct SectionTitle: View {
    var title: String
    var symbol: String
    var color: Color
    var body: some View {
        Label(title, systemImage: symbol).font(.title3.bold()).foregroundStyle(color)
    }
}

#if DEBUG
#Preview("饼图 / 圆环") {
    HStack {
        OverflowPie(progress: 0.7, color: .proteinColor, label: "蛋白质")
        OverflowPie(progress: 1.35, color: .fatColor, label: "脂肪")
        DayRingCell(exercise: 1.3, diet: 1.15, lineWidth: 8)
    }
    .padding()
}
#endif
