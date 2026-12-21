import Foundation
import HealthKit
import Observation

@Observable
final class HealthKitManager {
    static let shared = HealthKitManager()

    private let store = HKHealthStore()
    private let enabledKey = "xantin_healthkit_enabled"

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }
    var isAuthorized: Bool = false
    var isSyncing: Bool = false
    var lastSyncMessage: String?

    // Live metrics read from Apple Health
    var todaySteps: Int = 0
    var activeKcal: Int = 0
    var latestHeartRateBPM: Int?
    var latestWeightKg: Double?
    var lastSleepHours: Double = 0
    var lastSleepStart: String = ""
    var lastSleepEnd: String = ""

    var isEnabled: Bool {
        get { SharedCache.sharedDefaults.bool(forKey: enabledKey) }
        set { SharedCache.sharedDefaults.set(newValue, forKey: enabledKey) }
    }

    private var readTypes: Set<HKObjectType> {
        var set = Set<HKObjectType>()
        if let steps = HKQuantityType.quantityType(forIdentifier: .stepCount) { set.insert(steps) }
        if let weight = HKQuantityType.quantityType(forIdentifier: .bodyMass) { set.insert(weight) }
        if let activeEnergy = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned) { set.insert(activeEnergy) }
        if let hr = HKQuantityType.quantityType(forIdentifier: .heartRate) { set.insert(hr) }
        if let sleep = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) { set.insert(sleep) }
        return set
    }

    private var writeTypes: Set<HKSampleType> {
        var set = Set<HKSampleType>()
        if let water = HKQuantityType.quantityType(forIdentifier: .dietaryWater) { set.insert(water) }
        if let energy = HKQuantityType.quantityType(forIdentifier: .dietaryEnergyConsumed) { set.insert(energy) }
        if let protein = HKQuantityType.quantityType(forIdentifier: .dietaryProtein) { set.insert(protein) }
        if let fat = HKQuantityType.quantityType(forIdentifier: .dietaryFatTotal) { set.insert(fat) }
        if let carbs = HKQuantityType.quantityType(forIdentifier: .dietaryCarbohydrates) { set.insert(carbs) }
        return set
    }

    private init() {}

    // MARK: - Authorization & Background Delivery

    @MainActor
    func requestAuthorization() async -> Bool {
        guard isAvailable else {
            lastSyncMessage = "Apple Health недоступен на этом устройстве"
            return false
        }
        do {
            try await store.requestAuthorization(toShare: writeTypes, read: readTypes)
            self.isAuthorized = true
            self.isEnabled = true
            enableBackgroundObservers()
            await syncAllToServer()
            return true
        } catch {
            self.lastSyncMessage = "Ошибка доступа к Apple Health: \(error.localizedDescription)"
            return false
        }
    }

    private func enableBackgroundObservers() {
        let typesToObserve: [HKSampleType] = [
            HKQuantityType.quantityType(forIdentifier: .stepCount),
            HKQuantityType.quantityType(forIdentifier: .bodyMass),
            HKCategoryType.categoryType(forIdentifier: .sleepAnalysis)
        ].compactMap { $0 }

        for sampleType in typesToObserve {
            store.enableBackgroundDelivery(for: sampleType, frequency: .hourly) { _, _ in }
            let query = HKObserverQuery(sampleType: sampleType, predicate: nil) { [weak self] _, completion, error in
                guard error == nil, let self else {
                    completion()
                    return
                }
                Task {
                    await self.syncAllToServer()
                    completion()
                }
            }
            store.execute(query)
        }
    }

    // MARK: - Full Sync (Apple Health -> XantinBot Backend)

    @MainActor
    func syncAllToServer() async {
        guard isAvailable, isEnabled, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        let todayISO = Formatters.todayISO()
        var syncedParts: [String] = []

        // 1. Steps today (includes Apple Watch + iPhone)
        let steps = await fetchTodayCumulative(.stepCount, unit: .count())
        if steps > 0 {
            self.todaySteps = Int(round(steps))
            if APIClient.shared.isAuthenticated {
                try? await APIClient.shared.logSteps(steps: self.todaySteps, date: todayISO)
            }
            syncedParts.append("\(self.todaySteps) шаг.")
        }

        // 2. Active Calories today
        let kcal = await fetchTodayCumulative(.activeEnergyBurned, unit: .kilocalorie())
        self.activeKcal = Int(round(kcal))

        // 3. Latest Heart Rate
        if let hr = await fetchLatestQuantity(.heartRate, unit: HKUnit.count().unitDivided(by: .minute())) {
            self.latestHeartRateBPM = Int(round(hr))
        }

        // 4. Latest Weight (within last 7 days)
        if let kg = await fetchLatestQuantity(.bodyMass, unit: .gramUnit(with: .kilo), maxAgeDays: 7), kg >= 30, kg <= 250 {
            let rounded = (kg * 10).rounded() / 10
            self.latestWeightKg = rounded
            if APIClient.shared.isAuthenticated {
                try? await APIClient.shared.logWeight(kg: rounded, date: todayISO)
            }
            syncedParts.append(String(format: "%.1f кг", rounded))
        }

        // 5. Last night's sleep
        if let sleep = await fetchLastNightSleep(), sleep.hours >= 0.5 {
            self.lastSleepHours = sleep.hours
            self.lastSleepStart = sleep.startHHMM
            self.lastSleepEnd = sleep.endHHMM
            if APIClient.shared.isAuthenticated {
                try? await APIClient.shared.logSleep(start: sleep.startHHMM, end: sleep.endHHMM, date: todayISO)
            }
            syncedParts.append(String(format: "сон %.1fч", sleep.hours))
        }

        if !syncedParts.isEmpty {
            self.lastSyncMessage = "Apple Health: " + syncedParts.joined(separator: " · ")
        }
    }

    // MARK: - Write Back to Apple Health

    func saveWaterToHealth(ml: Int) {
        guard isAvailable, isEnabled, ml > 0,
              let waterType = HKQuantityType.quantityType(forIdentifier: .dietaryWater) else { return }
        let now = Date()
        let qty = HKQuantity(unit: .literUnit(with: .milli), doubleValue: Double(ml))
        let sample = HKQuantitySample(type: waterType, quantity: qty, start: now, end: now)
        store.save(sample) { _, _ in }
    }

    func saveFoodToHealth(kcal: Double, protein: Double, fat: Double, carbs: Double) {
        guard isAvailable, isEnabled else { return }
        let now = Date()
        var samples: [HKQuantitySample] = []

        if kcal > 0, let t = HKQuantityType.quantityType(forIdentifier: .dietaryEnergyConsumed) {
            samples.append(HKQuantitySample(type: t, quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal), start: now, end: now))
        }
        if protein > 0, let t = HKQuantityType.quantityType(forIdentifier: .dietaryProtein) {
            samples.append(HKQuantitySample(type: t, quantity: HKQuantity(unit: .gram(), doubleValue: protein), start: now, end: now))
        }
        if fat > 0, let t = HKQuantityType.quantityType(forIdentifier: .dietaryFatTotal) {
            samples.append(HKQuantitySample(type: t, quantity: HKQuantity(unit: .gram(), doubleValue: fat), start: now, end: now))
        }
        if carbs > 0, let t = HKQuantityType.quantityType(forIdentifier: .dietaryCarbohydrates) {
            samples.append(HKQuantitySample(type: t, quantity: HKQuantity(unit: .gram(), doubleValue: carbs), start: now, end: now))
        }
        guard !samples.isEmpty else { return }
        store.save(samples) { _, _ in }
    }

    // MARK: - HealthKit Queries

    private func fetchTodayCumulative(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit) async -> Double {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { return 0 }
        let start = Calendar.current.startOfDay(for: Date())
        let predicate = HKQuery.predicateForSamples(withStart: start, end: Date(), options: .strictStartDate)
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum) { _, stats, _ in
                continuation.resume(returning: stats?.sumQuantity()?.doubleValue(for: unit) ?? 0)
            }
            store.execute(query)
        }
    }

    private func fetchLatestQuantity(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, maxAgeDays: Int = 2) async -> Double? {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { return nil }
        let start = Calendar.current.date(byAdding: .day, value: -maxAgeDays, to: Date()) ?? Date()
        let predicate = HKQuery.predicateForSamples(withStart: start, end: Date(), options: .strictStartDate)
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: 1, sortDescriptors: [sort]) { _, samples, _ in
                let val = (samples?.first as? HKQuantitySample)?.quantity.doubleValue(for: unit)
                continuation.resume(returning: val)
            }
            store.execute(query)
        }
    }

    private func fetchLastNightSleep() async -> (hours: Double, startHHMM: String, endHHMM: String)? {
        guard let sleepType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) else { return nil }
        let now = Date()
        let start = Calendar.current.date(byAdding: .hour, value: -20, to: now) ?? now
        let predicate = HKQuery.predicateForSamples(withStart: start, end: now, options: .strictStartDate)
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)

        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: sleepType, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { _, samples, _ in
                guard let catSamples = samples as? [HKCategorySample], !catSamples.isEmpty else {
                    continuation.resume(returning: nil)
                    return
                }
                // 1. Prefer detailed asleep stages (Apple Watch / bands)
                let asleep = catSamples.filter { s in
                    let v = HKCategoryValueSleepAnalysis(rawValue: s.value)
                    return v == .asleepUnspecified || v == .asleepCore || v == .asleepDeep || v == .asleepREM
                }
                // 2. Fallback to .inBed for iPhone-only automatic Sleep Schedule tracking (no watch!)
                let inBed = catSamples.filter { s in
                    HKCategoryValueSleepAnalysis(rawValue: s.value) == .inBed
                }
                let chosen = !asleep.isEmpty ? asleep : inBed
                guard !chosen.isEmpty else {
                    continuation.resume(returning: nil)
                    return
                }
                // Merge overlapping intervals so duration is never double-counted
                let sorted = chosen.sorted { $0.startDate < $1.startDate }
                var merged: [(Date, Date)] = []
                for s in sorted {
                    if let last = merged.last, s.startDate <= last.1 {
                        merged[merged.count - 1] = (last.0, max(last.1, s.endDate))
                    } else {
                        merged.append((s.startDate, s.endDate))
                    }
                }
                guard let firstStart = merged.first?.0, let lastEnd = merged.last?.1 else {
                    continuation.resume(returning: nil)
                    return
                }
                let totalSec = merged.reduce(0.0) { $0 + $1.1.timeIntervalSince($1.0) }
                let hours = (totalSec / 3600.0 * 10).rounded() / 10
                let df = DateFormatter()
                df.dateFormat = "HH:mm"
                continuation.resume(returning: (hours, df.string(from: firstStart), df.string(from: lastEnd)))
            }
            store.execute(query)
        }
    }
}
