import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState

    @State private var serverURL: String = SharedCache.baseURLString
    @State private var connectionStatus: String = "Проверка…"
    @State private var faceIDEnabled: Bool = SharedCache.faceIDEnabled
    @State private var notifyLoans: Bool = SharedCache.notifyLoans
    @State private var notifyShifts: Bool = SharedCache.notifyShifts
    @State private var notifyEvening: Bool = SharedCache.notifyEveningHealth
    @State private var geofence = GeofenceManager.shared
    @State private var offlineQueue = OfflineQueueManager.shared
    @State private var healthKit = HealthKitManager.shared

    @State private var settingsData: SettingsResponse?
    @State private var generatedVoiceToken: String?
    @State private var ymTokenInput: String = ""
    @State private var fnsTokenInput: String = ""
    @State private var exportFileURL: URL?
    @State private var isExporting: Bool = false
    @State private var statusBanner: String?

    var body: some View {
        @Bindable var state = appState

        NavigationStack {
            Form {
                Section("Подключение") {
                    TextField("URL сервера", text: $serverURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    HStack {
                        Text("Статус")
                        Spacer()
                        Text(connectionStatus)
                            .font(.subheadline)
                            .foregroundStyle(connectionStatus.contains("Подключено") ? Color.green : Color.secondary)
                    }
                    Button("Сохранить URL и проверить") {
                        guard let normalized = SharedCache.normalizedHTTPSBaseURL(serverURL) else {
                            statusBanner = "Введите корректный HTTPS URL сервера"
                            return
                        }
                        let oldHost = URLComponents(string: SharedCache.baseURLString)?.host?.lowercased()
                        let newHost = URLComponents(string: normalized)?.host?.lowercased()
                        serverURL = normalized
                        SharedCache.baseURLString = normalized
                        if oldHost != newHost {
                            KeychainStore.clearSessionToken()
                            SharedCache.clearAllCache()
                            appState.isAuthenticated = false
                            dismiss()
                            return
                        }
                        Task { await loadSettings() }
                    }
                }

                Section("Оформление и безопасность") {
                    Picker("Тема", selection: $state.themeOption) {
                        ForEach(AppThemeOption.allCases) { opt in
                            Text(opt.title).tag(opt)
                        }
                    }

                    Toggle("Защита по \(BiometricAuthManager.shared.biometryName)", isOn: $faceIDEnabled)
                        .onChange(of: faceIDEnabled) { oldVal, newVal in
                            if oldVal && !newVal {
                                Task {
                                    let ok = await BiometricAuthManager.shared.authenticate()
                                    if ok {
                                        SharedCache.faceIDEnabled = false
                                    } else {
                                        faceIDEnabled = true
                                    }
                                }
                            } else {
                                SharedCache.faceIDEnabled = newVal
                            }
                        }

                    if let st = settingsData?.settings {
                        NavigationLink {
                            ProfileSettingsView(settings: st) {
                                await loadSettings()
                            }
                        } label: {
                            Label("Профиль, учёба и ЗП", systemImage: "person.text.rectangle")
                        }
                    }

                    NavigationLink {
                        AccountCredentialsView(user: settingsData?.user) {
                            await loadSettings()
                        }
                    } label: {
                        Label("Логин и пароль", systemImage: "lock.shield")
                    }

                    if settingsData?.user?.is_admin == true {
                        NavigationLink {
                            AdminPanelView()
                        } label: {
                            Label("Админ-панель (пользователи и инвайты)", systemImage: "crown.fill")
                                .foregroundStyle(.orange)
                        }
                    }
                }

                Section("Локальные уведомления (без APNs)") {
                    Toggle("Кредиты (за 1–3 дня)", isOn: $notifyLoans)
                        .onChange(of: notifyLoans) { _, val in
                            SharedCache.notifyLoans = val
                            Task { await requestAndReschedule() }
                        }
                    Toggle("Напоминание перед сменой", isOn: $notifyShifts)
                        .onChange(of: notifyShifts) { _, val in
                            SharedCache.notifyShifts = val
                            Task { await requestAndReschedule() }
                        }
                    Toggle("Вечерний чек-ин здоровья (21:30)", isOn: $notifyEvening)
                        .onChange(of: notifyEvening) { _, val in
                            SharedCache.notifyEveningHealth = val
                            Task { await requestAndReschedule() }
                        }
                }

                Section("Apple Health (HealthKit)") {
                    LabeledContent("Статус", value: healthKit.isEnabled ? "Подключён" : "Отключён")
                        .font(.subheadline)
                    if let msg = healthKit.lastSyncMessage {
                        Text(msg)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button(healthKit.isEnabled ? "Синхронизировать Apple Health сейчас" : "Подключить Apple Health") {
                        Task {
                            if healthKit.isEnabled {
                                await healthKit.syncAllToServer()
                                statusBanner = healthKit.lastSyncMessage ?? "Синхронизация завершена"
                            } else {
                                let ok = await healthKit.requestAuthorization()
                                statusBanner = ok ? "Apple Health подключён" : (healthKit.lastSyncMessage ?? "Нет доступа")
                            }
                        }
                    }
                }

                Section("Dynamic Island и Live Activities") {
                    LabeledContent("Разрешено в iOS", value: LiveActivityManager.shared.isSupported ? "Да" : "Выключено")
                        .font(.subheadline)
                    Button("Тест Dynamic Island (15 мин)") {
                        Task {
                            statusBanner = await LiveActivityManager.shared.startTestActivity()
                        }
                    }
                    if LiveActivityManager.shared.activeMode != nil {
                        Button("Остановить Live Activity", role: .destructive) {
                            LiveActivityManager.shared.stopAllActivities()
                            statusBanner = "Live Activity остановлена"
                        }
                    }
                }

                Section("Геозоны и офлайн-очередь") {
                    Toggle("Гео-уведомления (ГПБ №3 и ВОЕНМЕХ)", isOn: Binding(
                        get: { geofence.isEnabled },
                        set: { geofence.isEnabled = $0 }
                    ))
                    LabeledContent("Статус геозоны", value: geofence.authorizationStatusText)
                        .font(.subheadline)

                    LabeledContent("Офлайн-очередь", value: offlineQueue.pendingCount == 0 ? "Пусто" : "\(offlineQueue.pendingCount) действий")
                        .font(.subheadline)
                    if offlineQueue.pendingCount > 0 {
                        Button("Синхронизировать очередь сейчас") {
                            Task {
                                await offlineQueue.flush()
                                statusBanner = "Очередь синхронизирована"
                            }
                        }
                    }
                }

                Section("Интеграции и iOS Команды") {
                    if let ical = settingsData?.integrations?.ical_url, !ical.isEmpty {
                        Button {
                            copySensitiveToClipboard(ical)
                            statusBanner = "Ссылка .ics скопирована (на 2 мин)"
                        } label: {
                            Label("Скопировать .ics календарь", systemImage: "calendar.badge.plus")
                        }
                    }

                    if let healthUrl = settingsData?.integrations?.health_sync_url, !healthUrl.isEmpty {
                        Button {
                            copySensitiveToClipboard(healthUrl)
                            statusBanner = "URL синхронизации Apple Health скопирован (на 2 мин)"
                        } label: {
                            Label("URL Apple Health (для Команд)", systemImage: "heart.text.square")
                        }
                    }

                    if let bankUrl = settingsData?.integrations?.bank_webhook_url, !bankUrl.isEmpty {
                        Button {
                            copySensitiveToClipboard(bankUrl)
                            statusBanner = "URL банк-вебхука скопирован (на 2 мин)"
                        } label: {
                            Label("URL авто-учёта банковских пушей", systemImage: "creditcard.and.123")
                        }
                    }

                    Button {
                        Task { await regenerateSyncKey() }
                    } label: {
                        Label("Перегенерировать Sync Key", systemImage: "arrow.triangle.2.circlepath")
                    }

                    Button {
                        Task { await generateBearerToken() }
                    } label: {
                        Label("Сгенерировать Bearer-токен (Siri / Дропс)", systemImage: "key.fill")
                    }

                    if let tok = generatedVoiceToken {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(tok)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                            Button("Скопировать токен") {
                                copySensitiveToClipboard(tok)
                                statusBanner = "Токен скопирован в буфер (на 2 мин)"
                            }
                            .font(.caption.weight(.semibold))
                        }
                    }
                }

                Section("Яндекс Музыка") {
                    if settingsData?.settings.ym_connected == true {
                        HStack {
                            Label("Подключено", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Spacer()
                            Button("Отключить", role: .destructive) {
                                Task {
                                    try? await APIClient.shared.disconnectYandexMusic()
                                    await loadSettings()
                                }
                            }
                        }
                        Button {
                            Task {
                                do {
                                    try await APIClient.shared.syncYandexMusic()
                                    statusBanner = "Яндекс Музыка синхронизирована"
                                } catch {
                                    statusBanner = "Ошибка синхронизации: \(error.localizedDescription)"
                                }
                            }
                        } label: {
                            Label("Синхронизировать сейчас", systemImage: "arrow.clockwise")
                        }
                    } else {
                        SecureField("OAuth-токен Яндекс Музыки", text: $ymTokenInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Подключить Яндекс Музыку") {
                            Task {
                                do {
                                    try await APIClient.shared.connectYandexMusic(token: ymTokenInput)
                                    ymTokenInput = ""
                                    statusBanner = "Яндекс Музыка подключена"
                                    await loadSettings()
                                } catch {
                                    statusBanner = "Ошибка: \(error.localizedDescription)"
                                }
                            }
                        }
                        .disabled(ymTokenInput.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                Section("ФНС Чеки (proverkacheka.com)") {
                    if settingsData?.settings.fns_connected == true {
                        HStack {
                            Label("Токен подключён", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Spacer()
                            Button("Удалить", role: .destructive) {
                                Task {
                                    try? await APIClient.shared.deleteFnsToken()
                                    statusBanner = "Токен ФНС удалён"
                                    await loadSettings()
                                }
                            }
                        }
                    } else {
                        SecureField("API-токен proverkacheka.com", text: $fnsTokenInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Сохранить токен ФНС") {
                            Task {
                                do {
                                    try await APIClient.shared.saveFnsToken(token: fnsTokenInput)
                                    fnsTokenInput = ""
                                    statusBanner = "Токен ФНС сохранён"
                                    await loadSettings()
                                } catch {
                                    statusBanner = "Ошибка: \(error.localizedDescription)"
                                }
                            }
                        }
                        .disabled(fnsTokenInput.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                Section("Экспорт и резервная копия") {
                    Button {
                        Task { await runExport(format: "json", filename: "xantinbot_backup.json") }
                    } label: {
                        Label("Полный бэкап (JSON)", systemImage: "square.and.arrow.up")
                    }
                    .disabled(isExporting)

                    Button {
                        Task { await runExport(format: "csv_expenses", filename: "xantinbot_expenses.csv") }
                    } label: {
                        Label("Экспорт расходов (CSV)", systemImage: "tablecells")
                    }
                    .disabled(isExporting)

                    Button {
                        Task { await runExport(format: "csv_shifts", filename: "xantinbot_shifts.csv") }
                    } label: {
                        Label("Экспорт смен (CSV)", systemImage: "calendar")
                    }
                    .disabled(isExporting)
                }

                if let statusBanner {
                    Section {
                        Text(statusBanner)
                            .font(.footnote)
                            .foregroundStyle(.blue)
                    }
                }

                Section {
                    Button("Выйти из аккаунта", role: .destructive) {
                        Task { await appState.logout() }
                    }
                }
            }
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
            .task { await loadSettings() }
            .sheet(isPresented: Binding(
                get: { exportFileURL != nil },
                set: { if !$0 { exportFileURL = nil } }
            )) {
                if let url = exportFileURL {
                    ExportShareSheet(fileURL: url)
                }
            }
        }
    }

    private func loadSettings() async {
        do {
            let res = try await APIClient.shared.fetchSettings()
            await MainActor.run {
                self.settingsData = res
                self.connectionStatus = "Подключено"
            }
        } catch {
            await MainActor.run {
                self.connectionStatus = "Нет связи"
            }
        }
    }

    private func generateBearerToken() async {
        do {
            let res = try await APIClient.shared.regenerateVoiceToken()
            await MainActor.run {
                self.generatedVoiceToken = res.token
                self.statusBanner = "Новый Bearer-токен создан"
            }
        } catch {
            await MainActor.run {
                self.statusBanner = "Ошибка: \(error.localizedDescription)"
            }
        }
    }

    private func regenerateSyncKey() async {
        do {
            _ = try await APIClient.shared.regenerateSyncKey()
            await loadSettings()
            await MainActor.run {
                self.statusBanner = "Sync Key перегенерирован — обновите ссылки в Командах/календаре"
            }
        } catch {
            await MainActor.run {
                self.statusBanner = "Ошибка: \(error.localizedDescription)"
            }
        }
    }

    private func runExport(format: String, filename: String) async {
        isExporting = true
        defer { isExporting = false }
        do {
            let data = try await APIClient.shared.exportData(format: format)
            let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
            try data.write(to: tmpURL, options: .atomic)
            await MainActor.run {
                self.exportFileURL = tmpURL
            }
        } catch {
            await MainActor.run {
                self.statusBanner = "Ошибка экспорта: \(error.localizedDescription)"
            }
        }
    }

    private func copySensitiveToClipboard(_ value: String) {
        let expiration = Date().addingTimeInterval(120)
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: value]],
            options: [.localOnly: true, .expirationDate: expiration]
        )
    }

    private func requestAndReschedule() async {
        _ = await LocalNotificationManager.shared.requestAuthorization()
        if let dash = SharedCache.load(DashboardResponse.self, forKey: "dashboard") {
            await LocalNotificationManager.shared.rescheduleAll(
                loans: dash.upcoming_loans,
                shifts: dash.shifts_today,
                tasks: dash.upcoming_tasks
            )
        }
    }
}
