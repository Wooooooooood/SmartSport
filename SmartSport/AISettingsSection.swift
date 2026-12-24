import SwiftUI
import Foundation

/// 「设置 → AI 深度分析」分组：配置任意 OpenAI 兼容接口，必须联通测试通过并保存后才能使用。
struct AISettingsSection: View {
    private let accent = AppTheme.brandInk
    private let fieldCorner: CGFloat = 12

    @AppStorage("aiIncludeBodyComposition") private var includeBodyComposition = true

    @State private var presetID = "openai"
    @State private var baseURL = AIProviderPreset.preset(id: "openai").baseURL
    @State private var model = AIProviderPreset.preset(id: "openai").defaultModel
    @State private var apiKey = ""
    @State private var isTesting = false
    @State private var testSucceeded = false
    @State private var testError: String?
    @State private var didLoad = false
    @State private var showClearAlert = false

    private var selectedPreset: AIProviderPreset { AIProviderPreset.preset(id: presetID) }

    var body: some View {
        SettingSection(title: "AI 接口配置", subtitle: "OpenAI 兼容 · 需通过联通测试") {
            providerPicker
            urlField
            modelField
            keyField
            bodyCompositionToggle
            testButton
            statusMessage
            clearButton
            notes
        }
        .onAppear {
            if !didLoad { loadSaved() }
        }
        .alert("清除已保存的 AI 配置？", isPresented: $showClearAlert) {
            Button("清除", role: .destructive) { clearSaved() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将删除本机钥匙串里的 API Key、接口配置与联通测试状态；下次使用需要重新填写并通过联通测试。")
        }
    }

    // MARK: 表单控件

    private var providerPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("服务商")
                .font(.caption.weight(.medium))
                .foregroundColor(.secondary)
            Picker("服务商", selection: Binding(
                get: { presetID },
                set: { newValue in applyPreset(newValue) }
            )) {
                ForEach(AIProviderPreset.selectable) { preset in
                    Text(preset.name).tag(preset.id)
                }
            }
            .pickerStyle(.menu)
            .disabled(isTesting)
            .tint(accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.fieldFill)
            .clipShape(RoundedRectangle(cornerRadius: fieldCorner, style: .continuous))
            Text(selectedPreset.id == "custom"
                 ? "自定义：填写任意 OpenAI 兼容接口的 Base URL 与模型名（需 HTTPS）。"
                 : "已填入预设地址与示例模型名，均可手动修改；模型名以服务商当前可用为准。")
                .font(.caption2)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var urlField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("接口地址（Base URL）")
                .font(.caption.weight(.medium))
                .foregroundColor(.secondary)
            TextField("https://api.openai.com/v1", text: $baseURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .font(.system(.footnote, design: .monospaced))
                .padding(12)
                .background(AppTheme.fieldFill)
                .clipShape(RoundedRectangle(cornerRadius: fieldCorner, style: .continuous))
                .disabled(isTesting)
                .onChange(of: baseURL) { _, _ in draftEdited() }
        }
    }

