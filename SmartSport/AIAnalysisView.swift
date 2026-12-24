import SwiftUI
import UIKit
import Foundation

// MARK: - 报告模型与本机缓存

struct AIReport: Codable, Equatable {
    var rangeDays: Int
    var markdown: String
    var generatedAt: Date
    var daysInRange: Int
    var daysWithScore: Int
    var dataCoverageTodayPct: Int
    var forcedRestDays: Int
}

/// 报告缓存：只对「生成当天」有效，不长期保留历史报告。
enum AIReportCache {
    static let defaultsKey = "aiReportCache"
    private static let maxEntries = 16

    static func cacheKey(rangeDays: Int, now: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar.current
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = Calendar.current.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return "\(formatter.string(from: now))-\(rangeDays)"
    }

    static func loadAll(defaults: UserDefaults = .standard) -> [String: AIReport] {
        guard let data = defaults.data(forKey: defaultsKey),
              let all = try? JSONDecoder().decode([String: AIReport].self, from: data) else { return [:] }
        return all
    }

    static func load(rangeDays: Int, now: Date = Date()) -> AIReport? {
        let key = cacheKey(rangeDays: rangeDays, now: now)
        guard let report = loadAll()[key] else { return nil }
        // 额外校验：生成日期必须就是今天（防止跨天/改系统时间的脏缓存被展示）
        let dayPrefix = String(key.prefix(10))
        return cacheKey(rangeDays: rangeDays, now: report.generatedAt).hasPrefix(dayPrefix) ? report : nil
    }

    static func save(_ report: AIReport, now: Date = Date()) {
        let todayPrefix = String(cacheKey(rangeDays: report.rangeDays, now: now).prefix(10))
        var all = loadAll().filter { $0.key.hasPrefix(todayPrefix) }
        all[cacheKey(rangeDays: report.rangeDays, now: now)] = report
        if all.count > maxEntries {
            let keep = all.sorted { $0.value.generatedAt > $1.value.generatedAt }.prefix(maxEntries)
            all = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
        if let data = try? JSONEncoder().encode(all) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
    }
}

// MARK: - AI 深度分析页

struct AIAnalysisView: View {
    @Environment(\.dismiss) private var dismiss

    private let accent = Color(red: 0, green: 0.83, blue: 0.67)

