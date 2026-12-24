import Foundation
import Darwin

// MARK: - 测试用内存钥匙串

final class MemoryKeyStore: APIKeyStoring {
    var key: String?
    init(key: String? = nil) { self.key = key }
    func readKey() -> String? { key }
    func saveKey(_ newKey: String) throws { key = newKey }
    func deleteKey() { key = nil }
}

@main
struct AITests {
    static var failures = 0
    static var checks = 0
    static let mockBase = ProcessInfo.processInfo.environment["AI_MOCK_BASE"] ?? "http://127.0.0.1:18765"

    static func check(_ condition: Bool, _ message: String, line: UInt = #line) {
        checks += 1
        if !condition {
            failures += 1
            print("  ✗ [line \(line)] \(message)")
        }
    }

    static func equal<T: Equatable>(_ actual: T, _ expected: T, _ label: String, line: UInt = #line) {
        checks += 1
        if actual != expected {
            failures += 1
            print("  ✗ [line \(line)] \(label)：期望 \(expected)，实际 \(actual)")
        }
    }

    static func section(_ title: String) { print("▶ \(title)") }

    static func main() async {
        testEndpoints()
        testConfigStore()
        testSnapshot()
        testPrompts()
        testReportFormat()
        await testClient()
        print("\n================================")
        print("通过 \(checks - failures)/\(checks) 项检查")
        if failures > 0 {
            print("❌ 失败 \(failures) 项")
            exit(1)
        }
        print("✅ 全部通过")
        exit(0)
    }

    // MARK: - 1. endpoint()

    static func testEndpoints() {
        section("endpoint() 地址归一与安全校验")
        func endpoint(_ base: String) throws -> String {
            try AIClient.endpoint(baseURL: base).absoluteString
        }
        check((try? endpoint("https://api.openai.com")) == "https://api.openai.com/v1/chat/completions", "无路径补 /v1 并追加 /chat/completions")
        check((try? endpoint("https://api.openai.com/")) == "https://api.openai.com/v1/chat/completions", "末尾斜杠被去掉")
        check((try? endpoint("https://api.openai.com/v1/")) == "https://api.openai.com/v1/chat/completions", "/v1/ 归一")
        check((try? endpoint("https://api.openai.com/v1/chat/completions")) == "https://api.openai.com/v1/chat/completions", "已是完整端点保持不变")
        check((try? endpoint("https://api.deepseek.com/v1")) == "https://api.deepseek.com/v1/chat/completions", "DeepSeek 预设地址")
        check((try? endpoint("https://gateway.example.com/openai/v1")) == "https://gateway.example.com/openai/v1/chat/completions", "自定义网关子路径保留")
        check((try? endpoint("  https://api.openai.com/v1  ")) == "https://api.openai.com/v1/chat/completions", "首尾空白被去除")
        check((try? endpoint("http://localhost:8000/v1")) == "http://localhost:8000/v1/chat/completions", "本机 localhost http 放行")
        check((try? endpoint("http://127.0.0.1:18765/ok/v1")) == "http://127.0.0.1:18765/ok/v1/chat/completions", "本机 127.0.0.1 http 放行")
        check((try? endpoint("https://api.openai.com/v1/chat/completions/")) == "https://api.openai.com/v1/chat/completions", "完整端点末尾斜杠归一")

        func expectError(_ base: String, _ expected: AIError, _ label: String) {
            do {
                let url = try AIClient.endpoint(baseURL: base)
                check(false, "\(label)：应被拒绝，却得到 \(url.absoluteString)")
            } catch let error as AIError {
                equal(error, expected, label)
            } catch {
                check(false, "\(label)：非预期错误类型 \(error)")
            }
        }
        expectError("http://api.openai.com/v1", .insecureURL, "公网 http 应拒绝")
        expectError("http://192.168.1.10:8000/v1", .insecureURL, "局域网 http 应拒绝")
        expectError("ftp://example.com/v1", .invalidURL, "非 http(s) 协议应拒绝")
        expectError("", .invalidURL, "空地址应拒绝")
        expectError("   ", .invalidURL, "空白地址应拒绝")
        expectError("not a url", .invalidURL, "非法地址应拒绝")
        expectError("https://", .invalidURL, "缺少主机应拒绝")
        expectError("https://api.openai.com/v1?x=1", .invalidURL, "带 query 应拒绝")
        expectError("https://api.openai.com/v1#frag", .invalidURL, "带 fragment 应拒绝")
    }

