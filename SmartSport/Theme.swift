import SwiftUI

// MARK: - SmartSport 统一设计系统（数据页 / 今日页 / 设置页共用）

/// 全局配色：每个指标一个主色，低饱和浅底 + 高对比主体，三个页面共用同一套色板。
enum AppTheme {
    /// 品牌主色（青绿）
    static let brand = Color(red: 0, green: 0.83, blue: 0.67)
    /// 品牌深色（用于浅底上的文字 / 图标，保证对比度）
    static let brandInk = Color(red: 0.0, green: 0.58, blue: 0.47)
    static let heart = Color(red: 0.97, green: 0.32, blue: 0.40)
    static let hrv = Color(red: 0.49, green: 0.36, blue: 0.93)
    static let oxygen = Color(red: 0.15, green: 0.55, blue: 0.97)
    static let recovery = Color(red: 0.02, green: 0.66, blue: 0.53)
    static let recoveryHigh = Color(red: 0.02, green: 0.78, blue: 0.62)
    static let recoveryGood = Color(red: 0.20, green: 0.70, blue: 0.38)
    static let recoveryFair = Color(red: 0.95, green: 0.60, blue: 0.15)
    static let recoveryLow = Color(red: 0.93, green: 0.32, blue: 0.34)
    static let sleep = Color(red: 0.32, green: 0.39, blue: 0.90)
    static let weight = Color(red: 0.90, green: 0.50, blue: 0.18)
    static let bodyFat = Color(red: 0.61, green: 0.32, blue: 0.86)
    static let cycle = Color(red: 0.93, green: 0.35, blue: 0.56)
    static let warning = Color(red: 0.95, green: 0.60, blue: 0.15)

    /// 评分 → 等级色（与数据页恢复评分柱状图同一口径）
    static func scoreColor(_ score: Int) -> Color {
        if score >= 85 { return recoveryHigh }
        if score >= 70 { return recoveryGood }
        if score >= 55 { return recoveryFair }
        return recoveryLow
    }

    /// 评分 → 等级名称
    static func scoreLabel(_ score: Int) -> String {
        if score >= 85 { return "充沛" }
        if score >= 70 { return "良好" }
        if score >= 55 { return "一般" }
        return "偏低"
    }

    /// 输入框 / 未选中选项的统一浅底
    static let fieldFill = Color(.tertiarySystemFill)
}

extension View {
    /// 统一卡片样式：白底（暗色自适应）、24pt 圆角、细描边 + 轻投影。
    func dsCard(padding: CGFloat = 18) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.05), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.05), radius: 14, x: 0, y: 6)
    }
}

/// 卡片标题左侧的彩色图标底板。
struct DSTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 34

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundColor(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: size * 0.31, style: .continuous))
    }
}

/// 右上角一团极淡的品牌色光晕，让页面有层次但不抢内容。
struct DSPageWash: View {
    var color: Color = AppTheme.brand
    var body: some View {
        GeometryReader { geo in
            Circle()
                .fill(color.opacity(0.13))
                .frame(width: 300, height: 300)
                .blur(radius: 70)
                .offset(x: geo.size.width - 170, y: -170)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// 分组标题：粗体圆角主标题 + 灰色副标题，与数据页的分区标题一致。
struct DSSectionHeader: View {
    let title: String
    var subtitle: String = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.system(size: 21, weight: .bold, design: .rounded))
                .foregroundColor(.primary)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .padding(.top, 10)
    }
}

/// 大标题页头（数据 / 今日 / 设置 三页共用同一字号与圆角字体）。
struct DSPageTitle: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundColor(.primary)
            Text(subtitle)
                .font(.footnote)
                .foregroundColor(.secondary)
        }
    }
}

/// 页头右侧的圆形按钮（刷新）。
struct DSRoundIconButton: View {
    let symbol: String
    var isBusy: Bool = false
    var tint: Color = AppTheme.brandInk
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(Color(.secondarySystemGroupedBackground))
                Circle()
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                if isBusy {
                    ProgressView()
                        .scaleEffect(0.8)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(tint)
                }
            }
            .frame(width: 42, height: 42)
            .shadow(color: Color.black.opacity(0.06), radius: 8, x: 0, y: 3)
        }
        .buttonStyle(.plain)
    }
}

/// 轻量状态胶囊（如 充沛 / 已就绪 / 未配置）。
struct DSStatusPill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundColor(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(color.opacity(0.13))
            .clipShape(Capsule())
    }
}

/// 主操作按钮：品牌色渐变 + 深色文字（保证对比度）+ 圆角 18。
struct DSPrimaryButton: View {
    let title: String
    let icon: String
    var isBusy: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isBusy {
                    ProgressView().tint(.black)
                } else {
                    Image(systemName: icon)
                }
                Text(title)
            }
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .foregroundColor(.black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(
                LinearGradient(
                    colors: [AppTheme.brand, Color(red: 0.0, green: 0.74, blue: 0.63)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: AppTheme.brand.opacity(0.28), radius: 10, x: 0, y: 4)
        }
        .buttonStyle(.plain)
    }
}
