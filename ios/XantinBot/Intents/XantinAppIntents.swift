import AppIntents
import Foundation
import WidgetKit

// MARK: - 1. Log Water Intent (also used by Interactive Widget)

struct LogWaterIntent: AppIntent {
    static var title: LocalizedStringResource = "Добавить воду в XantinBot"
    static var description = IntentDescription("Записывает выпитую воду в XantinBot и обновляет виджеты.")
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Объём (мл)", default: 250)
    var amountMl: Int

    init() {
        self.amountMl = 250
    }

    init(amountMl: Int) {
        self.amountMl = amountMl
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard APIClient.shared.isAuthenticated else {
            return .result(dialog: "Сначала войдите в приложение XantinBot по PIN-коду.")
        }
        let res = try await APIClient.shared.addWater(deltaMl: amountMl)
        WidgetCenter.shared.reloadAllTimelines()
        return .result(dialog: "Добавлено \(amountMl) мл воды. Всего за сегодня: \(res.water_ml) мл.")
    }
}

// MARK: - 2. Toggle Sleep Intent

struct ToggleSleepIntent: AppIntent {
    static var title: LocalizedStringResource = "Сон в XantinBot"
    static var description = IntentDescription("Отмечает отход ко сну или пробуждение в XantinBot.")
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard APIClient.shared.isAuthenticated else {
            return .result(dialog: "Сначала войдите в приложение XantinBot.")
        }
        let health = try await APIClient.shared.fetchHealth()
        if health.active_sleep != nil {
            let wake = try await APIClient.shared.wakeSleep()
            let hrs = String(format: "%.1f", wake.sleep_hours ?? 0)
            return .result(dialog: "Доброе утро! Сон завершён: \(hrs) ч.")
        } else {
            try await APIClient.shared.startSleep()
            return .result(dialog: "Спокойной ночи! Запись сна запущена.")
        }
    }
}

// MARK: - 3. Add Expense Intent

struct AddExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "Записать трату в XantinBot"
    static var description = IntentDescription("Добавляет новый расход в раздел Финансы.")
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Сумма (₽)")
    var amount: Double

    @Parameter(title: "Категория", default: "Еда")
    var category: String

    @Parameter(title: "Комментарий", default: "")
    var note: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard APIClient.shared.isAuthenticated else {
            return .result(dialog: "Сначала войдите в приложение XantinBot.")
        }
        try await APIClient.shared.addExpense(amount: amount, category: category, note: note)
        return .result(dialog: "Трата \(Formatters.rub(amount)) в категории «\(category)» записана.")
    }
}

// MARK: - 4. Daily Briefing Intent (Siri & Yandex Drops)

struct DailyBriefingIntent: AppIntent {
    static var title: LocalizedStringResource = "Сводка дня XantinBot"
    static var description = IntentDescription("Возвращает короткую голосовую сводку дня для Siri и Яндекс Дропс.")
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard APIClient.shared.isAuthenticated else {
            let msg = "Войдите в XantinBot, чтобы получить сводку дня."
            return .result(value: msg, dialog: IntentDialog(stringLiteral: msg))
        }
        let dash: DashboardResponse
        if let fresh = try? await APIClient.shared.fetchDashboard() {
            dash = fresh
        } else if let cached = SharedCache.load(DashboardResponse.self, forKey: "dashboard") {
            dash = cached
        } else {
            let msg = "Не удалось загрузить сводку дня."
            return .result(value: msg, dialog: IntentDialog(stringLiteral: msg))
        }

        var parts: [String] = []
        if let w = dash.weather, let t = w.temp {
            parts.append("В Петербурге \(t) градусов, \(w.desc ?? "").")
        }
        if !dash.classes_today.isEmpty {
            let first = dash.classes_today[0]
            parts.append("Сегодня \(dash.classes_today.count) пар, первая в \(first.start_time): \(first.subject).")
        } else if !dash.shifts_today.isEmpty {
            let s = dash.shifts_today[0]
            parts.append("Сегодня смена с \(s.start_time) до \(s.end_time).")
        } else {
            parts.append("Сегодня пар и смен нет.")
        }
        let steps = dash.health_today.steps
        let water = dash.health_today.water_ml
        parts.append("Шагов: \(steps), воды: \(water) миллилитров.")
        if let free = dash.forecast?.per_day {
            parts.append("Свободно до выплаты \(Int(round(free))) рублей в день.")
        }

        let summary = parts.joined(separator: " ")
        return .result(value: summary, dialog: IntentDialog(stringLiteral: summary))
    }
}

// MARK: - App Shortcuts Provider (main app target only)

#if !WIDGET_EXTENSION
struct XantinShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogWaterIntent(),
            phrases: [
                "Добавить воду в \(.applicationName)",
                "Записать воду в \(.applicationName)"
            ],
            shortTitle: "Добавить воду",
            systemImageName: "drop.fill"
        )
        AppShortcut(
            intent: ToggleSleepIntent(),
            phrases: [
                "Я пошёл спать в \(.applicationName)",
                "Я проснулся в \(.applicationName)"
            ],
            shortTitle: "Сон / Пробуждение",
            systemImageName: "bed.double.fill"
        )
        AppShortcut(
            intent: DailyBriefingIntent(),
            phrases: [
                "Сводка дня \(.applicationName)",
                "Что сегодня в \(.applicationName)"
            ],
            shortTitle: "Сводка дня",
            systemImageName: "sparkles"
        )
    }
}
#endif
