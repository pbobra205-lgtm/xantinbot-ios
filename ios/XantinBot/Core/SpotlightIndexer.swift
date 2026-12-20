import CoreSpotlight
import Foundation
import UniformTypeIdentifiers

enum SpotlightIndexer {
    static let domainIdentifier = "com.xantinbot.app.spotlight"

    static func indexDashboard(_ dash: DashboardResponse) {
        var items: [CSSearchableItem] = []

        // Upcoming Study Deadlines
        for task in dash.upcoming_tasks {
            let attrs = CSSearchableItemAttributeSet(contentType: .text)
            attrs.title = "Дедлайн: \(task.title)"
            let due = task.due_date.map { Formatters.shortRuDate($0) } ?? "скоро"
            attrs.contentDescription = "\(task.subject_name ?? "Учёба") · до \(due)"
            attrs.keywords = ["учёба", "дедлайн", "лаба", task.title, task.subject_name ?? ""]
            items.append(CSSearchableItem(
                uniqueIdentifier: "xantin:study:task:\(task.id)",
                domainIdentifier: domainIdentifier,
                attributeSet: attrs
            ))
        }

        // Today's Classes
        for cls in dash.classes_today {
            let attrs = CSSearchableItemAttributeSet(contentType: .text)
            attrs.title = "Пара: \(cls.subject)"
            let room = cls.room?.isEmpty == false ? " · ауд. \(cls.room!)" : ""
            attrs.contentDescription = "\(cls.start_time)–\(cls.end_time)\(room)"
            attrs.keywords = ["пара", "расписание", "военмех", cls.subject, cls.room ?? ""]
            items.append(CSSearchableItem(
                uniqueIdentifier: "xantin:study:class:\(cls.id)",
                domainIdentifier: domainIdentifier,
                attributeSet: attrs
            ))
        }

        // Upcoming Loans
        for loan in dash.upcoming_loans {
            let attrs = CSSearchableItemAttributeSet(contentType: .text)
            attrs.title = "Кредит: \(loan.loan_name) · \(Formatters.rub(loan.amount))"
            attrs.contentDescription = "Платёж до \(Formatters.shortRuDate(loan.due_date))"
            attrs.keywords = ["кредит", "финансы", "платёж", loan.loan_name, loan.loan_title ?? ""]
            items.append(CSSearchableItem(
                uniqueIdentifier: "xantin:finance:loan:\(loan.id)",
                domainIdentifier: domainIdentifier,
                attributeSet: attrs
            ))
        }

        // Friend Debts
        for debt in dash.active_debts {
            let attrs = CSSearchableItemAttributeSet(contentType: .text)
            attrs.title = "Долг: \(debt.debtor_name) · \(Formatters.rub(debt.amount))"
            attrs.contentDescription = "Вернуть до \(Formatters.shortRuDate(debt.due_date))"
            attrs.keywords = ["долг", "финансы", debt.debtor_name]
            items.append(CSSearchableItem(
                uniqueIdentifier: "xantin:finance:debt:\(debt.id)",
                domainIdentifier: domainIdentifier,
                attributeSet: attrs
            ))
        }

        let index = CSSearchableIndex.default()
        index.deleteSearchableItems(withDomainIdentifiers: [domainIdentifier]) { _ in
            index.indexSearchableItems(items, completionHandler: nil)
        }
    }

    static func targetTab(forUniqueIdentifier id: String) -> MainTab? {
        if id.hasPrefix("xantin:study:") { return .study }
        if id.hasPrefix("xantin:finance:") { return .finance }
        if id.hasPrefix("xantin:work:") { return .work }
        if id.hasPrefix("xantin:health:") { return .health }
        return .dashboard
    }
}
