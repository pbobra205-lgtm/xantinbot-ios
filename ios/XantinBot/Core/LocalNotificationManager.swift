import Foundation
import UserNotifications

final class LocalNotificationManager {
    static let shared = LocalNotificationManager()
    private let center = UNUserNotificationCenter.current()

    private init() {}

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .badge, .sound])) ?? false
    }

    func rescheduleAll(
        loans: [LoanPayment] = [],
        shifts: [WorkShift] = [],
        tasks: [StudyTask] = []
    ) async {
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized else { return }

        center.removeAllPendingNotificationRequests()

        if SharedCache.notifyEveningHealth {
            scheduleEveningHealthReminder()
        }
        if SharedCache.notifyLoans {
            scheduleLoanReminders(loans)
        }
        if SharedCache.notifyShifts {
            scheduleShiftReminders(shifts)
        }
        scheduleDeadlineReminders(tasks)
    }

    private func scheduleEveningHealthReminder() {
        let content = UNMutableNotificationContent()
        content.title = "Вечерний чек-ин здоровья"
        content.body = "Проверьте воду, калории и отметьте отход ко сну в XantinBot."
        content.sound = .default

        var comps = DateComponents()
        comps.hour = 21
        comps.minute = 30
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        let req = UNNotificationRequest(identifier: "xantin_evening_health", content: content, trigger: trigger)
        center.add(req)
    }

    private func scheduleLoanReminders(_ loans: [LoanPayment]) {
        let cal = Calendar.current
        let now = Date()

        for loan in loans.prefix(10) {
            guard let due = Formatters.parseISODate(loan.due_date) else { continue }
            for daysBefore in [3, 1] {
                guard let fireDay = cal.date(byAdding: .day, value: -daysBefore, to: due) else { continue }
                var comps = cal.dateComponents([.year, .month, .day], from: fireDay)
                comps.hour = 10
                comps.minute = 0
                guard let fireDate = cal.date(from: comps), fireDate > now else { continue }

                let content = UNMutableNotificationContent()
                content.title = "Платёж по кредиту через \(daysBefore) дн."
                content.body = "\(loan.loan_name) — до \(Formatters.shortRuDate(loan.due_date)). Откройте приложение для деталей."
                content.sound = .default
                content.interruptionLevel = (daysBefore <= 1) ? .timeSensitive : .active

                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                let req = UNNotificationRequest(
                    identifier: "xantin_loan_\(loan.id)_\(daysBefore)d",
                    content: content,
                    trigger: trigger
                )
                center.add(req)
            }
        }
    }

    private func scheduleShiftReminders(_ shifts: [WorkShift]) {
        let cal = Calendar.current
        let now = Date()

        for shift in shifts.prefix(12) {
            guard let day = Formatters.parseISODate(shift.shift_date) else { continue }
            guard let eve = cal.date(byAdding: .day, value: -1, to: day) else { continue }
            var comps = cal.dateComponents([.year, .month, .day], from: eve)
            comps.hour = 20
            comps.minute = 0
            guard let fireDate = cal.date(from: comps), fireDate > now else { continue }

            let content = UNMutableNotificationContent()
            content.title = "Завтра смена в \(shift.start_time)"
            content.body = "\(shift.note?.isEmpty == false ? shift.note! : "Рабочая смена") (\(shift.start_time)–\(shift.end_time))"
            content.sound = .default
            content.interruptionLevel = .timeSensitive

            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let req = UNNotificationRequest(
                identifier: "xantin_shift_\(shift.id)",
                content: content,
                trigger: trigger
            )
            center.add(req)
        }
    }

    private func scheduleDeadlineReminders(_ tasks: [StudyTask]) {
        let cal = Calendar.current
        let now = Date()

        for task in tasks where !task.isDoneBool {
            guard let rawDue = task.due_date, !rawDue.isEmpty,
                  let due = Formatters.parseISODate(rawDue),
                  let eve = cal.date(byAdding: .day, value: -1, to: due) else { continue }
            var comps = cal.dateComponents([.year, .month, .day], from: eve)
            comps.hour = 18
            comps.minute = 0
            guard let fireDate = cal.date(from: comps), fireDate > now else { continue }

            let content = UNMutableNotificationContent()
            content.title = "Дедлайн завтра: \(task.subject_name ?? "Учёба")"
            content.body = task.title
            content.sound = .default

            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let req = UNNotificationRequest(
                identifier: "xantin_task_\(task.id)",
                content: content,
                trigger: trigger
            )
            center.add(req)
        }
    }
}