    // MARK: - 2. 配置存储

    static func testConfigStore() {
        section("配置存储：联通测试门槛、指纹与凭据")
        let suiteName = "smartsport.ai.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let keyStore = MemoryKeyStore()
        let store = AIConfigurationStore(defaults: defaults, keyStore: keyStore)

        check(!store.isVerified, "初始未验证")
        check(!store.hasStoredConfig, "初始无配置")
        check(store.includeBodyComposition, "身体成分默认包含")
        check(!store.consentGranted, "首次外发确认默认未同意")

        let config = AIConfiguration(baseURL: "https://api.openai.com/v1", model: "gpt-4o-mini", providerName: "OpenAI")
        do {
            try store.saveVerified(configuration: config, apiKey: "  sk-test-123  ")
        } catch {
            check(false, "saveVerified 不应抛错：\(error)")
        }
        check(store.isVerified, "保存后通过验证")
        equal(store.configuration?.model, "gpt-4o-mini", "配置已持久化")
        equal(store.apiKey, "sk-test-123", "Key 去除首尾空白后保存并读回")
        equal(keyStore.key, "sk-test-123", "Key 写入注入的钥匙串")
        check(store.verifiedAt != nil, "记录了验证时间")
        let storedStrings = defaults.dictionaryRepresentation().values.compactMap { $0 as? String }
        check(!storedStrings.contains(where: { $0.contains("sk-test-123") }), "UserDefaults 中不应出现明文 Key")

        // 改 Key → 指纹失效
        keyStore.key = "sk-test-456"
        check(!store.isVerified, "Key 改变后必须重新做联通测试")
        keyStore.key = "sk-test-123"
        check(store.isVerified, "Key 恢复后验证状态恢复")

        // 改模型/地址（保存时）→ 新配置通过验证；但直接篡改配置不更新指纹 → 失效
        let config2 = AIConfiguration(baseURL: "https://api.deepseek.com/v1", model: "deepseek-chat", providerName: "DeepSeek")
        try? store.saveVerified(configuration: config2, apiKey: "sk-test-123")
        check(store.isVerified, "新配置重新保存后通过验证")
        if let data = try? JSONEncoder().encode(config) {
            defaults.set(data, forKey: "aiConfiguration")
        }
        check(!store.isVerified, "配置被改动（未重新测试）后必须失效")
        check(store.hasStoredConfig, "仍视为有已保存配置")

        // 指纹性质
        let c1 = AIConfiguration(baseURL: "https://api.openai.com/v1", model: "gpt-4o-mini", providerName: nil)
        let f1 = AIFingerprint.make(configuration: c1, apiKey: "k")
        let f2 = AIFingerprint.make(configuration: AIConfiguration(baseURL: "https://api.openai.com/v1", model: "gpt-4o", providerName: nil), apiKey: "k")
        let f3 = AIFingerprint.make(configuration: c1, apiKey: "k2")
        let f4 = AIFingerprint.make(configuration: AIConfiguration(baseURL: "https://api.openai.com/v1", model: "gpt-4o-mini", providerName: "OpenAI"), apiKey: "k")
        let f5 = AIFingerprint.make(configuration: AIConfiguration(baseURL: "https://api.deepseek.com/v1", model: "gpt-4o-mini", providerName: nil), apiKey: "k")
        equal(f1.count, 64, "SHA-256 十六进制长度")
        equal(f1, f4, "指纹不受展示名 providerName 影响")
        check(f1 != f2, "模型不同则指纹不同")
        check(f1 != f3, "Key 不同则指纹不同")
        check(f1 != f5, "Base URL 不同则指纹不同")

        // 预设与预设识别
        equal(AIProviderPreset.suggestedPreset(for: config)?.id, "openai", "预设地址能反查服务商")
        check(AIProviderPreset.suggestedPreset(for: AIConfiguration(baseURL: "https://my.gateway.example.com/api", model: "m", providerName: nil)) == nil, "未知地址回落到自定义")
        check(AIProviderPreset.selectable.contains(where: { $0.id == "custom" }), "可选列表包含自定义")
        check(AIProviderPreset.all.allSatisfy { $0.baseURL.hasPrefix("https://") }, "所有内置预设都是 HTTPS")

        // 清除
        store.consentGranted = true
        store.includeBodyComposition = false
        store.clear()
        check(!store.isVerified, "clear() 后未验证")
        check(store.configuration == nil, "clear() 后无配置")
        check(store.apiKey == nil, "clear() 后无 Key")
        check(store.verifiedAt == nil, "clear() 后无验证时间")
        check(store.consentGranted, "clear() 不重置首次外发确认")
        check(!store.includeBodyComposition, "clear() 不改动身体成分开关")
        defaults.removePersistentDomain(forName: suiteName)
    }

