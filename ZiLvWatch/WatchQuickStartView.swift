import SwiftUI

/// 随时练：选一个动作（最近练过的在前）→ 组数 → 开始，用和计划训练相同的训练界面
struct WatchQuickStartView: View {
    let store: WatchStore
    let exercises: [WatchPlanExercise]

    var body: some View {
        List {
            ForEach(exercises) { e in
                NavigationLink { WatchQuickSetupView(store: store, exercise: e) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.displayName).font(.headline).lineLimit(2)
                        if let last = lastText(e) {
                            Text("上次 " + last).font(.footnote).foregroundStyle(Color.brand).lineLimit(1)
                        }
                    }
                }
            }
        }
        .navigationTitle(QuickTraining.prefix)
    }

    private func lastText(_ e: WatchPlanExercise) -> String? {
        guard let sets = store.plan?.previousSets[e.name], !sets.isEmpty else { return nil }
        let working = sets.filter { $0.kind != .warmup }
        return (working.isEmpty ? sets : working).prefix(3).map { $0.summary(e.recordType, unit: e.unit) }.joined(separator: " ")
    }
}

struct WatchQuickSetupView: View {
    let store: WatchStore
    let exercise: WatchPlanExercise
    @State private var sets = QuickTraining.defaultSets

    var body: some View {
        List {
            Section {
                Stepper(value: $sets, in: 1...10) {
                    Text("\(sets) 组").font(.title3.bold().monospacedDigit())
                }
            } footer: {
                Text("不属于计划，不推进循环。")
            }
            Section {
                Button {
                    store.startQuick(exercise, sets: sets)
                } label: {
                    Label("开始", systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity)
                }
                .listRowBackground(Color.brand.opacity(0.85).clipShape(RoundedRectangle(cornerRadius: 12)))
                .foregroundStyle(.black)
            }
        }
        .navigationTitle(exercise.displayName)
    }
}
