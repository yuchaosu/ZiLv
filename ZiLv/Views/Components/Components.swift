import SwiftUI
import UIKit

extension Color {
    /// 主色「紫律紫」：浅色模式偏深、深色模式偏亮，保证文字与按钮的对比度
    static let brand = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.66, green: 0.56, blue: 1.00, alpha: 1)
            : UIColor(red: 0.45, green: 0.33, blue: 0.91, alpha: 1)
    })
    static let proteinColor = Color(red: 0.95, green: 0.55, blue: 0.25)
    static let carbsColor = Color(red: 0.30, green: 0.60, blue: 0.95)
    static let fatColor = Color(red: 0.95, green: 0.75, blue: 0.20)
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct RingView: View {
    var progress: Double
    var lineWidth: CGFloat = 14
    var color: Color = .brand

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.15), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1, max(0, progress)))
                .stroke(progress > 1 ? Color.orange : color,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut, value: progress)
        }
    }
}

/// 首页预算圆环：整圈 = 当天预算（饮食目标，计入运动时再加运动消耗）
/// 紫色 = 目标以内已摄入；浅橙 = 运动换来的额度；深橙 = 已用掉的运动额度；红色 = 超出预算（绕第二圈）
struct BudgetRing: View {
    var target: Double
    var exercise: Double      // 计入预算的运动消耗（不计运动时为 0）
    var intake: Double
    var lineWidth: CGFloat = 14

    static let exerciseColor = Color.orange
    static let overColor = Color.red

    var body: some View {
        let budget = max(target + exercise, 1)
        let t = target / budget
        let eaten = intake / budget
        ZStack {
            Circle().stroke(Color.brand.opacity(0.13), lineWidth: lineWidth)
            if exercise > 0 {
                arc(from: t, to: 1, Self.exerciseColor.opacity(0.28))
            }
            arc(from: 0, to: min(eaten, t), Color.brand)
            if eaten > t {
                arc(from: t, to: min(eaten, 1), Self.exerciseColor)
            }
            if eaten > 1 {
                arc(from: 0, to: min(eaten - 1, 1), Self.overColor)
                    .shadow(color: .black.opacity(0.25), radius: 1.5)
            }
        }
        .animation(.easeOut, value: intake)
        .animation(.easeOut, value: exercise)
    }

    private func arc(from a: Double, to b: Double, _ color: Color) -> some View {
        Circle()
            .trim(from: max(0, a), to: max(max(0, a), min(1, b)))
            .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
            .rotationEffect(.degrees(-90))
    }
}

struct MacroBar: View {
    var title: String
    var value: Double
    var target: Double
    var color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            ProgressView(value: min(value, target), total: max(target, 1)).tint(color)
            Text("\(Int(value)) / \(Int(target)) 克").font(.caption2.monospacedDigit())
        }
    }
}

struct DaySwitcher: View {
    @Binding var date: Date

    var body: some View {
        HStack {
            Button { date = date.adding(days: -1) } label: { Image(systemName: "chevron.left") }
            Spacer()
            DatePicker("", selection: $date, in: ...Date.now, displayedComponents: .date)
                .labelsHidden()
            if !Calendar.current.isDateInToday(date) {
                Button("今天") { date = .now }.font(.footnote)
            }
            Spacer()
            Button { date = date.adding(days: 1) } label: { Image(systemName: "chevron.right") }
                .disabled(Calendar.current.isDateInToday(date))
        }
        // 放在 List 行里：不设 borderless 时点行里任何一处会同时触发所有按钮（点「今天」连带 ← →，日期跑到明天）
        .buttonStyle(.borderless)
        .padding(.horizontal)
    }
}

/// 跨天时回到今天：App 一直开着（在后台没被关掉），第二天打开时首页、饮食页还停在昨天。
/// 回到前台、或开着时过了午夜（系统发出日期变化通知），只要日历日和上次看到的不同就跳到今天；
/// 同一天里自己切到别的日子看不受影响
enum DayRollover {
    /// 上次看到的"今天"（当天 0 点）之后日历日变了
    static func dayChanged(since lastSeenDay: Date, now: Date = .now, calendar: Calendar = .current) -> Bool {
        !calendar.isDate(lastSeenDay, inSameDayAs: now)
    }
}