    // MARK: - 3. 快照构建

    static func testSnapshot() {
        section("AISnapshotBuilder：日级快照、口径一致性、隐私开关")
        let std = UserDefaults.standard
        let keys = ["trainingGoal", "preferredExercises", "profileHeight", "profileWeight", "profileAge", "profileBodyFat", "profileMuscle", "profileBone", "userGender"]
        let backup: [String: Any?] = Dictionary(uniqueKeysWithValues: keys.map { ($0, std.object(forKey: $0)) })
        defer {
            for key in keys {
                if let old = backup[key] ?? nil { std.set(old, forKey: key) } else { std.removeObject(forKey: key) }
            }
        }
        std.set("muscle", forKey: "trainingGoal")
        std.set(["跑步", "力量训练"], forKey: "preferredExercises")
        std.set(175.0, forKey: "profileHeight")
        std.set(70.0, forKey: "profileWeight")
        std.set(30, forKey: "profileAge")
        std.set(18.0, forKey: "profileBodyFat")
        std.set(33.0, forKey: "profileMuscle")
        std.set(3.0, forKey: "profileBone")
        std.set("male", forKey: "userGender")

        let cal = Calendar.current
        let asOf = cal.startOfDay(for: Date())
        func day(_ offset: Int) -> Date { cal.date(byAdding: .day, value: -offset, to: asOf)! }
        let formatter = DateFormatter()
        formatter.calendar = cal
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = cal.timeZone
        formatter.dateFormat = "yyyy-MM-dd"

        var hrv: [Date: Double] = [:]
        var rhr: [Date: Double] = [:]
        var sleep: [Date: Double] = [:]
        var oxygen: [Date: Double] = [:]
        var respiratory: [Date: Double] = [:]
        var energy: [Date: Double] = [:]
        var exercise: [Date: Double] = [:]
        for i in 0..<45 {
            let d = day(i)
            hrv[d] = 55 + Double((i * 7) % 11) - 5
            rhr[d] = 54 + Double((i * 3) % 5) - 2
            sleep[d] = 7.2 + Double(i % 4) * 0.3
            oxygen[d] = 97.5
            respiratory[d] = 14.5
            energy[d] = 380 + Double(i % 6) * 20
            exercise[d] = 25 + Double(i % 5) * 5
        }
        let profile = UserProfile()
        let input = AISnapshotInput(
            asOf: asOf,
            rangeDays: 14,
            profile: profile,
            hrvHistory: hrv,
            rhrHistory: rhr,
            sleepHistory: sleep,
            oxygenHistory: oxygen,
            respiratoryHistory: respiratory,
            energyHistory: energy,
            exerciseHistory: exercise,
            menstrualDays: [],
            todayCalories: 520,
            todayExerciseMinutes: 50,
            includeBodyComposition: true
        )
        let snap = AISnapshotBuilder.build(input)

        equal(snap.days.count, 14, "14 天范围输出 14 条日数据")
        equal(snap.days.first?.date, formatter.string(from: day(13)), "首日为 asOf-13 天")
        equal(snap.days.last?.date, formatter.string(from: asOf), "末日为 asOf 当天")
        check(snap.days.allSatisfy { !$0.weekday.isEmpty }, "每天都有星期文案")
        equal(snap.days.map { $0.date }, snap.days.map { $0.date }.sorted(), "日期升序")
        equal(snap.profile.trainingGoal, "增肌", "训练目标映射为中文")
        equal(snap.profile.preferredExercises, ["跑步", "力量训练"], "运动偏好保留")
        equal(snap.profile.weightKg, 70.0, "体重纳入快照")
        check(abs((snap.profile.bmi ?? 0) - 22.9) < 0.001, "BMI 四舍五入到 1 位（22.9）")
        check(snap.profile.bodyCompositionIncluded, "身体成分开关为 true")
        equal(snap.meta.rangeDays, 14, "meta.rangeDays")
        equal(snap.meta.snapshotDate, formatter.string(from: asOf), "meta.snapshotDate")
        equal(snap.summary.daysInRange, 14, "summary.daysInRange")
        equal(snap.summary.daysWithScore, 14, "14 天完整数据都有评分")
        equal(snap.summary.latestScore, snap.days.last?.totalScore, "latestScore 取最后一天")
        check(snap.summary.averageScore != nil, "有平均分")
        equal(snap.days.last?.exerciseMinutes, 50.0, "今天锻炼分钟取传入的 todayExerciseMinutes")
        equal(snap.days.last?.activeEnergyKcal, 520.0, "今天活动能量取传入的 todayCalories")
        equal(snap.days.dropLast().last?.exerciseMinutes, exercise[day(1)].map { ($0 * 10).rounded() / 10 }, "历史日锻炼分钟取字典值")

        // 与引擎逐日回放一致
        let engine = RecoveryEngine()
        for index in [0, 6, 13] {
            let d = snap.days[index]
            let dayStart = cal.startOfDay(for: formatter.date(from: d.date)!)
            let isToday = index == 13
            let result = engine.evaluate(
                hrvHistory: hrv, rhrHistory: rhr, sleepHistory: sleep,
                oxygenHistory: oxygen, respiratoryHistory: respiratory,
                energyHistory: energy, menstrualDays: [],
                todayCalories: isToday ? 520 : (energy[dayStart] ?? 0),
                todayExerciseMinutes: isToday ? 50 : (exercise[dayStart] ?? 0),
                profile: profile, asOf: dayStart
            )
            equal(d.totalScore, result.totalScore, "第 \(index) 天总分与引擎回放一致")
            equal(d.dataCoveragePct, result.dataCoverage, "第 \(index) 天数据完整度一致")
            equal(d.isForcedRest, result.isForcedRest, "第 \(index) 天强制休息标记一致")
            equal(d.hrvScore, result.hrvScore >= 0 ? result.hrvScore : nil, "第 \(index) 天 HRV 子项分一致")
            equal(d.rhrScore, result.rhrScore >= 0 ? result.rhrScore : nil, "第 \(index) 天 RHR 子项分一致")
            equal(d.sleepLoadScore, result.sleepLoadScore, "第 \(index) 天睡眠负荷子项分一致")
        }

        // 身体成分隐私开关
        var hiddenInput = input
        hiddenInput.includeBodyComposition = false
        let hidden = AISnapshotBuilder.build(hiddenInput)
        check(hidden.profile.weightKg == nil && hidden.profile.bmi == nil && hidden.profile.bodyFatPct == nil && hidden.profile.muscleKg == nil && hidden.profile.boneKg == nil && hidden.profile.bmrKcal == nil, "关闭身体成分后相关字段全部省略")
        check(!hidden.profile.bodyCompositionIncluded, "标记身体成分未包含")
        check(hidden.profile.heightCm == 175.0, "身高仍保留")
        equal(hidden.profile.age, 30, "年龄仍保留")
        let hiddenJSON = hidden.jsonString()
        check(!hiddenJSON.contains("weightKg") && !hiddenJSON.contains("bodyFatPct") && !hiddenJSON.contains("bmrKcal") && !hiddenJSON.contains("muscleKg") && !hiddenJSON.contains("boneKg"), "关闭后 JSON 中不出现身体成分键")
        check(!hiddenJSON.contains("\"weightKg\":70"), "JSON 文本不含体重数值字段")

        // JSON 顶层结构
        if let data = snap.jsonString().data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            check(obj["meta"] != nil && obj["profile"] != nil && obj["days"] != nil && obj["summary"] != nil, "JSON 顶层包含 meta/profile/days/summary")
            equal((obj["days"] as? [[String: Any]])?.count, 14, "JSON days 14 条")
        } else {
            check(false, "jsonString() 应输出合法 JSON")
        }

