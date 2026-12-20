import CoreMotion
import Foundation
import Observation

@Observable
final class PedometerManager {
    static let shared = PedometerManager()

    private let pedometer = CMPedometer()

    var isAvailable: Bool { CMPedometer.isStepCountingAvailable() }
    var todaySteps: Int = 0
    var last7DaysSteps: [String: Int] = [:]
    var lastSyncError: String?

    private init() {}

    func fetchTodaySteps() async -> Int {
        guard isAvailable else { return 0 }
        let now = Date()
        let startOfDay = Calendar.current.startOfDay(for: now)
        let steps = await querySteps(from: startOfDay, to: now)
        await MainActor.run {
            self.todaySteps = steps
        }
        return steps
    }

    func syncLast7DaysToServer() async {
        guard isAvailable else { return }
        let cal = Calendar.current
        let now = Date()
        let startOfToday = cal.startOfDay(for: now)

        var results: [String: Int] = [:]
        for offset in (0..<7).reversed() {
            guard let dayStart = cal.date(byAdding: .day, value: -offset, to: startOfToday) else { continue }
            let dayEnd: Date = offset == 0
                ? now
                : (cal.date(byAdding: .day, value: 1, to: dayStart) ?? now)
            let steps = await querySteps(from: dayStart, to: dayEnd)
            let iso = Formatters.isoDate(dayStart)
            results[iso] = steps
            if offset == 0 {
                await MainActor.run { self.todaySteps = steps }
            }
            if steps > 0 {
                try? await APIClient.shared.logSteps(steps: steps, date: iso)
            }
        }
        await MainActor.run {
            self.last7DaysSteps = results
        }
    }

    private func querySteps(from start: Date, to end: Date) async -> Int {
        await withCheckedContinuation { continuation in
            pedometer.queryPedometerData(from: start, to: end) { data, error in
                if let error {
                    Task { @MainActor in
                        self.lastSyncError = error.localizedDescription
                    }
                    continuation.resume(returning: 0)
                    return
                }
                continuation.resume(returning: data?.numberOfSteps.intValue ?? 0)
            }
        }
    }
}
