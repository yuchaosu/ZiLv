import SwiftUI

/// 搜索结果上方：理解到的意图（「高蛋白 · 低脂」「胸 · 哑铃」），点 × 从搜索词里去掉
struct IntentChipsRow: View {
    let chips: [IntentChip]
    @Binding var query: String

    var body: some View {
        if !chips.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkle.magnifyingglass").foregroundStyle(Color.brand)
                    ForEach(chips) { c in
                        Button { query = c.removed(from: query) } label: {
                            HStack(spacing: 3) {
                                Text(c.title)
                                Image(systemName: "xmark").font(.caption2.bold())
                            }
                            .font(.caption)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Color.brand.opacity(0.12), in: Capsule())
                            .foregroundStyle(Color.brand)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("去掉条件 \(c.title)")
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
        }
    }
}

/// 结果行右侧的小标签：为什么出现在这里（别名、拼音、同部位 · 同器械、营养相近…）
struct SearchReasonTag: View {
    let text: String?
    var body: some View {
        if let text, !text.isEmpty {
            Text(text)
                .font(.caption2)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color(.tertiarySystemFill), in: Capsule())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

/// 没有完全一致时：「新建『…』」
struct SearchCreateRow: View {
    let query: String
    var subtitle: String? = nil
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Label("新建「\(query.trimmingCharacters(in: .whitespaces))」", systemImage: "plus.circle.fill")
                    .foregroundStyle(Color.brand).font(.body.weight(.semibold))
                if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .accessibilityIdentifier("search.create")
    }
}

/// 一个都没搜到时：「没找到，试试：…」
struct SearchSuggestionsRow: View {
    let suggestions: [String]
    @Binding var query: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(suggestions.isEmpty ? "没找到「\(query)」" : "没找到，试试：").foregroundStyle(.secondary)
            if !suggestions.isEmpty {
                HStack {
                    ForEach(suggestions, id: \.self) { s in
                        Button(s) { query = s }.buttonStyle(.bordered).tint(.brand).font(.callout)
                    }
                }
            }
        }
    }
}

extension SemanticEmbedder {
    /// 后台把一批名称的向量算好（界面里只用已经算好的）
    static func prewarmInBackground(_ texts: [String]) async {
        await Task.detached(priority: .utility) { SemanticEmbedder.shared.prewarm(texts) }.value
    }
}
