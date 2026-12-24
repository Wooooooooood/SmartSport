import Foundation

// MARK: - 趋势分析工具
struct TrendAnalyzer {

    /// 等间隔序列的线性回归斜率（每个采样点的变化量）
    static func slope(_ values: [Double]) -> Double {
        let n = values.count
        guard n >= 3 else { return 0 }
        let points = values.enumerated().map { (x: Double($0.offset), y: $0.element) }
        return slope(points: points)
    }

    /// 带真实时间轴的线性回归斜率（单位：y / x）。缺测日不会扭曲趋势。
    static func slope(points: [(x: Double, y: Double)]) -> Double {
        let n = points.count
        guard n >= 3 else { return 0 }
        let meanX = points.reduce(0.0) { $0 + $1.x } / Double(n)
        let meanY = points.reduce(0.0) { $0 + $1.y } / Double(n)
        var num = 0.0
        var den = 0.0
        for p in points {
            num += (p.x - meanX) * (p.y - meanY)
            den += (p.x - meanX) * (p.x - meanX)
        }
        return den == 0 ? 0 : num / den
    }

    static func average(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }

    static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count % 2 == 1 { return sorted[mid] }
        return (sorted[mid - 1] + sorted[mid]) / 2
    }

    /// 中位数绝对偏差（MAD）
    static func mad(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let m = median(values)
        return median(values.map { abs($0 - m) })
    }

    /// 样本标准差（n-1）
    static func standardDeviation(_ values: [Double]) -> Double {
        guard values.count >= 2 else { return 0 }
        let avg = average(values)
        let variance = values.map { ($0 - avg) * ($0 - avg) }.reduce(0, +) / Double(values.count - 1)
        return sqrt(variance)
    }

    static func coefficientOfVariation(_ values: [Double]) -> Double {
        let avg = average(values)
        guard values.count >= 2, avg > 0 else { return 0 }
        let variance = values.map { ($0 - avg) * ($0 - avg) }.reduce(0, +) / Double(values.count)
        return sqrt(variance) / avg * 100
    }
}

// MARK: - 生理周期
enum CyclePhase: String {
    case menstrual = "月经期"
    case follicular = "卵泡期"
    case ovulation = "排卵期"
    case luteal = "黄体期"
    case unknown = "未知"
}

struct CycleInfo {
    let cycleDay: Int
    let phase: CyclePhase
    let avgCycleLength: Int
}

struct CycleTracker {

    static func analyze(menstrualDays: Set<Date>, asOf: Date = Date()) -> CycleInfo? {
        guard !menstrualDays.isEmpty else { return nil }
        let cal = Calendar.current
        let today = cal.startOfDay(for: asOf)
        let days = Set(menstrualDays.map { cal.startOfDay(for: $0) })
        let sorted = days.sorted()

        var periodStarts: [Date] = []
        for day in sorted {
            guard let prev = cal.date(byAdding: .day, value: -1, to: day) else { continue }
            if !days.contains(prev) {
                periodStarts.append(day)
            }
        }
        guard let lastStart = periodStarts.last else { return nil }

        var avgLength = 28
        if periodStarts.count >= 2 {
            var gaps: [Int] = []
            for i in 1..<periodStarts.count {
                let gap = cal.dateComponents([.day], from: periodStarts[i - 1], to: periodStarts[i]).day ?? 0
                if gap >= 15 && gap <= 45 { gaps.append(gap) }
            }
            if !gaps.isEmpty { avgLength = gaps.reduce(0, +) / gaps.count }
        }

        let cycleDay = (cal.dateComponents([.day], from: lastStart, to: today).day ?? 0) + 1
        if cycleDay > 45 {
            return CycleInfo(cycleDay: cycleDay, phase: .unknown, avgCycleLength: avgLength)
        }

        let ovulationDay = avgLength - 14
        let phase: CyclePhase
        if cycleDay <= 5 {
            phase = .menstrual
        } else if cycleDay < ovulationDay - 2 {
            phase = .follicular
        } else if cycleDay <= ovulationDay + 1 {
            phase = .ovulation
        } else {
            phase = .luteal
        }
        return CycleInfo(cycleDay: cycleDay, phase: phase, avgCycleLength: avgLength)
    }
}

