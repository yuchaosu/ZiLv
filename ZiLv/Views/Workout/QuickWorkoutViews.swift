import SwiftUI
import SwiftData

/// 随时练：选动作（最近练过的在最上面，可选变体）→ 组数 → 开始。开始后用和普通训练相同的训练界面
struct QuickStartSheet: View {
    @Bindable var profile: UserProfile
    /// 新建好的训练（已插入数据库）；由调用方关掉这个页面后打开训练界面
    var onStart: (WorkoutSession) -> Void
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkoutSession.startedAt, order: .reverse) private var sessions: [WorkoutSession]
    @State private var picked: Exercise?

    var body: some View {
        NavigationStack {
            ExerciseLibraryView(profile: profile, onPick: { picked = $0 },
                                pinned: QuickWorkout.recentExercises(sessions), pickTitle: "随时练 · 选动作")
                .navigationDestination(item: $picked) { e in
                    QuickSetupView(exercise: e, sessions: sessions) { ex, n in
                        // 使用指南进行中只演示，不开始训练
                        guard !TutorialCenter.isActive else { return }
                        let s = QuickWorkout.makeSession(exercise: ex, sets: n)
                        context.insert(s)
                        // 先存一次：新插入的记录 id 是临时的，第一次保存时会变，按 id 弹出的训练页会被重建（状态丢失、甚至被收起）
                        try? context.save()
                        onStart(s)
                    }
                }
        }
        .tourScreen("quickStart")
    }
}

/// 随时练：确认动作 / 变体和组数
struct QuickSetupView: View {
    let exercise: Exercise
    let sessions: [WorkoutSession]
    var onStart: (Exercise, Int) -> Void
    @State private var variant: String?
    @State private var sets = QuickTraining.defaultSets
    @State private var loaded = false

    var body: some View {
        Form {
            Section {
                if !exercise.variants.isEmpty {
                    Picker("变体", selection: $variant) {
                        Text("标准").tag(String?.none)
                        ForEach(exercise.variants, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    .tourAnchor("quickSetup.variant")
                }
                Stepper(value: $sets, in: 1...10) {
                    LabeledContent("组数", value: "\(sets) 组")
                }
                .tourAnchor("quickSetup.sets")
                if let last {
                    LabeledContent("上次", value: last)
                }
            } footer: {
                Text("随时练不属于训练计划：不推进循环、不算计划里的训练日，也不会占用或抵消休息。组数、历史、个人纪录、容量和热量照常记录。")
            }
            Section {
                Button {
                    onStart(exercise.withVariant(variant), sets)
                } label: {
                    Label("开始", systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity)
                }
                .foregroundStyle(.white)
                .tourAnchor("quickSetup.start")
                .listRowBackground(Color.brand)
            }
        }
        .navigationTitle(ExerciseRef.display(exercise.name, variant))
        .navigationBarTitleDisplayMode(.inline)
        .tourScreen("quickSetup")
        .onAppear {
            if !loaded { loaded = true; variant = exercise.pickedVariant }
        }
    }

    /// 这个动作（这个变体）上次做的组
    private var last: String? {
        guard let h = SessionStore.history(of: exercise.name, in: sessions, variant: .only(variant)).first else { return nil }
        let e = h.exercise
        let working = e.doneSets.filter { $0.kind != .warmup }
        let text = (working.isEmpty ? e.doneSets : working).prefix(4).map { e.summary($0) }.joined(separator: "，")
        return text.isEmpty ? nil : text
    }
}

/// 首页的随时练入口；有进行中的训练时改为「继续训练」
struct QuickTrainCard: View {
    let active: WorkoutSession?
    var onQuick: () -> Void
    var onResume: (WorkoutSession) -> Void

    var body: some View {
        Card {
            if let active {
                Button { onResume(active) } label: {
                    HStack {
                        Image(systemName: "timer").font(.title2).foregroundStyle(Color.brand)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("继续训练：\(active.displayTitle)").font(.headline).foregroundStyle(.primary)
                            Text("\(active.doneSetCount) 组已完成").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
            } else {
                Button(action: onQuick) {
                    HStack {
                        Image(systemName: "bolt.fill").font(.title2).foregroundStyle(Color.brand)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(QuickTraining.prefix).font(.headline).foregroundStyle(.primary)
                            Text("挑一个动作练几组，比如两组平板支撑；不算计划里的训练日").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
