import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Timeline Entry

struct XantinWidgetEntry: TimelineEntry {
    let date: Date
    let dashboard: DashboardResponse?

    var steps: Int { dashboard?.health_today.steps ?? 0 }
    var stepsGoal: Int { max(1, dashboard?.settings?.steps_goal ?? 12500) }
    var stepsProgress: Double { min(1.0, Double(steps) / Double(stepsGoal)) }

    var waterMl: Int { dashboard?.health_today.water_ml ?? 0 }
    var waterProgress: Double { min(1.0, Double(waterMl) / 2500.0) }

    var kcalEaten: Int { Int(round(dashboard?.health_today.food?.kcal ?? 0)) }
    var kcalGoal: Int { max(1200, dashboard?.settings?.calories_goal ?? 2200) }
    var kcalRemaining: Int { max(0, kcalGoal - kcalEaten) }

    var nextHeadline: String {
        if let cls = dashboard?.classes_today.first {
            return cls.subject
        }
        if let shift = dashboard?.shifts_today.first {
            return shift.note?.isEmpty == false ? shift.note! : "Смена"
        }
        return "Свободный день"
    }

    var nextSubheadline: String {
        if let cls = dashboard?.classes_today.first {
            let room = cls.room?.isEmpty == false ? " · \(cls.room!)" : ""
            return "\(cls.start_time)–\(cls.end_time)\(room)"
        }
        if let shift = dashboard?.shifts_today.first {
            return "\(shift.start_time)–\(shift.end_time)"
        }
        return dashboard?.day_name ?? "XantinBot"
    }

    var nextLoan: LoanPayment? {
        dashboard?.upcoming_loans.first
    }
}

// MARK: - Timeline Provider

struct XantinWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> XantinWidgetEntry {
        XantinWidgetEntry(date: Date(), dashboard: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (XantinWidgetEntry) -> Void) {
        let cached = SharedCache.load(DashboardResponse.self, forKey: "dashboard")
        completion(XantinWidgetEntry(date: Date(), dashboard: cached))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<XantinWidgetEntry>) -> Void) {
        let cached = SharedCache.load(DashboardResponse.self, forKey: "dashboard")
        Task {
            var latest = cached
            if APIClient.shared.isAuthenticated {
                if let fresh = try? await APIClient.shared.fetchDashboard() {
                    latest = fresh
                }
            }
            let now = Date()
            let nextUpdate = Calendar.current.date(byAdding: .minute, value: 45, to: now) ?? now.addingTimeInterval(2700)
            let entry = XantinWidgetEntry(date: now, dashboard: latest)
            completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
        }
    }
}

// MARK: - Small Widget View

