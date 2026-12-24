import Foundation

/// 恢复评分引擎的纯逻辑单测（不依赖 UIKit / HealthKit）。
/// 运行方式（在仓库根目录）：
///   swiftc SmartSport/RecoveryEngine.swift SmartSport/UserProfile.swift Tests/RecoveryEngineTests.swift -o /tmp/smartsport-tests && /tmp/smartsport-tests
@main
struct RecoveryEngineTests {

    struct Fixture {
        var hrv: [Date: Double] = [:]
        var rhr: [Date: Double] = [:]
        var sleep: [Date: Double] = [:]
        var oxygen: [Date: Double] = [:]
        var respiratory: [Date: Double] = [:]
        var energy: [Date: Double] = [:]
        var menstrual: Set<Date> = []
    }

    static let cal = Calendar.current
    static let todayDate = Calendar.current.startOfDay(for: Date())
    static var passed = 0
    static var failures = 0

    // MARK: - 断言

    static func check(_ condition: Bool, _ message: String, line: Int = #line) {
        if condition {
            passed += 1
        } else {
            failures += 1
            print("  ❌ [行 \(line)] \(message)")
        }
    }

    static func checkEqual<T: Equatable>(_ actual: T, _ expected: T, _ label: String, line: Int = #line) {
        if actual == expected {
            passed += 1
        } else {
            failures += 1
            print("  ❌ [行 \(line)] \(label)：期望 \(expected)，实际 \(actual)")
        }
    }

    // MARK: - 辅助

    /// 相对真实今天的某一天（0 = 今天，-1 = 昨天）
    static func day(_ offset: Int, from base: Date? = nil) -> Date {
        let anchor = base ?? todayDate
        return cal.date(byAdding: .day, value: offset, to: anchor)!
    }

    /// 构造"一切正常"的基线人：HRV 60ms、RHR 60、睡 7.5h、血氧 98、呼吸 15、活动能量 100（无连续运动）
    static func fixture(days: Int = 30,
                        todayHRV: Double = 60, todayRHR: Double = 60,
                        sleepHours: Double = 7.5, energy: Double = 100,
                        spo2: Double = 98, rr: Double = 15) -> Fixture {
        var f = Fixture()
        for i in 0..<days {
            let d = day(-i)
            f.hrv[d] = i == 0 ? todayHRV : 60
            f.rhr[d] = i == 0 ? todayRHR : 60
            f.sleep[d] = sleepHours
            f.oxygen[d] = spo2
            f.respiratory[d] = rr
            f.energy[d] = energy
        }
        return f
    }

    static func evaluate(_ f: Fixture, asOf: Date? = nil) -> RecoveryResult {
        RecoveryEngine().evaluate(
            hrvHistory: f.hrv, rhrHistory: f.rhr, sleepHistory: f.sleep,
            oxygenHistory: f.oxygen, respiratoryHistory: f.respiratory,
            energyHistory: f.energy, menstrualDays: f.menstrual,
            todayCalories: 0, todayExerciseMinutes: 0,
            profile: UserProfile(), asOf: asOf ?? todayDate
        )
    }

    static func run(_ name: String, _ body: () -> Void) {
        let before = failures
        body()
        let mark = failures == before ? "✅" : "❌"
        print("\(mark) \(name)")
    }

    // MARK: - 入口

