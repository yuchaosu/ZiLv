import XCTest
@testable import ZiLv

/// 向 AI 服务商发送数据前的同意（不联网）
final class AIConsentTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "AIConsentTests"

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    func testGrantIsPerProviderAndCategory() {
        XCTAssertFalse(AIConsent.isGranted(.photo, provider: .kimi, defaults: defaults))
        AIConsent.grant(.photo, provider: .kimi, defaults: defaults)
        XCTAssertTrue(AIConsent.isGranted(.photo, provider: .kimi, defaults: defaults))
        XCTAssertFalse(AIConsent.isGranted(.statistics, provider: .kimi, defaults: defaults), "换数据类别要重新同意")
        XCTAssertFalse(AIConsent.isGranted(.photo, provider: .openai, defaults: defaults), "换服务商要重新同意")
        XCTAssertFalse(AIConsent.isGranted(.exerciseText, provider: .kimi, defaults: defaults))
        // 重复同意不产生重复记录
        AIConsent.grant(.photo, provider: .kimi, defaults: defaults)
        XCTAssertEqual(AIConsent.grants(defaults).count, 1)
        XCTAssertEqual(AIConsent.grants(defaults).first?.providerName, AIProvider.kimi.title)
    }

    func testCustomEndpointHostIsPartOfProvider() {
        AIConsent.grant(.statistics, provider: .custom, customBase: "https://a.example.com/v1", defaults: defaults)
        XCTAssertTrue(AIConsent.isGranted(.statistics, provider: .custom, customBase: "https://a.example.com/v1/chat/completions", defaults: defaults))
        XCTAssertFalse(AIConsent.isGranted(.statistics, provider: .custom, customBase: "https://b.example.com/v1", defaults: defaults),
                       "自定义接口换地址要重新同意")
        XCTAssertEqual(AIConsent.providerName(.custom, customBase: "https://a.example.com/v1"), "自定义接口（a.example.com）")
    }

    func testRevoke() throws {
        AIConsent.grant(.photo, provider: .claude, defaults: defaults)
        AIConsent.grant(.statistics, provider: .claude, defaults: defaults)
        let g = try XCTUnwrap(AIConsent.grants(defaults).first { $0.category == .photo })
        AIConsent.revoke(g, defaults: defaults)
        XCTAssertFalse(AIConsent.isGranted(.photo, provider: .claude, defaults: defaults))
        XCTAssertTrue(AIConsent.isGranted(.statistics, provider: .claude, defaults: defaults))
        AIConsent.revokeAll(defaults: defaults)
        XCTAssertTrue(AIConsent.grants(defaults).isEmpty)
    }

    func testConnectionCheckNeedsNoConsent() {
        XCTAssertTrue(AIConsent.isGranted(.connectionCheck, provider: .deepseek, defaults: defaults))
        AIConsent.grant(.connectionCheck, provider: .deepseek, defaults: defaults)
        XCTAssertTrue(AIConsent.grants(defaults).isEmpty, "验证 Key 不记录同意")
    }

    func testClientGateChecksConsent() throws {
        var s = FoodAIAnalyzer()
        s.provider = .qwen
        s.apiKey = "sk-test"
        XCTAssertThrowsError(try AIClient.checkConsent(s, category: .photo, defaults: defaults)) { e in
            guard case FoodAIError.consentRequired(let name) = e else { return XCTFail("\(e)") }
            XCTAssertEqual(name, AIProvider.qwen.title)
        }
        XCTAssertNoThrow(try AIClient.checkConsent(s, category: .connectionCheck, defaults: defaults))
        AIConsent.grant(.photo, provider: .qwen, defaults: defaults)
        XCTAssertNoThrow(try AIClient.checkConsent(s, category: .photo, defaults: defaults))
        XCTAssertThrowsError(try AIClient.checkConsent(s, category: .statistics, defaults: defaults))
    }

    /// 没有同意时 send 直接报错，不发请求（自定义接口指向 .invalid 域名：即使出错也不会连到真实服务商）
    func testSendWithoutConsentThrowsBeforeNetwork() async {
        var s = FoodAIAnalyzer()
        s.provider = .custom
        s.customBaseURL = "https://zilv-consent-test.invalid/v1"
        s.apiKey = "sk-test"
        let before = KimiUsage.records.count
        do {
            _ = try await AIClient.send(s, system: "x", parts: [.text("y")], feature: "测试", category: .statistics, timeout: 1)
            XCTFail("没有同意却发送了")
        } catch FoodAIError.consentRequired(let name) {
            XCTAssertTrue(name.contains("zilv-consent-test.invalid"))
        } catch {
            XCTFail("应在发请求前因未同意而失败：\(error)")
        }
        XCTAssertEqual(KimiUsage.records.count, before)
    }

    func testEveryCategoryDescribesWhatIsSent() {
        for c in AIConsent.Category.allCases {
            XCTAssertFalse(c.sentData.isEmpty)
            XCTAssertFalse(c.notSent.isEmpty)
        }
        XCTAssertTrue(AIConsent.Category.statistics.notSent.contains("照片"))
        XCTAssertTrue(AIConsent.Category.statistics.notSent.contains("位置"))
    }
}
