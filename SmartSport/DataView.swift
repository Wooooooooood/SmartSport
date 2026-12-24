import SwiftUI
import HealthKit
import Charts
import Foundation

struct ChartPoint: Identifiable {
    let id = UUID()
    let date: Date
    let value: Double
}

// MARK: - 配色与基础组件

// 数据页配色与基础组件统一来自 Theme.swift 的 AppTheme / DSTile / dsCard()。
private typealias DataPalette = AppTheme
private typealias IconTile = DSTile

private func formattedValue(_ value: Double, precision: Int) -> String {
    if precision <= 0 { return String(format: "%.0f", value) }
    return String(format: "%.\(precision)f", value)
}

// MARK: - 趋势卡（30 天 HRV / 静息心率、体重 / 体脂率）

private struct TrendCard: View {
    let title: String
    let subtitle: String
    let symbol: String
    let color: Color
    let points: [ChartPoint]
    let unit: String
    var precision: Int = 1
    var maxLabels: Int = 6
    /// true 时在首末两个端点上方标注数值（体重 / 体脂率用）。
    var annotateEndpoints: Bool = false
    var emptyText: String = "暂无数据"

    @State private var selected: ChartPoint?

    private static let tickFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M/d"
        return f
    }()

    private static let bubbleFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEE"
        return f
    }()

    private var sortedPoints: [ChartPoint] {
        points.sorted { $0.date < $1.date }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if sortedPoints.isEmpty {
                emptyBlock
            } else {
                hero
                chart
            }
        }
        .dsCard()
    }

    // MARK: 头部

    private var header: some View {
        HStack(spacing: 10) {
            IconTile(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundColor(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: 大数字 + 区间变化

    private var hero: some View {
        let first = sortedPoints.first
        let last = sortedPoints.last
        return HStack(alignment: .center, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(formattedValue(last?.value ?? 0, precision: precision))
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundColor(.primary)
                Text(unit)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 4)
            if let f = first, let l = last, sortedPoints.count > 1, let delta = deltaInfo(from: f, to: l) {
                VStack(alignment: .trailing, spacing: 4) {
                    HStack(spacing: 3) {
                        Image(systemName: delta.symbol)
                            .font(.system(size: 11, weight: .bold))
                        Text(delta.text)
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundColor(color)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(color.opacity(0.12))
                    .clipShape(Capsule())

                    Text("较 \(Self.tickFormatter.string(from: f.date))")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    private func deltaInfo(from first: ChartPoint, to last: ChartPoint) -> (symbol: String, text: String)? {
        let delta = last.value - first.value
        let step = pow(10.0, Double(-precision))
        if abs(delta) < step / 2 {
            return ("minus", "持平")
        }
        let sign = delta > 0 ? "+" : "−"
        let text = "\(sign)\(formattedValue(abs(delta), precision: precision)) \(unit)"
        return (delta > 0 ? "arrow.up.right" : "arrow.down.right", text)
    }

    private var emptyBlock: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(color.opacity(0.85))
                .frame(width: 46, height: 46)
                .background(color.opacity(0.12))
                .clipShape(Circle())
            Text(emptyText)
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
    }

    // MARK: 图表

    private var chart: some View {
        Chart {
            ForEach(sortedPoints) { p in
                AreaMark(
                    x: .value("日期", p.date),
                    yStart: .value("底", yDomain.lowerBound),
                    yEnd: .value(unit, p.value)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(
                    LinearGradient(
                        colors: [color.opacity(0.28), color.opacity(0.015)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                LineMark(x: .value("日期", p.date), y: .value(unit, p.value))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(color)
            }

            ForEach(sortedPoints.filter { isEndpoint($0) }) { p in
                PointMark(x: .value("日期", p.date), y: .value(unit, p.value))
                    .foregroundStyle(color)
                    .symbolSize(p.id == sortedPoints.last?.id ? 70 : 40)
                    .annotation(position: .top, alignment: labelAlignment(p), spacing: 3) {
                        // 只在最新一个点上标数值：起始点只留圆点，避免与早期波动曲线互相压住。
                        if annotateEndpoints && p.id == sortedPoints.last?.id {
                            Text(formattedValue(p.value, precision: precision))
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(color)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(color.opacity(0.13))
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                .fixedSize()
                        }
                    }
            }

            if let sel = selected {
                RuleMark(x: .value("选中", sel.date))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Color.primary.opacity(0.22))
                    .annotation(
                        position: .top,
                        spacing: 4,
                        overflowResolution: .init(x: .fit, y: .disabled)
                    ) {
                        bubble(for: sel)
                    }
                PointMark(x: .value("选中", sel.date), y: .value("值", sel.value))
                    .foregroundStyle(color)
                    .symbolSize(120)
                PointMark(x: .value("选中", sel.date), y: .value("值", sel.value))
                    .foregroundStyle(Color(.secondarySystemGroupedBackground))
                    .symbolSize(40)
            }
        }
        .chartXScale(domain: xDomain)
        .chartYScale(domain: yDomain)
        .chartXAxis {
            AxisMarks(values: xTicks) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 4]))
                    .foregroundStyle(Color.primary.opacity(0.10))
                AxisValueLabel {
                    if let d = value.as(Date.self) {
                        Text(Self.tickFormatter.string(from: d))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .chartYAxis(.hidden)
        .frame(height: 168)
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle()
                    .fill(Color.clear)
                    .contentShape(Rectangle())
                    .simultaneousGesture(
                        SpatialTapGesture()
                            .onEnded { v in
                                let x = v.location.x - geo[proxy.plotAreaFrame].origin.x
                                guard let date: Date = proxy.value(atX: x) else { return }
                                guard let hit = sortedPoints.min(by: {
                                    abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
                                }) else { return }
                                selected = hit
                                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                                    if selected?.id == hit.id { selected = nil }
                                }
                            }
                    )
            }
        }
    }

    private func bubble(for p: ChartPoint) -> some View {
        HStack(spacing: 5) {
            Text(Self.bubbleFormatter.string(from: p.date))
                .foregroundColor(.secondary)
            Text("\(formattedValue(p.value, precision: precision)) \(unit)")
                .foregroundColor(color)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.12), radius: 5, x: 0, y: 2)
        .fixedSize()
    }

    private func isEndpoint(_ p: ChartPoint) -> Bool {
        guard let f = sortedPoints.first, let l = sortedPoints.last else { return false }
        return p.id == f.id || p.id == l.id
    }

    private func labelAlignment(_ p: ChartPoint) -> Alignment {
        guard sortedPoints.count > 1 else { return .center }
        if p.id == sortedPoints.last?.id { return .trailing }
        return .leading
    }

    /// 左 0.8 天、右 1.6 天留白，避免端点标注和气泡贴边被裁。
    private var xDomain: ClosedRange<Date> {
        let cal = Calendar.current
        let first = cal.startOfDay(for: sortedPoints.first?.date ?? Date())
        let last = cal.startOfDay(for: sortedPoints.last?.date ?? Date())
        let lower = cal.date(byAdding: .hour, value: -19, to: first) ?? first
        let upper = cal.date(byAdding: .hour, value: 38, to: last) ?? last
        return lower...upper
    }

    /// 从最后一天向前等距取刻度，并丢掉离左右边缘太近、会被截断的刻度。
    private var xTicks: [Date] {
        let cal = Calendar.current
        let days = sortedPoints.map { cal.startOfDay(for: $0.date) }
        guard let first = days.first, let last = days.last else { return [] }
        let totalDays = (cal.dateComponents([.day], from: first, to: last).day ?? 0) + 1
        guard totalDays > 1 else { return [first] }
        let step = max(1, Int(ceil(Double(totalDays - 1) / Double(max(1, maxLabels - 1)))))
        let domain = xDomain
        let span = domain.upperBound.timeIntervalSince(domain.lowerBound)
        guard span > 0 else { return [] }
        var ticks: [Date] = []
        var d = last
        while d >= first {
            let position = d.timeIntervalSince(domain.lowerBound) / span
            if position >= 0.08 && position <= 0.90 {
                ticks.append(d)
            }
            guard let prev = cal.date(byAdding: .day, value: -step, to: d) else { break }
            d = prev
        }
        if ticks.isEmpty { ticks = [first] }
        return ticks.reversed()
    }

    private var yDomain: ClosedRange<Double> {
        let values = sortedPoints.map { $0.value }
        guard let minV = values.min(), let maxV = values.max() else { return 0...1 }
        let delta = maxV - minV
        let pad = annotateEndpoints ? max(delta * 0.45, 1.6) : max(delta * 0.30, 1.0)
        return (minV - pad)...(maxV + pad)
    }
}

// MARK: - 7 天柱状卡（恢复评分 / 睡眠时长）

private struct DayBar: Identifiable {
    let id: String
    let value: Double
}

private struct WeeklyBarCard: View {
    let title: String
    let subtitle: String
    let symbol: String
    let color: Color
    let points: [ChartPoint]
    let unit: String
    let precision: Int
    let yUpper: Double
    var colorForValue: ((Double) -> Color)?
    var target: Double?
    var footnote: String?
    var legend: [(String, Color)] = []
    let emptyText: String

    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "EEE"
        return f
    }()

    private var sorted: [ChartPoint] {
        points.sorted { $0.date < $1.date }
    }

    private var items: [DayBar] {
        sorted.map { p in
            let label = Calendar.current.isDateInToday(p.date) ? "今天" : Self.weekdayFormatter.string(from: p.date)
            return DayBar(id: label, value: p.value)
        }
    }

    private var average: Double? {
        let vals = sorted.map { $0.value }
        guard !vals.isEmpty else { return nil }
        return vals.reduce(0, +) / Double(vals.count)
    }

    private func barColor(_ v: Double) -> Color {
        colorForValue?(v) ?? color
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerRow
            if sorted.isEmpty {
                emptyBlock
            } else {
                chart
                if let footnote {
                    Text(footnote)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                if !legend.isEmpty {
                    HStack(spacing: 10) {
                        ForEach(Array(legend.enumerated()), id: \.offset) { _, item in
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(item.1)
                                    .frame(width: 6, height: 6)
                                Text(item.0)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .dsCard()
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 10) {
            IconTile(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundColor(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 0)
            if let avg = average {
                VStack(alignment: .trailing, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(formattedValue(avg, precision: precision))
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundColor(.primary)
                        Text(unit)
                            .font(.caption.weight(.medium))
                            .foregroundColor(.secondary)
                    }
                    Text("7 天均值")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    private var emptyBlock: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(color.opacity(0.85))
                .frame(width: 46, height: 46)
                .background(color.opacity(0.12))
                .clipShape(Circle())
            Text(emptyText)
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
    }

    private var chart: some View {
        let labels = items.map { $0.id }
        return Chart {
            ForEach(items) { item in
                BarMark(
                    x: .value("日期", item.id),
                    y: .value(unit, item.value),
                    width: .ratio(0.42)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [barColor(item.value).opacity(0.95), barColor(item.value).opacity(0.55)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .cornerRadius(6)
                .annotation(position: .top, spacing: 4) {
                    Text(formattedValue(item.value, precision: precision))
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(barColor(item.value))
                        .padding(.horizontal, target == nil ? 0 : 4)
                        .padding(.vertical, target == nil ? 0 : 2)
                        .background {
                            if target != nil {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Color(.secondarySystemGroupedBackground))
                            }
                        }
                        .fixedSize()
                }
            }
            if let target {
                RuleMark(y: .value("目标", target))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Color.primary.opacity(0.30))
            }
        }
        .chartYScale(domain: 0...yUpper)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: labels) { value in
                AxisValueLabel {
                    if let label = value.as(String.self) {
                        Text(label)
                            .font(.caption2.weight(label == "今天" ? .bold : .regular))
                            .foregroundColor(label == "今天" ? color : .secondary)
                    }
                }
            }
        }
        .frame(height: 172)
    }
}

// MARK: - 今日指标卡（心率 / HRV / 血氧 分段切换）

private enum TodayMetric: String, CaseIterable, Identifiable {
    case heartRate = "心率"
    case hrv = "HRV"
    case oxygen = "血氧"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .heartRate: return "heart.fill"
        case .hrv: return "waveform.path.ecg"
        case .oxygen: return "lungs.fill"
        }
    }

    var color: Color {
        switch self {
        case .heartRate: return DataPalette.heart
        case .hrv: return DataPalette.hrv
        case .oxygen: return DataPalette.oxygen
        }
    }

    var unit: String {
        switch self {
        case .heartRate: return "bpm"
        case .hrv: return "ms"
        case .oxygen: return "%"
        }
    }

    var precision: Int {
        switch self {
        case .heartRate: return 0
        case .hrv: return 1
        case .oxygen: return 0
        }
    }

    var emptyText: String {
        switch self {
        case .heartRate: return "今日暂无心率数据\n佩戴 Apple Watch 后会自动记录"
        case .hrv: return "今日暂无 HRV 数据\n夜间佩戴手表睡眠后会有记录"
        case .oxygen: return "今日暂无血氧数据\n夜间佩戴手表睡眠后会有记录"
        }
    }
}

private struct TodayMetricCard: View {
    let heartRate: [ChartPoint]
    let hrv: [ChartPoint]
    let oxygen: [ChartPoint]

    @State private var metric: TodayMetric = .heartRate
    @State private var selected: ChartPoint?

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private var points: [ChartPoint] {
        switch metric {
        case .heartRate: return heartRate.sorted { $0.date < $1.date }
        case .hrv: return hrv.sorted { $0.date < $1.date }
        case .oxygen: return oxygen.sorted { $0.date < $1.date }
        }
    }

    private var averageValue: Double {
        let vals = points.map { $0.value }
        guard !vals.isEmpty else { return 0 }
        return vals.reduce(0, +) / Double(vals.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                IconTile(symbol: metric.symbol, color: metric.color)
                Text("今日指标")
                    .font(.headline)
                    .foregroundColor(.primary)
                Spacer(minLength: 0)
                Text("24 小时")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            segmentedControl

            if points.isEmpty {
                emptyState
            } else {
                hero
                statsRow
                chart
            }
        }
        .dsCard()
    }

    // MARK: 分段选择

    private var segmentedControl: some View {
        HStack(spacing: 4) {
            ForEach(TodayMetric.allCases) { m in
                Button {
                    guard metric != m else { return }
                    metric = m
                    selected = nil
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: m.symbol)
                            .font(.caption.weight(.semibold))
                        Text(m.rawValue)
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundColor(metric == m ? m.color : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if metric == m {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(Color(.secondarySystemGroupedBackground))
                                .shadow(color: Color.black.opacity(0.08), radius: 4, x: 0, y: 1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("查看今日\(m.rawValue)")
                .accessibilityAddTraits(metric == m ? [.isSelected] : [])
            }
        }
        .padding(4)
        .background(Color.primary.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    // MARK: 大数字

    private var hero: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(formattedValue(points.last?.value ?? 0, precision: metric.precision))
                .font(.system(size: 38, weight: .bold, design: .rounded))
                .foregroundColor(.primary)
            Text(metric.unit)
                .font(.subheadline.weight(.medium))
                .foregroundColor(.secondary)
            Spacer(minLength: 4)
            if let latest = points.last {
                Text("最近一次 \(Self.timeFormatter.string(from: latest.date))")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.05))
                    .clipShape(Capsule())
            }
        }
    }

    // MARK: 平均 / 最高 / 最低

    private var statsRow: some View {
        let values = points.map { $0.value }
        let mx = values.max() ?? 0
        let mn = values.min() ?? 0
        return HStack(spacing: 0) {
            statCell(title: "平均", value: averageValue)
            statDivider
            statCell(title: "最高", value: mx)
            statDivider
            statCell(title: "最低", value: mn)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 14)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var statDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(width: 1, height: 26)
    }

    private func statCell(title: String, value: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundColor(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(formattedValue(value, precision: metric.precision))
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
                Text(metric.unit)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 2)
    }

    // MARK: 空态

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: metric.symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundColor(metric.color.opacity(0.85))
                .frame(width: 52, height: 52)
                .background(metric.color.opacity(0.12))
                .clipShape(Circle())
            Text(metric.emptyText)
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
    }

    // MARK: 24 小时图表

    private var chart: some View {
        Chart {
            if metric == .heartRate {
                ForEach(points) { p in
                    AreaMark(
                        x: .value("时间", p.date),
                        yStart: .value("下限", yDomain.lowerBound),
                        yEnd: .value(metric.unit, p.value)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [metric.color.opacity(0.30), metric.color.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    LineMark(x: .value("时间", p.date), y: .value(metric.unit, p.value))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(metric.color)
                }
            } else {
                RuleMark(y: .value("平均", averageValue))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 5]))
                    .foregroundStyle(metric.color.opacity(0.45))
                ForEach(points) { p in
                    PointMark(x: .value("时间", p.date), y: .value(metric.unit, p.value))
                        .foregroundStyle(metric.color)
                        .symbolSize(46)
                }
            }

            if let sel = selected {
                RuleMark(x: .value("选中", sel.date))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Color.primary.opacity(0.22))
                    .annotation(
                        position: .top,
                        spacing: 4,
                        overflowResolution: .init(x: .fit, y: .disabled)
                    ) {
                        bubble(for: sel)
                    }
                PointMark(x: .value("选中", sel.date), y: .value("值", sel.value))
                    .foregroundStyle(metric.color)
                    .symbolSize(110)
                PointMark(x: .value("选中", sel.date), y: .value("值", sel.value))
                    .foregroundStyle(Color(.secondarySystemGroupedBackground))
                    .symbolSize(36)
            }
        }
        .chartXScale(domain: xDomain)
        .chartYScale(domain: yDomain)
        .chartXAxis {
            AxisMarks(values: xTicks) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 4]))
                    .foregroundStyle(Color.primary.opacity(0.10))
                AxisValueLabel {
                    if let d = value.as(Date.self) {
                        Text(tickLabel(d))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .chartYAxis(.hidden)
        .frame(height: 168)
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle()
                    .fill(Color.clear)
                    .contentShape(Rectangle())
                    .simultaneousGesture(
                        SpatialTapGesture()
                            .onEnded { v in
                                let x = v.location.x - geo[proxy.plotAreaFrame].origin.x
                                guard let date: Date = proxy.value(atX: x) else { return }
                                guard let hit = points.min(by: {
                                    abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
                                }) else { return }
                                selected = hit
                                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                                    if selected?.id == hit.id { selected = nil }
                                }
                            }
                    )
            }
        }
    }

    private func bubble(for p: ChartPoint) -> some View {
        HStack(spacing: 5) {
            Text(Self.timeFormatter.string(from: p.date))
                .foregroundColor(.secondary)
            Text("\(formattedValue(p.value, precision: metric.precision)) \(metric.unit)")
                .foregroundColor(metric.color)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.12), radius: 5, x: 0, y: 2)
        .fixedSize()
    }

    /// 左右各留 1 小时，让 0 时 / 24 时刻度完整显示。
    private var xDomain: ClosedRange<Date> {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? start
        let lower = cal.date(byAdding: .hour, value: -1, to: start) ?? start
        let upper = cal.date(byAdding: .hour, value: 3, to: end) ?? end
        return lower...upper
    }

    private var xTicks: [Date] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        return [0, 6, 12, 18, 24].compactMap { cal.date(byAdding: .hour, value: $0, to: start) }
    }

    private func tickLabel(_ d: Date) -> String {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let h = cal.dateComponents([.hour], from: start, to: d).hour ?? 0
        return "\(h)时"
    }

    private var yDomain: ClosedRange<Double> {
        let values = points.map { $0.value }
        guard let minV = values.min(), let maxV = values.max() else { return 0...1 }
        let span = maxV - minV
        let pad: Double
        switch metric {
        case .heartRate: pad = max(span * 0.18, 8)
        case .hrv: pad = max(span * 0.22, 5)
        case .oxygen: pad = max(span * 0.35, 1.0)
        }
        return (minV - pad)...(maxV + pad)
    }
}