    private var modelField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("模型名")
                .font(.caption.weight(.medium))
                .foregroundColor(.secondary)
            TextField("例如 gpt-4o-mini、deepseek-flash", text: $model)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(.footnote, design: .monospaced))
                .padding(12)
                .background(AppTheme.fieldFill)
                .clipShape(RoundedRectangle(cornerRadius: fieldCorner, style: .continuous))
                .disabled(isTesting)
                .onChange(of: model) { _, _ in draftEdited() }
        }
    }

    private var keyField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("API Key")
                .font(.caption.weight(.medium))
                .foregroundColor(.secondary)
            SecureField("粘贴你的 API Key", text: $apiKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(.footnote, design: .monospaced))
                .padding(12)
                .background(AppTheme.fieldFill)
                .clipShape(RoundedRectangle(cornerRadius: fieldCorner, style: .continuous))
                .disabled(isTesting)
                .onChange(of: apiKey) { _, _ in draftEdited() }
        }
    }

    private var bodyCompositionToggle: some View {
        Toggle(isOn: $includeBodyComposition) {
            VStack(alignment: .leading, spacing: 2) {
                Text("分析时发送身体成分数据")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(.primary)
                Text("体重、BMI、体脂率、肌肉量、骨盐量、基础代谢；关闭后这些字段不会出现在请求里")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(AppTheme.brand)
        .disabled(isTesting)
    }

    private var testButton: some View {
        DSPrimaryButton(
            title: isTesting ? "正在测试联通…" : "联通测试并保存",
            icon: "checkmark.shield",
            isBusy: isTesting
        ) {
            Task { await runTest() }
        }
        .disabled(isTesting)
        .opacity(isTesting ? 0.7 : 1)
        .padding(.top, 2)
    }

    @ViewBuilder
    private var statusMessage: some View {
        if let error = testError {
            statusRow(icon: "xmark.octagon.fill", color: .red, text: "联通测试未通过：\(error)")
        } else if testSucceeded {
            statusRow(icon: "checkmark.seal.fill", color: accent, text: "联通测试通过，配置已保存，可以直接使用。")
        } else if AIConfigurationStore.shared.isVerified && draftMatchesSaved {
            statusRow(icon: "checkmark.seal.fill", color: accent, text: "已保存并通过联通测试 — 可以直接使用。")
        } else if AIConfigurationStore.shared.isVerified {
            statusRow(icon: "exclamationmark.circle.fill", color: .orange, text: "输入已修改：请重新做联通测试并保存，通过后才会生效。")
        } else if AIConfigurationStore.shared.hasStoredConfig {
            statusRow(icon: "exclamationmark.circle.fill", color: .orange, text: "当前保存的配置尚未通过联通测试，修改后请点击「联通测试并保存」。")
        }
    }

    private func statusRow(icon: String, color: Color, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundColor(color)
                .padding(.top, 2)
            Text(text)
                .font(.footnote)
                .foregroundColor(color == .orange ? Color.secondary : color)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(color.opacity(0.09))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var clearButton: some View {
        Button {
            showClearAlert = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "trash")
                    .font(.caption)
                Text("清除已保存的 AI 配置")
                    .font(.footnote.weight(.semibold))
            }
            .foregroundColor(.red)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(Color.red.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isTesting)
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("• API Key 只保存在本机钥匙串（仅本设备，不同步 iCloud，不写入备份），不写进 UserDefaults。")
            Text("• 修改接口地址、模型名或 API Key 后，必须重新做联通测试并保存，通过后才会生效。")
            Text("• 分析时由 App 直接请求你填写的 Base URL，不经过任何中转服务器；请只填写你信任的接口地址。")
            Text("• 只要服务商支持 OpenAI 的 /chat/completions 协议，就能用「自定义」接入（需 HTTPS）。")
            Text("• 联通测试会真实请求接口一次；若服务商按调用计费，可能产生极小费用。")
        }
        .font(.caption2)
        .foregroundColor(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 2)
    }

    // MARK: 状态与行为

    private var draftMatchesSaved: Bool {
        let store = AIConfigurationStore.shared
        guard let config = store.configuration, let savedKey = store.apiKey else { return false }
        return config.baseURL == baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            && config.model == model.trimmingCharacters(in: .whitespacesAndNewlines)
            && savedKey == apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func loadSaved() {
        let store = AIConfigurationStore.shared
        if let config = store.configuration {
            baseURL = config.baseURL
            model = config.model
            apiKey = store.apiKey ?? ""
            presetID = AIProviderPreset.suggestedPreset(for: config)?.id ?? "custom"
            testSucceeded = false
            testError = nil
        } else {
            resetToDefaults()
        }
        didLoad = true
    }

    private func resetToDefaults() {
        let openAI = AIProviderPreset.preset(id: "openai")
        presetID = openAI.id
        baseURL = openAI.baseURL
        model = openAI.defaultModel
        apiKey = ""
        testSucceeded = false
        testError = nil
    }

    private func applyPreset(_ id: String) {
        let preset = AIProviderPreset.preset(id: id)
        presetID = preset.id
        if preset.id != "custom" {
            baseURL = preset.baseURL
            model = preset.defaultModel
        }
        if didLoad {
            testSucceeded = false
            testError = nil
        }
    }

    private func draftEdited() {
        guard didLoad else { return }
        testSucceeded = false
        testError = nil
    }

    private func clearSaved() {
        AIConfigurationStore.shared.clear()
        resetToDefaults()
    }

    @MainActor
    private func runTest() async {
        guard !isTesting else { return }
        testError = nil
        testSucceeded = false

        let base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let modelName = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)

        if base.isEmpty {
            testError = "请填写接口地址（Base URL），例如 https://api.openai.com/v1"
            return
        }
        if modelName.isEmpty {
            testError = AIError.missingModel.errorDescription
            return
        }
        if key.isEmpty {
            testError = AIError.missingAPIKey.errorDescription
            return
        }

        do {
            // 先做本地校验（地址格式 / HTTPS），再发请求
            _ = try AIClient.endpoint(baseURL: base)

            let configuration = AIConfiguration(
                baseURL: base,
                model: modelName,
                providerName: selectedPreset.id == "custom" ? nil : selectedPreset.name
            )

            isTesting = true
            defer { isTesting = false }

            try await AIClient.shared.testConnection(configuration: configuration, apiKey: key)
            try AIConfigurationStore.shared.saveVerified(configuration: configuration, apiKey: key)

            testSucceeded = true
            testError = nil
        } catch let error as AIError {
            testError = error.errorDescription ?? error.localizedDescription
        } catch {
            testError = error.localizedDescription
        }
    }
}
