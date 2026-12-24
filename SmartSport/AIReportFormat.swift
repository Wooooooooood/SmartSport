import Foundation

// MARK: - AI 报告的解析与清洗（纯 Foundation，可单元测试）

/// 列表项前的可信度标签：只允许「事实」与「推测」两种；建议/就医类条目为 `.none`。
enum AIReportTag: String, Equatable {
    case fact = "事实"
    case guess = "推测"
    case none = ""
}

struct AIReportItem: Equatable {
    let tag: AIReportTag
    let text: String
    let isBullet: Bool
}

enum AIReportSectionKind: String, Equatable {
    case conclusion
    case findings
    case causes
    case advice
    case gaps
    case redFlags
    case other

    /// 用标题里的关键词映射到版式：模型只要用了这六个语义标题（带不带编号、措辞略有差异都可）就能拿到对应卡片样式。
    static func from(title: String) -> AIReportSectionKind {
        let compact = title.replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "：", with: "")
            .replacingOccurrences(of: ":", with: "")
        if compact.contains("结论") { return .conclusion }
        if compact.contains("关键发现") || compact.contains("核心发现") || compact.contains("主要发现") { return .findings }
        if compact.contains("原因") || compact.contains("关联") { return .causes }
        if compact.contains("就医") || compact.contains("进一步评估") || compact.contains("警示信号") { return .redFlags }
        if compact.contains("数据缺口") || compact.contains("不确定性") { return .gaps }
        if compact.contains("建议") || compact.contains("接下来") || compact.contains("恢复计划") { return .advice }
        return .other
    }
}

struct AIReportSection: Equatable, Identifiable {
    let id: Int
    let kind: AIReportSectionKind
    let title: String
    let items: [AIReportItem]
}

enum AIReportFormat {

