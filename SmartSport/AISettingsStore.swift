import Foundation
import Security
import CryptoKit

// MARK: - 通知

extension Notification.Name {
    /// 从今日页 / AI 分析页跳到「设置」标签页
    static let switchToSettingsTab = Notification.Name("SmartSport.switchToSettingsTab")
}

// MARK: - 配置模型与供应商预设

struct AIConfiguration: Codable, Equatable {
    var baseURL: String
    var model: String
    var providerName: String?
}

struct AIProviderPreset: Identifiable, Equatable {
    let id: String
    let name: String
    let baseURL: String
    let defaultModel: String

    static let all: [AIProviderPreset] = [
        AIProviderPreset(id: "openai", name: "OpenAI", baseURL: "https://api.openai.com/v1", defaultModel: "gpt-4o-mini"),
        AIProviderPreset(id: "deepseek", name: "DeepSeek", baseURL: "https://api.deepseek.com/v1", defaultModel: "deepseek-flash"),
        AIProviderPreset(id: "kimi", name: "Kimi（月之暗面）", baseURL: "https://api.moonshot.cn/v1", defaultModel: "moonshot-v1-8k"),
        AIProviderPreset(id: "qwen", name: "通义千问（阿里云百炼）", baseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1", defaultModel: "qwen-plus"),
        AIProviderPreset(id: "zhipu", name: "智谱（BigModel）", baseURL: "https://open.bigmodel.cn/api/paas/v4", defaultModel: "glm-4-flash"),
        AIProviderPreset(id: "openrouter", name: "OpenRouter", baseURL: "https://openrouter.ai/api/v1", defaultModel: "openai/gpt-4o-mini"),
        AIProviderPreset(id: "siliconflow", name: "硅基流动 SiliconFlow", baseURL: "https://api.siliconflow.cn/v1", defaultModel: "Qwen/Qwen2.5-7B-Instruct")
    ]

    static let custom = AIProviderPreset(id: "custom", name: "自定义（任意 OpenAI 兼容接口）", baseURL: "", defaultModel: "")

    /// 设置页下拉框的顺序：常用服务商 + 自定义
    static var selectable: [AIProviderPreset] { all + [custom] }

    static func preset(id: String) -> AIProviderPreset {
        selectable.first(where: { $0.id == id }) ?? custom
    }

    /// 已保存的 Base URL 若正好等于某个预设的地址，就回显该预设；否则显示「自定义」
    static func suggestedPreset(for configuration: AIConfiguration) -> AIProviderPreset? {
        let target = configuration.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: " /"))
        return all.first(where: { $0.baseURL.lowercased() == target.lowercased() })
    }
}

// MARK: - Keychain 存取

protocol APIKeyStoring {
    func readKey() -> String?
    func saveKey(_ key: String) throws
    func deleteKey()
}

struct KeychainAccessError: LocalizedError {
    let status: OSStatus

    var errorDescription: String? {
        let detail = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
        return "钥匙串错误（\(status)）：\(detail)"
    }
}

/// 通用密码项：kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
/// —— 仅保存在本机，不同步到 iCloud，也不随设备迁移/备份恢复。
struct KeychainAPIKeyStore: APIKeyStoring {
    static let service = "com.wood.SmartSport.ai"
    static let account = "openai-compatible-api-key"

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.account
        ]
    }

    func readKey() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let key = String(data: data, encoding: .utf8) else { return nil }
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func saveKey(_ key: String) throws {
        SecItemDelete(baseQuery as CFDictionary)
        var attributes = baseQuery
        attributes[kSecValueData as String] = Data(key.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainAccessError(status: status) }
    }

    func deleteKey() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}

// MARK: - 配置与「联通测试通过」状态

enum AIFingerprint {
    /// 对「Base URL + 模型 + API Key」做 SHA-256 指纹，只保存指纹、不保存明文 Key。
    /// 任意一项被修改，指纹就对不上 → 必须重新做联通测试。
    static func make(configuration: AIConfiguration, apiKey: String) -> String {
        let material = [
            configuration.baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            configuration.model.trimmingCharacters(in: .whitespacesAndNewlines),
            apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        ].joined(separator: "\n")
        let digest = SHA256.hash(data: Data(material.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

final class AIConfigurationStore {
    static let shared = AIConfigurationStore()

    private enum Keys {
        static let configuration = "aiConfiguration"
        static let verifiedFingerprint = "aiVerifiedFingerprint"
        static let verifiedAt = "aiVerifiedAt"
        static let consentGranted = "aiConsentGranted"
        static let includeBodyComposition = "aiIncludeBodyComposition"
    }

    private let defaults: UserDefaults
    private let keyStore: APIKeyStoring

    init(defaults: UserDefaults = .standard, keyStore: APIKeyStoring = KeychainAPIKeyStore()) {
        self.defaults = defaults
        self.keyStore = keyStore
    }

    /// 已保存（且当时通过联通测试）的接口配置
    var configuration: AIConfiguration? {
        guard let data = defaults.data(forKey: Keys.configuration) else { return nil }
        return try? JSONDecoder().decode(AIConfiguration.self, from: data)
    }

    /// 已保存的 API Key（从钥匙串读取）
    var apiKey: String? { keyStore.readKey() }

    var verifiedAt: Date? { defaults.object(forKey: Keys.verifiedAt) as? Date }

    /// 只有「配置 + Key 存在」且指纹与上次联通测试通过时一致，才允许直接使用。
    var isVerified: Bool {
        guard let config = configuration, let key = apiKey, !key.isEmpty else { return false }
        guard let saved = defaults.string(forKey: Keys.verifiedFingerprint) else { return false }
        return saved == AIFingerprint.make(configuration: config, apiKey: key)
    }

    var hasStoredConfig: Bool { configuration != nil || apiKey != nil }

    /// 联通测试通过后调用：保存 Key、配置与通过指纹，之后「今日」页即可直接使用。
    func saveVerified(configuration: AIConfiguration, apiKey: String) throws {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let config = AIConfiguration(
            baseURL: configuration.baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            model: configuration.model.trimmingCharacters(in: .whitespacesAndNewlines),
            providerName: configuration.providerName
        )
        guard let data = try? JSONEncoder().encode(config) else {
            throw AIError.invalidResponse
        }
        try keyStore.saveKey(trimmedKey)
        defaults.set(data, forKey: Keys.configuration)
        defaults.set(AIFingerprint.make(configuration: config, apiKey: trimmedKey), forKey: Keys.verifiedFingerprint)
        defaults.set(Date(), forKey: Keys.verifiedAt)
    }

    /// 清除已保存的 Key、配置与通过状态（不影响报告缓存与「首次外发确认」）
    func clear() {
        keyStore.deleteKey()
        defaults.removeObject(forKey: Keys.configuration)
        defaults.removeObject(forKey: Keys.verifiedFingerprint)
        defaults.removeObject(forKey: Keys.verifiedAt)
    }

    /// 是否已经同意过一次「把健康摘要发给 AI 服务」
    var consentGranted: Bool {
        get { defaults.bool(forKey: Keys.consentGranted) }
        set { defaults.set(newValue, forKey: Keys.consentGranted) }
    }

    /// 分析时是否附带体重、体脂、肌肉量、骨盐量、BMI、基础代谢（默认包含）
    var includeBodyComposition: Bool {
        get {
            guard defaults.object(forKey: Keys.includeBodyComposition) != nil else { return true }
            return defaults.bool(forKey: Keys.includeBodyComposition)
        }
        set { defaults.set(newValue, forKey: Keys.includeBodyComposition) }
    }
}