private struct FollowsToday: ViewModifier {
    @Binding var date: Date
    @Environment(\.scenePhase) private var scenePhase
    @State private var lastSeenDay = Calendar.current.startOfDay(for: .now)

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase) { _, phase in if phase == .active { rollIfNeeded() } }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
                rollIfNeeded()
            }
    }

    private func rollIfNeeded() {
        let now = Date.now
        guard DayRollover.dayChanged(since: lastSeenDay, now: now) else { return }
        lastSeenDay = Calendar.current.startOfDay(for: now)
        date = now
    }
}

extension View {
    /// 跨天（第二天回到 App / 开着过了午夜）时把 date 设回今天
    func followsToday(_ date: Binding<Date>) -> some View { modifier(FollowsToday(date: date)) }
}

extension View {
    /// 标签页的第一层页面和首页一样不显示标题栏（底部标签栏已经写了是哪一页），原来标题栏上的按钮放进页面里。
    /// navigationTitle 照常设：点进下一层时返回按钮还显示这一页的名字。
    /// isTabRoot = false（同一个页面从别处单独打开时）保留标题栏
    func tabRootChrome(_ isTabRoot: Bool = true) -> some View {
        toolbar(isTabRoot ? .hidden : .automatic, for: .navigationBar)
    }
}

/// 摄入占建议量的百分比（四舍五入到整数）；没有建议量时为 nil
enum NutrientPercent {
    static func value(_ intake: Double, of target: Double) -> Int? {
        guard target > 0, intake.isFinite else { return nil }
        return Int((intake / target * 100).rounded())
    }
    static func text(_ intake: Double, of target: Double) -> String? {
        value(intake, of: target).map { "\($0)%" }
    }
}

struct NutritionLine: View {
    var n: Nutrition
    var body: some View {
        HStack(spacing: 10) {
            Text("蛋白 \(n.protein, specifier: "%.0f") 克").foregroundStyle(Color.proteinColor)
            Text("碳水 \(n.carbs, specifier: "%.0f") 克").foregroundStyle(Color.carbsColor)
            Text("脂肪 \(n.fat, specifier: "%.0f") 克").foregroundStyle(Color.fatColor)
        }
        .font(.caption)
    }
}

extension View {
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert("出错了", isPresented: Binding(get: { message.wrappedValue != nil },
                                          set: { if !$0 { message.wrappedValue = nil } })) {
            Button("好") { message.wrappedValue = nil }
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

/// 数字输入行：直接填写（数字键盘），右侧显示单位；编辑结束时把超出范围的值修正到范围内
struct NumberField: View {
    let title: String
    @Binding var value: Double
    var unit: String
    var fractionDigits: Int = 0
    var range: ClosedRange<Double>
    /// 灰色占位（如上次的值）；nil = 默认（标题或 0）
    var placeholder: String? = nil
    /// 清空后离开输入框：true = 恢复成原来的值（设置、个人资料，清空不变 0）；false = 留空（0，如体围：不填就不保存）
    var restoreWhenCleared: Bool = true
    @FocusState private var focused: Bool
    /// 获得焦点时的值、这次是不是清空了
    @State private var original: Double?
    @State private var cleared = false

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField(placeholder ?? (range.lowerBound > 0 ? title : "0"),
                          value: Binding<Double?>(get: { value == 0 ? nil : value },
                                                  set: { cleared = $0 == nil; value = $0 ?? 0 }),
                          format: .number.precision(.fractionLength(0...fractionDigits)).grouping(.never))
                    .keyboardType(fractionDigits > 0 ? .decimalPad : .numberPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .focused($focused)
                    .frame(maxWidth: 110)
                Text(unit).foregroundStyle(.secondary)
            }
        }
        .onChange(of: focused) { _, isFocused in
            if isFocused {
                original = value
                cleared = false
                return
            }
            if cleared, restoreWhenCleared, let o = original, o != 0 { value = o; cleared = false; return }
            // 留空（0）且允许留空：不夹到下限
            if value == 0, !restoreWhenCleared { return }
            value = min(max(value, range.lowerBound), range.upperBound)
        }
    }
}

