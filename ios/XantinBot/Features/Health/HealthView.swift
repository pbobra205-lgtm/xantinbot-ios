import Charts
import PhotosUI
import SwiftUI

struct HealthView: View {
    @Environment(AppState.self) private var appState
    @State private var health: HealthResponse? = SharedCache.load(HealthResponse.self, forKey: "health")
    @State private var pedometer = PedometerManager.shared
    @State private var healthKit = HealthKitManager.shared
    @State private var waterHaptic: Int = 0
    @State private var toastMessage: String?

    // Food & Scanner
    @State private var showFoodSearchSheet: Bool = false
    @State private var showBarcodeScanner: Bool = false
    @State private var showLogWeightSheet: Bool = false
    @State private var showProfileSheet: Bool = false
    @State private var showAddComboSheet: Bool = false
    @State private var editingFoodEntry: FoodDiaryEntry?
    @State private var aiPhotoItem: PhotosPickerItem?
    @State private var aiPendingEstimate: AIFoodEstimate?
    @State private var barcodePendingProduct: FoodSearchItem?

    private var effectiveSteps: Int {
        max(health?.log?.steps ?? 0, pedometer.todaySteps, healthKit.todaySteps)
    }

    var body: some View {
        NavigationStack {
            List {
                if let h = health {
                    // Steps (CoreMotion + Apple Health) & Water & Sleep
                    Section("Сегодня") {
                        stepsRow(h)
                        waterRow(h)
                        sleepRow(h)
                        appleHealthRow()
                    }

                    // Nutrition & Quick Actions
                    Section("Питание и КБЖУ") {
                        caloriesSummaryRow(h)

                        HStack(spacing: 8) {
                            Button {
                                showFoodSearchSheet = true
                            } label: {
                                Label("Поиск", systemImage: "magnifyingglass")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)

                            Button {
                                showBarcodeScanner = true
                            } label: {
                                Label("Штрихкод", systemImage: "barcode.viewfinder")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            PhotosPicker(selection: $aiPhotoItem, matching: .images) {
                                Label("ИИ-фото", systemImage: "camera.macro")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(.vertical, 2)

                        Button {
                            Task {
                                let cnt = (try? await APIClient.shared.repeatYesterdayFood()) ?? 0
                                await loadHealth(syncPedometer: false)
                                showToast(cnt > 0 ? "Повторено блюд: \(cnt)" : "Вчера записей не было")
                            }
                        } label: {
                            Label("Повторить вчерашнее меню", systemImage: "arrow.counterclockwise")
                                .font(.subheadline)
                        }

                        if h.diary.isEmpty {
                            Text("Дневник питания за сегодня пуст")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(h.diary) { entry in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(entry.food_name).font(.subheadline.weight(.medium))
                                        Text("\(Int(entry.grams)) г · Б \(Int(entry.protein)) / Ж \(Int(entry.fat)) / У \(Int(entry.carbs))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .monospacedDigit()
                                    }
                                    Spacer()
                                    Text("\(Int(round(entry.kcal))) ккал")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.orange)
                                        .monospacedDigit()
                                }
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    editingFoodEntry = entry
                                }
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        Task {
                                            try? await APIClient.shared.deleteFood(id: entry.id)
                                            await loadHealth(syncPedometer: false)
                                        }
                                    } label: {
                                        Label("Удалить", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }

                    // Food Combos
                    Section("Комбо-наборы (\(h.combos.count))") {
                        if h.combos.isEmpty {
                            Text("Сохраните любимые приёмы пищи, чтобы добавлять их в 1 тап")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(h.combos) { combo in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(combo.name)
                                            .font(.subheadline.weight(.medium))
                                        Text("\(Int(combo.total_grams)) г · \(Int(round(combo.total_kcal))) ккал · Б \(Int(combo.total_protein)) / Ж \(Int(combo.total_fat)) / У \(Int(combo.total_carbs))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .monospacedDigit()
                                    }
                                    Spacer()
                                    Button("Съел") {
                                        Task {
                                            try? await APIClient.shared.applyFoodCombo(id: combo.id)
                                            await loadHealth(syncPedometer: false)
                                            showToast("Комбо «\(combo.name)» добавлено")
                                        }
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        Task {
                                            try? await APIClient.shared.deleteFoodCombo(id: combo.id)
                                            await loadHealth(syncPedometer: false)
                                        }
                                    } label: {
                                        Label("Удалить", systemImage: "trash")
                                    }
                                }
                            }
                        }
                        Button {
                            showAddComboSheet = true
                        } label: {
                            Label("Создать комбо-набор", systemImage: "plus.rectangle.on.rectangle")
                                .font(.subheadline.weight(.medium))
                        }
                    }

                    // Swift Charts: Steps 7 days
                    Section("Шаги за 7 дней") {
                        steps7DaysChart(h)
                            .frame(height: 190)
                            .padding(.vertical, 6)
                    }

                    // Swift Charts: Weight dynamics + 7-day moving average
                    Section {
                        if h.weight_logs.count >= 2 {
                            weightChart(h.weight_logs)
                                .frame(height: 200)
                                .padding(.vertical, 6)
                        } else {
                            Text("Добавьте минимум 2 замера веса для графика")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        Button {
                            showLogWeightSheet = true
                        } label: {
                            Label("Записать вес (сейчас \(String(format: "%.1f", h.body_metrics.weight_kg)) кг)", systemImage: "scalemass.fill")
                        }
                    } header: {
                        Text("Динамика веса")
                    }

                    // Yandex Music Weekly Stats
                    if let music = h.music_week, (music.total_minutes ?? 0) > 0 || (music.active_days ?? 0) > 0 {
                        Section("Яндекс Музыка за неделю") {
                            if let track = music.track_of_week, !track.isEmpty {
                                LabeledContent("Трек недели", value: track)
                            }
                            if let mins = music.total_minutes {
                                LabeledContent("Прослушано", value: "\(Int(round(mins))) мин (\(music.active_days ?? 0) дн.)")
                                    .monospacedDigit()
                            }
                            if let artists = music.top_artists, !artists.isEmpty {
                                LabeledContent("Топ-артисты", value: artists.joined(separator: ", "))
                            }
                            if let withM = music.avg_steps_with_music, withM > 0 {
                                LabeledContent("Шаги с музыкой", value: "\(Formatters.int(withM)) / день")
                                    .monospacedDigit()
                            }
                        }
                    }
                } else {
                    Section {
                        ProgressView("Загрузка здоровья…")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Здоровье")
            .navigationBarTitleDisplayMode(.large)
            .refreshable { await loadHealth(syncPedometer: true) }
            .sensoryFeedback(.impact(weight: .light), trigger: waterHaptic)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showProfileSheet = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .disabled(health == nil)
                }
            }
            .overlay(alignment: .bottom) {
                if let toastMessage {
                    Text(toastMessage)
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.bottom, 12)
                }
            }
            .onChange(of: aiPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self) {
                        await runAIFoodPhoto(data)
                    }
                    await MainActor.run { aiPhotoItem = nil }
                }
            }
            .sheet(isPresented: $showFoodSearchSheet) {
                FoodSearchSheet {
                    await loadHealth(syncPedometer: false)
                    showToast("Блюдо добавлено")
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showBarcodeScanner) {
                NativeCodeScannerSheet(mode: .barcodeFood) { code in
                    Task { await lookupBarcode(code) }
                }
            }
            .sheet(isPresented: $showLogWeightSheet) {
                LogWeightSheet(currentWeight: health?.body_metrics.weight_kg ?? 75.0) {
                    await loadHealth(syncPedometer: false)
                    showToast("Вес обновлён")
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showProfileSheet) {
                if let h = health {
                    HealthProfileSheet(
                        metrics: h.body_metrics,
                        currentStepsGoal: h.settings?.steps_goal ?? 12500
                    ) {
                        await loadHealth(syncPedometer: false)
                        showToast("Профиль КБЖУ обновлён")
                    }
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                }
            }
            .sheet(isPresented: $showAddComboSheet) {
                AddFoodComboSheet {
                    await loadHealth(syncPedometer: false)
                    showToast("Комбо сохранено")
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .sheet(item: $editingFoodEntry) { entry in
                EditFoodEntrySheet(entry: entry) {
                    await loadHealth(syncPedometer: false)
                    showToast("Запись обновлена")
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .sheet(item: $barcodePendingProduct) { prod in
                ConfirmFoodPortionSheet(
                    name: prod.name,
                    barcode: prod.barcode ?? "",
                    kcal100: prod.kcal_100g,
                    protein100: prod.protein_100g,
                    fat100: prod.fat_100g,
                    carbs100: prod.carbs_100g,
                    defaultGrams: 100
                ) {
                    await loadHealth(syncPedometer: false)
                    showToast("Продукт записан")
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: Binding(
                get: { aiPendingEstimate != nil },
                set: { if !$0 { aiPendingEstimate = nil } }
            )) {
                if let est = aiPendingEstimate {
                    ConfirmFoodPortionSheet(
                        name: est.name ?? "Блюдо (ИИ)",
                        barcode: "",
                        kcal100: est.kcal_100g ?? 150,
                        protein100: est.protein_100g ?? 10,
                        fat100: est.fat_100g ?? 6,
                        carbs100: est.carbs_100g ?? 15,
                        defaultGrams: est.grams ?? 200
                    ) {
                        await loadHealth(syncPedometer: false)
                        showToast("Блюдо от ИИ добавлено")
                    }
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
                }
            }
            .task { await loadHealth(syncPedometer: true) }
        }
    }

    // MARK: - Subviews

    @ViewBuilder
    private func stepsRow(_ h: HealthResponse) -> some View {
        let goal = max(1, h.settings?.steps_goal ?? 12500)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Шаги (CoreMotion)", systemImage: "figure.walk")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.green)
                Spacer()
                Text("\(Formatters.int(effectiveSteps)) / \(Formatters.int(goal))")
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
            }
            ProgressView(value: min(1.0, Double(effectiveSteps) / Double(goal)))
                .tint(.green)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func waterRow(_ h: HealthResponse) -> some View {
        let water = h.log?.water_ml ?? 0
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Label("Вода", systemImage: "drop.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.cyan)
                Text("\(water) / 2500 мл")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer()
            Button("+250") {
                Task { await addWater(250) }
            }
            .buttonStyle(.bordered)
            .tint(.cyan)
            .controlSize(.small)

            Button("+500") {
                Task { await addWater(500) }
            }
            .buttonStyle(.borderedProminent)
            .tint(.cyan)
            .controlSize(.small)
        }
    }

    @ViewBuilder
    private func sleepRow(_ h: HealthResponse) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Label("Сон", systemImage: "bed.double.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.indigo)
                if let active = h.active_sleep {
                    Text("Сон идёт с \(String(active.started_at.suffix(8).prefix(5)))")
                        .font(.caption)
                        .foregroundStyle(.indigo)
                        .monospacedDigit()
                } else if let hrs = h.log?.sleep_hours, hrs > 0 {
                    Text(String(format: "%.1f ч (%@–%@)", hrs, h.log?.sleep_start ?? "", h.log?.sleep_end ?? ""))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else {
                    Text("Сон не записан")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if h.active_sleep != nil {
                Button("Проснулся") {
                    Task {
                        let res = try? await APIClient.shared.wakeSleep()
                        LiveActivityManager.shared.stopAllActivities()
                        await loadHealth(syncPedometer: false)
                        showToast(String(format: "Сон: %.1f ч", res?.sleep_hours ?? 0))
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.indigo)
                .controlSize(.small)
            } else {
                Button("Лёг спать") {
                    Task {
                        try? await APIClient.shared.startSleep()
                        _ = await LiveActivityManager.shared.startSleepActivity()
                        await loadHealth(syncPedometer: false)
                        showToast("Спокойной ночи!")
                    }
                }
                .buttonStyle(.bordered)
                .tint(.indigo)
                .controlSize(.small)
            }
        }
    }

    @ViewBuilder
    private func appleHealthRow() -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Label("Apple Health", systemImage: "heart.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.pink)
                if healthKit.isEnabled {
                    let hrText = healthKit.latestHeartRateBPM.map { "Пульс \($0) уд/м · " } ?? ""
                    Text("\(hrText)Актив. \(healthKit.activeKcal) ккал")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else {
                    Text("Авто-синхронизация сна, веса и Apple Watch")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button(healthKit.isEnabled ? "Синхр." : "Подключить") {
                Task {
                    if healthKit.isEnabled {
                        await healthKit.syncAllToServer()
                        await loadHealth(syncPedometer: false)
                        showToast(healthKit.lastSyncMessage ?? "Apple Health синхронизирован")
                    } else {
                        let ok = await healthKit.requestAuthorization()
                        if ok {
                            await loadHealth(syncPedometer: false)
                            showToast("Apple Health подключён!")
                        } else if let msg = healthKit.lastSyncMessage {
                            showToast(msg)
                        }
                    }
                }
            }
            .buttonStyle(.bordered)
            .tint(.pink)
            .controlSize(.small)
        }
    }

    @ViewBuilder
    private func caloriesSummaryRow(_ h: HealthResponse) -> some View {
        let eaten = Int(round(h.totals.kcal ?? 0))
        let goal = h.body_metrics.target_kcal + (h.activity_bonus?.extra_kcal ?? 0)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(eaten) / \(goal) ккал")
                    .font(.headline.weight(.bold))
                    .monospacedDigit()
                Spacer()
                Text("Б \(Int(h.totals.protein ?? 0)) · Ж \(Int(h.totals.fat ?? 0)) · У \(Int(h.totals.carbs ?? 0))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            ProgressView(value: min(1.0, Double(eaten) / Double(max(1, goal))))
                .tint(.orange)
        }
        .padding(.vertical, 2)
    }

    // MARK: - Swift Charts

    @ViewBuilder
    private func steps7DaysChart(_ h: HealthResponse) -> some View {
        let goal = h.settings?.steps_goal ?? 12500
        Chart {
            ForEach(h.history_7d) { item in
                let st = max(item.steps, pedometer.last7DaysSteps[item.date] ?? 0)
                BarMark(
                    x: .value("День", item.label),
                    y: .value("Шаги", st)
                )
                .foregroundStyle(st >= goal ? Color.green : Color.blue.opacity(0.75))
                .cornerRadius(6)
            }
            RuleMark(y: .value("Цель", goal))
                .foregroundStyle(.green)
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .annotation(position: .top, alignment: .trailing) {
                    Text("Цель \(Formatters.int(goal))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.green)
                }
        }
        .chartYAxis {
            AxisMarks(position: .leading)
        }
    }

    @ViewBuilder
    private func weightChart(_ logs: [WeightLog]) -> some View {
        let sorted = logs.sorted { $0.log_date < $1.log_date }
        let maPoints: [(String, Double)] = sorted.enumerated().map { idx, item in
            let start = max(0, idx - 6)
            let slice = sorted[start...idx]
            let avg = slice.reduce(0.0) { $0 + $1.weight_kg } / Double(slice.count)
            return (item.log_date, avg)
        }
        let minW = (sorted.map(\.weight_kg).min() ?? 60) - 1.5
        let maxW = (sorted.map(\.weight_kg).max() ?? 90) + 1.5

        Chart {
            ForEach(sorted) { item in
                PointMark(
                    x: .value("Дата", Formatters.shortRuDate(item.log_date)),
                    y: .value("Вес", item.weight_kg)
                )
                .foregroundStyle(.blue.opacity(0.65))
                .symbolSize(36)
            }
            ForEach(maPoints, id: \.0) { pt in
                LineMark(
                    x: .value("Дата", Formatters.shortRuDate(pt.0)),
                    y: .value("Среднее 7д", pt.1)
                )
                .foregroundStyle(.indigo)
                .lineStyle(StrokeStyle(lineWidth: 2.5))
                .interpolationMethod(.catmullRom)
            }
        }
        .chartYScale(domain: minW...maxW)
        .chartYAxis {
            AxisMarks(position: .leading)
        }
    }

    // MARK: - Actions

    private func loadHealth(syncPedometer: Bool) async {
        if syncPedometer {
            await pedometer.syncLast7DaysToServer()
            if healthKit.isEnabled {
                await healthKit.syncAllToServer()
            }
        }
        do {
            let res = try await APIClient.shared.fetchHealth()
            await MainActor.run { self.health = res }
        } catch APIError.unauthorized {
            await MainActor.run { appState.handleUnauthorized() }
        } catch {}
    }

    private func addWater(_ ml: Int) async {
        waterHaptic += 1
        healthKit.saveWaterToHealth(ml: ml)
        if let res = try? await APIClient.shared.addWater(deltaMl: ml) {
            await loadHealth(syncPedometer: false)
            showToast("Вода: \(res.water_ml) мл")
        }
    }

    private func lookupBarcode(_ code: String) async {
        showToast("Поиск штрихкода \(code)…")
        do {
            let res = try await APIClient.shared.lookupBarcode(code: code)
            if let prod = res.product {
                await MainActor.run { self.barcodePendingProduct = prod }
            } else {
                showToast("Товар не найден в базе")
            }
        } catch {
            showToast("Товар не найден")
        }
    }

    private func runAIFoodPhoto(_ data: Data) async {
        showToast("ИИ анализирует фото…")
        do {
            let est = try await APIClient.shared.analyzeFoodPhoto(imageData: data)
            await MainActor.run { self.aiPendingEstimate = est }
        } catch {
            showToast("Ошибка ИИ: \(error.localizedDescription)")
        }
    }

    private func showToast(_ text: String) {
        withAnimation { toastMessage = text }
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            await MainActor.run { withAnimation { toastMessage = nil } }
        }
    }
}

// MARK: - Health Sheets

struct FoodSearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onAdded: () async -> Void

    @State private var query: String = ""
    @State private var recentItems: [FoodSearchItem] = []
    @State private var searchItems: [FoodSearchItem] = []
    @State private var selectedItem: FoodSearchItem?

    var body: some View {
        NavigationStack {
            List {
                let items = query.isEmpty ? recentItems : searchItems
                Section(query.isEmpty ? "Недавние блюда" : "Результаты поиска") {
                    if items.isEmpty {
                        Text(query.isEmpty ? "Введите название блюда" : "Ничего не найдено")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(items) { item in
                            Button {
                                selectedItem = item
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                        Text("Б \(Int(item.protein_100g)) · Ж \(Int(item.fat_100g)) · У \(Int(item.carbs_100g)) на 100 г")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text("\(Int(item.kcal_100g)) ккал")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.orange)
                                        .monospacedDigit()
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Поиск блюда (ккал/100 г)")
            .onChange(of: query) { _, newQ in
                Task {
                    let trimmed = newQ.trimmingCharacters(in: .whitespaces)
                    if trimmed.count >= 2 {
                        searchItems = (try? await APIClient.shared.searchFood(query: trimmed)) ?? []
                    } else {
                        searchItems = []
                    }
                }
            }
            .navigationTitle("Добавить еду")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } }
            }
            .task {
                recentItems = (try? await APIClient.shared.recentFood()) ?? []
            }
            .sheet(item: $selectedItem) { item in
                ConfirmFoodPortionSheet(
                    name: item.name,
                    barcode: item.barcode ?? "",
                    kcal100: item.kcal_100g,
                    protein100: item.protein_100g,
                    fat100: item.fat_100g,
                    carbs100: item.carbs_100g,
                    defaultGrams: 150
                ) {
                    await onAdded()
                    await MainActor.run { dismiss() }
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
        }
    }
}

struct ConfirmFoodPortionSheet: View {
    @Environment(\.dismiss) private var dismiss
    let name: String
    let barcode: String
    let kcal100: Double
    let protein100: Double
    let fat100: Double
    let carbs100: Double
    let onSaved: () async -> Void

    @State private var gramsText: String

    init(
        name: String,
        barcode: String,
        kcal100: Double,
        protein100: Double,
        fat100: Double,
        carbs100: Double,
        defaultGrams: Double,
        onSaved: @escaping () async -> Void
    ) {
        self.name = name
        self.barcode = barcode
        self.kcal100 = kcal100
        self.protein100 = protein100
        self.fat100 = fat100
        self.carbs100 = carbs100
        self.onSaved = onSaved
        _gramsText = State(initialValue: String(format: "%.0f", defaultGrams))
    }

    private var grams: Double {
        Double(gramsText.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(name) {
                    TextField("Порция (г)", text: $gramsText)
                        .keyboardType(.decimalPad)
                        .monospacedDigit()
                    let factor = grams / 100.0
                    LabeledContent("Калории", value: "\(Int(round(kcal100 * factor))) ккал")
                        .monospacedDigit()
                    LabeledContent("Б / Ж / У", value: "\(Int(protein100 * factor)) / \(Int(fat100 * factor)) / \(Int(carbs100 * factor)) г")
                        .monospacedDigit()
                }
            }
            .navigationTitle("Порция")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Добавить") {
                        Task {
                            guard grams > 0 else { return }
                            try? await APIClient.shared.addFood(
                                name: name,
                                grams: grams,
                                kcal100: kcal100,
                                protein100: protein100,
                                fat100: fat100,
                                carbs100: carbs100,
                                barcode: barcode
                            )
                            let factor = grams / 100.0
                            HealthKitManager.shared.saveFoodToHealth(
                                kcal: kcal100 * factor,
                                protein: protein100 * factor,
                                fat: fat100 * factor,
                                carbs: carbs100 * factor
                            )
                            await onSaved()
                            await MainActor.run { dismiss() }
                        }
                    }
                    .disabled(grams <= 0)
                }
            }
        }
    }
}

struct LogWeightSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onSaved: () async -> Void
    @State private var weightText: String

    init(currentWeight: Double, onSaved: @escaping () async -> Void) {
        self.onSaved = onSaved
        _weightText = State(initialValue: String(format: "%.1f", currentWeight))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Замер веса") {
                    TextField("Вес (кг)", text: $weightText)
                        .keyboardType(.decimalPad)
                        .monospacedDigit()
                }
            }
            .navigationTitle("Записать вес")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        Task {
                            guard let kg = Double(weightText.replacingOccurrences(of: ",", with: ".")), kg >= 30, kg <= 250 else { return }
                            try? await APIClient.shared.logWeight(kg: kg)
                            await onSaved()
                            await MainActor.run { dismiss() }
                        }
                    }
                }
            }
        }
    }
}
