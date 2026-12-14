import SwiftUI
import SwiftData
import PhotosUI

/// 围度与体态照片：减脂增肌时体重可能不变，靠围度和照片看进展
struct MeasurementsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \BodyMeasurement.date, order: .reverse) private var items: [BodyMeasurement]
    @State private var adding = false
    @State private var comparing = false

    var body: some View {
        List {
            if let latest = items.first, let first = items.last, items.count >= 2 {
                Section("变化（\(first.date.formatted(.dateTime.month().day())) → \(latest.date.formatted(.dateTime.month().day()))）") {
                    ForEach(BodyMeasurement.fields, id: \.title) { f in
                        let a = first[keyPath: f.key], b = latest[keyPath: f.key]
                        if a > 0 && b > 0 {
                            LabeledContent(f.title) {
                                Text(LengthUnit.text(b) + "  " + String(format: "%+.1f", LengthUnit.fromCm(b - a)))
                                    .foregroundStyle(b < a && f.title == "腰围" ? .green : .primary)
                            }
                        }
                    }
                    if items.filter({ $0.photoFile != nil }).count >= 2 {
                        Button { comparing = true } label: { Label("对比照片", systemImage: "rectangle.split.2x1") }
                    }
                }
            }
            Section {
                if items.isEmpty { Text("每 1–2 周量一次腰围等，并在同样的光线、角度拍一张照片。").foregroundStyle(.secondary) }
                ForEach(items) { m in
                    NavigationLink { MeasurementEditView(item: m) } label: {
                        HStack {
                            if let img = m.photo {
                                Image(uiImage: img).resizable().scaledToFill().frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                            VStack(alignment: .leading) {
                                Text(m.date.formatted(date: .abbreviated, time: .omitted))
                                Text(BodyMeasurement.fields.filter { m[keyPath: $0.key] > 0 }.prefix(3)
                                        .map { "\($0.title) \(LengthUnit.text(m[keyPath: $0.key]))" }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onDelete { idx in for i in idx { items[i].setPhoto(nil); context.delete(items[i]) } }
            } footer: {
                Text("照片只保存在这台 iPhone 的紫律里，不写入「健康」，不上传。")
            }
        }
        .navigationTitle("围度与体态")
        .toolbar { Button { adding = true } label: { Image(systemName: "plus") }.tourAnchor("measure.add") }
        .tourScreen("measurements")
        .sheet(isPresented: $adding) {
            NavigationStack { MeasurementEditView(item: nil) }
        }
        .sheet(isPresented: $comparing) {
            NavigationStack { PhotoCompareView(items: items.filter { $0.photoFile != nil }) }
        }
    }
}

struct MeasurementEditView: View {
    var item: BodyMeasurement?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now
    @State private var values: [Double] = Array(repeating: 0, count: BodyMeasurement.fields.count)
    @State private var note = ""
    @State private var pick: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var loaded = false
    @Query(sort: \BodyMeasurement.date, order: .reverse) private var history: [BodyMeasurement]

    var body: some View {
        Form {
            DatePicker("日期", selection: $date, in: ...Date.now, displayedComponents: .date)
            Section {
                ForEach(BodyMeasurement.fields.indices, id: \.self) { i in
                    NumberField(title: BodyMeasurement.fields[i].title, value: $values[i], unit: LengthUnit.symbol, fractionDigits: 1,
                                range: 0...(LengthUnit.usesInches ? 80 : 200),
                                placeholder: Self.lastText(BodyMeasurement.fields[i].key, in: history, excluding: item),
                                restoreWhenCleared: false)
                }
            } footer: {
                Text("腰围在肚脐高度、自然呼气时量。灰色是上次的数值，只作参考：不量的项目空着，不会保存。")
            }
            Section("体态照片") {
                if let image { Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 260) }
                PhotosPicker(selection: $pick, matching: .images) {
                    Label(image == nil ? "选择照片" : "换一张", systemImage: "photo")
                }
                if image != nil { Button("移除照片", role: .destructive) { image = nil } }
            }
            TextField("备注", text: $note)
        }
        .keyboardDoneButton()
        .navigationTitle(item == nil ? "记录围度" : "修改")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if item == nil { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
            ToolbarItem(placement: .confirmationAction) { Button("保存") { save() } }
        }
        .onChange(of: pick) { _, p in
            Task { if let d = try? await p?.loadTransferable(type: Data.self) { image = UIImage(data: d) } }
        }
        .onAppear {
            guard !loaded, let m = item else { return }
            loaded = true
            date = m.date
            values = BodyMeasurement.fields.map { max(0, LengthUnit.fromCm(m[keyPath: $0.key])) }
            note = m.note
            image = m.photo
        }
    }

    /// 某项上次量的数值（灰色参考；没量过 = nil）
    static func lastText(_ key: ReferenceWritableKeyPath<BodyMeasurement, Double>, in history: [BodyMeasurement],
                         excluding item: BodyMeasurement?) -> String? {
        guard let v = history.first(where: { $0 !== item && $0[keyPath: key] > 0 })?[keyPath: key] else { return nil }
        return String(format: "%.1f", LengthUnit.fromCm(v))
    }

    private func save() {
        guard !TutorialCenter.isActive else { return }
        let m = item ?? BodyMeasurement(date: date)
        if item == nil { context.insert(m) }
        m.date = date
        for (i, f) in BodyMeasurement.fields.enumerated() {
            m[keyPath: f.key] = values[i] > 0 ? (LengthUnit.toCm(values[i]) * 10).rounded() / 10 : -1
        }
        m.note = note
        if image !== item?.photo { m.setPhoto(image) }
        try? context.save()
        dismiss()
    }
}

struct PhotoCompareView: View {
    let items: [BodyMeasurement]
    @Environment(\.dismiss) private var dismiss
    @State private var left: String = ""
    @State private var right: String = ""

    var body: some View {
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.uid, $0) })
        VStack {
            HStack(spacing: 6) {
                column(byID[left], selection: $left)
                column(byID[right], selection: $right)
            }
            .padding(.horizontal, 6)
            Spacer()
        }
        .navigationTitle("对比照片")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("完成") { dismiss() } }
        .onAppear {
            left = items.last?.uid ?? ""
            right = items.first?.uid ?? ""
        }
    }

    private func column(_ m: BodyMeasurement?, selection: Binding<String>) -> some View {
        VStack {
            Picker("日期", selection: selection) {
                ForEach(items) { Text($0.date.formatted(.dateTime.year().month().day())).tag($0.uid) }
            }
            if let img = m?.photo {
                Image(uiImage: img).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 8))
            }
            if let m, m.waistCm > 0 { Text("腰围 " + LengthUnit.text(m.waistCm)).font(.caption) }
        }
        .frame(maxWidth: .infinity)
    }
}
