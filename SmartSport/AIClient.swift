import Foundation

// MARK: - 错误模型

enum AIError: LocalizedError, Equatable {
    case invalidURL
    case insecureURL
    case missingModel
    case missingAPIKey
    case invalidResponse
    case emptyResponse
    case truncated
    case unauthorized
    case insufficientBalance
    case forbidden
    case notFound
    case rateLimited
    case badRequest(String)
    case serverError(Int, String)
    case http(Int, String)
    case timeout
    case network(String)
    case keychain(String)
    case healthPermissionDenied
    case healthNoData
    case notConfigured

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "接口地址格式不正确。请填写完整的 Base URL，例如 https://api.openai.com/v1"
        case .insecureURL:
            return "接口地址必须使用 HTTPS（仅本机调试允许 localhost / 127.0.0.1 的 HTTP 地址）。"
        case .missingModel:
            return "请填写模型名，例如 gpt-4o-mini、deepseek-flash。"
        case .missingAPIKey:
            return "请填写 API Key。"
        case .invalidResponse:
            return "接口返回的不是有效的 OpenAI 兼容格式，请检查 Base URL 是否指向 /v1 或兼容网关。"
        case .emptyResponse:
            return "AI 返回了空内容，请稍后重试或换一个模型。"
        case .truncated:
            return "AI 输出达到长度上限，报告被截断、不完整。请再点一次「重新分析」；若仍被截断，请换一个输出上限更高的模型。"
        case .unauthorized:
            return "API Key 无效或已过期（HTTP 401）。"
        case .insufficientBalance:
            return "账户余额或额度不足（HTTP 402）。"
        case .forbidden:
            return "无权访问该接口或模型（HTTP 403），请检查账号权限或模型是否已开通。"
        case .notFound:
            return "接口地址或模型不存在（HTTP 404），请检查 Base URL 与模型名。"
        case .rateLimited:
            return "请求过于频繁或触发了限流（HTTP 429），请稍后再试。"
        case .badRequest(let message):
            return "请求被拒绝（HTTP 400）：\(message)"
        case .serverError(let status, let message):
            return "AI 服务暂时不可用（HTTP \(status)）\(message.isEmpty ? "" : "：\(message)")"
        case .http(let status, let message):
            return "请求失败（HTTP \(status)）\(message.isEmpty ? "" : "：\(message)")"
        case .timeout:
            return "请求超时，请检查网络后重试。"
        case .network(let message):
            return "网络请求失败：\(message)"
        case .keychain(let message):
            return "保存到本机钥匙串失败：\(message)"
        case .healthPermissionDenied:
            return "无法读取 Apple 健康数据，请确认已授权健康访问。"
        case .healthNoData:
            return "没有读到 Apple Health 数据（或读取超时）。请确认健康 App 里已有 HRV、静息心率、睡眠、血氧、呼吸、活动能量、锻炼等记录后再试。"
        case .notConfigured:
            return "AI 接口尚未通过联通测试，请先到「设置」完成配置与联通测试。"
        }
    }
}

// MARK: - 消息

struct AIChatMessage: Codable, Equatable {
    let role: String
    let content: String
}

// MARK: - OpenAI 兼容客户端（/chat/completions，非流式）

final class AIClient: @unchecked Sendable {
    static let shared = AIClient()

    private let testTimeout: TimeInterval
    private let reportTimeout: TimeInterval
    private let session: URLSession