// MARK: - 评估结果
struct RecoveryResult {
    let totalScore: Int
    /// 子项缺失时为 -1
    let hrvScore: Int
    let rhrScore: Int
    let baselineScore: Int
    let sleepLoadScore: Int
    let todayHRV: Double
    let hrvBaseline: Double
    let todayRHR: Double
    let rhrBaseline: Double
    let spo2: Double
    let respiratoryRate: Double
    let sleepDebt: Double
    let rhrTrend: Double
    let consecutiveDays: Int
    let todayCalories: Double
    let todayExerciseMinutes: Double
    let calorieTarget: Double
    let bmi: Double
    let bmiCategory: String
    let cycleInfo: CycleInfo?
    let warnings: [String]
    let recommendation: String
    /// 参与评分的权重之和（0–100），即数据完整度
    let dataCoverage: Int
    /// 是否触发了强制休息红线
    let isForcedRest: Bool
}

// MARK: - 恢复评分引擎
struct RecoveryEngine {

    // 权重：HRV 30 + 静息心率 25 + 基础指标 15 + 睡眠与负荷 30 = 100
    private let hrvWeight = 30.0
    private let rhrWeight = 25.0
    private let vitalsWeight = 15.0
    private let sleepLoadWeight = 30.0

    // 低于该覆盖度时保守封顶，避免只靠单一指标给出"状态极佳"
    private let lowCoverageThreshold = 60.0

    private let highIntensity = ["高强度间歇训练", "跑步", "力量训练", "跳绳", "球类运动", "滑雪", "划船机", "爬楼梯/踏步机"]
    private let mediumIntensity = ["跑步", "骑行", "游泳", "力量训练", "球类运动", "椭圆机", "划船机", "徒步", "舞蹈", "爬楼梯/踏步机", "多项目运动"]
    private let lowIntensity = ["快走/散步", "瑜伽/拉伸", "普拉提", "太极", "骑行", "游泳", "椭圆机", "徒步", "整理放松", "舞蹈"]
    private let highImpact = ["跑步", "高强度间歇训练", "跳绳", "球类运动", "滑雪", "爬楼梯/踏步机"]

