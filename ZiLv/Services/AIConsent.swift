import Foundation

/// 向第三方大模型服务商发送数据前的同意记录（App Store 审核指南 5.1.2(i)）。
/// 按「服务商 + 数据类别」分别记录：换服务商（自定义接口换地址）或换类别都要重新同意。
/// AIClient.send 在发送前检查这里；没有同意就不发请求（不只是界面上拦截）。
enum AIConsent {
    /// 发送的数据类别
    enum Category: String, Codable, CaseIterable, Identifiable {
        /// 拍照识别：照片 + 补充说明
        case photo
        /// 智能分析、建议优化：统计摘要
        case statistics
        /// 动作库「AI 分析」：动作名称和已有说明
        case exerciseText
        /// AI 设置里的「验证 Key」：固定的测试消息，不含任何用户数据，不需要同意
        case connectionCheck

        var id: String { rawValue }

        var requiresConsent: Bool { self != .connectionCheck }

        /// 用在同意页和撤销列表里的功能名
        var title: String {
            switch self {
            case .photo: return "拍照识别菜品"
            case .statistics: return "智能分析与建议优化"
            case .exerciseText: return "动作 AI 分析"
            case .connectionCheck: return "验证 Key"
            }
        }

        /// 会发送什么
        var sentData: String {
            switch self {
            case .photo:
                return "你拍摄或选择的这张食物照片（缩小后的 JPEG），以及你填写的补充说明。"
            case .statistics:
                return "所选时段在本机算好的统计摘要：性别、年龄（或年龄段）、身高、体重与目标体重、目的、训练经验；训练次数、组数与容量、主要动作的估算力量趋势、有氧时长；日均热量与营养素、执行率，以及常吃食物和常做动作的名称；体重 / 体脂 / 围度趋势；智能分析还会发送本机保存的教练记忆（含你的反馈），开启相关选项时包括经期阶段统计。其中部分数字可能来自你授权读取的「健康」App 数据（如体重、体能训练、经期）。"
            case .exerciseText:
                return "你输入的动作名称，以及这个动作已经填写的要领和注意事项文字。"
            case .connectionCheck:
                return "一条固定的测试消息。"
            }
        }

        /// 不会发送什么
        var notSent: String {
            switch self {
            case .photo: return "不发送其他照片、你的健康记录、位置或身份信息。"
            case .statistics: return "不发送姓名、照片、备注、具体日期和位置。"
            case .exerciseText: return "不发送任何健康记录、照片、位置或身份信息。"
            case .connectionCheck: return "不含任何个人数据。"
            }
        }
    }

    /// 一条同意记录
    struct Grant: Codable, Hashable, Identifiable {
        var providerID: String
        var providerName: String
        var category: Category
        var date: Date
        var id: String { providerID + "|" + category.rawValue }
    }

    static let defaultsKey = "ai_data_sharing_consents"

    /// 服务商的标识：内置服务商用 rawValue；自定义接口带上主机名（换地址要重新同意）
    static func providerID(_ p: AIProvider, customBase: String? = nil) -> String {
        guard p == .custom else { return p.rawValue }
        let base = p.baseURL(custom: customBase)
        return "custom:" + (URL(string: base)?.host?.lowercased() ?? base.lowercased())
    }

    /// 同意页里显示的服务商名称（自定义接口显示地址的主机名）
    static func providerName(_ p: AIProvider, customBase: String? = nil) -> String {
        guard p == .custom else { return p.title }
        let base = p.baseURL(custom: customBase)
        let host = URL(string: base)?.host ?? base
        return host.isEmpty ? "自定义接口" : "自定义接口（\(host)）"
    }

    static func grants(_ defaults: UserDefaults = .standard) -> [Grant] {
        guard let d = defaults.data(forKey: defaultsKey) else { return [] }
        return (try? JSONDecoder().decode([Grant].self, from: d)) ?? []
    }

    private static func save(_ list: [Grant], _ defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(list), forKey: defaultsKey)
    }

    static func isGranted(_ category: Category, provider: AIProvider, customBase: String? = nil,
                          defaults: UserDefaults = .standard) -> Bool {
        guard category.requiresConsent else { return true }
        let pid = providerID(provider, customBase: customBase)
        return grants(defaults).contains { $0.providerID == pid && $0.category == category }
    }

    static func grant(_ category: Category, provider: AIProvider, customBase: String? = nil,
                      defaults: UserDefaults = .standard, now: Date = .now) {
        guard category.requiresConsent else { return }
        let g = Grant(providerID: providerID(provider, customBase: customBase),
                      providerName: providerName(provider, customBase: customBase), category: category, date: now)
        save(grants(defaults).filter { $0.id != g.id } + [g], defaults)
    }

    static func revoke(_ grant: Grant, defaults: UserDefaults = .standard) {
        save(grants(defaults).filter { $0.id != grant.id }, defaults)
    }

    static func revokeAll(defaults: UserDefaults = .standard) { defaults.removeObject(forKey: defaultsKey) }
}