/// 数字输入框获得焦点时，已有数值就全选（直接输入即覆盖，不会接在后面变成 062）。App 启动时装一次，对所有数字键盘的输入框生效
@MainActor
enum NumberFieldSelectAll {
    private static var token: NSObjectProtocol?

    static func install() {
        guard token == nil else { return }
        token = NotificationCenter.default.addObserver(forName: UITextField.textDidBeginEditingNotification,
                                                       object: nil, queue: .main) { n in
            guard let tf = n.object as? UITextField else { return }
            MainActor.assumeIsolated { selectIfNumeric(tf) }
        }
    }

    static func shouldSelect(keyboard: UIKeyboardType, text: String?) -> Bool {
        [.decimalPad, .numberPad].contains(keyboard) && !(text ?? "").isEmpty
    }

    private static func selectIfNumeric(_ tf: UITextField) {
        guard shouldSelect(keyboard: tf.keyboardType, text: tf.text) else { return }
        // 等系统放好光标后再全选
        DispatchQueue.main.async { tf.selectAll(nil) }
    }
}

extension NumberField {
    /// 整数版本（如分钟数）
    init(_ title: String, value: Binding<Int>, unit: String, range: ClosedRange<Int>) {
        self.init(title: title,
                  value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0.rounded()) }),
                  unit: unit, fractionDigits: 0,
                  range: Double(range.lowerBound)...Double(range.upperBound))
    }
}

/// 收起键盘。打开选择表单（如「添加动作」）前先调用：否则表单关闭后系统会把焦点还给之前的输入框，
/// 键盘弹出、列表跳回顶部的名称栏
@MainActor func dismissKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

/// 列表里「添加」按钮的滚动定位 id（追加条目后滚到这里，新条目就在按钮上方）
enum AppendAnchor: Hashable { case add }

extension ScrollViewProxy {
    /// 追加条目后滚过去：等选择表单收起、新行布局好再滚（立即滚时新行还不存在）
    func scrollAfterAppend(to id: some Hashable, anchor: UnitPoint = .bottom, delay: Double = 0.35) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            withAnimation { scrollTo(id, anchor: anchor) }
        }
    }
}

extension View {
    /// 数字键盘没有回车键：在键盘上方加「完成」收起键盘（放在表单容器上，只加一次）
    func keyboardDoneButton() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { dismissKeyboard() }
            }
        }
    }
}

extension Binding where Value == Double {
    /// 公斤数值 ↔ 指定单位（公斤 / 磅）显示与输入
    func inWeightUnit(_ u: WeightUnit) -> Binding<Double> {
        // 显示时取到 0.01，避免磅换算误差显示成 40.0002
        Binding(get: { (u.fromKg(wrappedValue) * 100).rounded() / 100 }, set: { wrappedValue = u.kgFromInput($0) })
    }

    /// 带输入原值的重量（公斤）：显示单位与原值单位相同时显示原值；输入时原样记下数值 + 单位，公斤精确换算
    func inWeightUnit(_ u: WeightUnit, entry: Binding<WeightAmount?>) -> Binding<Double> {
        Binding(get: { u.value(wrappedValue, entry: entry.wrappedValue) },
                set: { let a = u.amount($0); wrappedValue = a.kg; entry.wrappedValue = a })
    }

    /// 输入框用：0 显示为空（只显示灰色占位），避免在"0"后面接着输入变成 062；清空即 0
    var emptyWhenZero: Binding<Double?> {
        Binding<Double?>(get: { wrappedValue == 0 ? nil : wrappedValue }, set: { wrappedValue = $0 ?? 0 })
    }
}
