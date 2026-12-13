import SwiftUI
import SwiftData

/// 记录 / 编辑某天的经量、症状和备注
struct CycleDayEditor: View {
    let date: Date
    var info: CycleDayInfo?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var flow: FlowLevel = .none
    @State private var symptoms: Set<String> = []
    @State private var note = ""
    @State private var hasRecord = false
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                if let info {
                    Section {
                        HStack {
                            Image(systemName: info.phase.symbol).foregroundStyle(info.phase.color)
                            Text((info.isPredicted ? "预测：" : "") + info.phase.title
                                 + (info.isOvulationDay ? " · 排卵日" : ""))
                            Spacer()
                            Text("周期第 \(info.cycleDay) 天").foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                    }
                }

                Section {
                    Picker("经量", selection: $flow) {
                        ForEach(FlowLevel.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .tourAnchor("cycleDay.flow")
                } header: {
                    Text("经量")
                } footer: {
                    Text("「点滴」指少量点状出血，不计入经期。连续出血日中间间隔 2 天以上会被视为新的经期。")
                }

                Section("症状") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)], spacing: 8) {
                        ForEach(CycleSymptom.all, id: \.self) { s in
                            let on = symptoms.contains(s)
                            Button {
                                if on { symptoms.remove(s) } else { symptoms.insert(s) }
                            } label: {
                                Text(s)
                                    .font(.subheadline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .background(on ? Color.cycleMenstrual.opacity(0.18) : Color(.tertiarySystemFill),
                                                in: Capsule())
                                    .overlay(Capsule().strokeBorder(on ? Color.cycleMenstrual : .clear, lineWidth: 1))
                                    .foregroundStyle(on ? Color.cycleMenstrual : .primary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("备注") {
                    TextField("例如：服用了止痛药", text: $note, axis: .vertical)
                        .lineLimit(1...4)
                }

                if hasRecord {
                    Section {
                        Button("删除这天的记录", role: .destructive) {
                            guard !TutorialCenter.isActive else { return }
                            CycleStore.delete(date: date, context)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(date.formatted(.dateTime.month().day().weekday()))
            .environment(\.locale, Locale(identifier: "zh_CN"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.tourAnchor("cycleDay.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard !TutorialCenter.isActive else { return }
                        CycleStore.save(date: date, flow: flow,
                                        symptoms: CycleSymptom.all.filter(symptoms.contains)
                                            + symptoms.subtracting(CycleSymptom.all).sorted(),
                                        note: note, context)
                        dismiss()
                    }
                    .bold()
                    .tourAnchor("cycleDay.save")
                }
            }
            .onAppear(perform: load)
        }
        .presentationDetents([.medium, .large])
        .tourScreen("cycleDay")
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let r = CycleStore.day(on: date, context) {
            flow = r.flow
            symptoms = Set(r.symptoms)
            note = r.note
            hasRecord = true
        }
    }
}

/// 用于 `.sheet(item:)` 的日期包装
struct CycleEditTarget: Identifiable {
    let date: Date
    var id: Date { date }
}
