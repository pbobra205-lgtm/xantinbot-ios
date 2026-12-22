import SwiftUI

struct DashboardView: View {
    @Environment(AppState.self) private var appState
    @State private var dayOffset: Int = 0 // -1 = Вчера, 0 = Сегодня, 1 = Завтра
    @State private var dashboard: DashboardResponse? = SharedCache.load(DashboardResponse.self, forKey: "dashboard")
    @State private var pedometer = PedometerManager.shared
    @State private var offlineQueue = OfflineQueueManager.shared
    @State private var liveActivity = LiveActivityManager.shared
    @State private var isRefreshing: Bool = false
    @State private var toastMessage: String?
    @State private var waterHapticTrigger: Int = 0

    // AI Quick Input & Weekly Digest
    @State private var aiInputText: String = ""
    @State private var isSendingAI: Bool = false
    @State private var showDigestSheet: Bool = false
    @State private var digestText: String?
    @State private var isLoadingDigest: Bool = false
    @State private var selectedDutyTab: Int = 0 // 0=1-й пост, 1=2-й пост, 2=Распорядок
    @State private var assigningDutyItem: ShiftDutyItem?

    // Quick action sheets
    @State private var showQuickExpense: Bool = false
    @State private var showQRScanner: Bool = false
    @State private var showQuickShift: Bool = false
    @State private var showQuickSkip: Bool = false

    private var selectedDateISO: String {
        Formatters.todayISO(offsetDays: dayOffset)
    }

