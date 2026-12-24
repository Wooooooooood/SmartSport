import Foundation
import HealthKit

/// 从 Apple Health 拉取的原始聚合数据。真正发给 AI 之前还要经过 AISnapshotBuilder 裁剪。
struct AIRawSnapshotData {
    var asOf: Date = Date()
    var hrvHistory: [Date: Double] = [:]
    var rhrHistory: [Date: Double] = [:]
    var sleepHistory: [Date: Double] = [:]
    var oxygenHistory: [Date: Double] = [:]
    var respiratoryHistory: [Date: Double] = [:]
    var energyHistory: [Date: Double] = [:]
    var exerciseHistory: [Date: Double] = [:]
    var menstrualDays: Set<Date> = []
    var todayCalories: Double = 0
    var todayExerciseMinutes: Double = 0
    var authorized: Bool = false
}

/// 线程安全的取数暂存盒：并发回调写入，超时后也能拿到已经到达的部分数据（并可安全丢弃晚到写入）。
private final class RawDataBox: @unchecked Sendable {
    let lock = NSLock()
    private var data = AIRawSnapshotData()

    init(asOf: Date, authorized: Bool) {
        data.asOf = asOf
        data.authorized = authorized
    }

    func write(_ body: (inout AIRawSnapshotData) -> Void) {
        lock.lock()
        body(&data)
        lock.unlock()
    }

    func snapshot() -> AIRawSnapshotData {
        lock.lock()
        var copy = data
        lock.unlock()
        return copy
    }
}

enum AIAnalysisLoader {

    private static let timeoutSeconds: TimeInterval = 25

    /// 读取 14 / 28 天（以及评分所需的更长基线窗口）的日级聚合数据。
    /// 不读取任何姓名、账号、设备标识或逐条原始采样；只读 HealthKit 数值与日期。
    static func load(rangeDays: Int, asOf: Date = Date()) async -> Result<AIRawSnapshotData, AIError> {
        let hk = HealthKitManager.shared
        let isFemale = UserProfile().isFemale

        let authorized: Bool = await withCheckedContinuation { continuation in
            hk.requestAuthorization(isFemale: isFemale) { ok in
                continuation.resume(returning: ok)
            }
        }
        guard authorized else { return .failure(.healthPermissionDenied) }

        let extra = max(0, rangeDays - 14)

        let snapshot: AIRawSnapshotData = await withCheckedContinuation { continuation in
            let box = RawDataBox(asOf: asOf, authorized: true)
            let group = DispatchGroup()

            group.enter()
            hk.fetchHRVHistory(days: 75 + extra) { value in
                box.write { $0.hrvHistory = value }
                group.leave()
            }

            group.enter()
            hk.fetchRHRHistory(days: 75 + extra) { value in
                box.write { $0.rhrHistory = value }
                group.leave()
            }

            group.enter()
            hk.fetchSleepHistory(days: 30 + extra) { value in
                box.write { $0.sleepHistory = value }
                group.leave()
            }

            group.enter()
            hk.fetchOxygenHistory(days: 30 + extra) { value in
                box.write { $0.oxygenHistory = value }
                group.leave()
            }

            group.enter()
            hk.fetchRespiratoryHistory(days: 30 + extra) { value in
                box.write { $0.respiratoryHistory = value }
                group.leave()
            }

            group.enter()
            hk.fetchEnergyHistory(days: 84 + extra) { value in
                box.write { $0.energyHistory = value }
                group.leave()
            }

            group.enter()
            hk.fetchExerciseMinutesHistory(days: 24 + extra) { value in
                box.write { $0.exerciseHistory = value }
                group.leave()
            }

            group.enter()
            hk.fetchTodayEnergy { value in
                box.write { $0.todayCalories = value }
                group.leave()
            }

            group.enter()
            hk.fetchTodayExerciseMinutes { value in
                box.write { $0.todayExerciseMinutes = value }
                group.leave()
            }

            group.enter()
            if isFemale {
                hk.fetchMenstrualDays(days: 200) { value in
                    box.write { $0.menstrualDays = value }
                    group.leave()
                }
            } else {
                group.leave()
            }

            DispatchQueue.global(qos: .userInitiated).async {
                _ = group.wait(timeout: .now() + timeoutSeconds)
                let value = box.snapshot()
                continuation.resume(returning: value)
            }
        }

        // 超时后盒子会返回已到达的部分数据；只有完全没有数据时才视为读取失败。
        let hasAnyData = !(snapshot.hrvHistory.isEmpty
            && snapshot.rhrHistory.isEmpty
            && snapshot.sleepHistory.isEmpty
            && snapshot.oxygenHistory.isEmpty
            && snapshot.respiratoryHistory.isEmpty
            && snapshot.energyHistory.isEmpty
            && snapshot.exerciseHistory.isEmpty)
        let hasTodayData = snapshot.todayCalories > 0 || snapshot.todayExerciseMinutes > 0
        guard hasAnyData || hasTodayData else { return .failure(.healthNoData) }

        return .success(snapshot)
    }
}
