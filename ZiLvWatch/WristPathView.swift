import SwiftUI

/// 训练中测量一组的腕部轨迹：开始 → 做动作（实时显示次数和速度）→ 结束 → 结果发到 iPhone
struct WristPathView: View {
    let store: WatchStore
    /// 发起时的动作和组
    let exercise: Int
    let set: Int
    @Environment(\.dismiss) private var dismiss
    @State private var recorder = WristPathRecorder()
    @State private var sent = false

    private var exerciseName: String {
        store.training.flatMap { $0.exercises.indices.contains(exercise) ? $0.exercises[exercise].name : nil } ?? "动作"
    }
    private var unit: WeightUnit {
        store.training.flatMap { $0.exercises.indices.contains(exercise) ? $0.exercises[exercise].unit : nil } ?? .training
    }
    private var weightKg: Double {
        guard let t = store.training, t.exercises.indices.contains(exercise),
              t.exercises[exercise].sets.indices.contains(set) else { return 0 }
        return t.exercises[exercise].sets[set].weight
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                switch recorder.state {
                case .idle: idle
                case .recording: recording
                case .finished: finished
                }
                if let e = recorder.error {
                    Text(e).font(.footnote).foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("腕部轨迹")
        .onDisappear { if recorder.state == .recording { recorder.cancel() } }
    }

    // MARK: 开始前

    private var idle: some View {
        VStack(spacing: 8) {
            Text(exerciseName + (weightKg > 0 ? " · " + unit.text(weightKg) : ""))
                .font(.headline).lineLimit(1)
            Text("表戴在握杠的手腕上。点开始后先静止 1 秒，每次动作在顶端稍停；做完静止再点结束。")
                .font(.footnote).foregroundStyle(.secondary)
            Button {
                recorder.start(workoutRunning: store.workout.isRunning)
            } label: {
                Label("开始", systemImage: "record.circle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(.brand)
            Text("测的是手腕而不是杠铃中心，数值为估计值。")
                .font(.caption2).foregroundStyle(.tertiary)
        }
    }

    // MARK: 录制中

    private var recording: some View {
        VStack(spacing: 4) {
            Text("\(recorder.live.reps.count)")
                .font(.system(size: 48, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(Color.brand)
            Text("次").font(.footnote).foregroundStyle(.secondary)
            if let last = recorder.live.reps.last {
                HStack(spacing: 10) {
                    metric(String(format: "%.2f", last.meanVelocity), "m/s")
                    metric(String(format: "%.0f", last.rom * 100), "cm")
                }
            } else {
                Text("记录中…").font(.footnote).foregroundStyle(.secondary)
            }
            if let s = recorder.startedAt {
                Text(s, style: .timer).font(.caption2).monospacedDigit().foregroundStyle(.tertiary)
            }
            Button {
                Task { await finish() }
            } label: {
                Label("结束", systemImage: "stop.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(.red)
        }
    }

    private func metric(_ value: String, _ unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(value).font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(unit).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func finish() async {
        let r = await recorder.stop()
        guard !r.path.isEmpty else { return }
        let p = WatchBarPathPayload(date: recorder.startedAt ?? .now, exerciseName: exerciseName, weightKg: weightKg,
                                    workoutSessionUID: store.training?.uid ?? "", sensor: recorder.sensor,
                                    sampleRate: recorder.sampleRate, result: r)
        PhoneConnector.shared.sendBarPath(p)
        sent = true
    }

    // MARK: 结果

    @ViewBuilder private var finished: some View {
        let r = recorder.result ?? .empty
        VStack(alignment: .leading, spacing: 4) {
            if r.reps.isEmpty {
                Text("没有识别到完整的动作（竖直行程至少 10 cm）").font(.footnote).foregroundStyle(.secondary)
            } else {
                row("次数", "\(r.reps.count)")
                row("平均速度", String(format: "%.2f m/s", r.meanVelocity ?? 0))
                row("最快一次", String(format: "%.2f m/s", r.bestVelocity ?? 0))
                if let loss = r.velocityLoss { row("速度损失", String(format: "%.0f%%", loss)) }
                row("平均行程", String(format: "%.0f cm", (r.meanROM ?? 0) * 100))
                // 手表积分得到的水平位移误差与信号同一量级，只显示相对指标（晃动、一致性），不显示前后偏移厘米数
                let summary = LiftPathReport.summarize(exerciseName: exerciseName, source: .watch, metres: true,
                                                       directionKnown: false, reps: r.liftMetrics)
                if let st = summary.stability { row("水平晃动", st.rawValue) }
                if let c = summary.consistency { row("轨迹一致性", c.consistencyText) }
            }
            if sent {
                Label("已发送到 iPhone，可在「轨迹分析」中查看轨迹图", systemImage: "iphone")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if !r.reps.isEmpty {
                Button {
                    let (e, i, n) = (exercise, set, r.reps.count)
                    store.update { t in
                        guard t.exercises.indices.contains(e), t.exercises[e].sets.indices.contains(i) else { return }
                        t.exercises[e].sets[i].reps = n
                    }
                    dismiss()
                } label: {
                    Text("本组记为 \(r.reps.count) 次").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(.brand)
            }
            Button("完成") { dismiss() }.frame(maxWidth: .infinity)
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.footnote)
    }
}
