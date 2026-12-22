import SwiftUI

struct WorkView: View {
    @Environment(AppState.self) private var appState
    @State private var currentMonthDate: Date = Date()
    @State private var work: WorkResponse? = SharedCache.load(WorkResponse.self, forKey: "work")

    // Quick shift calendar stamp
    @State private var selectedStamp: ShiftStamp = .daily24
    @State private var tapHaptic: Int = 0
    @State private var lastCreatedShiftIDs: [Int] = []
    @State private var showUndoBanner: Bool = false

    // Overlap conflict alert
    @State private var overlapDateISO: String?
    @State private var overlapConflicts: [ClassItem] = []

    // Sheets
    @State private var showAutofillSheet: Bool = false
    @State private var showAddGigSheet: Bool = false
    @State private var showAddPayoutSheet: Bool = false
    @State private var showTemplatesSheet: Bool = false
    @State private var shiftPendingDelete: WorkShift?

    enum ShiftStamp: String, CaseIterable, Identifiable {
        case daily24 = "Суточная"
        case day = "Дневная"
        case night = "Ночная"

        var id: String { rawValue }
        var apiType: String {
            switch self {
            case .daily24: return "daily_24"
            case .day: return "day"
            case .night: return "night"
            }
        }
        var startTime: String {
            switch self {
            case .daily24, .day: return "09:00"
            case .night: return "21:00"
            }
        }
        var endTime: String {
            switch self {
            case .daily24, .night: return "09:00"
            case .day: return "21:00"
            }
        }
        var color: Color {
            switch self {
            case .daily24: return .blue
            case .day: return .orange
            case .night: return .indigo
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                // Month Switcher + Summary
                Section {
                    HStack {
                        Button { changeMonth(-1) } label: {
                            Image(systemName: "chevron.left.circle.fill").font(.title3)
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        Text(Formatters.ruMonthTitle(currentMonthDate))
                            .font(.headline)
                        Spacer()
                        Button { changeMonth(1) } label: {
                            Image(systemName: "chevron.right.circle.fill").font(.title3)
                        }
                        .buttonStyle(.plain)
                    }

                    if let w = work {
                        let totalHours = w.shifts.reduce(0.0) { $0 + $1.hours }
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Начислено (на руки)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(Formatters.rub(w.salary_calc.net_estimate))
                                    .font(.title2.weight(.bold))
                                    .foregroundStyle(.green)
                                    .monospacedDigit()
                                Text(w.salary_calc.ndfl_enabled ? "С учётом НДФЛ 13%" : "Без вычета НДФЛ")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 4) {
                                Text("Часы за месяц")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text("\(String(format: "%.0f", totalHours)) / \(String(format: "%.0f", w.salary_calc.hours_norm)) ч")
                                    .font(.headline)
                                    .monospacedDigit()
                                Text("Смен: \(w.shifts.count)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                // Native Quick-Stamp Shift Calendar
                Section {
                    Picker("Шаблон смены", selection: $selectedStamp) {
                        ForEach(ShiftStamp.allCases) { stamp in
                            Text(stamp.rawValue).tag(stamp)
                        }
                    }
                    .pickerStyle(.segmented)

                    shiftCalendarGrid()

                    Button {
                        showAutofillSheet = true
                    } label: {
                        Label("Автозаполнение по паттерну (1/3, 2/2…)", systemImage: "wand.and.stars")
                            .font(.subheadline.weight(.medium))
                    }
                } header: {
                    Text("Календарь смен (тап по дате)")
                }

                // Shifts list
                if let w = work {
                    Section("Смены в месяце (\(w.shifts.count))") {
                        if w.shifts.isEmpty {
                            Text("Смен пока нет — нажмите на дату в календаре")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(w.shifts) { shift in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(Formatters.shortRuDate(shift.shift_date)) · \(shift.note?.isEmpty == false ? shift.note! : "Смена")")
                                            .font(.subheadline.weight(.medium))
                                        Text("\(shift.start_time)–\(shift.end_time) (\(String(format: "%.0f", shift.hours)) ч)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .monospacedDigit()
                                    }
                                    Spacer()
                                    Text(Formatters.rub(shift.earnings))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.green)
                                        .monospacedDigit()
                                }
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        shiftPendingDelete = shift
                                    } label: {
                                        Label("Удалить", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }

                    // Side Gigs
                    Section("Подработки (\(w.gigs.count))") {
                        if w.gigs.isEmpty {
                            Text("Подработок нет").foregroundStyle(.secondary)
                        } else {
                            ForEach(w.gigs) { gig in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(gig.platform).font(.subheadline.weight(.medium))
                                        Text(Formatters.shortRuDate(gig.gig_date))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(Formatters.rub(gig.amount))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.green)
                                        .monospacedDigit()
                                }
                            }
                        }
                    }

                    // Salary Payouts
                    Section {
                        if w.payouts.isEmpty {
                            Text("Выплат за этот месяц не зафиксировано")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(w.payouts) { p in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(p.period_label?.isEmpty == false ? p.period_label! : "Выплата")
                                            .font(.subheadline.weight(.medium))
                                        Text("\(Formatters.shortRuDate(p.payout_date))\(p.note?.isEmpty == false ? " · \(p.note!)" : "")")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text(Formatters.rub(p.actual_amount))
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.green)
                                            .monospacedDigit()
                                        if let sav = p.recommended_savings, sav > 0 {
                                            Text("отл. \(Formatters.rub(sav))")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                        Button {
                            showAddPayoutSheet = true
                        } label: {
                            Label("Зафиксировать выплату ЗП / аванса", systemImage: "banknote.fill")
                                .font(.subheadline.weight(.medium))
                        }
                    } header: {
                        Text("Выплаты ЗП (\(w.payouts.count))")
                    }

                    // Shift Templates
                    Section {
                        if !w.templates.isEmpty {
                            ForEach(w.templates) { tpl in
                                HStack {
                                    Text(tpl.name).font(.subheadline.weight(.medium))
                                    Spacer()
                                    Text("\(tpl.start_time)–\(tpl.end_time)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        Task {
                                            try? await APIClient.shared.deleteShiftTemplate(id: tpl.id)
                                            await loadWork()
                                        }
                                    } label: {
                                        Label("Удалить", systemImage: "trash")
                                    }
                                }
                            }
                        }
                        Button {
                            showTemplatesSheet = true
                        } label: {
                            Label("Управление шаблонами смен", systemImage: "square.grid.2x2")
                                .font(.subheadline.weight(.medium))
                        }
                    } header: {
                        Text("Шаблоны смен (\(w.templates.count))")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Работа")
            .navigationBarTitleDisplayMode(.large)
            .refreshable { await loadWork() }
            .sensoryFeedback(.impact(weight: .light), trigger: tapHaptic)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showAddGigSheet = true
                        } label: {
                            Label("Добавить подработку", systemImage: "briefcase.fill")
                        }
                        Button {
                            showAddPayoutSheet = true
                        } label: {
                            Label("Зафиксировать выплату ЗП", systemImage: "banknote.fill")
                        }
                        Button {
                            showTemplatesSheet = true
                        } label: {
                            Label("Шаблоны смен", systemImage: "square.grid.2x2")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if showUndoBanner && !lastCreatedShiftIDs.isEmpty {
                    HStack(spacing: 12) {
                        Text("Добавлено смен: \(lastCreatedShiftIDs.count)")
                            .font(.subheadline.weight(.medium))
                        Button("Отменить") {
                            Task { await undoLastCreated() }
                        }
                        .font(.subheadline.weight(.bold))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .shadow(radius: 6)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .alert(
                "Конфликт с парами!",
                isPresented: Binding(
                    get: { overlapDateISO != nil },
                    set: { if !$0 { overlapDateISO = nil } }
                )
            ) {
                Button("Поставить и отметить пропуск") {
                    if let iso = overlapDateISO {
                        Task { await placeShift(dateISO: iso, force: true, markSkips: true) }
                    }
                }
                Button("Поставить без пропуска") {
                    if let iso = overlapDateISO {
                        Task { await placeShift(dateISO: iso, force: true, markSkips: false) }
                    }
                }
                Button("Отмена", role: .cancel) { overlapDateISO = nil }
            } message: {
                let names = overlapConflicts.map { "\($0.start_time) \($0.subject)" }.joined(separator: "\n")
                Text("Смена пересекается с парами:\n\(names)")
            }
            .confirmationDialog(
                "Удалить смену?",
                isPresented: Binding(
                    get: { shiftPendingDelete != nil },
                    set: { if !$0 { shiftPendingDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Удалить", role: .destructive) {
                    if let s = shiftPendingDelete {
                        Task {
                            try? await APIClient.shared.deleteShift(id: s.id)
                            shiftPendingDelete = nil
                            await loadWork()
                        }
                    }
                }
                Button("Отмена", role: .cancel) { shiftPendingDelete = nil }
            }
            .sheet(isPresented: $showAutofillSheet) {
                AutofillShiftsSheet(monthDate: currentMonthDate) { createdIds in
                    lastCreatedShiftIDs = createdIds
                    withAnimation { showUndoBanner = !createdIds.isEmpty }
                    await loadWork()
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showAddGigSheet) {
                AddGigSheet {
                    await loadWork()
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showAddPayoutSheet) {
                AddPayoutSheet(defaultExpected: work?.salary_calc.net_estimate ?? 0) {
                    await loadWork()
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showTemplatesSheet) {
                ShiftTemplatesSheet(templates: work?.templates ?? []) {
                    await loadWork()
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .task { await loadWork() }
        }
    }

    // MARK: - Calendar Grid

    @ViewBuilder
    private func shiftCalendarGrid() -> some View {
        let cal = Calendar(identifier: .gregorian)
        let comps = cal.dateComponents([.year, .month], from: currentMonthDate)
        let firstOfMonth = cal.date(from: comps) ?? currentMonthDate
        let daysInMonth = cal.range(of: .day, in: .month, for: firstOfMonth)?.count ?? 30
        // Monday = 0 ... Sunday = 6
        let firstWeekday = (cal.component(.weekday, from: firstOfMonth) + 5) % 7
        let shiftByDate = Dictionary(grouping: work?.shifts ?? [], by: \.shift_date)

        VStack(spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                ForEach(Formatters.weekdayShortRu, id: \.self) { wd in
                    Text(wd)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                ForEach(0..<firstWeekday, id: \.self) { _ in
                    Color.clear.frame(height: 36)
                }

                ForEach(1...daysInMonth, id: \.self) { day in
                    let dateObj = cal.date(byAdding: .day, value: day - 1, to: firstOfMonth) ?? firstOfMonth
                    let iso = Formatters.isoDate(dateObj)
                    let shiftsOnDay = shiftByDate[iso] ?? []
                    let hasShift = !shiftsOnDay.isEmpty

                    Button {
                        tapHaptic += 1
                        Task {
                            if let existing = shiftsOnDay.first {
                                try? await APIClient.shared.deleteShift(id: existing.id)
                                await loadWork()
                            } else {
                                await placeShift(dateISO: iso, force: false, markSkips: false)
                            }
                        }
                    } label: {
                        VStack(spacing: 2) {
                            Text("\(day)")
                                .font(.caption.weight(hasShift ? .bold : .regular))
                                .monospacedDigit()
                            Circle()
                                .fill(hasShift ? selectedStamp.color : Color.clear)
                                .frame(width: 5, height: 5)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(
                            hasShift ? selectedStamp.color.opacity(0.18) : Color(.tertiarySystemFill).opacity(0.5),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Actions

    private func changeMonth(_ delta: Int) {
        if let next = Calendar.current.date(byAdding: .month, value: delta, to: currentMonthDate) {
            currentMonthDate = next
            Task { await loadWork() }
        }
    }

    private func loadWork() async {
        do {
            let res = try await APIClient.shared.fetchWork(month: Formatters.monthParam(currentMonthDate))
            await MainActor.run { self.work = res }
        } catch APIError.unauthorized {
            await MainActor.run { appState.handleUnauthorized() }
        } catch {}
    }

    private func placeShift(dateISO: String, force: Bool, markSkips: Bool) async {
        do {
            let res = try await APIClient.shared.addShift(
                shiftDate: dateISO,
                shiftType: selectedStamp.apiType,
                startTime: selectedStamp.startTime,
                endTime: selectedStamp.endTime,
                note: selectedStamp.rawValue,
                force: force,
                markSkips: markSkips
            )
            if res.overlap == true, let conflicts = res.conflicts, !conflicts.isEmpty {
                await MainActor.run {
                    self.overlapConflicts = conflicts
                    self.overlapDateISO = dateISO
                }
                return
            }
            if let newID = res.id {
                await MainActor.run {
                    self.lastCreatedShiftIDs = [newID]
                    withAnimation { self.showUndoBanner = true }
                }
            }
            await loadWork()
        } catch {}
    }

    private func undoLastCreated() async {
        for id in lastCreatedShiftIDs {
            try? await APIClient.shared.deleteShift(id: id)
        }
        await MainActor.run {
            lastCreatedShiftIDs = []
            withAnimation { showUndoBanner = false }
        }
        await loadWork()
    }
}

struct AutofillShiftsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let monthDate: Date
    let onFilled: ([Int]) async -> Void

    @State private var startDate: Date = Date()
    @State private var pattern: String = "1/3"
    @State private var startTime: String = "09:00"
    @State private var endTime: String = "09:00"
    @State private var note: String = "Суточная"
    @State private var isSaving: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Автозаполнение до конца месяца") {
                    DatePicker("Первая смена", selection: $startDate, displayedComponents: .date)
                    Picker("График", selection: $pattern) {
                        Text("Сутки через трое (1/3)").tag("1/3")
                        Text("1/2").tag("1/2")
                        Text("2/2").tag("2/2")
                        Text("5/2 (будни)").tag("5/2")
                    }
                    HStack {
                        TextField("Начало", text: $startTime).monospacedDigit()
                        Text("–")
                        TextField("Конец", text: $endTime).monospacedDigit()
                    }
                    TextField("Название", text: $note)
                }
            }
            .navigationTitle("Автозаполнение")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Заполнить") {
                        Task {
                            isSaving = true
                            if let res = try? await APIClient.shared.autofillShifts(
                                startDate: Formatters.isoDate(startDate),
                                pattern: pattern,
                                startTime: startTime,
                                endTime: endTime,
                                note: note
                            ) {
                                await onFilled(res.created_ids)
                            }
                            await MainActor.run { dismiss() }
                        }
                    }
                    .disabled(isSaving)
                }
            }
        }
    }
}

struct AddGigSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onSaved: () async -> Void

    @State private var date: Date = Date()
    @State private var platform: String = ""
    @State private var amountText: String = ""
    @State private var note: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Подработка") {
                    DatePicker("Дата", selection: $date, displayedComponents: .date)
                    TextField("Площадка / заказчик", text: $platform)
                    TextField("Сумма (₽)", text: $amountText)
                        .keyboardType(.decimalPad)
                        .monospacedDigit()
                    TextField("Заметка", text: $note)
                }
            }
            .navigationTitle("Новая подработка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        Task {
                            guard let amt = Double(amountText.replacingOccurrences(of: ",", with: ".")), amt > 0 else { return }
                            try? await APIClient.shared.addGig(
                                gigDate: Formatters.isoDate(date),
                                platform: platform,
                                amount: amt,
                                note: note
                            )
                            await onSaved()
                            await MainActor.run { dismiss() }
                        }
                    }
                    .disabled(platform.isEmpty || (Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0) <= 0)
                }
            }
        }
    }
}