    init(testTimeout: TimeInterval = 30, reportTimeout: TimeInterval = 120, session: URLSession? = nil) {
        self.testTimeout = testTimeout
        self.reportTimeout = reportTimeout
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = max(testTimeout, reportTimeout) + 10
            configuration.timeoutIntervalForResource = max(testTimeout, reportTimeout) + 20
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            configuration.urlCache = nil
            configuration.httpCookieStorage = nil
            self.session = URLSession(configuration: configuration)
        }
    }

    struct ChatResult: Equatable {
        let content: String
        let finishReason: String?
    }

    private struct RequestBody: Encodable {
        let model: String
        let messages: [AIChatMessage]
        let stream: Bool
        let temperature: Double?
        let max_tokens: Int?
    }

    // MARK: 地址规整

    /// 把用户填写的 Base URL 规整成 `.../chat/completions` 端点：
    /// - 去掉末尾斜杠；路径为空时补 `/v1`（如 https://api.openai.com → https://api.openai.com/v1/chat/completions）
    /// - 已经以 `/chat/completions` 结尾则原样使用
    /// - 只允许 HTTPS；http 仅放行 localhost / 127.0.0.1 / ::1（本机调试）
    static func endpoint(baseURL: String) throws -> URL {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = components.host, !host.isEmpty else {
            throw AIError.invalidURL
        }
        if scheme == "http" {
            let loopbackHosts: Set<String> = ["localhost", "127.0.0.1", "::1"]
            guard loopbackHosts.contains(host.lowercased()) else { throw AIError.insecureURL }
        }
        guard components.query == nil, components.fragment == nil else { throw AIError.invalidURL }
        var path = components.path
        while path.hasSuffix("/") { path.removeLast() }
        if path.isEmpty { path = "/v1" }
        if !path.hasSuffix("/chat/completions") { path += "/chat/completions" }
        components.path = path
        guard let url = components.url else { throw AIError.invalidURL }
        return url
    }

    // MARK: 对外接口

    /// 联通测试：发一条极短的对话，能拿到合法的 200 + choices 即视为通过（不设 max_tokens / temperature，兼容推理模型）。
    func testConnection(configuration: AIConfiguration, apiKey: String) async throws {
        let messages = [AIChatMessage(role: "user", content: "这是接口联通测试，请只回复 OK。")]
        _ = try await perform(messages: messages, configuration: configuration, apiKey: apiKey,
                              maxTokens: nil, temperature: nil, timeout: testTimeout)
    }

    /// 生成深度分析报告，返回模型输出的 Markdown 文本。
    func generateReport(snapshotJSON: String, rangeDays: Int, configuration: AIConfiguration, apiKey: String) async throws -> String {
        let messages = AIPrompt.reportMessages(snapshotJSON: snapshotJSON, rangeDays: rangeDays)
        let result = try await chat(messages: messages, configuration: configuration, apiKey: apiKey,
                                    maxTokens: 4096, temperature: 0.3, timeout: reportTimeout)
        guard !result.content.isEmpty else { throw AIError.emptyResponse }
        // 推理模型或输出上限过小的模型可能把内容截在半句：宁可报错重试，也不把半截报告当成品展示/缓存。
        if result.finishReason?.lowercased() == "length" { throw AIError.truncated }
        return result.content
    }

    // MARK: 请求

    /// 先带 temperature + max_tokens 请求；若服务商因这两个参数返回 400，则去掉它们重试一次（适配只接受最小参数的模型/网关）。
    private func chat(messages: [AIChatMessage], configuration: AIConfiguration, apiKey: String,
                      maxTokens: Int?, temperature: Double?, timeout: TimeInterval) async throws -> ChatResult {
        do {
            return try await perform(messages: messages, configuration: configuration, apiKey: apiKey,
                                     maxTokens: maxTokens, temperature: temperature, timeout: timeout)
        } catch AIError.badRequest(let message) {
            guard maxTokens != nil || temperature != nil else { throw AIError.badRequest(message) }
            let lower = message.lowercased()
            let hints = ["max_tokens", "max_completion_tokens", "temperature", "unsupported", "not supported", "unsupported_value", "不支持"]
            guard hints.contains(where: { lower.contains($0) }) else { throw AIError.badRequest(message) }
            return try await perform(messages: messages, configuration: configuration, apiKey: apiKey,
                                     maxTokens: nil, temperature: nil, timeout: timeout)
        }
    }

    private func perform(messages: [AIChatMessage], configuration: AIConfiguration, apiKey: String,
                         maxTokens: Int?, temperature: Double?, timeout: TimeInterval) async throws -> ChatResult {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw AIError.missingAPIKey }
        let model = configuration.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { throw AIError.missingModel }
        let url = try Self.endpoint(baseURL: configuration.baseURL)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("SmartSport/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        let body = RequestBody(model: model, messages: messages, stream: false, temperature: temperature, max_tokens: maxTokens)
        do {
            request.httpBody = try JSONEncoder().encode(body)
        } catch {
            throw AIError.invalidResponse
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let urlError as URLError {
            if urlError.code == .timedOut { throw AIError.timeout }
            if urlError.code == .cancelled { throw AIError.network("请求已取消") }
            let hints: [URLError.Code: String] = [
                .notConnectedToInternet: "设备当前没有网络连接",
                .cannotFindHost: "无法解析服务器地址，请检查 Base URL 或网络",
                .cannotConnectToHost: "无法连接到服务器，请检查 Base URL、端口或网络",
                .networkConnectionLost: "网络连接中断",
                .dnsLookupFailed: "域名解析失败，请检查 Base URL 或网络",
                .secureConnectionFailed: "HTTPS 安全连接失败，请检查证书或接口地址",
                .serverCertificateUntrusted: "服务器证书不受信任",
                .serverCertificateHasBadDate: "服务器证书已过期或日期无效"
            ]
            if let hint = hints[urlError.code] { throw AIError.network(hint) }
            throw AIError.network(urlError.localizedDescription)
        } catch {
            throw AIError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else { throw AIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw Self.mapHTTPError(status: http.statusCode, message: Self.errorMessage(from: data))
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AIError.invalidResponse
        }
        // 少数网关在 200 响应里返回 error 字段
        if let errorValue = json["error"], !(errorValue is NSNull) {
            throw AIError.http(http.statusCode, Self.errorMessage(from: data))
        }
        guard let choices = json["choices"] as? [[String: Any]], let first = choices.first,
              let message = first["message"] as? [String: Any] else {
            throw AIError.invalidResponse
        }
        let content = (message["content"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let finish = first["finish_reason"] as? String
        return ChatResult(content: content, finishReason: finish)
    }

    // MARK: 错误解析

    static func mapHTTPError(status: Int, message: String) -> AIError {
        switch status {
        case 400: return .badRequest(message)
        case 401: return .unauthorized
        case 402: return .insufficientBalance
        case 403: return .forbidden
        case 404: return .notFound
        case 408: return .timeout
        case 429: return .rateLimited
        default:
            if (500...599).contains(status) { return .serverError(status, message) }
            return .http(status, message)
        }
    }

    /// 从错误响应中尽量提取可读原因（截断到 300 字，避免超长 HTML 刷屏）
    static func errorMessage(from data: Data) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let err = obj["error"] as? [String: Any] {
                if let message = err["message"] as? String, !message.isEmpty { return clip(message) }
                if let code = err["code"] as? String, !code.isEmpty { return clip(code) }
            }
            if let message = obj["error"] as? String, !message.isEmpty { return clip(message) }
            if let message = obj["message"] as? String, !message.isEmpty { return clip(message) }
        }
        let raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return clip(raw)
    }

    private static func clip(_ text: String) -> String {
        let oneLine = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return oneLine.count <= 300 ? oneLine : String(oneLine.prefix(300)) + "…"
    }
}