    private var effectiveSteps: Int {
        let serverSteps = dashboard?.health_today.steps ?? 0
        if dayOffset == 0 {
            return max(serverSteps, pedometer.todaySteps, HealthKitManager.shared.todaySteps)
        }
        return serverSteps
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Day Picker: Вчера / Сегодня / Завтра
                    Picker("День", selection: $dayOffset) {
                        Text("Вчера").tag(-1)
                        Text("Сегодня").tag(0)
                        Text("Завтра").tag(1)
                    }
                    .pickerStyle(.segmented)

                    // Offline / Pending Sync Banner
                    if !offlineQueue.isOnline || offlineQueue.pendingCount > 0 {
                        HStack(spacing: 10) {
                            Image(systemName: offlineQueue.isOnline ? "arrow.triangle.2.circlepath.circle.fill" : "wifi.slash")
                                .foregroundStyle(offlineQueue.isOnline ? .blue : .orange)
                            Text(
                                !offlineQueue.isOnline
                                    ? "Офлайн-режим · действия сохранятся в очередь (\(offlineQueue.pendingCount))"
                                    : "Ожидает синхронизации: \(offlineQueue.pendingCount)"
                            )
                            .font(.caption.weight(.medium))
                            Spacer()
                            if offlineQueue.isOnline && offlineQueue.pendingCount > 0 {
                                Button("Отправить") {
                                    Task { await offlineQueue.flush(); await loadDashboard(forcePedometer: false) }
                                }
                                .font(.caption.weight(.bold))
                            }
                        }
                        .padding(12)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                    }

                    if let dash = dashboard {
                        // Weather & Day Status Card + Live Activity Controls
                        weatherStatusCard(dash)

                        // Quick AI One-Line Input + Weekly Digest
                        aiQuickInputCard()

                        // Apple Fitness-style Daily Rings
                        activityRingsCard(dash)

                        // Shift Duties Checklist (only on shift days)
                        if let duties = dash.shift_duties {
                            shiftDutiesCard(duties, workDate: dash.today)
                        }

                        // Summary Cards (clickable -> switch tab)
                        studySummaryCard(dash)
                        workSummaryCard(dash)
                        financeSummaryCard(dash)
                    } else if isRefreshing {
                        ProgressView("Загрузка сводки…")
                            .padding(.top, 48)
                    } else {
                        ContentUnavailableView(
                            "Нет данных",
                            systemImage: "wifi.slash",
                            description: Text("Потяните вниз для обновления.")
                        )
                        .padding(.top, 32)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Главная")
            .navigationBarTitleDisplayMode(.large)
            .refreshable {
                await loadDashboard(forcePedometer: dayOffset == 0)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        appState.showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            Task { await quickAddWater(250) }
                        } label: {
                            Label("+250 мл воды", systemImage: "drop.fill")
                        }
                        Button {
                            showQuickExpense = true
                        } label: {
                            Label("Записать трату", systemImage: "rublesign.circle")
                        }
                        Button {
                            showQRScanner = true
                        } label: {
                            Label("Сканер QR-чека", systemImage: "qrcode.viewfinder")
                        }
                        Button {
                            showQuickShift = true
                        } label: {
                            Label("Добавить смену", systemImage: "cross.case")
                        }
                        Button {
                            showQuickSkip = true
                        } label: {
                            Label("Добавить пропуск", systemImage: "calendar.badge.minus")
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: waterHapticTrigger)
            .overlay(alignment: .bottom) {
                if let toastMessage {
                    Text(toastMessage)
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .shadow(radius: 6)
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .onChange(of: dayOffset) { _, _ in
                Task { await loadDashboard(forcePedometer: dayOffset == 0) }
            }
            .task {
                await loadDashboard(forcePedometer: true)
            }
            .sheet(isPresented: $showQuickExpense) {
                QuickExpenseSheet {
                    await loadDashboard(forcePedometer: false)
                    showToast("Трата записана")
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showQRScanner) {
                NativeCodeScannerSheet(mode: .qrReceipt) { qr in
                    Task { await processQR(qr) }
                }
            }
            .sheet(isPresented: $showQuickShift) {
                QuickShiftSheet(defaultDate: selectedDateISO) {
                    await loadDashboard(forcePedometer: false)
                    showToast("Смена добавлена")
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showQuickSkip) {
                QuickSkipSheet(defaultDate: selectedDateISO, subjects: []) {
                    await loadDashboard(forcePedometer: false)
                    showToast("Пропуск записан")
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showDigestSheet) {
                NavigationStack {
                    ScrollView {
                        if isLoadingDigest {
                            ProgressView("ИИ собирает дайджест недели…")
                                .padding(.top, 48)
                        } else if let text = digestText {
                            Text(text)
                                .font(.body)
                                .padding(16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .navigationTitle("ИИ-дайджест недели")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Готово") { showDigestSheet = false }
                        }
                    }
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .sheet(item: $assigningDutyItem) { item in
                AssignDutyPersonSheet(
                    item: item,
                    workDate: dashboard?.today ?? selectedDateISO,
                    recentPeople: dashboard?.shift_duties?.recent_people ?? []
                ) {
                    await loadDashboard(forcePedometer: false)
                    showToast("Дежурный назначен")
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
    }

    // MARK: - Cards

    @ViewBuilder
    private func weatherStatusCard(_ dash: DashboardResponse) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let w = dash.weather {
                    Label {
                        Text("СПб: \(w.temp ?? 0)°C, \(w.desc ?? "")")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                    } icon: {
                        Image(systemName: weatherSymbol(for: w.desc ?? ""))
                            .foregroundStyle(.blue)
                    }
                } else {
                    Label(dash.day_name, systemImage: "calendar")
                        .font(.subheadline.weight(.semibold))
                }
                Spacer()
                Text("Нед. \(dash.week.number) (\(dash.week.code == "odd" ? "A" : "B"))")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color(.tertiarySystemFill), in: Capsule())
            }

            Text(dash.day_timer)
                .font(.footnote)
                .foregroundStyle(.secondary)

            if let hint = dash.weather?.hint, !hint.isEmpty {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.blue)
            }

            // Dynamic Island / Live Activity quick toggle
            if dayOffset == 0 && (!dash.shifts_today.isEmpty || !dash.classes_today.isEmpty || liveActivity.activeMode != nil) {
                HStack(spacing: 8) {
                    if let shift = dash.shifts_today.first {
                        Button {
                            Task {
                                let msg = await liveActivity.startShiftActivity(shift: shift)
                                showToast(msg)
                            }
                        } label: {
                            Label("Смена на экран", systemImage: "platter.filled.top.and.arrow.up.iphone")
                                .font(.caption2.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .tint(.green)
                        .controlSize(.mini)
                    } else if let cls = dash.classes_today.first {
                        Button {
                            Task {
                                let msg = await liveActivity.startClassActivity(cls: cls)
                                showToast(msg)
                            }
                        } label: {
                            Label("Пара на экран", systemImage: "platter.filled.top.and.arrow.up.iphone")
                                .font(.caption2.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .tint(.blue)
                        .controlSize(.mini)
                    }

                    if liveActivity.activeMode != nil {
                        Button("Скрыть") {
                            liveActivity.stopAllActivities()
                            showToast("Live Activity остановлена")
                        }
                        .font(.caption2.weight(.semibold))
                        .buttonStyle(.bordered)
                        .tint(.secondary)
                        .controlSize(.mini)
                    }
                    Spacer()
                }
                .padding(.top, 2)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder
    private func aiQuickInputCard() -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Быстрый ИИ-ввод", systemImage: "sparkles")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button {
                    showDigestSheet = true
                    Task { await loadWeeklyDigest() }
                } label: {
                    Label("Дайджест", systemImage: "doc.text.magnifyingglass")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            HStack(spacing: 8) {
                TextField("Напр: кофе 250₽ и банан 120г", text: $aiInputText)
                    .textFieldStyle(.roundedBorder)
                    .font(.subheadline)
                    .submitLabel(.send)
                    .onSubmit {
                        Task { await submitAIQuickInput() }
                    }
                Button {
                    Task { await submitAIQuickInput() }
                } label: {
                    if isSendingAI {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                    }
                }
                .disabled(isSendingAI || aiInputText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder
    private func shiftDutiesCard(_ duties: ShiftDutiesPayload, workDate: String) -> some View {
        let group: ShiftDutyGroup? = {
            switch selectedDutyTab {
            case 0: return duties.post1
            case 1: return duties.post2
            default: return duties.routine
            }
        }()

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Чек-лист смены", systemImage: "checklist")
                    .font(.headline)
                Spacer()
                if let gen = group?.general, !gen.isEmpty {
                    Text(gen)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Picker("Пост", selection: $selectedDutyTab) {
                Text("1-й пост").tag(0)
                Text("2-й пост").tag(1)
                Text("Распорядок").tag(2)
            }
            .pickerStyle(.segmented)

            if let items = group?.items {
                ForEach(items) { item in
                    HStack(spacing: 10) {
                        Button {
                            Task {
                                try? await APIClient.shared.toggleShiftChecklist(taskKey: item.key, workDate: workDate)
                                await loadDashboard(forcePedometer: false)
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(item.done ? Color.green : Color.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.label)
                                        .font(.subheadline)
                                        .foregroundStyle(item.done ? .secondary : .primary)
                                        .strikethrough(item.done)
                                    if let t = item.time, !t.isEmpty {
                                        Text(t)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .monospacedDigit()
                                    }
                                    if let assigned = item.assignments, !assigned.isEmpty {
                                        HStack(spacing: 6) {
                                            ForEach(assigned) { a in
                                                HStack(spacing: 4) {
                                                    Text("\(a.person_name)\(a.ward_number?.isEmpty == false ? " (п.\(a.ward_number!))" : "") · \(a.points ?? 0)б")
                                                        .font(.caption2.weight(.medium))
                                                    Button {
                                                        Task {
                                                            try? await APIClient.shared.unassignShiftDuty(id: a.id)
                                                            await loadDashboard(forcePedometer: false)
                                                        }
                                                    } label: {
                                                        Image(systemName: "xmark.circle.fill")
                                                            .font(.caption2)
                                                    }
                                                }
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Color.blue.opacity(0.14), in: Capsule())
                                                .foregroundStyle(.blue)
                                            }
                                        }
                                    }
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)

                        if (item.max_people ?? 0) > (item.assignments?.count ?? 0) {
                            Button {
                                assigningDutyItem = item
                            } label: {
                                Image(systemName: "person.badge.plus")
                                    .font(.subheadline)
                                    .foregroundStyle(.blue)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if let people = duties.people_summary, !people.isEmpty {
                Divider()
                Text("Баллы за смену")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(people) { p in
                    HStack {
                        Text("\(p.person_name)\(p.ward_number?.isEmpty == false ? " (п.\(p.ward_number!))" : "")")
                            .font(.caption)
                        Spacer()
                        Text("\(p.points) б. (\(p.tasks_count) зад.)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.blue)
                            .monospacedDigit()
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder
    private func activityRingsCard(_ dash: DashboardResponse) -> some View {
        let stepsGoal = max(1, dash.settings?.steps_goal ?? 12500)
        let kcal = Int(round(dash.health_today.food?.kcal ?? 0))
        let kcalGoal = max(1200, dash.settings?.calories_goal ?? 2200)
        let water = dash.health_today.water_ml
        let sleep = dash.health_today.sleep_hours

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Активность дня")
                    .font(.headline)
                Spacer()
                Button {
                    Task { await quickAddWater(250) }
                } label: {
                    Label("+250 мл", systemImage: "drop.fill")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.cyan.opacity(0.16), in: Capsule())
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 12) {
                ActivityRingItem(
                    title: "Шаги",
                    valueText: Formatters.int(effectiveSteps),
                    progress: min(1.0, Double(effectiveSteps) / Double(stepsGoal)),
                    color: .green,
                    icon: "figure.walk"
                )
                ActivityRingItem(
                    title: "Ккал",
                    valueText: "\(kcal)",
                    progress: min(1.0, Double(kcal) / Double(kcalGoal)),
                    color: .orange,
                    icon: "flame.fill"
                )
                ActivityRingItem(
                    title: "Вода",
                    valueText: "\(water)",
                    progress: min(1.0, Double(water) / 2500.0),
                    color: .cyan,
                    icon: "drop.fill"
                )
                ActivityRingItem(
                    title: "Сон",
                    valueText: String(format: "%.1fч", sleep),
                    progress: min(1.0, sleep / 8.0),
                    color: .indigo,
                    icon: "bed.double.fill"
                )
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        .onTapGesture {
            appState.selectedTab = .health
        }
    }

    @ViewBuilder
    private func studySummaryCard(_ dash: DashboardResponse) -> some View {
        Button {
            appState.selectedTab = .study
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Учёба сегодня", systemImage: "graduationcap.fill")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }

                if dash.classes_today.isEmpty {
                    Text("Пар на выбранный день нет")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(dash.classes_today) { cls in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(cls.start_time)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.blue)
                                .monospacedDigit()
                                .frame(width: 44, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cls.subject)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text("\(cls.class_type ?? "Занятие")\(cls.room?.isEmpty == false ? " · ауд. \(cls.room!)" : "")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                }

                if !dash.upcoming_tasks.isEmpty {
                    Divider()
                    Text("Ближайшие дедлайны (\(dash.upcoming_tasks.count))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(dash.upcoming_tasks.prefix(3)) { task in
                        HStack {
                            Image(systemName: "clock.badge.exclamationmark")
                                .font(.caption)
                                .foregroundStyle(.orange)
                            Text(task.title)
                                .font(.caption)
                                .foregroundStyle(.primary)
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
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func workSummaryCard(_ dash: DashboardResponse) -> some View {
        Button {
            appState.selectedTab = .work
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Работа", systemImage: "cross.case.fill")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Spacer()
                    if let hrs = dash.month_summary?.hospital_hours {
                        Text("\(String(format: "%.0f", hrs)) ч/мес")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }

                if dash.shifts_today.isEmpty && dash.gigs_today.isEmpty {
                    Text("Смен и подработок на этот день нет")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(dash.shifts_today) { shift in
                        HStack {
                            Text(shift.note?.isEmpty == false ? shift.note! : "Смена")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("\(shift.start_time)–\(shift.end_time)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            Text(Formatters.rub(shift.earnings))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.green)
                                .monospacedDigit()
                        }
                    }
                    ForEach(dash.gigs_today) { gig in
                        HStack {
                            Text("Подработка: \(gig.platform)")
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(Formatters.rub(gig.amount))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.green)
                                .monospacedDigit()
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func financeSummaryCard(_ dash: DashboardResponse) -> some View {
        Button {
            appState.selectedTab = .finance
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Финансы", systemImage: "creditcard.fill")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }

                if let f = dash.forecast {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Свободно до \(f.payday_label ?? "выплаты")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(Formatters.rub(f.free_amount ?? 0))
                                .font(.title3.weight(.bold))
                                .foregroundStyle((f.free_amount ?? 0) >= 0 ? Color.primary : Color.red)
                                .monospacedDigit()
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("Бюджет в день")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("\(Formatters.rub(f.per_day ?? 0))/дн")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.blue)
                                .monospacedDigit()
                        }
                    }
                }

                if !dash.upcoming_loans.isEmpty {
                    Divider()
                    ForEach(dash.upcoming_loans.prefix(3)) { loan in
                        HStack {
                            Text(loan.loan_name)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(Formatters.shortRuDate(loan.due_date))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            Text(Formatters.rub(loan.amount))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.orange)
                                .monospacedDigit()
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Actions

    private func loadDashboard(forcePedometer: Bool) async {
        isRefreshing = true
        if forcePedometer {
            if HealthKitManager.shared.isEnabled {
                await HealthKitManager.shared.syncAllToServer()
            } else {
                let steps = await pedometer.fetchTodaySteps()
                if steps > 0 {
                    try? await APIClient.shared.logSteps(steps: steps, date: Formatters.todayISO())
                }
            }
        }
        do {
            let res = try await APIClient.shared.fetchDashboard(date: selectedDateISO)
            await MainActor.run {
                self.dashboard = res
                self.isRefreshing = false
            }
            SpotlightIndexer.indexDashboard(res)
            await LocalNotificationManager.shared.rescheduleAll(
                loans: res.upcoming_loans,
                shifts: res.shifts_today,
                tasks: res.upcoming_tasks
            )
        } catch APIError.unauthorized {
            await MainActor.run {
                self.isRefreshing = false
                appState.handleUnauthorized()
            }
        } catch {
            await MainActor.run { self.isRefreshing = false }
        }
    }

    private func quickAddWater(_ ml: Int) async {
        waterHapticTrigger += 1
        HealthKitManager.shared.saveWaterToHealth(ml: ml)
        do {
            let res = try await APIClient.shared.addWater(deltaMl: ml, date: selectedDateISO)
            await loadDashboard(forcePedometer: false)
            showToast("Вода: \(res.water_ml) мл")
        } catch APIError.networkError {
            offlineQueue.enqueueWater(deltaMl: ml, dateISO: selectedDateISO)
            showToast("Офлайн: +\(ml) мл в очереди")
        } catch {
            showToast("Ошибка: \(error.localizedDescription)")
        }
    }

    private func submitAIQuickInput() async {
        let trimmed = aiInputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSendingAI = true
        do {
            let res = try await APIClient.shared.aiQuickInput(text: trimmed)
            await MainActor.run {
                self.aiInputText = ""
                self.isSendingAI = false
            }
            let summary = res.summary?.joined(separator: "; ") ?? "Готово"
            showToast(summary)
            await loadDashboard(forcePedometer: false)
        } catch {
            await MainActor.run { self.isSendingAI = false }
            showToast("ИИ: \(error.localizedDescription)")
        }
    }

    private func loadWeeklyDigest() async {
        isLoadingDigest = true
        do {
            let txt = try await APIClient.shared.fetchWeeklyDigest()
            await MainActor.run {
                self.digestText = txt
                self.isLoadingDigest = false
            }
        } catch {
            await MainActor.run {
                self.digestText = "Не удалось загрузить дайджест: \(error.localizedDescription)"
                self.isLoadingDigest = false
            }
        }
    }

    private func processQR(_ qr: String) async {
        do {
            let res = try await APIClient.shared.scanReceipt(qrRaw: qr)
            let amount = Formatters.rub(res.amount ?? 0)
            showToast("Чек: \(res.merchant ?? "Покупка") · \(amount)")
            await loadDashboard(forcePedometer: false)
        } catch {
            showToast("Ошибка чека: \(error.localizedDescription)")
        }
    }

    private func showToast(_ text: String) {
        withAnimation { toastMessage = text }
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            await MainActor.run {
                withAnimation { toastMessage = nil }
            }
        }
    }

    private func weatherSymbol(for desc: String) -> String {
        let lower = desc.lowercased()
        if lower.contains("дожд") || lower.contains("ливен") || lower.contains("морос") { return "cloud.rain.fill" }
        if lower.contains("снег") { return "snowflake" }
        if lower.contains("гроз") { return "cloud.bolt.rain.fill" }
        if lower.contains("ясн") { return "sun.max.fill" }
        if lower.contains("туман") { return "cloud.fog.fill" }
        return "cloud.sun.fill"
    }
}

struct ActivityRingItem: View {
    let title: String
    let valueText: String
    let progress: Double
    let color: Color
    let icon: String

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .stroke(color.opacity(0.18), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.spring(duration: 0.45), value: progress)
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(color)
            }
            .frame(width: 48, height: 48)

            Text(valueText)
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Reusable Quick Sheets

struct QuickExpenseSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onSaved: () async -> Void

    @State private var amountText: String = ""
    @State private var category: String = "Еда"
    @State private var note: String = ""
    @State private var date: Date = Date()
    @State private var isSaving: Bool = false
    @State private var errorMsg: String?

    private let categories = ["Еда", "Продукты", "Транспорт", "Кафе", "Связь", "Здоровье", "Развлечения", "Другое"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Сумма и категория") {
                    TextField("Сумма (₽)", text: $amountText)
                        .keyboardType(.decimalPad)
                        .monospacedDigit()
                    Picker("Категория", selection: $category) {
                        ForEach(categories, id: \.self) { Text($0).tag($0) }
                    }
                    DatePicker("Дата", selection: $date, displayedComponents: .date)
                    TextField("Комментарий", text: $note)
                }
                if let errorMsg {
                    Text(errorMsg).foregroundStyle(.red).font(.footnote)
                }
            }
            .navigationTitle("Новый расход")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        Task { await save() }
                    }
                    .disabled(isSaving || (Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0) <= 0)
                }
            }
        }
    }

    private func save() async {
        guard let amount = Double(amountText.replacingOccurrences(of: ",", with: ".")), amount > 0 else { return }
        isSaving = true
        do {
            try await APIClient.shared.addExpense(amount: amount, category: category, note: note, date: Formatters.isoDate(date))
            await onSaved()
            await MainActor.run { dismiss() }
        } catch APIError.networkError {
            OfflineQueueManager.shared.enqueueExpense(amount: amount, category: category, note: note, dateISO: Formatters.isoDate(date))
            await MainActor.run { dismiss() }
        } catch {
            await MainActor.run {
                errorMsg = error.localizedDescription
                isSaving = false
            }
        }
    }
}

struct QuickShiftSheet: View {
    @Environment(\.dismiss) private var dismiss
    let defaultDate: String
    let onSaved: () async -> Void

    @State private var date: Date
    @State private var shiftType: String = "daily_24"
    @State private var startTime: String = "09:00"
    @State private var endTime: String = "09:00"
    @State private var note: String = "Суточная"
    @State private var isSaving: Bool = false
    @State private var errorMsg: String?

    init(defaultDate: String, onSaved: @escaping () async -> Void) {
        self.defaultDate = defaultDate
        self.onSaved = onSaved
        _date = State(initialValue: Formatters.parseISODate(defaultDate) ?? Date())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Параметры смены") {
                    DatePicker("Дата", selection: $date, displayedComponents: .date)
                    Picker("Шаблон", selection: $shiftType) {
                        Text("Суточная (09:00–09:00)").tag("daily_24")
                        Text("Дневная (09:00–21:00)").tag("day")
                        Text("Ночная (21:00–09:00)").tag("night")
                    }
                    .onChange(of: shiftType) { _, newVal in
                        switch newVal {
                        case "daily_24": startTime = "09:00"; endTime = "09:00"; note = "Суточная"
                        case "day": startTime = "09:00"; endTime = "21:00"; note = "Дневная"
                        case "night": startTime = "21:00"; endTime = "09:00"; note = "Ночная"
                        default: break
                        }
                    }
                    HStack {
                        TextField("Начало", text: $startTime).monospacedDigit()
                        Text("–")
                        TextField("Конец", text: $endTime).monospacedDigit()
                    }
                    TextField("Заметка", text: $note)
                }
                if let errorMsg {
                    Text(errorMsg).foregroundStyle(.red).font(.footnote)
                }
            }
            .navigationTitle("Добавить смену")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Добавить") { Task { await save() } }.disabled(isSaving)
                }
            }
        }
    }

    private func save() async {
        isSaving = true
        do {
            _ = try await APIClient.shared.addShift(
                shiftDate: Formatters.isoDate(date),
                shiftType: shiftType,
                startTime: startTime,
                endTime: endTime,
                note: note,
                force: true
            )
            await onSaved()
            await MainActor.run { dismiss() }
        } catch {
            await MainActor.run { errorMsg = error.localizedDescription; isSaving = false }
        }
    }
}

struct QuickSkipSheet: View {
    @Environment(\.dismiss) private var dismiss
    let defaultDate: String
    let subjects: [String]
    let onSaved: () async -> Void

    @State private var date: Date
    @State private var subject: String
    @State private var reason: String = "excused"
    @State private var note: String = ""
    @State private var isSaving: Bool = false

    init(defaultDate: String, subjects: [String], preselectedSubject: String = "", onSaved: @escaping () async -> Void) {
        self.defaultDate = defaultDate
        self.subjects = subjects
        self.onSaved = onSaved
        _date = State(initialValue: Formatters.parseISODate(defaultDate) ?? Date())
        _subject = State(initialValue: preselectedSubject.isEmpty ? (subjects.first ?? "") : preselectedSubject)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Детали пропуска") {
                    DatePicker("Дата", selection: $date, displayedComponents: .date)
                    TextField("Предмет", text: $subject)
                    if !subjects.isEmpty {
                        Picker("Выбрать из списка", selection: $subject) {
                            ForEach(subjects, id: \.self) { Text($0).tag($0) }
                        }
                    }
                    Picker("Причина", selection: $reason) {
                        Text("Уважительная").tag("excused")
                        Text("Прогул").tag("truancy")
                    }
                    .pickerStyle(.segmented)
                    TextField("Комментарий (напр. Смена / Справка)", text: $note)
                }
            }
            .navigationTitle("Новый пропуск")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") { Task { await save() } }
                        .disabled(isSaving || subject.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func save() async {
        isSaving = true
        try? await APIClient.shared.addSkip(
            subject: subject.trimmingCharacters(in: .whitespaces),
            reason: reason,
            skipDate: Formatters.isoDate(date),
            note: note
        )
        await onSaved()
        await MainActor.run { dismiss() }
    }
}

struct AssignDutyPersonSheet: View {
    @Environment(\.dismiss) private var dismiss
    let item: ShiftDutyItem
    let workDate: String
    let recentPeople: [RecentDutyPerson]
    let onSaved: () async -> Void

    @State private var personName: String = ""
    @State private var wardNumber: String = ""
    @State private var points: Int = 5
    @State private var isSaving: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section(item.label) {
                    TextField("Фамилия / имя", text: $personName)
                    TextField("Номер палаты", text: $wardNumber)
                        .keyboardType(.numberPad)
                    Stepper("Баллы: \(points)", value: $points, in: 0...50, step: 1)
                        .monospacedDigit()
                }

                if !recentPeople.isEmpty {
                    Section("Недавние дежурные") {
                        ForEach(recentPeople.prefix(10)) { p in
                            Button {
                                personName = p.person_name
                                wardNumber = p.ward_number ?? ""
                            } label: {
                                HStack {
                                    Text(p.person_name).foregroundStyle(.primary)
                                    Spacer()
                                    if let w = p.ward_number, !w.isEmpty {
                                        Text("Палата \(w)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Назначить дежурного")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Назначить") {
                        Task {
                            isSaving = true
                            try? await APIClient.shared.assignShiftDuty(
                                taskKey: item.key,
                                personName: personName.trimmingCharacters(in: .whitespaces),
                                wardNumber: wardNumber.trimmingCharacters(in: .whitespaces),
                                points: points,
                                workDate: workDate
                            )
                            await onSaved()
                            await MainActor.run { dismiss() }
                        }
                    }
                    .disabled(isSaving || personName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
