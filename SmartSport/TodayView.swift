import SwiftUI

struct TodayView: View {

    @State private var result: RecoveryResult?
    @State private var loadFailed = false
    @State private var showQuickUpdate = false
    @State private var showAIAnalysis = false
    @State private var showAIConfigAlert = false
    @State private var lastUpdated: Date?
    @AppStorage("userGender") private var gender = "male"
    /// 个性化配置总开关：关闭时今日页不出现 AI 分析入口。
    @AppStorage("aiPersonalizationEnabled") private var personalizationEnabled = false

    private var isFemale: Bool { gender == "female" }
    private var profile: UserProfile { UserProfile() }

    private static let updatedFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()
            DSPageWash()

            if let result = result {
                mainContent(result)
            } else if loadFailed {
                failureContent
            } else {
                loadingContent
            }
        }
        .onAppear {
            if result == nil { loadData() }
        }
        .sheet(isPresented: $showQuickUpdate, onDismiss: {
            refresh()
        }) {
            QuickUpdateSheet()
        }
        .alert("AI 接口尚未就绪", isPresented: $showAIConfigAlert) {
            Button("去设置") {
                NotificationCenter.default.post(name: .switchToSettingsTab, object: nil)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("请先在「设置 → 个性化配置」打开开关，再填写接口地址、模型名与 API Key，并通过联通测试。")
        }
    }

    private func refresh() {
        result = nil
        loadFailed = false
        loadData()
    }

    // MARK: - 页头与加载状态

    private var headerSubtitle: String {
        if loadFailed { return "恢复报告 · 读取失败" }
        guard result != nil else { return "正在读取健康数据…" }
        if let t = lastUpdated { return "恢复报告 · 更新于 \(Self.updatedFormatter.string(from: t))" }
        return "恢复报告"
    }

    private var header: some View {
        HStack(alignment: .center) {
            DSPageTitle(title: "今日", subtitle: headerSubtitle)
            Spacer(minLength: 8)
            DSRoundIconButton(symbol: "arrow.clockwise", action: refresh)
                .disabled(result == nil && !loadFailed)
                .opacity(result == nil && !loadFailed ? 0.5 : 1)
                .accessibilityLabel("刷新数据")
        }
        .padding(.top, 6)
        .padding(.bottom, 2)
    }

    private var loadingContent: some View {
        VStack(spacing: 0) {
            header
            Spacer()
            VStack(spacing: 14) {
                ProgressView()
                    .scaleEffect(1.3)
                    .tint(AppTheme.brandInk)
                Text("正在读取健康数据…")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var failureContent: some View {
        VStack(spacing: 0) {
            header
            Spacer()
            VStack(spacing: 14) {
                DSTile(symbol: "heart.slash.fill", color: AppTheme.warning, size: 56)
                Text("健康数据读取失败")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                Text("请检查是否已允许本 App 访问健康数据\n（设置 → 健康 → 数据访问与设备）")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                DSPrimaryButton(title: "重新加载", icon: "arrow.clockwise", action: refresh)
                    .frame(maxWidth: 220)
                    .padding(.top, 6)
            }
            .frame(maxWidth: .infinity)
            .dsCard(padding: 24)
            Spacer()
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: - 主内容

    private func mainContent(_ r: RecoveryResult) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                header

                if profile.needsWeeklyUpdate {
                    profileBanner
                }

                heroCard(r)

                if let cycle = r.cycleInfo {
                    cycleCard(cycle)
                }

                DSSectionHeader(title: "今日消耗", subtitle: "活动消耗与目标")
                activityCard(r)

                DSSectionHeader(title: "评分明细", subtitle: "得分构成与今日指标")
                detailCard(r)

                if !r.warnings.isEmpty {
                    warningsCard(r)
                }

                if personalizationEnabled {
                    aiAnalysisCard()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .refreshable {
            refresh()
        }
    }

    // MARK: - 身体数据更新提醒

    private var profileBanner: some View {
        Button(action: { showQuickUpdate = true }) {
            HStack(spacing: 12) {
                DSTile(symbol: "figure.stand", color: AppTheme.warning)
                VStack(alignment: .leading, spacing: 3) {
                    Text(profile.lastUpdated == nil ? "还没有身体数据" : "身体数据已 \(profile.daysSinceUpdate) 天未更新")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.primary)
                    Text(profile.lastUpdated == nil ? "点这里填写，评分与热量目标才能算准" : "点这里 30 秒快速更新本周数据")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
            }
            .dsCard(padding: 14)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 恢复评分总览

    private func heroCard(_ r: RecoveryResult) -> some View {
        let color = AppTheme.scoreColor(r.totalScore)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                DSTile(symbol: "bolt.heart.fill", color: color)
                VStack(alignment: .leading, spacing: 2) {
                    Text("恢复评分")
                        .font(.headline)
                    Text("综合 HRV、静息心率、睡眠与负荷")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 6)
                DSStatusPill(text: AppTheme.scoreLabel(r.totalScore), color: color)
            }

            HStack(alignment: .center, spacing: 18) {
                ZStack {
                    Circle()
                        .stroke(color.opacity(0.13), lineWidth: 14)
                    Circle()
                        .trim(from: 0, to: max(0, min(1, Double(r.totalScore) / 100)))
                        .stroke(
                            AngularGradient(colors: [color.opacity(0.5), color], center: .center),
                            style: StrokeStyle(lineWidth: 14, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("\(r.totalScore)")
                            .font(.system(size: 54, weight: .bold, design: .rounded))
                            .foregroundColor(.primary)
                        Text("满分 100")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                .frame(width: 150, height: 150)

                VStack(alignment: .leading, spacing: 9) {
                    Text(adviceTitle(r))
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .foregroundColor(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    miniFact(icon: "chart.bar.fill", color: AppTheme.sleep, text: "数据完整度 \(r.dataCoverage)%")
                    miniFact(icon: "figure.run", color: AppTheme.recovery, text: "连续运动 \(r.consecutiveDays) 天")
                    if r.isForcedRest {
                        miniFact(icon: "pause.circle.fill", color: AppTheme.recoveryLow, text: "已触发强制休息")
                    }
                }
                Spacer(minLength: 0)
            }

            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "text.bubble.fill")
                    .font(.footnote)
                    .foregroundColor(color)
                    .padding(.top, 2)
                Text(r.recommendation)
                    .font(.subheadline)
                    .foregroundColor(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(0.10))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .dsCard()
    }

    private func miniFact(icon: String, color: Color, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 14)
            Text(text)
                .font(.footnote.weight(.medium))
                .foregroundColor(color == AppTheme.recoveryLow ? color : .secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private func adviceTitle(_ r: RecoveryResult) -> String {
        if r.isForcedRest { return "今天建议休息" }
        switch r.totalScore {
        case 85...: return "状态充沛，可以好好练"
        case 70..<85: return "状态良好，适合规律训练"
        case 55..<70: return "状态一般，量力而行"
        default: return "状态偏低，以恢复为主"
        }
    }

    // MARK: - 生理周期

    private func cycleCard(_ cycle: CycleInfo) -> some View {
        HStack(alignment: .top, spacing: 12) {
            DSTile(symbol: "moonphase.first.quarter", color: AppTheme.cycle)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("生理周期 · 第 \(cycle.cycleDay) 天")
                        .font(.subheadline.weight(.semibold))
                    DSStatusPill(text: cycle.phase.rawValue, color: AppTheme.cycle)
                    Spacer(minLength: 0)
                }
                Text(cycleAdvice(cycle))
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .dsCard(padding: 16)
    }

    private func cycleAdvice(_ cycle: CycleInfo) -> String {
        switch cycle.phase {
        case .menstrual: return "经期注意保暖休息，平均周期 \(cycle.avgCycleLength) 天"
        case .follicular: return "卵泡期状态回升，适合安排训练，平均周期 \(cycle.avgCycleLength) 天"
        case .ovulation: return "排卵期状态最佳，可以进行高质量训练"
        case .luteal: return "黄体期评分标准已自动放宽，注意情绪波动"
        case .unknown: return "已超过平均周期长度，如月经推迟请注意身体状况"
        }
    }

    // MARK: - 今日活动

    private func activityCard(_ r: RecoveryResult) -> some View {
        let percent = targetPercent(r)
        let fraction = min(max(Double(r.todayCalories) / max(r.calorieTarget, 1), 0), 1)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                DSTile(symbol: "flame.fill", color: AppTheme.weight)
                VStack(alignment: .leading, spacing: 2) {
                    Text("今日活动")
                        .font(.headline)
                    Text("每日运动消耗目标 \(Int(r.calorieTarget)) 千卡")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 6)
            }

            HStack(alignment: .top, spacing: 0) {
                activityStat(title: "已消耗", value: "\(Int(r.todayCalories))", unit: "千卡", color: AppTheme.weight)
                statDivider
                activityStat(title: "已活动", value: "\(Int(r.todayExerciseMinutes))", unit: "分钟", color: AppTheme.heart)
                statDivider
                activityStat(title: "目标完成", value: "\(percent)", unit: "%", color: AppTheme.recovery)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.06))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [AppTheme.brand, Color(red: 0.0, green: 0.74, blue: 0.63)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(8, geo.size.width * fraction))
                }
            }
            .frame(height: 8)
        }
        .dsCard()
    }

    private func activityStat(title: String, value: String, unit: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Circle()
                    .fill(color)
                    .frame(width: 6, height: 6)
                Text(title)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(unit)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(width: 1, height: 38)
            .padding(.horizontal, 8)
            .padding(.top, 2)
    }

    private func targetPercent(_ r: RecoveryResult) -> Int {
        guard r.calorieTarget > 0 else { return 0 }
        return Int(r.todayCalories / r.calorieTarget * 100)
    }

    // MARK: - 评分明细

    private func detailCard(_ r: RecoveryResult) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                DSTile(symbol: "chart.bar.fill", color: AppTheme.hrv)
                VStack(alignment: .leading, spacing: 2) {
                    Text("评分明细")
                        .font(.headline)
                    Text("四项加权得分 · 缺失项会自动重新归一")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 12) {
                scoreRow(title: "HRV", weight: "权重 30%", score: r.hrvScore, color: AppTheme.hrv)
                scoreRow(title: "静息心率", weight: "权重 25%", score: r.rhrScore, color: AppTheme.heart)
                scoreRow(title: "睡眠与负荷", weight: "权重 30%", score: r.sleepLoadScore, color: AppTheme.sleep)
                scoreRow(title: "基础指标", weight: "权重 15%", score: r.baselineScore, color: AppTheme.oxygen)
            }

            Divider()
                .overlay(Color.primary.opacity(0.06))

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                metricTile(title: "今日 HRV", value: hrvValue(r), note: hrvNote(r), symbol: "waveform.path.ecg", color: AppTheme.hrv)
                metricTile(title: "今日静息心率", value: rhrValue(r), note: rhrNote(r), symbol: "heart.fill", color: AppTheme.heart)
                metricTile(title: "血氧", value: r.spo2 > 0 ? String(format: "%.0f%%", r.spo2) : "无数据", note: r.spo2 > 0 ? "今日均值" : "等待手表数据", symbol: "lungs.fill", color: AppTheme.oxygen)
                metricTile(title: "呼吸频率", value: r.respiratoryRate > 0 ? String(format: "%.1f 次/分", r.respiratoryRate) : "无数据", note: r.respiratoryRate > 0 ? "今日均值" : "等待手表数据", symbol: "wind", color: AppTheme.recovery)
                metricTile(title: "睡眠负债（近 7 天）", value: String(format: "%.1f 小时", r.sleepDebt), note: "每晚目标 8 小时", symbol: "moon.stars.fill", color: AppTheme.sleep)
                metricTile(title: "静息心率趋势", value: String(format: "%+.2f 次/天", r.rhrTrend), note: "近 7 天线性斜率", symbol: "chart.line.uptrend.xyaxis", color: AppTheme.heart)
                metricTile(title: "连续运动", value: "\(r.consecutiveDays) 天", note: "活动量 > 200 千卡/天", symbol: "figure.run", color: AppTheme.recovery)
                metricTile(title: "BMI", value: r.bmi > 0 ? String(format: "%.1f", r.bmi) : "未填写", note: r.bmi > 0 ? r.bmiCategory : "在设置中填写身高体重", symbol: "scalemass.fill", color: AppTheme.weight)
            }
        }
        .dsCard()
    }

    private func scoreRow(title: String, weight: String, score: Int, color: Color) -> some View {
        let valid = score >= 0
        let fraction = valid ? min(max(Double(score) / 100, 0), 1) : 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(.primary)
                Text(weight)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Spacer(minLength: 4)
                Text(valid ? "\(score) 分" : "未计入")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(valid ? color : Color.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.06))
                    if valid {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [color.opacity(0.55), color],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(6, geo.size.width * fraction))
                    }
                }
            }
            .frame(height: 6)
        }
    }

    private func metricTile(title: String, value: String, note: String, symbol: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(color)
                Text(title)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundColor(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(note)
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func hrvValue(_ r: RecoveryResult) -> String {
        r.todayHRV > 0 ? String(format: "%.1f ms", r.todayHRV) : "无数据"
    }

    private func hrvNote(_ r: RecoveryResult) -> String {
        guard r.todayHRV > 0 else { return "等待手表数据" }
        return r.hrvBaseline > 0 ? String(format: "基线 %.1f ms", r.hrvBaseline) : "基线积累中"
    }

    private func rhrValue(_ r: RecoveryResult) -> String {
        r.todayRHR > 0 ? String(format: "%.0f bpm", r.todayRHR) : "无数据"
    }

    private func rhrNote(_ r: RecoveryResult) -> String {
        guard r.todayRHR > 0 else { return "等待手表数据" }
        return r.rhrBaseline > 0 ? String(format: "基线 %.0f bpm", r.rhrBaseline) : "基线积累中"
    }

    // MARK: - 注意事项

    private func warningsCard(_ r: RecoveryResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                DSTile(symbol: "exclamationmark.triangle.fill", color: AppTheme.warning)
                Text("注意事项")
                    .font(.headline)
                Spacer(minLength: 6)
                DSStatusPill(text: "\(r.warnings.count) 条提醒", color: AppTheme.warning)
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(r.warnings, id: \.self) { warning in
                    HStack(alignment: .top, spacing: 8) {
                        Circle()
                            .fill(AppTheme.warning)
                            .frame(width: 5, height: 5)
                            .padding(.top, 5)
                        Text(warning)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.warning.opacity(0.09))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .dsCard()
    }

    // MARK: - AI 深度分析入口

    private func aiAnalysisCard() -> some View {
        let ready = AIConfigurationStore.shared.isVerified
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                DSTile(symbol: "sparkles", color: AppTheme.hrv)
                VStack(alignment: .leading, spacing: 2) {
                    Text("AI 深度分析")
                        .font(.headline)
                    Text("近 14 / 28 天恢复趋势解读")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 6)
                DSStatusPill(text: ready ? "接口已就绪" : "未配置", color: ready ? AppTheme.brandInk : Color.secondary)
            }
            Text("把近 14 或 28 天的恢复趋势、睡眠负债与训练负荷交给 AI，生成一份结合你身体档案与训练目标的训练与恢复建议。")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(ready
                 ? "已通过联通测试的接口可以直接使用；首次发送前会再次确认。"
                 : "先到「设置 → 个性化配置」打开开关，再填写 OpenAI 兼容接口并完成联通测试，通过后即可使用。")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                if ready {
                    showAIAnalysis = true
                } else {
                    showAIConfigAlert = true
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: ready ? "sparkles" : "gearshape")
                    Text(ready ? "开始深度分析" : "去设置 AI 接口")
                }
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundColor(ready ? Color.black : AppTheme.brandInk)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(
                    Group {
                        if ready {
                            LinearGradient(
                                colors: [AppTheme.brand, Color(red: 0.0, green: 0.74, blue: 0.63)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        } else {
                            AppTheme.brand.opacity(0.14)
                        }
                    }
                )
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .dsCard()
        .sheet(isPresented: $showAIAnalysis) {
            AIAnalysisView()
        }
    }

    // MARK: - 数据加载

    private func loadData() {
        let hk = HealthKitManager.shared
        hk.requestAuthorization(isFemale: isFemale) { ok in
            guard ok else {
                DispatchQueue.main.async { loadFailed = true }
                return
            }

            var hrvHistory: [Date: Double] = [:]
            var rhrHistory: [Date: Double] = [:]
            var sleepHistory: [Date: Double] = [:]
            var oxygenHistory: [Date: Double] = [:]
            var respiratoryHistory: [Date: Double] = [:]
            var energyHistory: [Date: Double] = [:]
            var menstrualDays: Set<Date> = []
            var todayCalories = 0.0
            var todayMinutes = 0.0

            let group = DispatchGroup()

            group.enter()
            hk.fetchHRVHistory(days: 30) { data in hrvHistory = data; group.leave() }

            group.enter()
            hk.fetchRHRHistory(days: 30) { data in rhrHistory = data; group.leave() }

            group.enter()
            hk.fetchSleepHistory(days: 7) { data in sleepHistory = data; group.leave() }

            group.enter()
            hk.fetchOxygenHistory(days: 7) { data in oxygenHistory = data; group.leave() }

            group.enter()
            hk.fetchRespiratoryHistory(days: 7) { data in respiratoryHistory = data; group.leave() }

            group.enter()
            hk.fetchEnergyHistory(days: 14) { data in energyHistory = data; group.leave() }

            group.enter()
            hk.fetchTodayEnergy { value in todayCalories = value; group.leave() }

            group.enter()
            hk.fetchTodayExerciseMinutes { value in todayMinutes = value; group.leave() }

            if isFemale {
                group.enter()
                hk.fetchMenstrualDays { days in menstrualDays = days; group.leave() }
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
                if result == nil && !loadFailed {
                    loadFailed = true
                }
            }

            group.notify(queue: .main) {
                result = RecoveryEngine().evaluate(
                    hrvHistory: hrvHistory,
                    rhrHistory: rhrHistory,
                    sleepHistory: sleepHistory,
                    oxygenHistory: oxygenHistory,
                    respiratoryHistory: respiratoryHistory,
                    energyHistory: energyHistory,
                    menstrualDays: menstrualDays,
                    todayCalories: todayCalories,
                    todayExerciseMinutes: todayMinutes,
                    profile: UserProfile()
                )
                lastUpdated = Date()
            }
        }
    }
}

// MARK: - 快速更新身体数据弹窗
struct QuickUpdateSheet: View {

    @Environment(\.dismiss) private var dismiss
    @State private var weight = ""
    @State private var bodyFat = ""
    @State private var muscle = ""
    @State private var bone = ""

    var body: some View {
        NavigationView {
            ZStack {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 16) {
                        HStack(spacing: 12) {
                            DSTile(symbol: "figure.stand", color: AppTheme.weight, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("更新本周身体数据")
                                    .font(.system(size: 20, weight: .bold, design: .rounded))
                                Text("保存后今日页会自动用新数据重新计算")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.top, 8)

                        VStack(spacing: 0) {
                            inputRow(title: "体重", unit: "kg", symbol: "scalemass.fill", color: AppTheme.weight, text: $weight)
                            rowDivider
                            inputRow(title: "体脂率", unit: "%", symbol: "percent", color: AppTheme.bodyFat, text: $bodyFat)
                            rowDivider
                            inputRow(title: "肌肉量", unit: "kg", symbol: "dumbbell.fill", color: AppTheme.heart, text: $muscle)
                            rowDivider
                            inputRow(title: "骨盐量", unit: "kg", symbol: "skeleton", color: AppTheme.sleep, text: $bone)
                        }
                        .dsCard(padding: 0)

                        DSPrimaryButton(title: "保存", icon: "checkmark.circle.fill", action: save)
                            .padding(.top, 4)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 28)
                }
                .scrollIndicators(.hidden)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundColor(AppTheme.brandInk)
                }
            }
        }
        .onAppear {
            let p = UserProfile()
            if p.weight > 0 { weight = String(format: "%.1f", p.weight) }
            if p.bodyFat > 0 { bodyFat = String(format: "%.1f", p.bodyFat) }
            if p.muscle > 0 { muscle = String(format: "%.1f", p.muscle) }
            if p.bone > 0 { bone = String(format: "%.2f", p.bone) }
        }
    }

    private var rowDivider: some View {
        Divider()
            .overlay(Color.primary.opacity(0.06))
            .padding(.horizontal, 16)
    }

    private func inputRow(title: String, unit: String, symbol: String, color: Color, text: Binding<String>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 24)
            Text(title)
                .font(.subheadline.weight(.medium))
            Spacer()
            TextField("输入数值", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .frame(width: 100)
            Text(unit)
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(width: 26, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private func save() {
        let d = UserDefaults.standard
        if let v = Double(weight) { d.set(v, forKey: "profileWeight") }
        if let v = Double(bodyFat) { d.set(v, forKey: "profileBodyFat") }
        if let v = Double(muscle) { d.set(v, forKey: "profileMuscle") }
        if let v = Double(bone) { d.set(v, forKey: "profileBone") }
        UserProfile.saveSnapshot()
        dismiss()
    }
}
