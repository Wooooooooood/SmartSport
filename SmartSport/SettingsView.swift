import SwiftUI

struct SettingsView: View {

    @AppStorage("userGender") private var gender = "male"
    /// 「个性化配置」总开关：默认关闭；关闭时整个 AI 接口配置区不出现，也不使用 AI 分析。
    @AppStorage("aiPersonalizationEnabled") private var personalizationEnabled = false
    @State private var height = ""
    @State private var age = ""
    @State private var weight = ""
    @State private var bodyFat = ""
    @State private var bmr = ""
    @State private var muscle = ""
    @State private var bone = ""
    @State private var preferredExercises: Set<String> = []
    @State private var detectedExercises: [String] = []
    @State private var trainingGoal = "health"
    @State private var showSaveAlert = false
    @State private var savedProfile = UserProfile()

    private let accent = AppTheme.brand
    private let exerciseOptions = ["跑步", "游泳", "骑行", "快走/散步", "徒步", "力量训练", "高强度间歇训练", "瑜伽/拉伸", "普拉提", "舞蹈", "太极", "球类运动", "划船机", "椭圆机", "爬楼梯/踏步机", "滑雪", "跳绳", "整理放松"]

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()
            DSPageWash()

            ScrollView {
                VStack(spacing: 14) {

                    HStack(alignment: .center) {
                        DSPageTitle(title: "设置", subtitle: "身体档案、训练偏好与个性化配置")
                        Spacer(minLength: 8)
                    }
                    .padding(.top, 6)
                    .padding(.bottom, 2)

                    statusCard

                    SettingSection(title: "基础信息", subtitle: "性别影响基础代谢估算与评分标准") {
                        HStack(spacing: 12) {
                            GenderButton(title: "男生", icon: "figure.stand", isSelected: gender == "male") {
                                gender = "male"
                            }
                            GenderButton(title: "女生", icon: "figure.stand.dress", isSelected: gender == "female") {
                                gender = "female"
                            }
                        }
                    }

                    SettingSection(title: "训练目标", subtitle: "决定推荐项目的侧重点") {
                        HStack(spacing: 10) {
                            goalButton(title: "减脂", value: "lose", icon: "flame.fill")
                            goalButton(title: "增肌", value: "muscle", icon: "dumbbell.fill")
                            goalButton(title: "保持健康", value: "health", icon: "heart.fill")
                        }
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "info.circle.fill")
                                .font(.caption2)
                                .foregroundColor(AppTheme.brandInk)
                                .padding(.top, 1)
                            Text(goalDescription)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                    }

                    SettingSection(title: "运动偏好", subtitle: "可多选，推荐会优先从你选的项目里挑") {
                        if !detectedExercises.isEmpty {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "applewatch")
                                    .font(.caption)
                                    .foregroundColor(AppTheme.brandInk)
                                    .padding(.top, 1)
                                Text("已从手表读取到你练过：\(detectedExercises.joined(separator: "、"))，已自动勾选")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AppTheme.brand.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            ForEach(exerciseOptions, id: \.self) { item in
                                exerciseChip(item)
                            }
                        }
                        if preferredExercises.isEmpty {
                            Text("不选择则按默认项目推荐")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    SettingSection(title: "长期数据", subtitle: "身高与年龄 · 不常变化") {
                        NumberInputRow(title: "身高", text: $height, unit: "cm")
                        Divider().overlay(Color.primary.opacity(0.06))
                        NumberInputRow(title: "年龄", text: $age, unit: "岁")
                    }

                    SettingSection(title: "每周数据", subtitle: "建议每 7 天更新一次，评分会更准") {
                        NumberInputRow(title: "体重", text: $weight, unit: "kg")
                        Divider().overlay(Color.primary.opacity(0.06))
                        NumberInputRow(title: "体脂率", text: $bodyFat, unit: "%")
                        Divider().overlay(Color.primary.opacity(0.06))
                        NumberInputRow(title: "肌肉量", text: $muscle, unit: "kg")
                        Divider().overlay(Color.primary.opacity(0.06))
                        NumberInputRow(title: "骨盐量", text: $bone, unit: "kg")
                        Divider().overlay(Color.primary.opacity(0.06))
                        NumberInputRow(title: "基础代谢率", text: $bmr, unit: "千卡（选填）")
                    }

                    SettingSection(title: "自动计算", subtitle: "根据已保存的数据实时估算") {
                        InfoRow(title: "BMI", value: savedProfile.bmi > 0 ? String(format: "%.1f（%@）", savedProfile.bmi, savedProfile.bmiCategory) : "保存后自动计算")
                        Divider().overlay(Color.primary.opacity(0.06))
                        InfoRow(title: "基础代谢率", value: savedProfile.bmr > 0 ? "\(Int(savedProfile.bmr)) 千卡/天" : "保存后自动估算")
                        Divider().overlay(Color.primary.opacity(0.06))
                        InfoRow(title: "每日运动消耗目标", value: "\(Int(savedProfile.calorieTarget)) 千卡")
                        Divider().overlay(Color.primary.opacity(0.06))
                        InfoRow(title: "体脂率状态", value: savedProfile.bodyFatStatus)
                    }

                    DSPrimaryButton(title: "保存并更新计算", icon: "checkmark.circle.fill", action: save)
                        .padding(.top, 4)

                    // 个性化配置放在页面最底部：默认关闭，打开后才显示 AI 接口配置。
                    SettingSection(title: "个性化配置", subtitle: "默认关闭 · 按需开启") {
                        Toggle(isOn: $personalizationEnabled) {
                            HStack(alignment: .top, spacing: 10) {
                                DSTile(symbol: "sparkles", color: AppTheme.hrv)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("AI 深度分析")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.primary)
                                    Text("按需开启。开启后可在今日页使用 AI 深度分析，并在下方配置接口；关闭时只做本地算法评分，不发送任何健康数据。")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .tint(AppTheme.brand)
                    }

                    if personalizationEnabled {
                        AISettingsSection()
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
        }
        .onAppear {
            loadValues()
            autoDetectExercises()
        }
        .alert("保存成功", isPresented: $showSaveAlert) {
            Button("好的", role: .cancel) { }
        } message: {
            Text("数据已保存，回到「今日」页点「刷新数据」即可用新数据重新计算")
        }
    }

    private var statusCard: some View {
        let needsUpdate = savedProfile.needsWeeklyUpdate
        return HStack(spacing: 12) {
            DSTile(
                symbol: needsUpdate ? "exclamationmark.circle.fill" : "checkmark.circle.fill",
                color: needsUpdate ? AppTheme.warning : AppTheme.recovery,
                size: 38
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(needsUpdate ? "需要更新身体数据" : "身体数据是最新的")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.primary)
                Text(statusSubtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .dsCard(padding: 16)
    }

    private var statusSubtitle: String {
        if savedProfile.lastUpdated == nil { return "还没有保存过数据，请填写后点下方保存" }
        let days = savedProfile.daysSinceUpdate
        if days == 0 { return "今天已更新" }
        return "上次更新：\(days) 天前（建议每 7 天更新一次）"
    }

    private var goalDescription: String {
        switch trainingGoal {
        case "lose": return "推荐会优先安排有氧项目，时长偏长，保持燃脂心率"
        case "muscle": return "推荐会优先安排力量训练，有氧作为辅助"
        default: return "有氧和力量均衡推荐"
        }
    }

    private func goalButton(title: String, value: String, icon: String) -> some View {
        let selected = trainingGoal == value
        return Button(action: { trainingGoal = value }) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(selected ? AppTheme.brand.opacity(0.16) : AppTheme.fieldFill)
            .foregroundColor(selected ? AppTheme.brandInk : .primary)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(selected ? AppTheme.brand : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
    }

    private func exerciseChip(_ item: String) -> some View {
        let selected = preferredExercises.contains(item)
        return Button(action: { toggleExercise(item) }) {
            HStack(spacing: 4) {
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                }
                Text(item)
                    .font(.caption.weight(selected ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .padding(.horizontal, 4)
            .background(selected ? AppTheme.brand.opacity(0.16) : AppTheme.fieldFill)
            .foregroundColor(selected ? AppTheme.brandInk : .primary)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(selected ? AppTheme.brand : Color.clear, lineWidth: 1.2)
            )
        }
        .buttonStyle(.plain)
    }

    private func toggleExercise(_ item: String) {
        if preferredExercises.contains(item) {
            preferredExercises.remove(item)
        } else {
            preferredExercises.insert(item)
        }
    }

    // 先请求授权，再从手表读取近一年练过的项目并自动勾选
    private func autoDetectExercises() {
        HealthKitManager.shared.requestAuthorization(isFemale: gender == "female") { ok in
            guard ok else {
                print("❌ 设置页授权失败")
                return
            }
            HealthKitManager.shared.fetchUsedWorkoutTypes(days: 365) { types in
                DispatchQueue.main.async {
                    detectedExercises = types
                    if !types.isEmpty {
                        preferredExercises.formUnion(types)
                    }
                }
            }
        }
    }

    private func loadValues() {
        let p = UserProfile()
        if p.height > 0 { height = String(format: "%.0f", p.height) }
        if p.age > 0 { age = "\(p.age)" }
        if p.weight > 0 { weight = String(format: "%.1f", p.weight) }
        if p.bodyFat > 0 { bodyFat = String(format: "%.1f", p.bodyFat) }
        let storedBMR = UserDefaults.standard.double(forKey: "profileBMR")
        if storedBMR > 0 { bmr = String(format: "%.0f", storedBMR) }
        if p.muscle > 0 { muscle = String(format: "%.1f", p.muscle) }
        if p.bone > 0 { bone = String(format: "%.2f", p.bone) }
        preferredExercises = Set(UserDefaults.standard.stringArray(forKey: "preferredExercises") ?? [])
        trainingGoal = UserDefaults.standard.string(forKey: "trainingGoal") ?? "health"
        savedProfile = p
    }

    private func save() {
        let d = UserDefaults.standard
        d.set(Double(height) ?? 0, forKey: "profileHeight")
        d.set(Int(age) ?? 0, forKey: "profileAge")
        d.set(Double(weight) ?? 0, forKey: "profileWeight")
        d.set(Double(bodyFat) ?? 0, forKey: "profileBodyFat")
        d.set(Double(bmr) ?? 0, forKey: "profileBMR")
        d.set(Double(muscle) ?? 0, forKey: "profileMuscle")
        d.set(Double(bone) ?? 0, forKey: "profileBone")
        d.set(Array(preferredExercises), forKey: "preferredExercises")
        d.set(trainingGoal, forKey: "trainingGoal")
        UserProfile.saveSnapshot()
        savedProfile = UserProfile()
        showSaveAlert = true
    }
}

// MARK: - 分组容器（与数据页同一套卡片风格）
struct SettingSection<Content: View>: View {
    let title: String
    var subtitle: String = ""
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DSSectionHeader(title: title, subtitle: subtitle)
            VStack(spacing: 12) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .dsCard()
        }
    }
}

// MARK: - 数字输入行
struct NumberInputRow: View {
    let title: String
    @Binding var text: String
    let unit: String

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.medium))
            Spacer(minLength: 8)
            TextField("未填写", text: $text)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .frame(width: 88)
            Text(unit)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: 72, alignment: .leading)
        }
    }
}

// MARK: - 性别按钮
struct GenderButton: View {
    let title: String
    let icon: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                Text(title)
                    .font(.subheadline.weight(.semibold))
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(isSelected ? AppTheme.brand.opacity(0.16) : AppTheme.fieldFill)
            .foregroundColor(isSelected ? AppTheme.brandInk : .primary)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isSelected ? AppTheme.brand : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 信息行
struct InfoRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title)
                .font(.subheadline)
                .foregroundColor(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.primary)
                .multilineTextAlignment(.trailing)
        }
    }
}