        // 28 天
        var input28 = input
        input28.rangeDays = 28
        let snap28 = AISnapshotBuilder.build(input28)
        equal(snap28.days.count, 28, "28 天范围输出 28 条")
        equal(snap28.days.first?.date, formatter.string(from: day(27)), "28 天首日为 asOf-27 天")
        equal(snap28.summary.daysInRange, 28, "28 天 daysInRange")

        // 空数据
        var emptyInput = AISnapshotInput(asOf: asOf, rangeDays: 14, profile: profile)
        emptyInput.includeBodyComposition = true
        let empty = AISnapshotBuilder.build(emptyInput)
        equal(empty.days.count, 14, "空历史仍输出 14 条日期")
        check(empty.days.allSatisfy { $0.totalScore == 0 && $0.dataCoveragePct == 0 && $0.level == "数据不足" }, "空历史每天 0 分/完整度 0/数据不足")
        equal(empty.summary.daysWithScore, 0, "空历史 daysWithScore 0")
        check(empty.summary.averageScore == nil, "空历史 averageScore 为 nil")
        check(empty.summary.latestScore == nil, "空历史 latestScore 为 nil")
        check(empty.days.allSatisfy { $0.hrvMs == nil && $0.hrvScore == nil && $0.hrvBaselineMs == nil }, "空历史 HRV 相关字段省略")
        check(empty.jsonString().contains("数据不足"), "空历史 JSON 含 数据不足 文案")

