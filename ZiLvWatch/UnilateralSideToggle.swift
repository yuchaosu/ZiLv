import SwiftUI
import WatchKit

/// 单侧动作的「左 / 右」切换（训练页标题行里）
struct UnilateralSideToggle: View {
    @Binding var side: BodySide

    var body: some View {
        Button {
            side = side.other
            WKInterfaceDevice.current().play(.click)
        } label: {
            HStack(spacing: 2) {
                ForEach(BodySide.allCases, id: \.self) { s in
                    Text(s.title)
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 18, height: 18)
                        .background(s == side ? (s == .left ? Color.brand : Color.orange) : Color.white.opacity(0.12), in: Circle())
                        .foregroundStyle(s == side ? Color.black : Color.secondary)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("当前记录\(side.title)侧，点按切换")
    }
}