    func evaluate(hrvHistory: [Date: Double],
                  rhrHistory: [Date: Double],
                  sleepHistory: [Date: Double],
                  oxygenHistory: [Date: Double],
                  respiratoryHistory: [Date: Double],
                  energyHistory: [Date: Double],
                  menstrualDays: Set<Date>,
                  todayCalories: Double,
                  todayExerciseMinutes: Double,
                  profile: UserProfile,
                  asOf: Date = Date()) -> RecoveryResult {

        let cal = Calendar.current
        let today = cal.startOfDay(for: asOf)
        var warnings: [String] = []

        let hrv = normalize(hrvHistory, calendar: cal)
        let rhr = normalize(rhrHistory, calendar: cal)
        let sleep = normalize(sleepHistory, calendar: cal)
        let oxygen = normalize(oxygenHistory, calendar: cal)
        let respiratory = normalize(respiratoryHistory, calendar: cal)
        let energy = normalize(energyHistory, calendar: cal, allowZero: true)

        let cycleInfo = profile.isFemale ? CycleTracker.analyze(menstrualDays: menstrualDays, asOf: asOf) : nil
        let isLuteal = cycleInfo?.phase == .luteal

        let preferred = UserDefaults.standard.stringArray(forKey: "preferredExercises") ?? []
        let goal = UserDefaults.standard.string(forKey: "trainingGoal") ?? "health"

        // ---------- 1. HRV 评分（30%）----------
        var hrvScore: Double? = nil
        var todayHRV = 0.0
        var rawHRVBaseline = 0.0
        var effectiveHRVBaseline = 0.0
        let hrvLatest = latestPoint(hrv, onOrBefore: today, maxStaleDays: 1, calendar: cal)
        if let latest = hrvLatest {
            todayHRV = latest.value
            let baseline = baselinePoints(hrv, before: today, window: 28, excluding: latest.date, calendar: cal)
            if baseline.count >= 4 {
                let logs = baseline.map { log($0.value) }
                // 中位数 + MAD：对单日感冒/熬夜/酒精造成的离群值更稳健
                let medianLog = TrendAnalyzer.median(logs)
                rawHRVBaseline = exp(medianLog)
                // 黄体期 HRV 系统性偏低：仅调整水平比较用的基线，趋势与红线统一使用该基线
                effectiveHRVBaseline = isLuteal ? rawHRVBaseline * 0.92 : rawHRVBaseline
                let logBaseline = log(effectiveHRVBaseline)
                let scale = max(1.4826 * TrendAnalyzer.mad(logs), 0.05)
                let z = clamp((log(latest.value) - logBaseline) / scale, -3.5, 3.5)
                let levelScore = clamp(80 + z * 14, 0, 100)

                // 趋势：近 3 个有效日的中位数 vs 之前 7 天，抑制单日噪声
                var trendScore = 80.0
                let recent = windowPoints(hrv, endingAt: today, days: 3, calendar: cal)
                let prior = windowPoints(hrv, endingAt: day(today, offsetBy: -3, calendar: cal), days: 7, calendar: cal)
                if recent.count >= 2 && prior.count >= 3 {
                    let recentMed = TrendAnalyzer.median(recent.map { $0.value })
                    let priorMed = TrendAnalyzer.median(prior.map { $0.value })
                    if priorMed > 0 {
                        let change = (recentMed - priorMed) / priorMed
                        trendScore = clamp(80 + change * 120, 0, 100)
                    }
                }

                // 稳定性：近 7 天对真实日期做线性回归去掉趋势后，看残差的离散程度
                var stabilityScore = 80.0
                let last7 = windowPoints(hrv, endingAt: today, days: 7, calendar: cal)
                if last7.count >= 4 {
                    let firstDay = last7[0].day
                    let pts = last7.map { (x: Double(daysBetween(firstDay, $0.day, calendar: cal)), y: $0.value) }
                    if let span = pts.last?.x, span >= 3 {
                        let slopeValue = TrendAnalyzer.slope(points: pts)
                        let meanX = pts.reduce(0.0) { $0 + $1.x } / Double(pts.count)
                        let meanY = pts.reduce(0.0) { $0 + $1.y } / Double(pts.count)
                        let residuals = pts.map { $0.y - (meanY + slopeValue * ($0.x - meanX)) }
                        let residCV = meanY > 0 ? TrendAnalyzer.standardDeviation(residuals) / meanY : 0
                        stabilityScore = clamp(100 - max(0, residCV - 0.05) * 250, 20, 100)
                    }
                }
                hrvScore = clamp(levelScore * 0.60 + trendScore * 0.20 + stabilityScore * 0.20, 0, 100)
            } else {
                warnings.append("HRV 基线数据不足（需要至少 4 天历史），该项暂不计分")
            }
        } else if let last = hrv.keys.filter({ $0 <= today }).max() {
            warnings.append("HRV 最近一次记录已是 \(daysBetween(last, today, calendar: cal)) 天前，该项暂不计分")
        } else {
            warnings.append("暂无 HRV 数据，该项暂不计分")
        }

        // ---------- 2. 静息心率评分（25%）----------
        var rhrScore: Double? = nil
        var todayRHR = 0.0
        var rawRHRBaseline = 0.0
        var effectiveRHRBaseline = 0.0
        var rhrSlope = 0.0
        let rhrLatest = latestPoint(rhr, onOrBefore: today, maxStaleDays: 1, calendar: cal)
        if let latest = rhrLatest {
            todayRHR = latest.value
            let baseline = baselinePoints(rhr, before: today, window: 28, excluding: latest.date, calendar: cal)
            if baseline.count >= 4 {
                rawRHRBaseline = TrendAnalyzer.median(baseline.map { $0.value })
                effectiveRHRBaseline = rawRHRBaseline + (isLuteal ? 2.0 : 0.0)
                let diff = latest.value - effectiveRHRBaseline
                let levelScore = clamp(80 - diff * 9, 0, 100)

                var trendScore = 80.0
                let last7 = windowPoints(rhr, endingAt: today, days: 7, calendar: cal)
                if last7.count >= 3 {
                    let firstDay = last7[0].day
                    let pts = last7.map { (x: Double(daysBetween(firstDay, $0.day, calendar: cal)), y: $0.value) }
                    if let span = pts.last?.x, span >= 3 {
                        rhrSlope = TrendAnalyzer.slope(points: pts)
                        if !isLuteal {
                            trendScore = clamp(80 - rhrSlope * 25, 0, 100)
                        }
                    }
                }
                rhrScore = clamp(levelScore * 0.75 + trendScore * 0.25, 0, 100)
            } else {
                warnings.append("静息心率基线数据不足（需要至少 4 天历史），该项暂不计分")
            }
        } else if let last = rhr.keys.filter({ $0 <= today }).max() {
            warnings.append("静息心率最近一次记录已是 \(daysBetween(last, today, calendar: cal)) 天前，该项暂不计分")
        } else {
            warnings.append("暂无静息心率数据，该项暂不计分")
        }

        if !isLuteal {
            if rhrSlope > 1.5 {
                warnings.append("静息心率持续上升，可能有疲劳积累或生病前兆")
            } else if rhrSlope > 0.8 {
                warnings.append("静息心率有上升趋势，注意休息")
            }
        }

        // ---------- 3. 基础指标评分（15%）----------
        let spo2Latest = latestPoint(oxygen, onOrBefore: today, maxStaleDays: 6, calendar: cal)
        let rrLatest = latestPoint(respiratory, onOrBefore: today, maxStaleDays: 6, calendar: cal)
        let spo2 = spo2Latest?.value ?? 0
        let rr = rrLatest?.value ?? 0
        if let s = spo2Latest, s.staleDays >= 2 {
            warnings.append("血氧数据为 \(s.staleDays) 天前，可能未同步")
        }
        if let r = rrLatest, r.staleDays >= 2 {
            warnings.append("呼吸频率数据为 \(r.staleDays) 天前，可能未同步")
        }

        var spo2Score: Double? = nil
        if spo2Latest != nil && spo2 > 0 {
            switch spo2 {
            case 97...: spo2Score = 90
            case 95..<97: spo2Score = 82
            case 93..<95: spo2Score = 70
            case 90..<93: spo2Score = 52
            default: spo2Score = 15
            }
        }
        var rrScore: Double? = nil
        if rrLatest != nil && rr > 0 {
            if rr >= 12 && rr <= 20 {
                rrScore = 90
            } else {
                let distance = rr < 12 ? 12 - rr : rr - 20
                rrScore = clamp(90 - distance * 12, 0, 90)
            }
        }
        let vitalsScore: Double?
        switch (spo2Score, rrScore) {
        case let (s?, r?): vitalsScore = s * 0.5 + r * 0.5
        case let (s?, nil): vitalsScore = s
        case let (nil, r?): vitalsScore = r
        default: vitalsScore = nil
        }
        if vitalsScore == nil {
            warnings.append("暂无血氧/呼吸频率数据，该项暂不计分")
        }

        // ---------- 4. 睡眠与负荷评分（30%）----------
        let sleepWindow = windowPoints(sleep, endingAt: today, days: 7, calendar: cal)
        var sleepScore: Double? = nil
        var sleepDebt = 0.0
        let lastNightSleep = sleep[today] ?? 0
        if let latestSleep = sleepWindow.last {
            let sleepHours = latestSleep.value
            if latestSleep.day < today {
                warnings.append("未检测到昨晚的睡眠数据，暂用最近一次记录（\(String(format: "%.1f", sleepHours)) 小时）")
            }
            // 锚点：7.5 小时 = 80 分
            let durationScore = clamp(80 + (sleepHours - 7.5) * 12, 0, 100)
            // 7 天净睡眠负债：缺测夜按已观测夜晚的平均缺口补齐，避免"没戴表 = 没欠债"
            let need = 7.5
            let observedDeltas = sleepWindow.map { need - $0.value }
            if !observedDeltas.isEmpty {
                let avgDelta = observedDeltas.reduce(0, +) / Double(observedDeltas.count)
                sleepDebt = max(0, avgDelta * 7)
            }
            let debtPenalty = clamp((sleepDebt - 1.5) * 1.6, 0, 18)
            sleepScore = clamp(durationScore - debtPenalty, 0, 100)
            if sleepDebt >= 10 {
                warnings.append("近7天睡眠负债 \(String(format: "%.1f", sleepDebt)) 小时，身体在透支")
            } else if sleepDebt >= 5 {
                warnings.append("近7天睡眠负债 \(String(format: "%.1f", sleepDebt)) 小时，注意补觉")
            }
        } else {
            warnings.append("近7天没有睡眠数据，睡眠项暂不计分")
        }

        var loadScore: Double? = nil
        var consecutive = 0
        let energyWindow = windowPoints(energy, endingAt: today, days: 15, calendar: cal)
        if !energyWindow.isEmpty {
            // 只看完整的历史日，不把今天尚未结束的数据算进连续天数
            var cursor = day(today, offsetBy: -1, calendar: cal)
            while consecutive < 60, let value = energy[cursor], value > 200 {
                consecutive += 1
                cursor = day(cursor, offsetBy: -1, calendar: cal)
            }
            loadScore = clamp(80 - Double(max(0, consecutive - 3)) * 15, 20, 80)
        } else {
            warnings.append("暂无活动能量数据，连续运动负荷暂不计分")
        }

        if consecutive >= 6 {
            warnings.append("已连续运动 \(consecutive) 天，建议安排休息日")
        }

        let sleepLoadScore: Double?
        switch (sleepScore, loadScore) {
        case let (s?, l?): sleepLoadScore = s * 0.6 + l * 0.4
        case let (s?, nil): sleepLoadScore = s
        case let (nil, l?): sleepLoadScore = l
        default: sleepLoadScore = nil
        }

        // ---------- 客观加权总分：只对可用项按权重重新归一化 ----------
        var weighted = 0.0
        var weightSum = 0.0
        if let s = hrvScore { weighted += s * hrvWeight; weightSum += hrvWeight }
        if let s = rhrScore { weighted += s * rhrWeight; weightSum += rhrWeight }
        if let s = vitalsScore { weighted += s * vitalsWeight; weightSum += vitalsWeight }
        if let s = sleepLoadScore { weighted += s * sleepLoadWeight; weightSum += sleepLoadWeight }
        let coverage = Int(weightSum.rounded())
        var total = weightSum > 0 ? weighted / weightSum : 0

        if weightSum == 0 {
            warnings.append("没有可用的健康数据，无法评估恢复状态")
        } else if weightSum < lowCoverageThreshold {
            total = min(total, 74)
            warnings.append("可用健康数据仅覆盖 \(coverage)%，评分可信度有限，已按保守上限 74 分处理")
        }

        // ---------- 红线一票否决 ----------
        var isForcedRest = false
        if spo2Latest != nil && spo2 < 90 {
            isForcedRest = true
            warnings.append("血氧低于90%，请停止运动，必要时就医")
        }
        if rrLatest != nil && rr >= 24 {
            total = min(total, 60)
            warnings.append("呼吸频率偏高，身体可能处于应激状态")
        }
        if hrvLatest != nil, rhrLatest != nil, rawHRVBaseline > 0, rawRHRBaseline > 0 {
            let hrvCrash = todayHRV < effectiveHRVBaseline * 0.75
            let rhrSpike = todayRHR > effectiveRHRBaseline + 7
            if hrvCrash && rhrSpike {
                isForcedRest = true
                warnings.append("HRV大幅下降且静息心率明显升高，身体未恢复，强制休息")
            }
        }
        if lastNightSleep > 0 && lastNightSleep < 4 {
            isForcedRest = true
            warnings.append("昨晚睡眠不足4小时，今天必须休息")
        }
        if isForcedRest {
            total = min(total, 39)
        }

        // ---------- 女性周期修正（黄体期只影响基线比较，不叠加经期建议）----------
        var cycleRec: String? = nil
        if !isForcedRest, let cycle = cycleInfo, cycle.phase == .menstrual, cycle.cycleDay <= 3 {
            total = min(total, 70)
            cycleRec = "经期第 \(cycle.cycleDay) 天：建议散步、温和拉伸或阴瑜伽，避免高强度训练"
        }

        // ---------- 身体成分修正 ----------
        var needLowImpact = false
        if profile.bmi >= 28 {
            needLowImpact = true
            warnings.append("BMI \(String(format: "%.1f", profile.bmi))（\(profile.bmiCategory)），优先低冲击运动保护关节")
        }
        if profile.isBodyFatHigh {
            needLowImpact = true
            warnings.append("体脂率偏高，建议以中低强度有氧为主")
        }
        if profile.isBoneLow {
            warnings.append("骨盐量偏低，注意补钙并安排适量力量训练")
        }
        if profile.isMuscleLow {
            warnings.append("肌肉量偏低，恢复期可安排适量力量训练")
        }

        // ---------- 今日已运动修正 ----------
        let doneToday = todayExerciseMinutes >= 45
        if doneToday && !isForcedRest {
            total = min(total, 74)
        }

        total = clamp(total, 0, 100)
        let totalInt = weightSum > 0 ? Int(total.rounded()) : 0

        // ---------- 最终推荐 ----------
        let recommendation: String
        if weightSum == 0 {
            recommendation = "暂无足够的健康数据，无法评估恢复状态。请检查「健康」App 的授权，佩戴手表后再试"
        } else if isForcedRest {
            recommendation = "今天身体需要恢复：请完全休息，不做训练，保证睡眠和营养；如不适持续或加重请及时就医"
        } else if let cycleRec = cycleRec {
            recommendation = cycleRec
        } else if doneToday {
            recommendation = "今天已完成 \(Int(todayExerciseMinutes)) 分钟运动，训练量够了，建议休息、拉伸或轻松散步"
        } else {
            recommendation = buildRecommendation(score: totalInt, preferred: preferred, needLowImpact: needLowImpact, goal: goal)
        }

        return RecoveryResult(
            totalScore: totalInt,
            hrvScore: hrvScore.map { Int($0.rounded()) } ?? -1,
            rhrScore: rhrScore.map { Int($0.rounded()) } ?? -1,
            baselineScore: vitalsScore.map { Int($0.rounded()) } ?? -1,
            sleepLoadScore: sleepLoadScore.map { Int($0.rounded()) } ?? -1,
            todayHRV: todayHRV,
            hrvBaseline: rawHRVBaseline,
            todayRHR: todayRHR,
            rhrBaseline: rawRHRBaseline,
            spo2: spo2,
            respiratoryRate: rr,
            sleepDebt: sleepDebt,
            rhrTrend: rhrSlope,
            consecutiveDays: consecutive,
            todayCalories: todayCalories,
            todayExerciseMinutes: todayExerciseMinutes,
            calorieTarget: profile.calorieTarget,
            bmi: profile.bmi,
            bmiCategory: profile.bmiCategory,
            cycleInfo: cycleInfo,
            warnings: warnings,
            recommendation: recommendation,
            dataCoverage: coverage,
            isForcedRest: isForcedRest
        )
    }