    static func main() {
        for key in ["profileHeight", "profileWeight", "profileAge", "profileBodyFat",
                    "profileMuscle", "profileBone", "profileBMR", "preferredExercises",
                    "trainingGoal", "userGender"] {
            UserDefaults.standard.removeObject(forKey: key)
        }

        run("1. 达到个人基线 ≈ 80 分档，不再虚高到'状态极佳'") {
            let r = evaluate(fixture())
            checkEqual(r.dataCoverage, 100, "完整数据覆盖度")
            check(r.totalScore >= 78 && r.totalScore <= 85, "基线人总分应落在 78–85，实际 \(r.totalScore)")
            check(r.recommendation.contains("状态良好"), "基线人推荐应为状态良好，实际 \(r.recommendation)")
            check(r.hrvScore >= 80 && r.hrvScore <= 86, "基线 HRV 子分约 80–85，实际 \(r.hrvScore)")
            checkEqual(r.rhrScore, 80, "基线静息心率子分为 80")
        }

        run("2. 今天更高的 HRV / 更低的 RHR 被采纳并合理抬分") {
            var f = fixture()
            let before = evaluate(f)
            f.hrv[todayDate] = 75
            f.rhr[todayDate] = 56
            let after = evaluate(f)
            checkEqual(after.todayHRV, 75, "今日 HRV 被采纳")
            checkEqual(after.todayRHR, 56, "今日 RHR 被采纳")
            check(after.totalScore >= 85, "状态明显变好应达到 ≥85，实际 \(after.totalScore)")
            check(after.totalScore > before.totalScore + 3, "应高于基线日 \(before.totalScore) 分，实际 \(after.totalScore)")
            check(after.recommendation.contains("状态极佳"), "高分推荐状态极佳，实际 \(after.recommendation)")
        }

        run("3. 完全没有数据时不产出虚假高分") {
            let r = evaluate(Fixture())
            checkEqual(r.dataCoverage, 0, "覆盖度")
            checkEqual(r.totalScore, 0, "总分")
            checkEqual(r.hrvScore, -1, "HRV 缺失记 -1")
            checkEqual(r.rhrScore, -1, "RHR 缺失记 -1")
            checkEqual(r.baselineScore, -1, "基础指标缺失记 -1")
            checkEqual(r.sleepLoadScore, -1, "睡眠与负荷缺失记 -1")
            checkEqual(r.isForcedRest, false, "无数据不算强制休息")
            check(r.recommendation.contains("暂无足够"), "提示无数据，实际 \(r.recommendation)")
            check(r.warnings.contains { $0.contains("没有可用的健康数据") }, "应有缺失警告")
        }

        run("4. 只有 HRV 时覆盖率 30%，且保守封顶 74") {
            var f = Fixture()
            f.hrv = fixture().hrv
            let r = evaluate(f)
            checkEqual(r.dataCoverage, 30, "覆盖度")
            check(r.totalScore <= 74, "单一指标不得给出最高档，实际 \(r.totalScore)")
            check(r.warnings.contains { $0.contains("仅覆盖 30%") }, "应有低覆盖警告")
            checkEqual(r.rhrScore, -1, "RHR 不计分")
        }

        run("5. 经期第 2 天 + 血氧 88%：强制休息优先于经期建议") {
            UserDefaults.standard.set("female", forKey: "userGender")
            defer { UserDefaults.standard.removeObject(forKey: "userGender") }
            var f = fixture(spo2: 88)
            f.menstrual = [day(-1), todayDate]
            let r = evaluate(f)
            checkEqual(r.cycleInfo?.phase, .menstrual, "周期阶段")
            checkEqual(r.cycleInfo?.cycleDay, 2, "周期日")
            checkEqual(r.isForcedRest, true, "触发强制休息")
            check(r.totalScore <= 39, "强制休息封顶 39，实际 \(r.totalScore)")
            check(r.recommendation.contains("完全休息"), "推荐完全休息，实际 \(r.recommendation)")
            check(!r.recommendation.contains("散步") && !r.recommendation.contains("经期"), "不得再给经期散步建议")
            check(r.warnings.contains { $0.contains("血氧低于90%") }, "应有血氧警告")
        }

        run("6. 昨晚睡眠不足 4 小时：强制休息，不再给 45 分") {
            let r = evaluate(fixture(sleepHours: 3.5))
            checkEqual(r.isForcedRest, true, "触发强制休息")
            check(r.totalScore <= 39, "封顶 39，实际 \(r.totalScore)")
            check(r.recommendation.contains("完全休息"), "推荐完全休息，实际 \(r.recommendation)")
            check(r.warnings.contains { $0.contains("昨晚睡眠不足4小时") }, "应有睡眠红线警告")
        }

        run("7. HRV 骤降 + 静息心率飙升：红线生效") {
            var f = Fixture()
            for i in 1...29 {
                let d = day(-i)
                f.hrv[d] = 60; f.rhr[d] = 55; f.sleep[d] = 7.5
                f.oxygen[d] = 98; f.respiratory[d] = 15; f.energy[d] = 100
            }
            f.hrv[todayDate] = 40; f.rhr[todayDate] = 65; f.sleep[todayDate] = 7.5
            f.oxygen[todayDate] = 98; f.respiratory[todayDate] = 15; f.energy[todayDate] = 100
            let r = evaluate(f)
            checkEqual(r.isForcedRest, true, "触发强制休息")
            check(r.totalScore <= 39, "封顶 39，实际 \(r.totalScore)")
            check(r.warnings.contains { $0.contains("HRV大幅下降") }, "应有 HRV/RHR 红线警告")
        }

        run("8. 黄体期：RHR 基线 +2 且不叠加趋势惩罚（女性）") {
            UserDefaults.standard.set("female", forKey: "userGender")
            defer { UserDefaults.standard.removeObject(forKey: "userGender") }
            var f = Fixture()
            for i in 0..<30 {
                let d = day(-i)
                f.hrv[d] = 60; f.rhr[d] = 60; f.sleep[d] = 7.5
                f.oxygen[d] = 98; f.respiratory[d] = 15; f.energy[d] = 100
            }
            // 近 7 天 RHR 从 60 升到 66（每天 +1，今天 66）
            for idx in 0..<7 {
                f.rhr[day(-(6 - idx))] = Double(60 + idx)
            }
            // 上一周期今天-49..-45，本周期今天-21..-17 → 周期第 22 天，黄体期
            f.menstrual = Set((45...49).map { day(-$0) } + (17...21).map { day(-$0) })
            let r = evaluate(f)
            checkEqual(r.cycleInfo?.phase, .luteal, "周期阶段")
            checkEqual(r.cycleInfo?.cycleDay, 22, "周期日")
            checkEqual(r.rhrScore, 53, "黄体期 RHR 子分 = 44*0.75 + 80*0.25")
            check(!r.warnings.contains { $0.contains("静息心率") }, "黄体期不应报静息心率趋势警告：\(r.warnings)")
            checkEqual(r.isForcedRest, false, "黄体期不应误触红线")
        }

        run("9. 同一组 RHR 数据在非黄体期会扣趋势分并给警告") {
            var f = Fixture()
            for i in 0..<30 {
                let d = day(-i)
                f.hrv[d] = 60; f.rhr[d] = 60; f.sleep[d] = 7.5
                f.oxygen[d] = 98; f.respiratory[d] = 15; f.energy[d] = 100
            }
            for idx in 0..<7 {
                f.rhr[day(-(6 - idx))] = Double(60 + idx)
            }
            let r = evaluate(f)
            checkEqual(r.cycleInfo == nil, true, "男性不做周期修正")
            checkEqual(r.rhrScore, 33, "非黄体期 RHR 子分 = 26*0.75 + 55*0.25")
            check(r.warnings.contains { $0.contains("静息心率有上升趋势") }, "应有趋势警告：\(r.warnings)")
        }

        run("10. 7 天只测到 1 晚 5 小时：缺测夜按平均缺口补齐睡眠负债") {
            var f = Fixture()
            f.sleep[todayDate] = 5.0
            let r = evaluate(f)
            check(abs(r.sleepDebt - 17.5) < 0.001, "睡眠负债应为 (7.5-5)*7 = 17.5，实际 \(r.sleepDebt)")
            check(r.warnings.contains { $0.contains("睡眠负债 17.5") }, "应有睡眠负债警告")
        }

        run("11. 历史回放以 asOf 为锚点计算连续运动天数") {
            let past = day(-10)
            var f = Fixture()
            for i in 0...10 {
                let d = day(-10 - i)
                f.hrv[d] = 60; f.rhr[d] = 60; f.sleep[d] = 7.5
                f.oxygen[d] = 98; f.respiratory[d] = 15
            }
            for k in 1...4 { f.energy[day(-10 - k)] = 300 }
            f.energy[day(-15)] = 100
            let r = evaluate(f, asOf: past)
            checkEqual(r.consecutiveDays, 4, "回放到过去某天时连续运动天数")
            checkEqual(evaluate(f).consecutiveDays, 0, "以真实今天评估时不应沿用旧的连续天数")
        }

        run("12. 趋势回归使用真实日期，不受缺测日扭曲") {
            let s = TrendAnalyzer.slope(points: [(0, 0), (2, 1), (4, 2)])
            check(abs(s - 0.5) < 1e-9, "隔天采样每自然日 +0.5，实际 \(s)")
            check(abs(TrendAnalyzer.slope([0, 1, 2]) - 1.0) < 1e-9, "等间隔版本每点 +1")
        }

        run("13. 缺少血氧/呼吸时不按 60 分兜底，而是从权重中剔除") {
            var f = fixture()
            f.oxygen = [:]
            f.respiratory = [:]
            let r = evaluate(f)
            checkEqual(r.baselineScore, -1, "基础指标未计入")
            checkEqual(r.dataCoverage, 85, "剩余权重 30+25+30")
            check(r.totalScore >= 78 && r.totalScore <= 86, "总分不被 60 分拖累，实际 \(r.totalScore)")
        }

        run("14. HRV 基线不足 4 天时不计分并说明原因") {
            let r = evaluate(fixture(days: 4))
            checkEqual(r.hrvScore, -1, "HRV 子分缺失")
            checkEqual(r.rhrScore, -1, "RHR 同样只有 3 天基线，不计分")
            check(r.warnings.contains { $0.contains("HRV 基线数据不足") }, "应说明基线不足：\(r.warnings)")
            checkEqual(r.dataCoverage, 45, "仅剩基础指标 15 + 睡眠与负荷 30")
        }

        print("\n===== 测试完成：通过 \(passed) 项断言，失败 \(failures) 项 =====")
        exit(failures == 0 ? 0 : 1)
    }
}
