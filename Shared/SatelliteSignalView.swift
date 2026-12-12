import SwiftUI

/// 卫星定位信号图标：信号格 + 颜色（强绿、中黄、弱橙、无红）
struct SatelliteSignalView: View {
    let signal: SatelliteSignal
    var showsText = false

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: signal == .none ? "location.slash.fill" : "cellularbars", variableValue: signal.bars)
            Text(showsText ? signal.title : "卫星").font(.caption2.bold())
        }
        .foregroundStyle(color)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(signal.title)
    }

    var color: Color {
        switch signal {
        case .none: return .red
        case .weak: return .orange
        case .fair: return .yellow
        case .strong: return .green
        }
    }
}
