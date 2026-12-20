import ActivityKit
import Foundation
import Observation

@Observable
final class LiveActivityManager {
    static let shared = LiveActivityManager()

    var activeMode: String?
    var lastError: String?

    var isSupported: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    private init() {
        syncCurrentState()
    }

    func syncCurrentState() {
        activeMode = Activity<XantinLiveActivityAttributes>.activities.first?.content.state.mode
    }

    func startShiftActivity(shift: WorkShift) {
        let now = Date()
        let end = now.addingTimeInterval(max(3600, shift.hours * 3600))
        let title = shift.note?.isEmpty == false ? shift.note! : "Рабочая смена"
        let state = XantinLiveActivityAttributes.ContentState(
            mode: "shift",
            title: title,
            subtitle: "\(shift.start_time)–\(shift.end_time) · \(String(format: "%.0f", shift.hours)) ч",
            startDate: now,
            endDate: end,
            metricText: Formatters.rub(shift.earnings)
        )
        startActivity(tag: "shift-\(shift.id)", state: state)
    }

    func startClassActivity(cls: ClassItem) {
        let now = Date()
        let end = parseTodayTime(cls.end_time) ?? now.addingTimeInterval(90 * 60)
        let start = parseTodayTime(cls.start_time) ?? now
        let roomStr = cls.room?.isEmpty == false ? "Ауд. \(cls.room!)" : (cls.class_type ?? "Пара")
        let state = XantinLiveActivityAttributes.ContentState(
            mode: "class",
            title: cls.subject,
            subtitle: "\(cls.start_time)–\(cls.end_time) · \(roomStr)",
            startDate: min(start, now),
            endDate: max(end, now.addingTimeInterval(60)),
            metricText: roomStr
        )
        startActivity(tag: "class-\(cls.id)", state: state)
    }

    func startSleepActivity(startedAtHHMM: String? = nil) {
        let now = Date()
        let label = startedAtHHMM?.isEmpty == false ? "С \(startedAtHHMM!)" : "Сон активен"
        let state = XantinLiveActivityAttributes.ContentState(
            mode: "sleep",
            title: "Сон",
            subtitle: label,
            startDate: now,
            endDate: now.addingTimeInterval(8 * 3600),
            metricText: "Zzz"
        )
        startActivity(tag: "sleep", state: state)
    }

    func stopAllActivities() {
        Task {
            for activity in Activity<XantinLiveActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            await MainActor.run {
                self.activeMode = nil
            }
        }
    }

    private func startActivity(tag: String, state: XantinLiveActivityAttributes.ContentState) {
        guard isSupported else {
            lastError = "Live Activities отключены в Настройках iOS"
            return
        }
        Task {
            for existing in Activity<XantinLiveActivityAttributes>.activities {
                await existing.end(nil, dismissalPolicy: .immediate)
            }
            do {
                let attrs = XantinLiveActivityAttributes(activityTag: tag)
                let content = ActivityContent(state: state, staleDate: state.endDate)
                _ = try Activity.request(attributes: attrs, content: content, pushType: nil)
                await MainActor.run {
                    self.activeMode = state.mode
                    self.lastError = nil
                }
            } catch {
                await MainActor.run {
                    self.lastError = error.localizedDescription
                }
            }
        }
    }

    private func parseTodayTime(_ hhmm: String) -> Date? {
        let parts = hhmm.split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2 else { return nil }
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = parts[0]
        comps.minute = parts[1]
        return Calendar.current.date(from: comps)
    }
}
