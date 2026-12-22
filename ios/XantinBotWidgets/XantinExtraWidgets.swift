import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Rich Combined Entry for Extra Widgets

struct XantinRichEntry: TimelineEntry {
    let date: Date
    let dashboard: DashboardResponse?
    let study: StudyResponse?
    let finance: FinanceResponse?
    let health: HealthResponse?

    var steps: Int { dashboard?.health_today.steps ?? health?.log?.steps ?? 0 }
    var stepsGoal: Int { max(1, dashboard?.settings?.steps_goal ?? health?.settings?.steps_goal ?? 12500) }
    var stepsProgress: Double { min(1.0, Double(steps) / Double(stepsGoal)) }

    var waterMl: Int { dashboard?.health_today.water_ml ?? health?.log?.water_ml ?? 0 }
    var waterProgress: Double { min(1.0, Double(waterMl) / 2500.0) }

    var kcalEaten: Int { Int(round(dashboard?.health_today.food?.kcal ?? health?.totals.kcal ?? 0)) }
    var kcalGoal: Int { max(1200, dashboard?.settings?.calories_goal ?? health?.body_metrics.target_kcal ?? 2200) }
    var kcalProgress: Double { min(1.0, Double(kcalEaten) / Double(kcalGoal)) }

    var sleepHours: Double { dashboard?.health_today.sleep_hours ?? health?.log?.sleep_hours ?? 0 }
    var sleepProgress: Double { min(1.0, sleepHours / 8.0) }
    var isSleepingNow: Bool { health?.active_sleep != nil }

    var forecast: SalaryForecast? { finance?.forecast ?? dashboard?.forecast }
    var upcomingLoans: [LoanPayment] { finance?.loans ?? dashboard?.upcoming_loans ?? [] }
    var monthlySavingsProfit: Double {
        (finance?.savings_accounts ?? []).reduce(0.0) { $0 + ($1.monthly_profit ?? 0) }
    }
}

struct XantinRichProvider: TimelineProvider {
    func placeholder(in context: Context) -> XantinRichEntry {
        XantinRichEntry(date: Date(), dashboard: nil, study: nil, finance: nil, health: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (XantinRichEntry) -> Void) {
        completion(loadCachedEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<XantinRichEntry>) -> Void) {
        Task {
            if APIClient.shared.isAuthenticated {
                _ = try? await APIClient.shared.fetchDashboard()
                _ = try? await APIClient.shared.fetchFinance()
            }
            let entry = loadCachedEntry()
            let nextUpdate = Calendar.current.date(byAdding: .minute, value: 45, to: Date()) ?? Date().addingTimeInterval(2700)
            completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
        }
    }

    private func loadCachedEntry() -> XantinRichEntry {
        XantinRichEntry(
            date: Date(),
            dashboard: SharedCache.load(DashboardResponse.self, forKey: "dashboard"),
            study: SharedCache.load(StudyResponse.self, forKey: "study"),
            finance: SharedCache.load(FinanceResponse.self, forKey: "finance"),
            health: SharedCache.load(HealthResponse.self, forKey: "health")
        )
    }
}

// MARK: - 1. Finance Widget (Small + Medium)

struct XantinFinanceWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: XantinRichEntry

