import SwiftUI
import SwiftData

extension PlannedSet {
    /// 动作库默认的一组：重量 × 次数、自重 10 次；计时 45 秒
    static func libraryDefault(_ type: WatchRecordType) -> PlannedSet {
        switch type {
        case .weightReps, .reps: return PlannedSet(reps: 10)
        case .time, .distanceTime: return PlannedSet(seconds: 45)
        }
    }

    /// 新加一组：复制上一组（没有就按动作库默认）
    static func next(after list: [PlannedSet], type: WatchRecordType) -> PlannedSet {
        list.last ?? libraryDefault(type)
    }
}

/// 计划编辑里每组的参考值（灰色占位）：上次同一组的成绩 → 动作库默认。不填就按它
enum PlanSetReference {
    /// 这个动作上次（同一变体优先）完成的组
    @MainActor static func previousSets(name: String, variant: String?, context: ModelContext) -> [WorkoutSet] {
        let sessions = (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? []
        return previousSets(name: name, variant: variant, sessions: sessions)
    }

    @MainActor static func previousSets(name: String, variant: String?, sessions: [WorkoutSession]) -> [WorkoutSet] {
        let item = SessionStore.history(of: name, in: sessions, variant: .only(variant)).first
            ?? SessionStore.history(of: name, in: sessions).first
        return item?.exercise.doneSets ?? []
    }

    /// 与 list 一一对应的参考值：上次同一组（同类型的第几组）→ 动作库默认（次数 / 时长；重量没有默认）
    static func references(for list: [PlannedSet], previous: [WorkoutSet], type: WatchRecordType) -> [SetHint] {
        let kinds = list.map { PlannedSet(kind: $0.kind) }
        let fromLast = SetHintBuilder.hints(plan: kinds, previous: previous,
                                            kindOf: { WatchSetKind(rawValue: $0.kind.rawValue) ?? .working }, recordType: type)
        let def = PlannedSet.libraryDefault(type)
        return fromLast.map { h in
            var r = h ?? SetHint()
            if r.reps == nil, type == .weightReps || type == .reps { r.reps = def.reps }
            if r.seconds == nil, type == .time || type == .distanceTime { r.seconds = def.seconds }
            return r
        }
    }

    /// 离开编辑页时：没填的次数 / 时长按参考值记下（重量不填 = 开始训练时按上次同一组）
    static func resolved(_ list: [PlannedSet], references: [SetHint], type: WatchRecordType) -> [PlannedSet] {
        list.enumerated().map { i, p in
            var p = p
            let ref = i < references.count ? references[i] : nil
            switch type {
            case .weightReps, .reps: if p.plannedReps == nil { p.reps = ref?.reps }
            case .time, .distanceTime: if p.plannedSeconds == nil { p.seconds = ref?.seconds }
            }
            return p
        }
    }
}

/// 逐组编辑：每组一行「重量 × 次数」（自重只有次数、计时只有秒数），可改组类型、增删组、复制上一组。
/// 空着的格子灰色显示参考值（上次同一组 → 动作库默认），不填就按它
struct PlanSetsEditor: View {
    @Binding var sets: [PlannedSet]
    let name: String
    let type: WatchRecordType
    var perHand = false
    var perSide = false
    /// 与 sets 一一对应的参考值（灰色占位）
    var references: [SetHint] = []
    /// 表还空着时「添加一组」加的第一组（nil = 动作库默认）
    var firstSet: PlannedSet? = nil

    @State private var unit: WeightUnit = .kg
    @State private var loaded = false

    var body: some View {
        if type == .weightReps {
            Picker("重量单位", selection: Binding(get: { unit }, set: { u in
                unit = u
                WeightUnit.setExerciseOverride(u, for: ExerciseLibrary.canonicalName(name))
            })) {
                ForEach(WeightUnit.allCases) { Text($0.symbol).tag($0) }
            }
            .pickerStyle(.segmented)
            .onAppear { if !loaded { unit = WeightUnit.forExercise(name); loaded = true } }
        }
        ForEach(sets.indices, id: \.self) { i in
            row(i)
        }
        .onDelete { idx in
            // 至少留一组
            guard sets.count - idx.count >= 1 else { return }
            sets.remove(atOffsets: idx)
        }
        Button {
            sets.append(sets.isEmpty ? (firstSet ?? PlannedSet.libraryDefault(type)) : PlannedSet.next(after: sets, type: type))
        } label: {
            Label(sets.isEmpty ? "添加一组" : "添加一组（复制上一组）", systemImage: "plus.circle")
        }
        .accessibilityIdentifier("planSets.add")
    }