struct XantinSmallWidgetView: View {
    let entry: XantinWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: entry.dashboard?.shifts_today.isEmpty == false ? "cross.case.fill" : "graduationcap.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.blue)
                Text("Сегодня")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.nextHeadline)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Text(entry.nextSubheadline)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }

            Spacer(minLength: 2)

            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .stroke(Color.green.opacity(0.2), lineWidth: 5)
                    Circle()
                        .trim(from: 0, to: entry.stepsProgress)
                        .stroke(Color.green, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "figure.walk")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.green)
                }
                .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 2) {
                    Text(Formatters.int(entry.steps))
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                    Text("Ост. \(entry.kcalRemaining) ккал")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
        .padding(2)
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

// MARK: - Medium Widget View (with interactive +250 ml button)

struct XantinMediumWidgetView: View {
    let entry: XantinWidgetEntry

    var body: some View {
        HStack(spacing: 12) {
            // Left: Today's Schedule
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "calendar")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.blue)
                    Text(entry.dashboard?.day_name ?? "Сводка дня")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                if let classes = entry.dashboard?.classes_today, !classes.isEmpty {
                    ForEach(classes.prefix(3)) { cls in
                        HStack(alignment: .top, spacing: 6) {
                            Text(cls.start_time)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.blue)
                                .monospacedDigit()
                            VStack(alignment: .leading, spacing: 0) {
                                Text(cls.subject)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                if let room = cls.room, !room.isEmpty {
                                    Text(room)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } else if let shifts = entry.dashboard?.shifts_today, !shifts.isEmpty {
                    ForEach(shifts.prefix(2)) { shift in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(shift.note?.isEmpty == false ? shift.note! : "Рабочая смена")
                                .font(.caption.weight(.semibold))
                            Text("\(shift.start_time)–\(shift.end_time)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                } else {
                    Text("Пар и смен нет")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()

            // Right: Health + Loan + Interactive +250 ml Water button
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Label(Formatters.int(entry.steps), systemImage: "figure.walk")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                        .monospacedDigit()
                    Spacer()
                }

                Label("\(entry.kcalEaten)/\(entry.kcalGoal) ккал", systemImage: "flame.fill")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.orange)
                    .monospacedDigit()

                if let loan = entry.nextLoan {
                    Label("\(Formatters.rub(loan.amount)) · \(Formatters.shortRuDate(loan.due_date))", systemImage: "creditcard.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .privacySensitive()
                }

                Spacer(minLength: 0)

                Button(intent: LogWaterIntent(amountMl: 250)) {
                    HStack(spacing: 4) {
                        Image(systemName: "drop.fill")
                        Text("+250 мл")
                        Spacer(minLength: 2)
                        Text("\(entry.waterMl)")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity)
                    .background(Color.cyan.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(2)
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

// MARK: - Lock Screen Widgets

struct XantinLockScreenView: View {
    @Environment(\.widgetFamily) private var family
    let entry: XantinWidgetEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: entry.stepsProgress) {
                Image(systemName: "figure.walk")
            } currentValueLabel: {
                Text("\(entry.steps / 1000)k")
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
            }
            .gaugeStyle(.accessoryCircular)
            .containerBackground(.clear, for: .widget)

        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "graduationcap.fill")
                    Text("XantinBot")
                        .font(.caption2.weight(.semibold))
                }
                .widgetAccentable()
                Text(entry.nextHeadline)
                    .font(.headline)
                    .lineLimit(1)
                    .privacySensitive()
                Text(entry.nextSubheadline)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .privacySensitive()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(.clear, for: .widget)

        case .accessoryInline:
            if let cls = entry.dashboard?.classes_today.first {
                let room = cls.room?.isEmpty == false ? " · \(cls.room!)" : ""
                Label("\(cls.start_time) \(cls.subject)\(room)", systemImage: "graduationcap.fill")
            } else if let shift = entry.dashboard?.shifts_today.first {
                Label("Смена \(shift.start_time)–\(shift.end_time)", systemImage: "cross.case.fill")
            } else if let perDay = entry.dashboard?.forecast?.per_day {
                Label("\(Formatters.rub(perDay))/дн · \(Formatters.int(entry.steps)) ш.", systemImage: "sparkles")
            } else {
                Label("\(Formatters.int(entry.steps)) шагов", systemImage: "figure.walk")
            }

        default:
            XantinSmallWidgetView(entry: entry)
        }
    }
}

// MARK: - Widget Definitions

struct XantinHomeWidget: Widget {
    let kind = "XantinHomeWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: XantinWidgetProvider()) { entry in
            XantinAdaptiveHomeView(entry: entry)
        }
        .configurationDisplayName("XantinBot — Сводка")
        .description("Расписание, шаги, калории и быстрое добавление воды +250 мл.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct XantinAdaptiveHomeView: View {
    @Environment(\.widgetFamily) private var family
    let entry: XantinWidgetEntry

    var body: some View {
        switch family {
        case .systemMedium:
            XantinMediumWidgetView(entry: entry)
        case .accessoryInline:
            if let cls = entry.dashboard?.classes_today.first {
                let room = cls.room?.isEmpty == false ? " · \(cls.room!)" : ""
                Label("\(cls.start_time) \(cls.subject)\(room)", systemImage: "graduationcap.fill")
            } else if let shift = entry.dashboard?.shifts_today.first {
                Label("Смена \(shift.start_time)–\(shift.end_time)", systemImage: "cross.case.fill")
            } else if let perDay = entry.dashboard?.forecast?.per_day {
                Label("\(Formatters.rub(perDay))/дн · \(Formatters.int(entry.steps)) ш.", systemImage: "sparkles")
            } else {
                Label("\(Formatters.int(entry.steps)) шагов", systemImage: "figure.walk")
            }

        default:
            XantinSmallWidgetView(entry: entry)
        }
    }
}

struct XantinLockScreenWidget: Widget {
    let kind = "XantinLockScreenWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: XantinWidgetProvider()) { entry in
            XantinLockScreenView(entry: entry)
        }
        .configurationDisplayName("XantinBot — Экран блокировки")
        .description("Ближайшая пара/смена, строка над часами и прогресс шагов на экране блокировки.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

// MARK: - Live Activity & Dynamic Island Widget

struct XantinLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: XantinLiveActivityAttributes.self) { context in
            // Lock Screen / Banner presentation
            HStack(spacing: 12) {
                Image(systemName: iconName(for: context.state.mode))
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(accentColor(for: context.state.mode))
                    .frame(width: 38, height: 38)
                    .background(accentColor(for: context.state.mode).opacity(0.16), in: Circle())

                VStack(alignment: .leading, spacing: 3) {
                    Text(context.state.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text(context.state.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 2) {
                    if context.state.mode == "class" {
                        Text(timerInterval: context.state.startDate...context.state.endDate, countsDown: true)
                            .font(.headline.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(.blue)
                    } else {
                        Text(context.state.startDate, style: .timer)
                            .font(.headline.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(accentColor(for: context.state.mode))
                    }
                    Text(context.state.metricText)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .padding(14)
            .activityBackgroundTint(Color(.secondarySystemBackground))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.state.title, systemImage: iconName(for: context.state.mode))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accentColor(for: context.state.mode))
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.metricText)
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(context.state.subtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                        if context.state.mode == "class" {
                            Text(timerInterval: context.state.startDate...context.state.endDate, countsDown: true)
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                        } else {
                            Text(context.state.startDate, style: .timer)
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: iconName(for: context.state.mode))
                    .foregroundStyle(accentColor(for: context.state.mode))
            } compactTrailing: {
                if context.state.mode == "class" {
                    Text(timerInterval: context.state.startDate...context.state.endDate, countsDown: true)
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .frame(maxWidth: 46)
                } else {
                    Text(context.state.startDate, style: .timer)
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .frame(maxWidth: 46)
                }
            } minimal: {
                Image(systemName: iconName(for: context.state.mode))
                    .foregroundStyle(accentColor(for: context.state.mode))
            }
        }
    }

    private func iconName(for mode: String) -> String {
        switch mode {
        case "shift": return "cross.case.fill"
        case "sleep": return "bed.double.fill"
        default: return "graduationcap.fill"
        }
    }

    private func accentColor(for mode: String) -> Color {
        switch mode {
        case "shift": return .green
        case "sleep": return .indigo
        default: return .blue
        }
    }
}

@main
struct XantinBotWidgetsBundle: WidgetBundle {
    var body: some Widget {
        XantinHomeWidget()
        XantinFullDayLargeWidget()
        XantinFinanceWidget()
        XantinStudyWidget()
        XantinHealthWidget()
        XantinLockScreenWidget()
        XantinLiveActivityWidget()
        if #available(iOS 18.0, *) {
            XantinWaterControlWidget()
            XantinSleepControlWidget()
        }
    }
}