        // 等级边界
        equal(AISnapshotBuilder.scoreLevel(100), "状态极佳", "100 分")
        equal(AISnapshotBuilder.scoreLevel(85), "状态极佳", "85 分边界")
        equal(AISnapshotBuilder.scoreLevel(84), "状态良好", "84 分边界")
        equal(AISnapshotBuilder.scoreLevel(70), "状态良好", "70 分边界")
        equal(AISnapshotBuilder.scoreLevel(69), "恢复一般", "69 分边界")
        equal(AISnapshotBuilder.scoreLevel(55), "恢复一般", "55 分边界")
        equal(AISnapshotBuilder.scoreLevel(54), "身体较疲劳", "54 分边界")
        equal(AISnapshotBuilder.scoreLevel(40), "身体较疲劳", "40 分边界")
        equal(AISnapshotBuilder.scoreLevel(39), "需要恢复", "39 分边界")
        equal(AISnapshotBuilder.scoreLevel(0), "需要恢复", "0 分")

        // 目标映射
        equal(AISnapshotBuilder.goalText("lose"), "减脂", "减脂映射")
        equal(AISnapshotBuilder.goalText("muscle"), "增肌", "增肌映射")
        equal(AISnapshotBuilder.goalText("health"), "保持健康", "保持健康映射")
        equal(AISnapshotBuilder.goalText(""), "保持健康", "空目标回落保持健康")
    }

    // MARK: - 4. 提示词

    static func testPrompts() {
        section("提示词：结构、约束与快照注入")
        let messages = AIPrompt.reportMessages(snapshotJSON: "{\"marker\":\"SMARTSPORT-UNIQUE-41\"}", rangeDays: 28)
        equal(messages.count, 2, "两条消息（system + user）")
        equal(messages.first?.role, "system", "第一条是 system")
        equal(messages.last?.role, "user", "第二条是 user")
        let system = messages.first?.content ?? ""
        for fragment in ["## 一句话结论", "## 关键发现", "## 可能的原因与关联", "## 接下来 3–7 天的训练与恢复建议", "## 数据缺口与不确定性", "## 何时需要就医或进一步评估"] {
            check(system.contains(fragment), "系统提示词包含小节：\(fragment)")
        }
        for fragment in ["不要重新计算", "不编造", "【事实】", "【推测】", "不做医疗诊断", "简体中文", "600–900 字", "不要使用 Markdown 表格", "绝不出现 JSON 字段名", "isForcedRest"] {
            check(system.contains(fragment), "系统提示词包含约束：\(fragment)")
        }
        let user = messages.last?.content ?? ""
        check(user.contains("{\"marker\":\"SMARTSPORT-UNIQUE-41\"}"), "用户消息包含完整快照 JSON")
        check(user.contains("近 28 天"), "用户消息包含天数")
        check(user.contains("```json"), "JSON 用代码块包裹")
        check(user.contains("六个二级标题"), "用户消息要求六个二级标题")
        check(user.contains("600–900 字"), "用户消息包含字数要求")
    }

    // MARK: - 4.5 报告渲染格式（纯格式化）

    static func testReportFormat() {
        section("报告渲染格式：分段、标签、编号与字段清洗")
        let raw = """
        **一句话结论**
        今天恢复一般，静息心率偏高。

        ## 关键发现
        - 【事实】总评分 66.6（isForcedRest=true），7 天睡眠负债 24.6 小时。
        - 【数据事实】HRV 得分 65，rhrTrendPerDay=1.71。
        ## 可能的原因与关联
        * 【推测】可能与连续训练有关。

        1. 第一点
        2. 第二点

        ### 接下来 3–7 天的训练与恢复建议
        - 今天只做 15 分钟拉伸。
        - 明后天睡眠 ≥ 8 小时再恢复训练。
        - [事实]：这是方括号标签。

        ## 数据缺口与不确定性
        - 呼吸频率缺失。

        ## 何时需要就医或进一步评估
        - 静息心率持续升高并伴胸闷时就医。
        """
        let sections = AIReportFormat.sections(from: raw)
        equal(sections.count, 6, "解析出 6 个小节")
        equal(sections.map { $0.kind }, [.conclusion, .findings, .causes, .advice, .gaps, .redFlags], "小节类型按标题识别")
        equal(sections[0].title, "一句话结论", "加粗标题识别")
        check(sections[0].items.count == 1 && !sections[0].items[0].isBullet, "结论是段落")
        equal(sections[1].items.count, 2, "关键发现两条列表")
        equal(sections[1].items[0].tag, .fact, "【事实】标签")
        equal(sections[1].items[1].tag, .fact, "【数据事实】也算事实")
        check(sections[1].items[0].text.contains("已触发强制休息条件"), "条目解析时已把 isForcedRest=true 翻成中文")
        check(!sections[1].items[0].text.contains("isForcedRest"), "原始条目文本不含字段名")
        equal(sections[2].items.count, 3, "原因节包含 1 条推测 + 2 条编号列表")
        equal(sections[2].items[0].tag, .guess, "【推测】标签")
        equal(sections[2].items[1].tag, .none, "编号列表不带标签")
        equal(sections[2].items[2].text, "第二点", "编号列表去掉序号")
        check(sections[2].items[2].text == "第二点" && sections[1].items.count == 2, "编号列表不会并进上一节")
        equal(sections[3].items.count, 3, "建议三条")
        equal(sections[3].items[2].tag, .fact, "方括号标签也能识别")
        equal(sections[3].items[2].text, "这是方括号标签。", "标签后的冒号被去掉")
        check(AIReportFormat.sections(from: "").isEmpty, "空文本 → 无小节")
        check(AIReportFormat.sections(from: "   \n\n  ").isEmpty, "纯空白 → 无小节")

        let dirty = "今天 isForcedRest=true，rhrTrendPerDay=1.71，hrvScore 65，sleepDebt7dHours：24.6 小时，dataCoveragePct 85%，训练目标=减脂，另有 isForcedRest=false 的情况。"
        let clean = AIReportFormat.clean(dirty)
        for fragment in ["已触发强制休息条件", "静息心率趋势：1.71", "HRV 得分 65", "7 天睡眠负债：24.6 小时", "数据完整度 85%", "训练目标：减脂", "未触发强制休息条件"] {
            check(clean.contains(fragment), "清洗后包含「\(fragment)」（实际：\(clean)）")
        }
        for banned in ["isForcedRest", "rhrTrendPerDay", "hrvScore", "sleepDebt7dHours", "dataCoveragePct", "true", "false"] {
            check(!clean.contains(banned), "清洗后不再出现「\(banned)」")
        }

        let rebuilt = AIReportFormat.cleanedMarkdown(raw)
        check(rebuilt.contains("## 一句话结论"), "重建 Markdown 保留标题")
        check(rebuilt.contains("- 【事实】总评分 66.6"), "重建后推断/事实标签保留在条目开头")
        check(rebuilt.contains("- 今天只做 15 分钟拉伸。"), "无标签条目重建后不带标签")
        check(!rebuilt.contains("isForcedRest"), "重建 Markdown 不含字段名")
        check(rebuilt.contains("1.71"), "重建时数值保留")
    }

    // MARK: - 5. 异步客户端（接本地 mock）

    static func bodyBadRequest(_ error: AIError) -> String? {
        if case .badRequest(let message) = error { return message }
        return nil
    }

    static func testClient() async {
        section("AIClient：对本地 mock 的联通、生成与错误映射")

        // 先确认 mock 服务在线
        do {
            let url = URL(string: "\(mockBase)/_health")!
            let (_, resp) = try await URLSession.shared.data(from: url)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
                check(false, "mock 服务不可用，请先运行：python3 Tests/ai_mock_server.py 18765")
                return
            }
        } catch {
            check(false, "mock 服务不可达（\(mockBase)）：\(error)")
            return
        }

        let client = AIClient()
        let okConfig = AIConfiguration(baseURL: "\(mockBase)/ok/v1", model: "gpt-4o-mini", providerName: nil)

        // 联通测试
        do {
            try await client.testConnection(configuration: okConfig, apiKey: "sk-test-123")
            check(true, "联通测试成功")
        } catch {
            check(false, "联通测试不应失败：\(error)")
        }
        do {
            try await client.testConnection(configuration: AIConfiguration(baseURL: "\(mockBase)/badkey/v1", model: "gpt-4o-mini", providerName: nil), apiKey: "sk-test-123")
            check(false, "401 应让联通测试失败")
        } catch let error as AIError {
            equal(error, .unauthorized, "401 → .unauthorized")
        } catch {
            check(false, "401 应映射为 AIError：\(error)")
        }
        do {
            try await client.testConnection(configuration: AIConfiguration(baseURL: "\(mockBase)/nested_ok/v1", model: "gpt-4o-mini", providerName: nil), apiKey: "sk-test-123")
            check(true, "无 usage 的合法 choices 也应通过联通测试")
        } catch {
            check(false, "nested_ok 不应失败：\(error)")
        }

        // 请求体与请求头
        let echoConfig = AIConfiguration(baseURL: "\(mockBase)/echo/v1", model: "gpt-4o-mini", providerName: nil)
        do {
            let out = try await client.generateReport(snapshotJSON: "{\"a\":1}", rangeDays: 14, configuration: echoConfig, apiKey: "sk-test-123")
            for fragment in ["auth=Bearer sk-test-123", "model=gpt-4o-mini", "max_tokens=4096", "temperature=0.3", "stream=false", "messages=2"] {
                check(out.contains(fragment), "echo 响应应包含：\(fragment)（实际：\(out)）")
            }
        } catch {
            check(false, "echo 请求不应失败：\(error)")
        }

        // 400 参数不支持 → 自动去掉 temperature/max_tokens 重试
        do {
            let out = try await client.generateReport(snapshotJSON: "{\"a\":1}", rangeDays: 14, configuration: AIConfiguration(baseURL: "\(mockBase)/fallback/v1", model: "gpt-4o-mini", providerName: nil), apiKey: "sk-test-123")
            equal(out, "fallback-ok|minimal-params", "参数被拒后最小参数重试成功")
        } catch {
            check(false, "fallback 不应失败：\(error)")
        }

        // 其他 400 不重试，直接抛出
        do {
            _ = try await client.generateReport(snapshotJSON: "{}", rangeDays: 14, configuration: AIConfiguration(baseURL: "\(mockBase)/badrequest_other/v1", model: "fake-model", providerName: nil), apiKey: "sk-test-123")
            check(false, "非参数类 400 应失败")
        } catch let error as AIError {
            let message = bodyBadRequest(error)
            check(message?.contains("Invalid model id") == true, "非参数类 400 保留服务端原因（实际：\(error)）")
        } catch {
            check(false, "badrequest_other 应为 AIError：\(error)")
        }

        // 各类 HTTP 错误映射
        func expectGenerate(_ scenario: String, _ label: String, verify: (AIError) -> Bool) async {
            do {
                _ = try await client.generateReport(snapshotJSON: "{}", rangeDays: 14, configuration: AIConfiguration(baseURL: "\(mockBase)/\(scenario)/v1", model: "m", providerName: nil), apiKey: "sk-test-123")
                check(false, "\(label)：应失败却成功")
            } catch let error as AIError {
                check(verify(error), "\(label)：得到 \(error)")
            } catch {
                check(false, "\(label)：应为 AIError，实际 \(error)")
            }
        }
        await expectGenerate("badkey", "401 → .unauthorized") { $0 == .unauthorized }
        await expectGenerate("nobalance", "402 → .insufficientBalance") { $0 == .insufficientBalance }
        await expectGenerate("forbidden", "403 → .forbidden") { $0 == .forbidden }
        await expectGenerate("model404", "404 → .notFound") { $0 == .notFound }
        await expectGenerate("ratelimit", "429 → .rateLimited") { $0 == .rateLimited }
        await expectGenerate("server500", "500 → .serverError(500, _)") {
            if case .serverError(let status, _) = $0 { return status == 500 }
            return false
        }
        await expectGenerate("teapot", "418 → .http(418, _)") {
            if case .http(let status, _) = $0 { return status == 418 }
            return false
        }
        await expectGenerate("invalid", "200 非 JSON → .invalidResponse") { $0 == .invalidResponse }
        await expectGenerate("invalid_choices", "200 choices 为空 → .invalidResponse") { $0 == .invalidResponse }
        await expectGenerate("error_in_200", "200 含 error 字段 → .http(200, _)") {
            if case .http(let status, _) = $0 { return status == 200 }
            return false
        }
        await expectGenerate("sse", "200 SSE → .invalidResponse（非流式）") { $0 == .invalidResponse }
        await expectGenerate("empty", "200 空 content → .emptyResponse") { $0 == .emptyResponse }
        await expectGenerate("truncated", "finish_reason=length 的截断输出 → .truncated") { $0 == .truncated }

        // 超时
        let fastClient = AIClient(testTimeout: 0.5, reportTimeout: 0.5)
        do {
            try await fastClient.testConnection(configuration: AIConfiguration(baseURL: "\(mockBase)/slow/v1", model: "m", providerName: nil), apiKey: "sk-test-123")
            check(false, "慢接口应触发超时")
        } catch let error as AIError {
            equal(error, .timeout, "超时 → .timeout")
        } catch {
            check(false, "超时应为 AIError.timeout，实际 \(error)")
        }

        // 本地参数校验（不发请求）
        do {
            try await client.testConnection(configuration: okConfig, apiKey: "   ")
            check(false, "空 Key 应被拒绝")
        } catch let error as AIError {
            equal(error, .missingAPIKey, "空 Key → .missingAPIKey")
        } catch {
            check(false, "空 Key 应为 AIError：\(error)")
        }
        do {
            try await client.testConnection(configuration: AIConfiguration(baseURL: "\(mockBase)/ok/v1", model: "  ", providerName: nil), apiKey: "sk-test-123")
            check(false, "空模型名应被拒绝")
        } catch let error as AIError {
            equal(error, .missingModel, "空模型名 → .missingModel")
        } catch {
            check(false, "空模型名应为 AIError：\(error)")
        }
        do {
            try await client.testConnection(configuration: AIConfiguration(baseURL: "http://example.com/v1", model: "m", providerName: nil), apiKey: "sk-test-123")
            check(false, "非本机 HTTP 应被拒绝")
        } catch let error as AIError {
            equal(error, .insecureURL, "非本机 HTTP → .insecureURL")
        } catch {
            check(false, "非本机 HTTP 应为 AIError：\(error)")
        }

        // 错误文案可读性（不含原始 Key）
        let unauthorizedText = AIError.unauthorized.errorDescription ?? ""
        check(unauthorizedText.contains("401"), "401 文案包含状态码")
        check(!unauthorizedText.contains("sk-test-123"), "错误文案不应泄露 API Key")
    }
}