    var body: some View {
        let perDay = entry.forecast?.per_day ?? 0
        let freeAmt = entry.forecast?.free_amount ?? 0
        let paydayLbl = entry.forecast?.payday_label ?? "выплаты"

        if family == .systemSmall {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "creditcard.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.blue)
                    Text("Бюджет")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(Formatters.rub(perDay))
                        .font(.title3.weight(.bold))
                        .foregroundStyle(perDay >= 0 ? Color.primary : Color.red)
                        .monospacedDigit()
                        .minimumScaleFactor(0.75)
                        .lineLimit(1)
                    Text("в день до \(paydayLbl)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 2)

                if let loan = entry.upcomingLoans.first {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Ближайший платёж")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Text("\(loan.loan_name) · \(Formatters.rub(loan.amount))")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                            .monospacedDigit()
                            .lineLimit(1)
                        Text(Formatters.shortRuDate(loan.due_date))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                } else {
                    Text("Свободно: \(Formatters.rub(freeAmt))")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.green)
                        .monospacedDigit()
                }
            }
            .padding(2)
            .containerBackground(.fill.tertiary, for: .widget)
        } else {
            HStack(spacing: 12) {
                // Left: Daily Budget & Savings Profit
                VStack(alignment: .leading, spacing: 6) {
                    Label("Финансы", systemImage: "creditcard.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.blue)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(Formatters.rub(perDay))/дн")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(perDay >= 0 ? Color.primary : Color.red)
                            .monospacedDigit()
                            .minimumScaleFactor(0.75)
                            .lineLimit(1)
                        Text("Свободно \(Formatters.rub(freeAmt)) (\(entry.forecast?.days_left ?? 0) дн.)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }

                    Spacer(minLength: 2)

                    if entry.monthlySavingsProfit > 0 {
                        Label("+\(Formatters.rub(entry.monthlySavingsProfit))/мес с %", systemImage: "chart.line.uptrend.xyaxis")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.green)
                            .monospacedDigit()
                            .lineLimit(1)
                    } else if let snap = entry.finance?.snapshots.first ?? entry.dashboard?.snapshot {
                        Text("Карта: \(Formatters.rub(snap.card_balance))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Divider()

                // Right: Next 3 Loans
                VStack(alignment: .leading, spacing: 6) {
                    Text("Кредиты")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    if entry.upcomingLoans.isEmpty {
                        Text("Ближайших платежей нет")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(entry.upcomingLoans.prefix(3)) { loan in
                            HStack(spacing: 4) {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(loan.loan_name)
                                        .font(.caption2.weight(.semibold))
                                        .lineLimit(1)
                                    Text(Formatters.shortRuDate(loan.due_date))
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                                Spacer(minLength: 2)
                                Text(Formatters.rub(loan.amount))
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.orange)
                                    .monospacedDigit()
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(2)
            .containerBackground(.fill.tertiary, for: .widget)
        }
    }
}

struct XantinFinanceWidget: Widget {
    let kind = "XantinFinanceWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: XantinRichProvider()) { entry in
            XantinFinanceWidgetView(entry: entry)
        }
        .configurationDisplayName("XantinBot — Финансы")
        .description("Дневной бюджет до зарплаты, ближайшие кредиты и доход с накопительных счетов.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - 2. Full Day Large Widget (systemLarge 4x4)

struct XantinFullDayLargeView: View {
    let entry: XantinRichEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header: Weather + Day Status
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    if let w = entry.dashboard?.weather {
                        Label("СПб: \(w.temp ?? 0)°C · \(w.desc ?? "")", systemImage: "cloud.sun.fill")
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                    } else {
                        Text(entry.dashboard?.day_name ?? "Сводка дня")
                            .font(.subheadline.weight(.bold))
                    }
                    Text(entry.dashboard?.day_timer ?? "Откройте XantinBot для обновления")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if let f = entry.forecast {
                    Text("\(Formatters.rub(f.per_day ?? 0))/дн")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.blue.opacity(0.15), in: Capsule())
                        .foregroundStyle(.blue)
                        .monospacedDigit()
                }
            }

            Divider()

            // Schedule: Classes or Shifts
            VStack(alignment: .leading, spacing: 5) {
                if let classes = entry.dashboard?.classes_today, !classes.isEmpty {
                    Text("Пары сегодня")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(classes.prefix(4)) { cls in
                        HStack(spacing: 8) {
                            Text(cls.start_time)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.blue)
                                .monospacedDigit()
                                .frame(width: 38, alignment: .leading)
                            Text(cls.subject)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Spacer()
                            if let room = cls.room, !room.isEmpty {
                                Text(room)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } else if let shifts = entry.dashboard?.shifts_today, !shifts.isEmpty {
                    Text("Работа сегодня")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(shifts.prefix(2)) { shift in
                        HStack {
                            Label(shift.note?.isEmpty == false ? shift.note! : "Смена", systemImage: "cross.case.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.green)
                            Spacer()
                            Text("\(shift.start_time)–\(shift.end_time)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                } else {
                    Text("Пар и смен сегодня нет")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            // Deadlines
            if let tasks = entry.dashboard?.upcoming_tasks, !tasks.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ближайшие дедлайны")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(tasks.prefix(2)) { task in
                        HStack {
                            Image(systemName: "clock.badge.exclamationmark")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                            Text(task.title)
                                .font(.caption2)
                                .lineLimit(1)
                            Spacer()
                            if let due = task.due_date, !due.isEmpty {
                                Text(Formatters.shortRuDate(due))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            }

            Spacer(minLength: 2)

            // Bottom: 4 Activity Rings + Interactive Buttons
            HStack(spacing: 10) {
                WidgetMiniRing(icon: "figure.walk", value: Formatters.int(entry.steps), progress: entry.stepsProgress, color: .green)
                WidgetMiniRing(icon: "flame.fill", value: "\(entry.kcalEaten)", progress: entry.kcalProgress, color: .orange)
                WidgetMiniRing(icon: "drop.fill", value: "\(entry.waterMl)", progress: entry.waterProgress, color: .cyan)
                WidgetMiniRing(icon: "bed.double.fill", value: String(format: "%.1fч", entry.sleepHours), progress: entry.sleepProgress, color: .indigo)
            }

            HStack(spacing: 8) {
                Button(intent: LogWaterIntent(amountMl: 250)) {
                    Label("+250 мл", systemImage: "drop.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(Color.cyan.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)

                Button(intent: ToggleSleepIntent()) {
                    Label(entry.isSleepingNow ? "Проснулся" : "Сон", systemImage: "bed.double.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(Color.indigo.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct XantinFullDayLargeWidget: Widget {
    let kind = "XantinFullDayLargeWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: XantinRichProvider()) { entry in
            XantinFullDayLargeView(entry: entry)
        }
        .configurationDisplayName("XantinBot — Весь день")
        .description("Погода, расписание, дедлайны, кольца активности и быстрые кнопки воды и сна.")
        .supportedFamilies([.systemLarge])
    }
}

// MARK: - 3. Study & Deadlines Widget (systemMedium)

struct XantinStudyWidgetView: View {
    let entry: XantinRichEntry

    var body: some View {
        let overall = entry.study?.attendance.overall
        let riskSubject = entry.study?.attendance.subjects.min(by: { $0.percent < $1.percent })
        let openTasks = (entry.study?.tasks.filter { !$0.isDoneBool }) ?? (entry.dashboard?.upcoming_tasks ?? [])

        HStack(spacing: 12) {
            // Left: Attendance & Risk Subject
            VStack(alignment: .leading, spacing: 6) {
                Label("Учёба", systemImage: "graduationcap.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.blue)

                if let ov = overall {
                    Text(String(format: "%.1f%%", ov.percent))
                        .font(.title2.weight(.bold))
                        .foregroundStyle(ov.percent >= 80 ? .green : (ov.percent >= 60 ? .orange : .red))
                        .monospacedDigit()
                    Text("Общая посещаемость")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                } else {
                    Text("—")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 2)

                if let risk = riskSubject {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(risk.name)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                        Text("Запас до 80%: \(risk.can_skip_80) пар")
                            .font(.system(size: 10))
                            .foregroundStyle(risk.can_skip_80 == 0 ? .red : .orange)
                            .monospacedDigit()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()

            // Right: Upcoming 3 Deadlines
            VStack(alignment: .leading, spacing: 6) {
                Text("Дедлайны (\(openTasks.count))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                if openTasks.isEmpty {
                    Text("Срочных задач нет")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(openTasks.prefix(3)) { task in
                        HStack(spacing: 4) {
                            Image(systemName: "circle.fill")
                                .font(.system(size: 5))
                                .foregroundStyle(.orange)
                            Text(task.title)
                                .font(.caption2.weight(.medium))
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            if let due = task.due_date, !due.isEmpty {
                                Text(Formatters.shortRuDate(due))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(2)
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct XantinStudyWidget: Widget {
    let kind = "XantinStudyWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: XantinRichProvider()) { entry in
            XantinStudyWidgetView(entry: entry)
        }
        .configurationDisplayName("XantinBot — Учёба")
        .description("Посещаемость, предмет в зоне риска и ближайшие дедлайны.")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: - 4. Health & Water Quick Tracker Widget (Small + Medium)

struct XantinHealthWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: XantinRichEntry

    var body: some View {
        if family == .systemSmall {
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    WidgetMiniRing(icon: "figure.walk", value: "\(entry.steps / 1000)k", progress: entry.stepsProgress, color: .green)
                    WidgetMiniRing(icon: "drop.fill", value: "\(entry.waterMl)", progress: entry.waterProgress, color: .cyan)
                }
                Button(intent: LogWaterIntent(amountMl: 250)) {
                    Label("+250 мл", systemImage: "drop.fill")
                        .font(.caption2.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(Color.cyan.opacity(0.2), in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
            }
            .padding(2)
            .containerBackground(.fill.tertiary, for: .widget)
        } else {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    WidgetMiniRing(icon: "figure.walk", value: Formatters.int(entry.steps), progress: entry.stepsProgress, color: .green)
                    WidgetMiniRing(icon: "flame.fill", value: "\(entry.kcalEaten)", progress: entry.kcalProgress, color: .orange)
                    WidgetMiniRing(icon: "drop.fill", value: "\(entry.waterMl)", progress: entry.waterProgress, color: .cyan)
                    WidgetMiniRing(icon: "bed.double.fill", value: String(format: "%.1fч", entry.sleepHours), progress: entry.sleepProgress, color: .indigo)
                }

                HStack(spacing: 8) {
                    Button(intent: LogWaterIntent(amountMl: 250)) {
                        Label("+250", systemImage: "drop.fill")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(Color.cyan.opacity(0.18), in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)

                    Button(intent: LogWaterIntent(amountMl: 500)) {
                        Label("+500", systemImage: "drop.fill")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(Color.blue.opacity(0.18), in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)

                    Button(intent: ToggleSleepIntent()) {
                        Label(entry.isSleepingNow ? "Подъём" : "Сон", systemImage: "bed.double.fill")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(Color.indigo.opacity(0.18), in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .containerBackground(.fill.tertiary, for: .widget)
        }
    }
}

struct XantinHealthWidget: Widget {
    let kind = "XantinHealthWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: XantinRichProvider()) { entry in
            XantinHealthWidgetView(entry: entry)
        }
        .configurationDisplayName("XantinBot — Здоровье")
        .description("Кольца активности и быстрые кнопки +250 мл, +500 мл и Сон.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Shared Mini Ring Helper

struct WidgetMiniRing: View {
    let icon: String
    let value: String
    let progress: Double
    let color: Color

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle()
                    .stroke(color.opacity(0.2), lineWidth: 4.5)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(color, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(color)
            }
            .frame(width: 34, height: 34)

            Text(value)
                .font(.system(size: 10, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 5. iOS 18 Control Center Widgets

@available(iOS 18.0, *)
struct XantinWaterControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "XantinWaterControl") {
            ControlWidgetButton(action: LogWaterIntent(amountMl: 250)) {
                Label("+250 мл воды", systemImage: "drop.fill")
            }
        }
        .displayName("XantinBot: +250 мл")
        .description("Мгновенно записывает 250 мл воды из Пункта управления.")
    }
}

@available(iOS 18.0, *)
struct XantinSleepControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "XantinSleepControl") {
            ControlWidgetButton(action: ToggleSleepIntent()) {
                Label("Сон / Проснулся", systemImage: "bed.double.fill")
            }
        }
        .displayName("XantinBot: Сон")
        .description("Запускает или завершает запись сна из Пункта управления.")
    }
}
