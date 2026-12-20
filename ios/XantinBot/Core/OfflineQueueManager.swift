import Foundation
import Network
import Observation

struct QueuedAction: Codable, Identifiable {
    let id: UUID
    let kind: String // "water", "expense", "skip", "steps"
    let createdAt: Date
    let intValue: Int?
    let doubleValue: Double?
    let text1: String?
    let text2: String?
    let text3: String?
    let dateISO: String?
}

@Observable
final class OfflineQueueManager {
    static let shared = OfflineQueueManager()

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.xantinbot.offlinequeue")
    private let cacheKey = "offline_queue_actions"

    var isOnline: Bool = true
    var pendingCount: Int = 0
    var isFlushing: Bool = false

    private init() {
        let items = loadQueue()
        self.pendingCount = items.count
        monitor.pathUpdateHandler = { [weak self] path in
            let online = (path.status == .satisfied)
            Task { @MainActor in
                guard let self else { return }
                let wasOffline = !self.isOnline
                self.isOnline = online
                if online && (wasOffline || self.pendingCount > 0) {
                    await self.flush()
                }
            }
        }
        monitor.start(queue: queue)
    }

    func enqueueWater(deltaMl: Int, dateISO: String) {
        append(QueuedAction(
            id: UUID(), kind: "water", createdAt: Date(),
            intValue: deltaMl, doubleValue: nil,
            text1: nil, text2: nil, text3: nil, dateISO: dateISO
        ))
    }

    func enqueueExpense(amount: Double, category: String, note: String, dateISO: String) {
        append(QueuedAction(
            id: UUID(), kind: "expense", createdAt: Date(),
            intValue: nil, doubleValue: amount,
            text1: category, text2: note, text3: nil, dateISO: dateISO
        ))
    }

    func enqueueSkip(subject: String, reason: String, note: String, dateISO: String) {
        append(QueuedAction(
            id: UUID(), kind: "skip", createdAt: Date(),
            intValue: nil, doubleValue: nil,
            text1: subject, text2: reason, text3: note, dateISO: dateISO
        ))
    }

    func enqueueSteps(steps: Int, dateISO: String) {
        append(QueuedAction(
            id: UUID(), kind: "steps", createdAt: Date(),
            intValue: steps, doubleValue: nil,
            text1: nil, text2: nil, text3: nil, dateISO: dateISO
        ))
    }

    @MainActor
    func flush() async {
        guard isOnline, !isFlushing, APIClient.shared.isAuthenticated else { return }
        let items = loadQueue()
        guard !items.isEmpty else {
            pendingCount = 0
            return
        }
        isFlushing = true
        var remaining: [QueuedAction] = []

        for item in items {
            do {
                switch item.kind {
                case "water":
                    _ = try await APIClient.shared.addWater(deltaMl: item.intValue ?? 250, date: item.dateISO)
                case "expense":
                    try await APIClient.shared.addExpense(
                        amount: item.doubleValue ?? 0,
                        category: item.text1 ?? "Другое",
                        note: item.text2 ?? "",
                        date: item.dateISO
                    )
                case "skip":
                    try await APIClient.shared.addSkip(
                        subject: item.text1 ?? "",
                        reason: item.text2 ?? "excused",
                        skipDate: item.dateISO ?? Formatters.todayISO(),
                        note: item.text3 ?? ""
                    )
                case "steps":
                    try await APIClient.shared.logSteps(steps: item.intValue ?? 0, date: item.dateISO)
                default:
                    break
                }
            } catch APIError.networkError {
                remaining.append(item)
            } catch {
                // Drop permanently invalid items so queue doesn't jam forever
            }
        }

        saveQueue(remaining)
        pendingCount = remaining.count
        isFlushing = false
    }

    private func append(_ action: QueuedAction) {
        var items = loadQueue()
        items.append(action)
        saveQueue(items)
        Task { @MainActor in
            self.pendingCount = items.count
        }
    }

    private func loadQueue() -> [QueuedAction] {
        SharedCache.load([QueuedAction].self, forKey: cacheKey) ?? []
    }

    private func saveQueue(_ items: [QueuedAction]) {
        SharedCache.save(items, forKey: cacheKey)
    }
}