    @State private var rangeDays: Int = 14
    @State private var report: AIReport?
    @State private var isGenerating = false
    @State private var statusText = ""
    @State private var errorMessage: String?
    @State private var showConsentAlert = false
    @State private var showConfigAlert = false
    @State private var copied = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    rangeCard
                    analyzeButton
                    if isGenerating { generatingCard }
                    if let errorMessage { errorCard(errorMessage) }
                    if let report {
                        reportHeader(report)
                        AIReportContentView(markdown: report.markdown)
                    } else if !isGenerating && errorMessage == nil {
                        introCard
                    }
                    footerNote
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("AI 深度分析")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundColor(accent)
                }
            }
        }
        .navigationViewStyle(.stack)
        .onAppear { loadCached() }
        .onChange(of: rangeDays) { _, _ in loadCached() }
        .alert("发送前确认", isPresented: $showConsentAlert) {
            Button("取消", role: .cancel) {}
            Button("同意并分析") {
                AIConfigurationStore.shared.consentGranted = true
                Task { await generate() }
            }
        } message: {
            Text(consentText)
        }
        .alert("AI 接口尚未就绪", isPresented: $showConfigAlert) {
            Button("去设置") { goToSettings() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("请先在「设置 → 个性化配置」打开开关，再填写接口地址、模型名与 API Key，并通过联通测试。")
        }
    }

    // MARK: 子视图

    private var rangeCard: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("分析范围", systemImage: "calendar")
                        .font(.headline)
                        .foregroundColor(.primary)
                    Spacer()
                    Text("近 \(rangeDays) 天")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(accent)
                }
                Picker("分析范围", selection: $rangeDays) {
                    Text("近 14 天").tag(14)
                    Text("近 28 天").tag(28)
                }
                .pickerStyle(.segmented)
                .disabled(isGenerating)
                Text("14 天适合看近期状态，28 天更容易看出周期趋势。两种范围都会结合更长的历史计算个人基线与近 7 天睡眠负债。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var analyzeButton: some View {
        Button {
            requestAnalysis()
        } label: {
            HStack(spacing: 8) {
                if isGenerating {
                    ProgressView().tint(.black)
                } else {
                    Image(systemName: report == nil ? "sparkles" : "arrow.clockwise")
                }
                Text(report == nil ? "开始深度分析" : "重新分析")
            }
            .font(.headline)
            .foregroundColor(.black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(accent.opacity(isGenerating ? 0.5 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .disabled(isGenerating)
    }

    private var generatingCard: some View {
        card {
            HStack(alignment: .top, spacing: 12) {
                ProgressView()
                VStack(alignment: .leading, spacing: 4) {
                    Text(statusText.isEmpty ? "正在生成…" : statusText)
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("生成期间请保持页面打开。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    private func errorCard(_ message: String) -> some View {
        card {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
                VStack(alignment: .leading, spacing: 4) {
                    Text("分析未完成")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.primary)
                    Text(message)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var introCard: some View {
        card {
            VStack(alignment: .leading, spacing: 10) {
                Label("AI 会看到什么", systemImage: "lock.shield")
                    .font(.headline)
                    .foregroundColor(.primary)
                bullet("近 \(rangeDays) 天的日级聚合指标：HRV、静息心率、睡眠、血氧、呼吸频率、活动能量、锻炼分钟。")
                bullet("本地恢复引擎算好的每日评分、子项分、个人基线、睡眠负债与告警；AI 不会重新计算评分。")
                bullet("必要档案：年龄、性别、身高、体重、BMI、体脂、肌肉量等（身体成分可在设置里关闭）与训练目标、运动偏好。")
                bullet("不会发送姓名、Apple 账号或逐条原始采样；数据直连你自己配置的 OpenAI 兼容接口。")
                bullet("报告仅保存在本机、当天有效；AI 分析仅供参考，不能替代医生诊断。")
            }
        }
    }

    /// 报告头部：标题、复制按钮、生成时间与三枚信息胶囊（替代原先挤成一行的小字说明）。
    private func reportHeader(_ report: AIReport) -> some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("深度分析报告")
                            .font(.headline)
                            .foregroundColor(.primary)
                        Text("\(generatedText(report)) · 近 \(report.rangeDays) 天")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer(minLength: 8)
                    Button {
                        UIPasteboard.general.string = AIReportFormat.cleanedMarkdown(report.markdown)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                            if copied { copied = false }
                        }
                    } label: {
                        Label(copied ? "已复制" : "复制", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(Color(red: 0, green: 0.52, blue: 0.44))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(accent.opacity(0.14))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        metaChip(icon: "chart.bar.fill", text: "评分覆盖 \(report.daysWithScore)/\(report.daysInRange) 天")
                        metaChip(icon: "checkmark.circle.fill", text: "今日完整度 \(report.dataCoverageTodayPct)%")
                        if report.forcedRestDays > 0 {
                            metaChip(icon: "bed.double.fill", text: "强制休息 \(report.forcedRestDays) 天")
                        }
                    }
                }
            }
        }
    }

    private func metaChip(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(accent)
            Text(text)
                .font(.caption2.weight(.medium))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color(.tertiarySystemFill))
        .clipShape(Capsule())
    }

    private func generatedText(_ report: AIReport) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return "生成于 \(formatter.string(from: report.generatedAt))"
    }

    private var footerNote: some View {
        Text("AI 分析由第三方模型生成，可能存在遗漏或错误；它不能替代医生诊断。若身体不适或症状持续，请及时就医。修改接口地址、模型或 API Key 后需要重新做联通测试。")
            .font(.caption2)
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
    }

    // MARK: 组件

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•")
                .font(.subheadline)
                .foregroundColor(accent)
            Text(text)
                .font(.subheadline)
                .foregroundColor(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var consentText: String {
        let bodyInfo: String
        if AIConfigurationStore.shared.includeBodyComposition {
            bodyInfo = "年龄、性别、身高、体重、BMI、体脂、肌肉量、骨盐量、基础代谢、训练目标与运动偏好"
        } else {
            bodyInfo = "年龄、性别、身高、训练目标与运动偏好（身体成分数据已在设置中关闭，不会发送）"
        }
        return "将把近 \(rangeDays) 天的日级聚合指标（HRV、静息心率、睡眠、血氧、呼吸、活动能量、锻炼分钟）、本地恢复评分与基线、告警、汇总，以及必要档案（\(bodyInfo)）发送到你在设置里配置的 AI 接口，用于生成分析报告。\n\n不会发送姓名、Apple 账号或逐条原始健康采样。是否继续？"
    }

    // MARK: 行为

    private func loadCached() {
        report = AIReportCache.load(rangeDays: rangeDays)
        errorMessage = nil
    }

    private func requestAnalysis() {
        guard !isGenerating else { return }
        let store = AIConfigurationStore.shared
        guard store.isVerified else {
            showConfigAlert = true
            return
        }
        if store.consentGranted {
            Task { await generate() }
        } else {
            showConsentAlert = true
        }
    }

    @MainActor
    private func generate() async {
        guard !isGenerating else { return }
        let store = AIConfigurationStore.shared
        guard store.isVerified, let configuration = store.configuration, let apiKey = store.apiKey else {
            errorMessage = AIError.notConfigured.errorDescription
            return
        }
        let requestedRange = rangeDays
        isGenerating = true
        errorMessage = nil
        copied = false
        statusText = "正在读取 Apple Health 数据…"
        defer {
            isGenerating = false
            statusText = ""
        }

        do {
            let loadResult = await AIAnalysisLoader.load(rangeDays: requestedRange)
            let raw: AIRawSnapshotData
            switch loadResult {
            case .failure(let error):
                throw error
            case .success(let value):
                raw = value
            }

            statusText = "正在整理近 \(requestedRange) 天的聚合指标…"
            let snapshot = AISnapshotBuilder.build(AISnapshotInput(
                asOf: raw.asOf,
                rangeDays: requestedRange,
                profile: UserProfile(),
                hrvHistory: raw.hrvHistory,
                rhrHistory: raw.rhrHistory,
                sleepHistory: raw.sleepHistory,
                oxygenHistory: raw.oxygenHistory,
                respiratoryHistory: raw.respiratoryHistory,
                energyHistory: raw.energyHistory,
                exerciseHistory: raw.exerciseHistory,
                menstrualDays: raw.menstrualDays,
                todayCalories: raw.todayCalories,
                todayExerciseMinutes: raw.todayExerciseMinutes,
                includeBodyComposition: store.includeBodyComposition
            ))

            statusText = "正在等待 \(configuration.model) 生成分析（可能需要 10–60 秒）…"
            let markdown = try await AIClient.shared.generateReport(
                snapshotJSON: snapshot.jsonString(),
                rangeDays: requestedRange,
                configuration: configuration,
                apiKey: apiKey
            )

            let today = snapshot.days.last
            let newReport = AIReport(
                rangeDays: requestedRange,
                markdown: markdown,
                generatedAt: Date(),
                daysInRange: snapshot.summary.daysInRange,
                daysWithScore: snapshot.summary.daysWithScore,
                dataCoverageTodayPct: today?.dataCoveragePct ?? 0,
                forcedRestDays: snapshot.summary.forcedRestDays.count
            )
            AIReportCache.save(newReport)
            report = newReport
        } catch {
            if let aiError = error as? AIError {
                errorMessage = aiError.errorDescription ?? aiError.localizedDescription
            } else {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func goToSettings() {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            NotificationCenter.default.post(name: .switchToSettingsTab, object: nil)
        }
    }
}

// MARK: - 轻量 Markdown 渲染（标题 / 列表 / 分隔线 / 行内加粗）

struct SimpleMarkdownView: View {
    private let accent = Color(red: 0, green: 0.83, blue: 0.67)

    private enum Block {
        case heading(Int, String)
        case bullet(String)
        case divider
        case paragraph(String)
    }

    private struct Item: Identifiable {
        let id: Int
        let block: Block
    }

    private let items: [Item]

    init(markdown: String) {
        self.items = SimpleMarkdownView.parse(markdown)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(items) { item in
                switch item.block {
                case .heading(let level, let text):
                    Text(Self.inline(text))
                        .font(level <= 1 ? .title3.weight(.bold) : (level == 2 ? .headline : .subheadline.weight(.semibold)))
                        .foregroundColor(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, item.id == 0 ? 0 : 6)
                case .bullet(let text):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(accent)
                        Text(Self.inline(text))
                            .font(.subheadline)
                            .foregroundColor(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, 2)
                case .divider:
                    Divider()
                        .padding(.vertical, 2)
                case .paragraph(let text):
                    Text(Self.inline(text))
                        .font(.subheadline)
                        .foregroundColor(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // 保持公开给测试调用（解析结果转成可断言的纯文本结构）
    struct ParsedLine: Equatable {
        let kind: String
        let level: Int
        let text: String
    }

    static func parseForTesting(_ markdown: String) -> [ParsedLine] {
        parseItems(markdown).map { item in
            switch item.block {
            case .heading(let level, let text): return ParsedLine(kind: "heading", level: level, text: text)
            case .bullet(let text): return ParsedLine(kind: "bullet", level: 0, text: text)
            case .divider: return ParsedLine(kind: "divider", level: 0, text: "")
            case .paragraph(let text): return ParsedLine(kind: "paragraph", level: 0, text: text)
            }
        }
    }

    private static func parse(_ markdown: String) -> [Item] {
        parseItems(markdown)
    }

    private static func parseItems(_ markdown: String) -> [Item] {
        var items: [Item] = []
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for rawLine in normalized.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("```") { continue }
            if line == "---" || line == "***" || line == "___" {
                items.append(Item(id: items.count, block: .divider))
                continue
            }
            if line.hasPrefix("#") {
                var level = 0
                for character in line {
                    if character == "#" { level += 1 } else { break }
                }
                let rest = String(line.dropFirst(level)).trimmingCharacters(in: .whitespaces)
                if level >= 1 && level <= 6 && !rest.isEmpty {
                    items.append(Item(id: items.count, block: .heading(level, rest)))
                    continue
                }
            }
            if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                let rest = String(line.dropFirst(1)).trimmingCharacters(in: .whitespaces)
                if !rest.isEmpty {
                    items.append(Item(id: items.count, block: .bullet(rest)))
                    continue
                }
            }
            var paragraph = line
            if paragraph.hasPrefix("> ") { paragraph = String(paragraph.dropFirst(2)) }
            items.append(Item(id: items.count, block: .paragraph(paragraph)))
        }
        return items
    }

    private static func inline(_ text: String) -> AttributedString {
        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .inlineOnlyPreservingWhitespace
        options.failurePolicy = .returnPartiallyParsedIfPossible
        if let attributed = try? AttributedString(markdown: text, options: options) {
            return attributed
        }
        return AttributedString(text)
    }
}