    private func ref(_ i: Int) -> SetHint? { i < references.count ? references[i] : nil }

    private func row(_ i: Int) -> some View {
        HStack(spacing: 6) {
            Menu {
                ForEach(WatchSetKind.allCases, id: \.self) { k in
                    Button(k.title + "组") { sets[i].kind = k }
                }
                Button("删除这一组", role: .destructive) { if sets.count > 1 { sets.remove(at: i) } }
                    .disabled(sets.count <= 1)
            } label: {
                Text(setLabel(i))
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .frame(minWidth: 34, alignment: .leading)
            }
            .accessibilityIdentifier("planSets.kind.\(i)")
            Spacer(minLength: 4)
            switch type {
            case .weightReps:
                if perHand { Text("每手").font(.caption).foregroundStyle(.secondary) }
                field(weightBinding(i), placeholder: ref(i)?.weight.map { unit.number($0, entry: ref(i)?.weightEntry) } ?? "重量",
                      decimal: true, id: "planSets.weight.\(i)")
                Text(unit.symbol).foregroundStyle(.secondary)
                Text("×").foregroundStyle(.secondary)
                field(repsBinding(i), placeholder: ref(i)?.reps.map(String.init) ?? "次数", decimal: false, id: "planSets.reps.\(i)")
                Text(perSide ? "次/边" : "次").foregroundStyle(.secondary)
            case .reps:
                field(repsBinding(i), placeholder: ref(i)?.reps.map(String.init) ?? "次数", decimal: false, id: "planSets.reps.\(i)")
                Text(perSide ? "次/边" : "次").foregroundStyle(.secondary)
            case .time, .distanceTime:
                field(secondsBinding(i), placeholder: ref(i)?.seconds.map { String(Int($0)) } ?? "秒数", decimal: false,
                      id: "planSets.seconds.\(i)")
                Text(perSide ? "秒/边" : "秒").foregroundStyle(.secondary)
            }
        }
    }

    /// 「1」「2」…；非正式组写类型，如「热身」
    private func setLabel(_ i: Int) -> String {
        let k = sets[i].kind
        if k != .working { return k.title }
        return "\(sets[..<i].filter { $0.kind == .working }.count + 1)"
    }

    private func field(_ value: Binding<Double?>, placeholder: String, decimal: Bool, id: String) -> some View {
        TextField(placeholder, value: value, format: .number.precision(.fractionLength(0...(decimal ? 3 : 0))).grouping(.never))
            .keyboardType(decimal ? .decimalPad : .numberPad)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(width: decimal ? 70 : 48)
            .accessibilityIdentifier(id)
    }

    private func weightBinding(_ i: Int) -> Binding<Double?> {
        Binding(get: {
            guard sets.indices.contains(i), let w = sets[i].plannedWeight else { return nil }
            return unit.value(w, entry: sets[i].weightEntry)
        }, set: { v in
            guard sets.indices.contains(i) else { return }
            if let v, v > 0 { let a = unit.amount(v); sets[i].setWeight(kg: a.kg, entry: a) } else { sets[i].setWeight(kg: nil, entry: nil) }
        })
    }

    private func repsBinding(_ i: Int) -> Binding<Double?> {
        Binding(get: { sets.indices.contains(i) ? sets[i].plannedReps.map(Double.init) : nil },
                set: { v in
                    guard sets.indices.contains(i) else { return }
                    sets[i].reps = v.flatMap { $0 > 0 ? min(Int($0.rounded()), 999) : nil }
                })
    }

    private func secondsBinding(_ i: Int) -> Binding<Double?> {
        Binding(get: { sets.indices.contains(i) ? sets[i].plannedSeconds.map { $0.rounded() } : nil },
                set: { v in
                    guard sets.indices.contains(i) else { return }
                    sets[i].seconds = v.flatMap { $0 > 0 ? min($0.rounded(), 3600) : nil }
                })
    }
}
