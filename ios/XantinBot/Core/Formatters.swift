import Foundation

enum Formatters {
    private static let rubFormatter: NumberFormatter = {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.groupingSeparator = " "
        nf.maximumFractionDigits = 0
        return nf
    }()

    private static let intFormatter: NumberFormatter = {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.groupingSeparator = " "
        nf.maximumFractionDigits = 0
        return nf
    }()

    private static let isoDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(identifier: "Europe/Moscow") ?? .current
        return df
    }()

    private static let ruShortDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "d MMM"
        df.locale = Locale(identifier: "ru_RU")
        return df
    }()

    private static let monthParamFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM"
        df.locale = Locale(identifier: "en_US_POSIX")
        return df
    }()

    private static let ruMonthTitleFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "LLLL yyyy"
        df.locale = Locale(identifier: "ru_RU")
        return df
    }()

    static func rub(_ value: Double) -> String {
        let formatted = rubFormatter.string(from: NSNumber(value: round(value))) ?? "\(Int(value))"
        return "\(formatted) ₽"
    }

    static func int(_ value: Int) -> String {
        intFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func isoDate(_ date: Date) -> String {
        isoDateFormatter.string(from: date)
    }

    static func parseISODate(_ raw: String) -> Date? {
        isoDateFormatter.date(from: String(raw.prefix(10)))
    }

    static func shortRuDate(_ iso: String) -> String {
        guard let d = parseISODate(iso) else { return iso }
        return ruShortDateFormatter.string(from: d)
    }

    static func monthParam(_ date: Date) -> String {
        monthParamFormatter.string(from: date)
    }

    static func ruMonthTitle(_ date: Date) -> String {
        ruMonthTitleFormatter.string(from: date).capitalized
    }

    static func todayISO(offsetDays: Int = 0) -> String {
        let cal = Calendar.current
        let d = cal.date(byAdding: .day, value: offsetDays, to: Date()) ?? Date()
        return isoDate(d)
    }

    static let weekdayNamesRu = ["Понедельник", "Вторник", "Среда", "Четверг", "Пятница", "Суббота", "Воскресенье"]
    static let weekdayShortRu = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]
}
