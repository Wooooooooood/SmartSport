import SwiftUI

/// 卡片式的 AI 报告渲染：一句话结论单独高亮；其余小节各自成卡；
/// 列表项用「事实 / 推测」胶囊取代内部字段名，建议类条目自动编号。
struct AIReportContentView: View {
    let markdown: String

    private let accent = Color(red: 0, green: 0.83, blue: 0.67)
    /// 浅底上的青绿色小字需要更深一点才够对比度。
    private let factTint = Color(red: 0, green: 0.52, blue: 0.44)

    var body: some View {
        let sections = AIReportFormat.sections(from: markdown)
        VStack(alignment: .leading, spacing: 12) {
            if sections.isEmpty {
                Text("报告内容为空，请重新分析。")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                ForEach(sections) { section in
                    if section.kind == .conclusion {
                        conclusionCard(section)
                    } else {
                        sectionCard(section)
                    }
                }
            }
        }
    }

    // MARK: - 卡片

    private struct SectionStyle {
        let icon: String
        let tint: Color
    }

    private func style(for kind: AIReportSectionKind) -> SectionStyle {
        switch kind {
        case .findings: return SectionStyle(icon: "heart.text.square.fill", tint: accent)
        case .causes: return SectionStyle(icon: "lightbulb.fill", tint: .orange)
        case .advice: return SectionStyle(icon: "figure.walk", tint: .blue)
        case .gaps: return SectionStyle(icon: "questionmark.circle.fill", tint: .gray)
        case .redFlags: return SectionStyle(icon: "cross.case.fill", tint: .red)
        default: return SectionStyle(icon: "text.alignleft", tint: accent)
        }
    }

    /// 结论卡：唯一一张带品牌色渐变与描边的卡片，字号最大，让人一眼看到「今天该练还是该休息」。
    private func conclusionCard(_ section: AIReportSection) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.caption.weight(.bold))
                    .foregroundColor(accent)
                Text(section.title.isEmpty ? "一句话结论" : section.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.primary)
                Spacer(minLength: 0)
            }
            ForEach(Array(section.items.enumerated()), id: \.offset) { _, item in
                Text(inline(item.text))
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundColor(.primary)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [accent.opacity(0.16), accent.opacity(0.05)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(accent.opacity(0.28), lineWidth: 1)
        )
    }

    private func sectionCard(_ section: AIReportSection) -> some View {
        let st = style(for: section.kind)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: st.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(st.tint)
                    .frame(width: 26, height: 26)
                    .background(st.tint.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(section.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer(minLength: 0)
            }
            itemsView(section, tint: st.tint)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - 条目

    @ViewBuilder
    private func itemsView(_ section: AIReportSection, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(section.items.enumerated()), id: \.offset) { index, item in
                if item.isBullet {
                    if section.kind == .advice {
                        adviceRow(item: item, number: bulletNumber(section.items, upTo: index))
                    } else {
                        taggedRow(item: item, tint: tint)
                    }
                } else {
                    paragraph(item.text)
                }
            }
        }
    }

    private func bulletNumber(_ items: [AIReportItem], upTo index: Int) -> Int {
        items.prefix(index + 1).filter { $0.isBullet }.count
    }

    /// 带标签的条目：事实 → 青绿胶囊；推测 → 橙色胶囊；无标签 → 小圆点。
    private func taggedRow(item: AIReportItem, tint: Color) -> some View {
        HStack(alignment: .top, spacing: 8) {
            switch item.tag {
            case .fact:
                Text("事实")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(factTint)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(factTint.opacity(0.14))
                    .clipShape(Capsule())
                    .padding(.top, 1)
            case .guess:
                Text("推测")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.orange)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.15))
                    .clipShape(Capsule())
                    .padding(.top, 1)
            case .none:
                Circle()
                    .fill(tint.opacity(0.75))
                    .frame(width: 6, height: 6)
                    .padding(.top, 7)
            }
            Text(inline(item.text))
                .font(.subheadline)
                .foregroundColor(.primary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    /// 建议类条目：序号圆点 + 正文，读起来像一份可以直接照做的清单。
    private func adviceRow(item: AIReportItem, number: Int) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.blue)
                .frame(width: 22, height: 22)
                .background(Color.blue.opacity(0.13))
                .clipShape(Circle())
            Text(inline(item.text))
                .font(.subheadline)
                .foregroundColor(.primary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func paragraph(_ text: String) -> some View {
        Text(inline(text))
            .font(.subheadline)
            .foregroundColor(.primary)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 行内 Markdown

    private func inline(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
    }
}