    // MARK: - 数据对齐辅助

    private func day(_ date: Date, offsetBy days: Int, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }

    private func daysBetween(_ from: Date, _ to: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: from, to: to).day ?? 0
    }

    /// 归一到自然日并剔除无效值
    private func normalize(_ history: [Date: Double], calendar: Calendar, allowZero: Bool = false) -> [Date: Double] {
        var out: [Date: Double] = [:]
        for (date, value) in history where value.isFinite && (allowZero ? value >= 0 : value > 0) {
            out[calendar.startOfDay(for: date)] = value
        }
        return out
    }

    /// 截至 today（含）的最近一条记录；过期超过 maxStaleDays 天视为无数据
    private func latestPoint(_ dict: [Date: Double], onOrBefore today: Date, maxStaleDays: Int, calendar: Calendar) -> (date: Date, value: Double, staleDays: Int)? {
        guard let date = dict.keys.filter({ $0 <= today }).max(), let value = dict[date] else { return nil }
        let stale = daysBetween(date, today, calendar: calendar)
        guard stale <= maxStaleDays else { return nil }
        return (date, value, stale)
    }

    /// 截至 endingAt（含）向前 days 天内的值，按日期升序
    private func windowPoints(_ dict: [Date: Double], endingAt end: Date, days: Int, calendar: Calendar) -> [(day: Date, value: Double)] {
        let start = day(end, offsetBy: -(days - 1), calendar: calendar)
        return dict.filter { $0.key >= start && $0.key <= end }
            .sorted { $0.key < $1.key }
            .map { (day: $0.key, value: $0.value) }
    }

    /// 基线：today 之前 window 天内（不含 today 与 excludeDay）的有效值
    private func baselinePoints(_ dict: [Date: Double], before today: Date, window: Int, excluding excludeDay: Date?, calendar: Calendar) -> [(day: Date, value: Double)] {
        let start = day(today, offsetBy: -window, calendar: calendar)
        let end = day(today, offsetBy: -1, calendar: calendar)
        return dict.filter { key, _ in
            key >= start && key <= end && key != excludeDay
        }
        .sorted { $0.key < $1.key }
        .map { (day: $0.key, value: $0.value) }
    }

    // MARK: - 按分数档位 + 偏好 + 训练目标生成推荐
    private func buildRecommendation(score: Int, preferred: [String], needLowImpact: Bool, goal: String) -> String {
        switch score {
        case 85...:
            let options = orderByGoal(pick(from: highIntensity, preferred: preferred, needLowImpact: needLowImpact), goal: goal)
            if options.isEmpty { return "状态极佳！适合高强度训练，45-60分钟" }
            return "状态极佳！推荐：\(options.joined(separator: "、"))" + goalSuffix(goal: goal, tier: 0)
        case 70..<85:
            let options = orderByGoal(pick(from: mediumIntensity, preferred: preferred, needLowImpact: needLowImpact), goal: goal)
            if options.isEmpty { return "状态良好，适合中等强度运动，45-60分钟" }
            return "状态良好！推荐：\(options.joined(separator: "、"))" + goalSuffix(goal: goal, tier: 1)
        case 55..<70:
            let options = orderByGoal(pick(from: lowIntensity, preferred: preferred, needLowImpact: needLowImpact), goal: goal)
            if options.isEmpty { return "恢复一般，建议低强度有氧，30分钟左右" }
            return "恢复一般，推荐：\(options.joined(separator: "、"))" + goalSuffix(goal: goal, tier: 2)
        case 40..<55:
            return "身体较疲劳，只做轻度活动：散步、温和拉伸，早点休息"
        default:
            return "身体需要恢复，今天完全休息，保证睡眠和营养"
        }
    }

    // 先按用户偏好过滤，再按低冲击需求过滤
    private func pick(from candidates: [String], preferred: [String], needLowImpact: Bool) -> [String] {
        var options = candidates
        if !preferred.isEmpty {
            let filtered = options.filter { preferred.contains($0) }
            if !filtered.isEmpty { options = filtered }
        }
        if needLowImpact {
            let filtered = options.filter { !highImpact.contains($0) }
            if !filtered.isEmpty { options = filtered }
        }
        return options
    }

    // 按训练目标给项目排序
    private func orderByGoal(_ options: [String], goal: String) -> [String] {
        let order: [String]
        switch goal {
        case "lose":
            order = ["跑步", "游泳", "骑行", "椭圆机", "划船机", "爬楼梯/踏步机", "跳绳", "高强度间歇训练", "快走/散步", "徒步", "舞蹈", "球类运动", "滑雪", "力量训练", "瑜伽/拉伸", "普拉提", "太极", "整理放松"]
        case "muscle":
            order = ["力量训练", "高强度间歇训练", "划船机", "球类运动", "跑步", "骑行", "游泳", "椭圆机", "爬楼梯/踏步机", "快走/散步", "徒步", "滑雪", "舞蹈", "跳绳", "瑜伽/拉伸", "普拉提", "太极", "整理放松"]
        default:
            return options
        }
        return options.sorted { a, b in
            (order.firstIndex(of: a) ?? 99) < (order.firstIndex(of: b) ?? 99)
        }
    }

    // 按训练目标给时长建议
    private func goalSuffix(goal: String, tier: Int) -> String {
        switch goal {
        case "lose":
            switch tier {
            case 0: return "，45-60分钟，以有氧为主，燃脂效率更高"
            case 1: return "，45-60分钟，保持燃脂心率区间"
            default: return "，30-40分钟，动起来就有消耗"
            }
        case "muscle":
            switch tier {
            case 0: return "，力量为主50-60分钟，可加10分钟有氧收尾"
            case 1: return "，力量40-50分钟 + 轻松有氧15分钟"
            default: return "，轻量恢复性训练即可，给肌肉修复时间"
            }
        default:
            switch tier {
            case 2: return "，30分钟左右"
            default: return "，45-60分钟"
            }
        }
    }

    private func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
        min(max(value, lower), upper)
    }
}