// MARK: - 数据页

struct DataView: View {
    @AppStorage("userGender") private var gender = "male"

    @State private var loaded = false
    @State private var isRefreshing = false
    @State private var authDenied = false
    @State private var lastUpdated: Date?
    // 今日 24 小时数据
    @State private var todayHeartRate: [ChartPoint] = []
    @State private var todayHRV: [ChartPoint] = []
    @State private var todayOxygen: [ChartPoint] = []
    // 趋势数据
    @State private var scoreTrend: [ChartPoint] = []
    @State private var sleepTrend: [ChartPoint] = []
    @State private var hrvTrend: [ChartPoint] = []
    @State private var rhrTrend: [ChartPoint] = []
    @State private var weightTrend: [ChartPoint] = []
    @State private var bodyFatTrend: [ChartPoint] = []

    private static let updatedFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()
            backgroundWash

            if !loaded {
                loadingView
            } else {
                scrollContent
            }
        }
        .onAppear {
            if !loaded { loadData() }
        }
    }

    // MARK: - 背景与头部

    /// 右上角一团极淡的品牌色光晕，让页面有层次但不抢内容。
    private var backgroundWash: some View {
        GeometryReader { geo in
            Circle()
                .fill(DataPalette.brand.opacity(0.13))
                .frame(width: 300, height: 300)
                .blur(radius: 70)
                .offset(x: geo.size.width - 170, y: -170)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("数据")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundColor(.primary)
                Text(subtitleText)
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 8)
            Button(action: refresh) {
                ZStack {
                    Circle()
                        .fill(Color(.secondarySystemGroupedBackground))
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                    if isRefreshing {
                        ProgressView()
                            .scaleEffect(0.8)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(DataPalette.brandInk)
                    }
                }
                .frame(width: 42, height: 42)
                .shadow(color: Color.black.opacity(0.06), radius: 8, x: 0, y: 3)
            }
            .buttonStyle(.plain)
            .disabled(isRefreshing)
            .accessibilityLabel("刷新数据")
        }
        .padding(.top, 6)
        .padding(.bottom, 2)
    }

    private var subtitleText: String {
        if !loaded || isRefreshing { return "正在同步健康数据…" }
        if let t = lastUpdated {
            return "更新于 \(Self.updatedFormatter.string(from: t)) · 轻点图表看详情"
        }
        return "轻点图表看详情"
    }

    private func sectionHeader(_ title: String, _ subtitle: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.system(size: 21, weight: .bold, design: .rounded))
                .foregroundColor(.primary)
            Text(subtitle)
                .font(.footnote)
                .foregroundColor(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .padding(.top, 10)
    }

    private var loadingView: some View {
        VStack(spacing: 0) {
            header
            Spacer()
            VStack(spacing: 14) {
                ProgressView()
                    .scaleEffect(1.3)
                Text("正在读取健康数据…")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: - 内容

    private var scrollContent: some View {
        ScrollView {
            VStack(spacing: 14) {
                header

                if authDenied {
                    permissionBanner
                }

                sectionHeader("今日", "24 小时")
                TodayMetricCard(heartRate: todayHeartRate, hrv: todayHRV, oxygen: todayOxygen)

                sectionHeader("近 7 天", "恢复与睡眠")
                WeeklyBarCard(
                    title: "恢复评分",
                    subtitle: "近 7 天 · 每日恢复状态",
                    symbol: "bolt.heart.fill",
                    color: DataPalette.recovery,
                    points: scoreTrend,
                    unit: "分",
                    precision: 0,
                    yUpper: 112,
                    colorForValue: { scoreColor($0) },
                    legend: [
                        ("充沛 ≥85", DataPalette.recoveryHigh),
                        ("良好 70+", DataPalette.recoveryGood),
                        ("一般 55+", DataPalette.recoveryFair),
                        ("偏低 <55", DataPalette.recoveryLow)
                    ],
                    emptyText: "近 7 天暂无恢复评分\n佩戴手表并授权健康数据后会自动生成"
                )
                WeeklyBarCard(
                    title: "睡眠时长",
                    subtitle: "近 7 天 · 每晚睡眠",
                    symbol: "moon.stars.fill",
                    color: DataPalette.sleep,
                    points: sleepTrend,
                    unit: "小时",
                    precision: 1,
                    yUpper: sleepYUpper,
                    target: 8.0,
                    footnote: "虚线为 8 小时推荐睡眠时长",
                    emptyText: "近 7 天暂无睡眠记录\n夜间佩戴手表睡眠后会有记录"
                )

                sectionHeader("近 30 天", "HRV 与静息心率")
                TrendCard(
                    title: "HRV（心率变异性）",
                    subtitle: hrvSubtitle,
                    symbol: "waveform.path.ecg",
                    color: DataPalette.hrv,
                    points: hrvTrend,
                    unit: "ms",
                    precision: 1,
                    emptyText: "近 30 天暂无 HRV 数据\n夜间佩戴手表睡眠后会有记录"
                )
                TrendCard(
                    title: "静息心率",
                    subtitle: rhrSubtitle,
                    symbol: "heart.fill",
                    color: DataPalette.heart,
                    points: rhrTrend,
                    unit: "bpm",
                    precision: 0,
                    emptyText: "近 30 天暂无静息心率数据\n佩戴 Apple Watch 后会自动记录"
                )

                sectionHeader("身体成分", "体重与体脂率")
                TrendCard(
                    title: "体重",
                    subtitle: weightSubtitle,
                    symbol: "scalemass.fill",
                    color: DataPalette.weight,
                    points: weightTrend,
                    unit: "kg",
                    precision: 1,
                    annotateEndpoints: true,
                    emptyText: "暂无体重记录\n在「设置」页填写身体数据后保存"
                )
                TrendCard(
                    title: "体脂率",
                    subtitle: bodyFatSubtitle,
                    symbol: "percent",
                    color: DataPalette.bodyFat,
                    points: bodyFatTrend,
                    unit: "%",
                    precision: 1,
                    annotateEndpoints: true,
                    emptyText: "暂无体脂率记录\n在「设置」页填写身体数据后保存"
                )
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
    }

    private var permissionBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.subheadline)
                .foregroundColor(DataPalette.recoveryFair)
            VStack(alignment: .leading, spacing: 3) {
                Text("无法读取健康数据")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.primary)
                Text("请到「设置 → 健康 → 数据访问与设备」允许本 App 读取；体重、体脂也可以在「设置」页手动填写。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - 动态副标题

    private var hrvSubtitle: String {
        guard let avg = average(hrvTrend) else { return "近 30 天 · 夜间测量的平均值" }
        return "近 30 天 · 均值 \(formattedValue(avg, precision: 1)) ms"
    }

    private var rhrSubtitle: String {
        guard let avg = average(rhrTrend) else { return "近 30 天 · 每日静息心率" }
        return "近 30 天 · 均值 \(formattedValue(avg, precision: 0)) bpm"
    }

    private var weightSubtitle: String {
        guard let first = weightTrend.first, let last = weightTrend.last, weightTrend.count > 1 else {
            return "全部记录"
        }
        return "全部记录 · \(shortDate(first.date)) 至 \(shortDate(last.date))"
    }

    private var bodyFatSubtitle: String {
        guard let first = bodyFatTrend.first, let last = bodyFatTrend.last, bodyFatTrend.count > 1 else {
            return "全部记录"
        }
        return "全部记录 · \(shortDate(first.date)) 至 \(shortDate(last.date))"
    }

    private func average(_ pts: [ChartPoint]) -> Double? {
        guard !pts.isEmpty else { return nil }
        return pts.reduce(0) { $0 + $1.value } / Double(pts.count)
    }

    private func shortDate(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        if Calendar.current.isDate(d, equalTo: Date(), toGranularity: .year) {
            f.dateFormat = "M/d"
        } else {
            f.dateFormat = "yyyy/M/d"
        }
        return f.string(from: d)
    }

    private var sleepYUpper: Double {
        let mx = sleepTrend.map { $0.value }.max() ?? 8
        return max(12.0, ceil(mx) + 2.5)
    }

    private func scoreColor(_ score: Double) -> Color {
        if score >= 85 { return DataPalette.recoveryHigh }
        if score >= 70 { return DataPalette.recoveryGood }
        if score >= 55 { return DataPalette.recoveryFair }
        return DataPalette.recoveryLow
    }

    // MARK: - 手动刷新

    private func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        loadData()
    }

    // MARK: - 工具

    /// 同一天只保留最后一条记录；日期统一对齐到当天0点，保证点在刻度正中间
    private func dedupeByDay(_ points: [ChartPoint]) -> [ChartPoint] {
        let cal = Calendar.current
        var byDay: [Date: ChartPoint] = [:]
        for p in points {
            let day = cal.startOfDay(for: p.date)
            byDay[day] = ChartPoint(date: day, value: p.value)
        }
        return byDay.values.sorted { $0.date < $1.date }
    }

    // MARK: - 数据加载

    private func loadData() {
        let isFemale = (gender == "female")

        HealthKitManager.shared.requestAuthorization(isFemale: isFemale) { ok in
            guard ok else {
                DispatchQueue.main.async {
                    self.loaded = true
                    self.isRefreshing = false
                    self.authDenied = true
                    self.lastUpdated = Date()
                }
                return
            }

            let group = DispatchGroup()
            var hrv: [Date: Double] = [:]
            var rhr: [Date: Double] = [:]
            var sleep: [Date: Double] = [:]
            var oxygen: [Date: Double] = [:]
            var respiratory: [Date: Double] = [:]
            var energy: [Date: Double] = [:]
            var menstrual: Set<Date> = []
            var todayHR: [(Date, Double)] = []
            var todayHRVRaw: [(Date, Double)] = []
            var todayO2: [(Date, Double)] = []

            // 今日 24 小时逐条数据
            group.enter()
            HealthKitManager.shared.fetchTodayHeartRate { r in todayHR = r; group.leave() }
            group.enter()
            HealthKitManager.shared.fetchTodayHRVSamples { r in todayHRVRaw = r; group.leave() }
            group.enter()
            HealthKitManager.shared.fetchTodayOxygenSamples { r in todayO2 = r; group.leave() }
            // 历史趋势数据
            group.enter()
            HealthKitManager.shared.fetchHRVHistory(days: 30) { r in hrv = r; group.leave() }
            group.enter()
            HealthKitManager.shared.fetchRestingHRHistory(days: 30) { r in rhr = r; group.leave() }
            group.enter()
            HealthKitManager.shared.fetchSleepHistory(days: 10) { r in sleep = r; group.leave() }
            group.enter()
            HealthKitManager.shared.fetchOxygenHistory(days: 10) { r in oxygen = r; group.leave() }
            group.enter()
            HealthKitManager.shared.fetchRespiratoryHistory(days: 10) { r in respiratory = r; group.leave() }
            group.enter()
            HealthKitManager.shared.fetchEnergyHistory(days: 14) { r in energy = r; group.leave() }
            if isFemale {
                group.enter()
                HealthKitManager.shared.fetchMenstrualDays(days: 180) { r in menstrual = r; group.leave() }
            }

            group.notify(queue: .main) {
                let cal = Calendar.current
                let today = cal.startOfDay(for: Date())
                let profile = UserProfile()
                let engine = RecoveryEngine()

                // 今日 24 小时
                self.todayHeartRate = todayHR.map { ChartPoint(date: $0.0, value: $0.1) }
                self.todayHRV = todayHRVRaw.map { ChartPoint(date: $0.0, value: $0.1) }
                self.todayOxygen = todayO2.map { ChartPoint(date: $0.0, value: $0.1) }

                // 近7天评分回放
                var scores: [ChartPoint] = []
                for offset in (0..<7).reversed() {
                    guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { continue }
                    let h = hrv.filter { $0.key <= day }
                    let r = rhr.filter { $0.key <= day }
                    let s = sleep.filter { $0.key <= day }
                    let o = oxygen.filter { $0.key <= day }
                    let rr = respiratory.filter { $0.key <= day }
                    let e = energy.filter { $0.key <= day }
                    let m = menstrual.filter { $0 <= day }
                    guard h[day] != nil || r[day] != nil else { continue }
                    let result = engine.evaluate(
                        hrvHistory: h, rhrHistory: r, sleepHistory: s,
                        oxygenHistory: o, respiratoryHistory: rr,
                        energyHistory: e, menstrualDays: Set(m),
                        todayCalories: e[day] ?? 0,
                        todayExerciseMinutes: 0,
                        profile: profile,
                        asOf: day
                    )
                    scores.append(ChartPoint(date: day, value: Double(result.totalScore)))
                }
                self.scoreTrend = scores

                let weekAgo = cal.date(byAdding: .day, value: -6, to: today)!
                let monthAgo = cal.date(byAdding: .day, value: -29, to: today)!

                self.sleepTrend = sleep.filter { $0.key >= weekAgo }
                    .map { ChartPoint(date: $0.key, value: min($0.value, 16)) }
                    .sorted { $0.date < $1.date }
                self.hrvTrend = hrv.filter { $0.key >= monthAgo }
                    .map { ChartPoint(date: $0.key, value: $0.value) }
                    .sorted { $0.date < $1.date }
                self.rhrTrend = rhr.filter { $0.key >= monthAgo }
                    .map { ChartPoint(date: $0.key, value: $0.value) }
                    .sorted { $0.date < $1.date }

                // 体重 / 体脂：过滤掉日期损坏的记录，同一天去重，日期对齐当天0点
                let lowerBound = cal.date(from: DateComponents(year: 2024, month: 1, day: 1))!
                let upperBound = cal.date(byAdding: .day, value: 1, to: today)!
                let validHistory = UserProfile.history.filter { record in
                    record.date >= lowerBound && record.date <= upperBound
                }

                let weightPoints = validHistory.filter { $0.weight > 0 }
                    .map { ChartPoint(date: $0.date, value: $0.weight) }
                let fatPoints = validHistory.filter { $0.bodyFat > 0 }
                    .map { ChartPoint(date: $0.date, value: $0.bodyFat) }
                self.weightTrend = self.dedupeByDay(weightPoints)
                self.bodyFatTrend = self.dedupeByDay(fatPoints)

                self.authDenied = false
                self.loaded = true
                self.isRefreshing = false
                self.lastUpdated = Date()
            }
        }
    }
}
