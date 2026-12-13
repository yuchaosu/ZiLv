import Foundation

/// 用大模型分析一个动作（新动作或已有动作）的分类、目标肌群和要点；结果只填入编辑表单，由用户确认后保存
enum ExerciseAIAnalyzer {
    struct Result: Equatable {
        var bodyPart: BodyPart
        var equipment: Equipment
        var recordType: RecordType
        var met: Double
        var muscles: [Muscle]
        var summary: String
        var steps: [String]
        var cautions: [String]
        var mistakes: [String]
    }

    private struct Raw: Decodable {
        var body_part: String
        var equipment: String
        var record_type: String
        var met: Double
        var muscles: [String]
        var summary: String
        var steps: [String]
        var cautions: [String]
        var mistakes: [String]
    }

    static var systemPrompt: String {
        func list<T: RawRepresentable & CaseIterable>(_ t: T.Type, _ title: (T) -> String) -> String where T.RawValue == String {
            T.allCases.map { "\($0.rawValue)=\(title($0))" }.joined(separator: "，")
        }
        return """
        你是认证的力量与体能教练。用户给出一个训练动作（可能附带现有说明），请分析并只输出一个 JSON 对象：
        {"body_part": "…", "equipment": "…", "record_type": "…", "met": 数字, "muscles": ["…"],
         "summary": "一句话说明练什么、适合谁", "steps": ["动作要领，3-5 步"], "cautions": ["注意事项，3-5 条"],
         "mistakes": ["常见错误，2-4 条"]}
        字段取值必须从下列英文代码中选（等号后是含义）：
        - body_part：\(list(BodyPart.self, \.title))
        - equipment：\(list(Equipment.self, \.title))
        - record_type：\(list(RecordType.self, \.title))
        - muscles：按主次排序，第一个为主要肌群，最多 4 个：\(list(Muscle.self, \.title))
        - met：代谢当量，参考 Compendium of Physical Activities（力量训练一般 3.5-6，跑步 8-11）
        文字用简体中文，每条不超过 40 字，具体可执行；涉及安全的要写清楚禁忌人群或强度控制。
        如果附带了现有说明，以它为基础修正和补充，不要无故删掉正确的内容。不做医疗诊断。
        """
    }

    static func userMessage(name: String, existing: String?) -> String {
        var t = "动作：\(name)"
        if let existing, !existing.isEmpty { t += "\n现有说明：\n\(existing)" }
        return t
    }

    static func analyze(name: String, existing: String?) async throws -> Result {
        let text = try await AIClient.completeJSON(system: systemPrompt, user: userMessage(name: name, existing: existing),
                                                     feature: "动作分析", category: .exerciseText)
        return try parse(text)
    }

    /// 解析并把字符串映射到 App 的枚举；不认识的取值用合理的默认值
    static func parse(_ text: String) throws -> Result {
        let raw: Raw
        do { raw = try JSONDecoder().decode(Raw.self, from: Data(text.utf8)) }
        catch { throw FoodAIError.decoding(error.localizedDescription) }
        var muscles: [Muscle] = []
        for m in raw.muscles {
            if let v = Muscle(rawValue: m) ?? Muscle.allCases.first(where: { $0.title == m }), !muscles.contains(v) {
                muscles.append(v)
            }
        }
        func clean(_ list: [String]) -> [String] {
            list.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        return Result(
            bodyPart: BodyPart(rawValue: raw.body_part) ?? BodyPart.allCases.first { $0.title == raw.body_part } ?? .fullBody,
            equipment: Equipment(rawValue: raw.equipment) ?? Equipment.allCases.first { $0.title == raw.equipment } ?? .none,
            recordType: RecordType(rawValue: raw.record_type) ?? .weightReps,
            met: min(max(raw.met, 1), 20),
            muscles: Array(muscles.prefix(4)),
            summary: raw.summary.trimmingCharacters(in: .whitespacesAndNewlines),
            steps: clean(raw.steps), cautions: clean(raw.cautions), mistakes: clean(raw.mistakes))
    }
}
