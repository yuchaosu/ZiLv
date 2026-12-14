import SwiftUI

/// 组间休息：大号倒计时 + 圆环，±15 秒 / 跳过
struct RestTimerView: View {
    let store: WatchStore
    /// 表冠累计值：每转一格 5 秒
    @State private var crown: Double = 0
    @State private var lastCrown: Double = 0

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            HeartRateBadge(bpm: store.displayHeartRate).padding(.trailing, 6).padding(.top, 2).zIndex(1)
            if let end = store.restEnd {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let left = max(0, end.timeIntervalSince(ctx.date))
                    VStack(spacing: 6) {
                        ZStack {
                            Circle().stroke(Color.brand.opacity(0.2), lineWidth: 9)
                            Circle()
                                .trim(from: 0, to: min(1, left / max(store.restTotal, 1)))
                                .stroke(Color.brand, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .animation(.linear(duration: 1), value: left)
                            VStack(spacing: 0) {
                                Text(store.restIsSideSwitch ? SideSwitch.title : "组间休息").font(.system(size: 12))
                                    .foregroundStyle(store.restIsSideSwitch ? Color.orange : .secondary)
                                Text(watchClock(left.rounded(.up)))
                                    .font(.system(size: 38, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                            }
                        }
                        .frame(width: 118, height: 118)
                        Text("转动表冠 ±5 秒").font(.system(size: 10)).foregroundStyle(.tertiary)
                        if let next = nextText {
                            Text(next).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        HStack(spacing: 6) {
                            Button("-15") { store.shiftRest(-15) }
                            Button("+15") { store.shiftRest(15) }
                            Button("跳过") { store.skipRest() }
                                .tint(.brand)
                        }
                        .font(.system(size: 15, weight: .semibold))
                        .buttonStyle(.bordered)
                        .frame(height: 36)
                    }
                    .frame(maxHeight: .infinity)
                }
            }
        }
        .focusable()
        .digitalCrownRotation($crown, from: -3600, through: 3600, by: 5, sensitivity: .low,
                              isContinuous: true, isHapticFeedbackEnabled: true)
        .onChange(of: crown) { _, v in
            let delta = (v - lastCrown) / 5
            guard abs(delta) >= 1 else { return }
            let steps = delta.rounded(.towardZero)
            store.shiftRest(steps * 5)
            lastCrown += steps * 5
        }
    }

    /// 下一组是什么
    private var nextText: String? {
        guard let t = store.training, t.exercises.indices.contains(t.current),
              t.exercises[t.current].sets.indices.contains(t.currentSet) else { return nil }
        let e = t.exercises[t.current]
        if store.restIsSideSwitch { return "接着做右侧：\(e.displayName)" }
        return "下一组：\(e.displayName) " + e.summary(e.sets[t.currentSet])
    }
}

/// 训练总结
struct WorkoutSummaryView: View {
    let summary: WatchFinishedSession
    /// 计划里的动作（训练名称按部位显示用）
    var plan: [WatchPlanExercise] = []
    var onDone: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(Color.brand)
                Text("训练完成").font(.title3.bold())
                Text(WorkoutTitles.watchDisplay(summary.title, exercises: summary.exercises, plan: plan)).font(.footnote).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    item(watchClock(summary.duration), "时长", .yellow)
                    item("\(summary.doneSetCount)", "组数", .brand)
                    item(WeightUnit.training.number(summary.totalVolume).components(separatedBy: ".")[0], "容量 \(WeightUnit.training.symbol)", .brand)
                    item("\(Int(summary.activeEnergyKcal))", "千卡", .orange)
                    item(summary.averageHeartRate.map { "\(Int($0))" } ?? "--", "平均心率", .red)
                }
                if let z = summary.heartRateZones { WatchZoneBar(zones: z) }
                Text(summary.doneSetCount > 0 ? "已发送到 iPhone，打开 App 即可看到记录" : "没有完成的组，未发送到 iPhone")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("完成", action: onDone)
                    .buttonStyle(.borderedProminent)
                    .tint(.brand)
                    .foregroundStyle(.black)
            }
        }
    }

    private func item(_ value: String, _ title: String, _ color: Color) -> some View {
        VStack(spacing: 0) {
            Text(value)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .foregroundStyle(color)
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// 训练总结里的心率区间：一条按时间比例分色的条 + Z4 以上时间
struct WatchZoneBar: View {
    let zones: HeartRateZoneSummary

    private static func color(_ z: Int) -> Color {
        [Color.gray, Color(red: 0.55, green: 0.67, blue: 0.80), .blue, .green, .orange, .red][max(0, min(5, z))]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("心率区间").font(.system(size: 11)).foregroundStyle(.secondary)
            GeometryReader { g in
                HStack(spacing: 1) {
                    ForEach(1...5, id: \.self) { z in
                        let f = zones.fraction(z)
                        if f > 0 { Self.color(z).frame(width: max(2, g.size.width * f)) }
                    }
                }
            }
            .frame(height: 8)
            .clipShape(Capsule())
            HStack {
                ForEach(1...5, id: \.self) { z in
                    Text("Z\(z) \(Int((zones.fraction(z) * 100).rounded()))%")
                        .font(.system(size: 9)).foregroundStyle(Self.color(z))
                        .frame(maxWidth: .infinity)
                }
            }
            let hi = zones.seconds(inZones: 4...5) / 60
            Text("Z4 以上 \(hi >= 1 ? "\(Int(hi.rounded())) 分钟" : "不到 1 分钟")")
                .font(.system(size: 11))
        }
        .padding(8)
        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }
}