    /// 把模型返回的 Markdown 拆成「小节 → 条目」，供卡片式渲染。
    /// 容错目标：模型偶尔使用 `#`/`###` 标题、`**加粗**` 独占行作标题、`1.` 编号列表、代码围栏，或把 `**` 包在标签外。
    static func sections(from markdown: String) -> [AIReportSection] {
        let normalized = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var result: [AIReportSection] = []
        var currentTitle: String? = nil
        var currentItems: [AIReportItem] = []
        var paragraphLines: [String] = []
        var inCodeBlock = false

        func flushParagraph() {
            guard !paragraphLines.isEmpty else { return }
            let joined = paragraphLines.joined(separator: "")
            paragraphLines.removeAll()
            let text = clean(joined)
            guard !text.isEmpty else { return }
            currentItems.append(AIReportItem(tag: .none, text: text, isBullet: false))
        }

        func flushSection() {
            flushParagraph()
            guard !currentItems.isEmpty else {
                currentTitle = nil
                return
            }
            let title = (currentTitle?.isEmpty == false) ? currentTitle! : "分析摘要"
            let kind: AIReportSectionKind = (currentTitle?.isEmpty == false) ? .from(title: title) : .other
            result.append(AIReportSection(id: result.count, kind: kind, title: title, items: currentItems))
            currentItems = []
            currentTitle = nil
        }

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                inCodeBlock.toggle()
                continue
            }
            if inCodeBlock { continue }
            if trimmed.isEmpty {
                flushParagraph()
                continue
            }
            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushParagraph()
                continue
            }

            if let heading = headingText(from: trimmed) {
                flushSection()
                currentTitle = heading
                continue
            }

            if let content = bulletContent(from: trimmed) {
                flushParagraph()
                let (tag, text) = extractTag(content)
                let cleaned = clean(text)
                if !cleaned.isEmpty {
                    currentItems.append(AIReportItem(tag: tag, text: cleaned, isBullet: true))
                }
                continue
            }

            paragraphLines.append(trimmed)
        }
        flushSection()
        return result
    }

    // MARK: - 行解析

    /// `## 标题` / `### 标题`，或独占一行的 `**标题**` / `**标题：**`（仅当作小节标题，不当作正文）。
    static func headingText(from line: String) -> String? {
        if line.hasPrefix("#") {
            let hashes = line.prefix(while: { $0 == "#" }).count
            guard hashes >= 1, hashes <= 4 else { return nil }
            var rest = String(line.dropFirst(hashes)).trimmingCharacters(in: .whitespaces)
            while rest.hasSuffix("#") { rest.removeLast() }
            rest = rest.trimmingCharacters(in: .whitespaces)
            let cleaned = clean(rest)
            return cleaned.isEmpty ? nil : cleaned
        }
        // 独占一行的加粗文字：**一句话结论** 或 **一句话结论：**
        if line.hasPrefix("**"), line.hasSuffix("**"), line.count > 4 {
            let inner = String(line.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespaces)
            if !inner.contains("**"), inner.count <= 32 {
                var title = inner
                if title.hasSuffix("：") || title.hasSuffix(":") { title.removeLast() }
                let cleaned = clean(title).trimmingCharacters(in: .whitespaces)
                // 纯标点/空不算标题
                if !cleaned.isEmpty { return cleaned }
            }
        }
        return nil
    }

    /// `- ` / `* ` / `• ` 无序列表，以及 `1.` / `1、` / `1)` 编号列表。
    static func bulletContent(from line: String) -> String? {
        if let first = line.first, "-*•".contains(first) {
            let rest = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
            if !rest.isEmpty { return rest }
        }
        // 编号列表：最多两位数字 + 分隔符 + 正文（正文首字符不能是数字，避免把 "12.5 小时" 误判为列表）
        var idx = line.startIndex
        var digits = 0
        while idx < line.endIndex, line[idx].isNumber, digits < 2 {
            idx = line.index(after: idx)
            digits += 1
        }
        if digits > 0, idx < line.endIndex, ".、)）".contains(line[idx]) {
            let rest = line[line.index(after: idx)...].trimmingCharacters(in: .whitespaces)
            if rest.count >= 2, let first = rest.first, !first.isNumber {
                return rest
            }
        }
        return nil
    }

    /// 提取开头的标签：支持 `【事实】` `【数据事实】` `【推测】` `[事实]`，以及标签被 `**` 包住/外面带冒号的情况。
    static func extractTag(_ raw: String) -> (AIReportTag, String) {
        var text = raw.trimmingCharacters(in: .whitespaces)
        while text.hasPrefix("**") { text = String(text.dropFirst(2)) }

        let mapping: [(String, AIReportTag)] = [
            ("【数据事实】", .fact), ("[数据事实]", .fact),
            ("【事实】", .fact), ("[事实]", .fact),
            ("【数据支持的发现】", .fact),
            ("【推测】", .guess), ("[推测]", .guess),
            ("【推断】", .guess), ("[推断]", .guess)
        ]
        for (prefix, tag) in mapping where text.hasPrefix(prefix) {
            var rest = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            if rest.hasPrefix("**") { rest = String(rest.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
            if rest.hasPrefix("：") || rest.hasPrefix(":") {
                rest = String(rest.dropFirst()).trimmingCharacters(in: .whitespaces)
            }
            return (tag, rest)
        }
        // 不是已知标签：保留原文（已去掉外层加粗标记），交给渲染器做行内 Markdown 解析
        return (.none, text)
    }

    // MARK: - 文本清洗：把泄漏的字段名翻译成自然中文

    /// JSON 字段 → 中文说法（按字段长度从长到短替换，避免短字段先命中长字段的一部分）。
    private static let fieldMap: [(String, String)] = [
        ("bodyCompositionIncluded", "是否包含身体成分"),
        ("daysWithExerciseRecorded", "有锻炼记录的天数"),
        ("averageExerciseMinutes", "日均锻炼分钟数"),
        ("totalExerciseMinutes", "总锻炼分钟数"),
        ("consecutiveActiveDays", "连续活动天数"),
        ("sleepLoadScore", "睡眠与负荷得分"),
        ("baselineScore", "基础指标得分"),
        ("averageSleepHours", "平均睡眠时长"),
        ("averageRhrBpm", "平均静息心率"),
        ("rhrBaselineBpm", "静息心率基线"),
        ("hrvBaselineMs", "HRV 基线"),
        ("sleepDebt7dHours", "7 天睡眠负债"),
        ("rhrTrendPerDay", "静息心率趋势"),
        ("dataCoveragePct", "数据完整度"),
        ("preferredExercises", "偏好运动"),
        ("forcedRestDays", "强制休息天数"),
        ("activeEnergyKcal", "活动能量"),
        ("respiratoryRate", "呼吸频率"),
        ("exerciseMinutes", "锻炼分钟数"),
        ("averageHrvMs", "平均 HRV"),
        ("averageScore", "平均评分"),
        ("lowestScoreDay", "最低评分日"),
        ("highestScoreDay", "最高评分日"),
        ("sleepHours", "睡眠时长"),
        ("trainingGoal", "训练目标"),
        ("cyclePhase", "周期阶段"),
        ("bodyFatPct", "体脂率"),
        ("snapshotDate", "快照日期"),
        ("rangeDays", "统计范围"),
        ("daysWithScore", "有评分天数"),
        ("daysInRange", "统计天数"),
        ("latestScore", "最新评分"),
        ("isForcedRest", "强制休息状态"),
        ("totalScore", "总评分"),
        ("cycleDay", "周期第几天"),
        ("hrvScore", "HRV 得分"),
        ("rhrScore", "静息心率得分"),
        ("muscleKg", "肌肉量"),
        ("boneKg", "骨盐量"),
        ("heightCm", "身高"),
        ("weightKg", "体重"),
        ("bmrKcal", "基础代谢"),
        ("hrvMs", "HRV"),
        ("rhrBpm", "静息心率"),
        ("spo2Pct", "血氧"),
        ("warnings", "提醒"),
        ("gender", "性别"),
        ("weekday", "星期"),
        ("summary", "汇总"),
        ("profile", "档案"),
        ("level", "等级")
    ]

    /// 清洗一段模型文本：布尔字段 → 中文状态，字段名 → 中文说法，顺手整理标点前后的空格。
    static func clean(_ text: String) -> String {
        var s = text
        if s.isEmpty { return s }

        // 1. isForcedRest=true / isForcedRest 为 true 之类先整段翻译
        s = replaceRegex(s, pattern: #"isForcedRest\s*(?:==|=|:|：|为|是)\s*true\b"#, template: "已触发强制休息条件", caseInsensitive: true)
        s = replaceRegex(s, pattern: #"isForcedRest\s*(?:==|=|:|：|为|是)\s*false\b"#, template: "未触发强制休息条件", caseInsensitive: true)

        // 2. 字段名 → 中文（长字段优先）
        for (field, chinese) in fieldMap.sorted(by: { $0.0.count > $1.0.count }) {
            s = s.replacingOccurrences(of: field, with: chinese)
        }

        // 3. 残留的布尔字面量："= true" / "：false" → "：是" / "：否"
        s = replaceRegex(s, pattern: #"\s*(?:==|=|:|：|为)\s*true\b"#, template: "：是", caseInsensitive: true)
        s = replaceRegex(s, pattern: #"\s*(?:==|=|:|：|为)\s*false\b"#, template: "：否", caseInsensitive: true)

        // 3.5 残留的等号（rhrTrendPerDay=1.71、训练目标=减脂）改成中文冒号
        s = replaceRegex(s, pattern: #"\s*(?:==|＝|=)\s*"#, template: "：")

        // 4. 多余空格与中文标点前的空格
        s = replaceRegex(s, pattern: #"[ \t]{2,}"#, template: " ")
        s = replaceRegex(s, pattern: #"[ \t]+([，。；、：！？])"#, template: "$1")
        // 标签与冒号相邻的中文说法去重，例如 “强制休息状态：已触发……”保留即可；此处只兜底 “：，” 这类脏组合
        s = s.replacingOccurrences(of: "：，", with: "，")
        s = s.replacingOccurrences(of: "：。", with: "。")
        return s
    }

    /// 复制给用户时的纯文本：与屏幕上看到的内容一致（去掉标签之外无额外装饰，保留 Markdown 小节）。
    static func cleanedMarkdown(_ markdown: String) -> String {
        let sections = sections(from: markdown)
        guard !sections.isEmpty else { return clean(markdown) }
        return sections.map { section in
            var lines: [String] = ["## \(section.title)"]
            for item in section.items {
                if item.isBullet {
                    switch item.tag {
                    case .fact: lines.append("- 【事实】\(item.text)")
                    case .guess: lines.append("- 【推测】\(item.text)")
                    case .none: lines.append("- \(item.text)")
                    }
                } else {
                    lines.append(item.text)
                }
            }
            return lines.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    private static func replaceRegex(_ source: String, pattern: String, template: String, caseInsensitive: Bool = false) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : []) else {
            return source
        }
        let range = NSRange(source.startIndex..., in: source)
        return regex.stringByReplacingMatches(in: source, options: [], range: range, withTemplate: template)
    }
}
