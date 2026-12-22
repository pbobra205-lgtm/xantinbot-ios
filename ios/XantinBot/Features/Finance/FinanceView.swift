import PhotosUI
import SwiftUI

struct FinanceView: View {
    @Environment(AppState.self) private var appState
    @State private var finance: FinanceResponse? = SharedCache.load(FinanceResponse.self, forKey: "finance")
    @State private var showAddExpense: Bool = false
    @State private var showQRScanner: Bool = false
    @State private var showSnapshotSheet: Bool = false
    @State private var selectedReceiptExpense: ExpenseItem?
    @State private var expandAllLoans: Bool = false
    @State private var receiptPhotoItem: PhotosPickerItem?
    @State private var yandexPayItems: [PhotosPickerItem] = []
    @State private var lastImportBatchId: String?
    @State private var showSavingsSheet: Bool = false
    @State private var editingSavingsAccount: SavingsAccount?
    @State private var editingLoanPayment: LoanPayment?
    @State private var showLoanScannerSheet: Bool = false
    @State private var showAddGoalSheet: Bool = false
    @State private var topupGoalTarget: FinancialGoal?
    @State private var showAddDebtSheet: Bool = false
    @State private var payHaptic: Int = 0
    @State private var toastMessage: String?
    @State private var loadError: String?

    @State private var expensePendingDelete: ExpenseItem?

    var body: some View {
        NavigationStack {
            List {
                if let fin = finance {
                    // Balance & Forecast Card
                    Section {
                        balanceCard(fin)
                    }

                    // Quick Actions: + Расход, QR-чек, Фото чека, Обновить баланс
                    Section {
                        HStack(spacing: 10) {
                            Button {
                                showAddExpense = true
                            } label: {
                                Label("Расход", systemImage: "plus.circle.fill")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)

                            Button {
                                showQRScanner = true
                            } label: {
                                Label("QR-чек", systemImage: "qrcode.viewfinder")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            PhotosPicker(selection: $receiptPhotoItem, matching: .images) {
                                Label("Фото", systemImage: "camera.fill")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    }

                    // Yandex Pay Multi-Screenshot Import + Undo Batch
                    Section {
                        PhotosPicker(
                            selection: $yandexPayItems,
                            maxSelectionCount: 6,
                            matching: .images
                        ) {
                            Label("Импорт скриншотов Яндекс Пэй (до 6 шт.)", systemImage: "rectangle.stack.badge.plus")
                                .font(.subheadline.weight(.medium))
                        }

                        if let batchId = lastImportBatchId {
                            Button(role: .destructive) {
                                Task {
                                    try? await APIClient.shared.undoImportBatch(batchId: batchId)
                                    lastImportBatchId = nil
                                    await loadFinance()
                                    showToast("Импорт отменён")
                                }
                            } label: {
                                Label("Отменить последний импорт", systemImage: "arrow.uturn.backward")
                                    .font(.subheadline)
                            }
                        }
                    }

                    // Savings Accounts (with % rate & auto-profit)
                    savingsAccountsSection(fin)

                    // Expenses by category summary + list
                    if let summary = fin.expenses_summary?.by_category, !summary.isEmpty {
                        Section {
                            ForEach(summary) { item in
                                HStack {
                                    Text(item.category).font(.subheadline)
                                    Spacer()
                                    Text(Formatters.rub(item.total))
                                        .font(.subheadline.weight(.semibold))
                                        .monospacedDigit()
                                }
                            }
                        } header: {
                            if let tot = fin.expenses_summary?.total {
                                Text("Траты за месяц · \(Formatters.rub(tot))")
                            } else {
                                Text("Траты за месяц по категориям")
                            }
                        }
                    }

                    Section("Последние траты (\(fin.expenses.count))") {
                        if fin.expenses.isEmpty {
                            Text("Трат за этот месяц нет").foregroundStyle(.secondary)
                        } else {
                            ForEach(fin.expenses) { exp in
                                let hasReceipt = !exp.parsedReceiptItems.isEmpty
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 4) {
                                            Text(exp.category)
                                                .font(.subheadline.weight(.semibold))
                                            if hasReceipt {
                                                Text("🧾")
                                                    .font(.caption)
                                            }
                                        }
                                        Text("\(Formatters.shortRuDate(exp.expense_date))\(exp.note?.isEmpty == false ? " · \(exp.note!)" : "")")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text("−\(Formatters.rub(exp.amount))")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.red)
                                        .monospacedDigit()
                                }
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    if hasReceipt {
                                        selectedReceiptExpense = exp
                                    }
                                }
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        expensePendingDelete = exp
                                    } label: {
                                        Label("Удалить", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }

                    // Loans Progress & Collapsed Schedule
                    loansSection(fin)

                    // Goals
                    Section("Финансовые цели (\(fin.goals.count))") {
                        if fin.goals.isEmpty {
                            Text("Финансовых целей пока нет")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(fin.goals) { goal in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(goal.title).font(.subheadline.weight(.semibold))
                                        Spacer()
                                        Text("\(Formatters.rub(goal.current_amount)) / \(Formatters.rub(goal.target_amount))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .monospacedDigit()
                                    }
                                    ProgressView(value: goal.progress)
                                        .tint(.blue)
                                }
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    topupGoalTarget = goal
                                }
                            }
                        }
                        Button {
                            showAddGoalSheet = true
                        } label: {
                            Label("Новая финансовая цель", systemImage: "target")
                                .font(.subheadline.weight(.medium))
                        }
                    }

                    // Friend Debts
                    Section("Долги друзей (\(fin.debts.count))") {
                        if fin.debts.isEmpty {
                            Text("Активных долгов нет")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(fin.debts) { debt in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(debt.debtor_name).font(.subheadline.weight(.medium))
                                        Text("До \(Formatters.shortRuDate(debt.due_date))\(debt.note?.isEmpty == false ? " · \(debt.note!)" : "")")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(Formatters.rub(debt.amount))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.green)
                                        .monospacedDigit()
                                }
                                .swipeActions(edge: .leading) {
                                    Button {
                                        Task {
                                            payHaptic += 1
                                            try? await APIClient.shared.closeDebt(id: debt.id)
                                            await loadFinance()
                                        }
                                    } label: {
                                        Label("Вернул", systemImage: "checkmark.circle")
                                    }
                                    .tint(.green)
                                }
                            }
                        }
                        Button {
                            showAddDebtSheet = true
                        } label: {
                            Label("Добавить долг", systemImage: "person.badge.plus")
                                .font(.subheadline.weight(.medium))
                        }
                    }
                } else if let err = loadError {
                    Section {
                        VStack(spacing: 12) {
                            ContentUnavailableView(
                                "Не удалось загрузить финансы",
                                systemImage: "exclamationmark.triangle",
                                description: Text(err)
                            )
                            Button("Повторить") {
                                Task { await loadFinance() }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                } else {
                    Section {
                        ProgressView("Загрузка финансов…")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Финансы")
            .navigationBarTitleDisplayMode(.large)
            .refreshable { await loadFinance() }
            .sensoryFeedback(.impact(weight: .medium), trigger: payHaptic)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showSnapshotSheet = true
                    } label: {
                        Image(systemName: "banknote")
                    }
                    Menu {
                        Button {
                            showAddExpense = true
                        } label: {
                            Label("Добавить расход", systemImage: "minus.circle")
                        }
                        Button {
                            showAddGoalSheet = true
                        } label: {
                            Label("Новая цель", systemImage: "target")
                        }
                        Button {
                            showAddDebtSheet = true
                        } label: {
                            Label("Добавить долг", systemImage: "person.badge.plus")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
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
            .onChange(of: receiptPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self) {
                        await processReceipt(qr: nil, imageData: data)
                    }
                    await MainActor.run { receiptPhotoItem = nil }
                }
            }
            .onChange(of: yandexPayItems) { _, items in
                guard !items.isEmpty else { return }
                Task {
                    showToast("ИИ разбирает скриншоты Яндекс Пэй…")
                    var datas: [Data] = []
                    for it in items.prefix(6) {
                        if let d = try? await it.loadTransferable(type: Data.self) {
                            datas.append(d)
                        }
                    }
                    await MainActor.run { yandexPayItems = [] }
                    guard !datas.isEmpty else { return }
                    do {
                        let res = try await APIClient.shared.scanYandexPayScreenshots(images: datas)
                        await MainActor.run { self.lastImportBatchId = res.batch_id }
                        await loadFinance()
                        showToast("Импортировано трат: \(res.importedCount)")
                    } catch {
                        showToast("Ошибка импорта: \(error.localizedDescription)")
                    }
                }
            }
            .sheet(isPresented: $showSavingsSheet) {
                SavingsAccountSheet(existing: editingSavingsAccount) {
                    await loadFinance()
                    showToast("Счёт сохранён")
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .sheet(item: $editingLoanPayment) { loan in
                EditLoanPaymentSheet(loan: loan) {
                    await loadFinance()
                    showToast("Платёж обновлён")
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showLoanScannerSheet) {
                LoanScheduleScannerSheet { count in
                    await loadFinance()
                    showToast("Добавлено платежей: \(count)")
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showAddExpense) {
                QuickExpenseSheet {
                    await loadFinance()
                    showToast("Расход записан")
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showQRScanner) {
                NativeCodeScannerSheet(mode: .qrReceipt) { qr in
                    Task { await processReceipt(qr: qr, imageData: nil) }
                }
            }
            .sheet(isPresented: $showSnapshotSheet) {
                UpdateBalanceSheet(
                    currentCard: finance?.snapshots.first?.card_balance ?? 0,
                    currentSavings: finance?.snapshots.first?.savings_balance ?? 0
                ) {
                    await loadFinance()
                    showToast("Остатки обновлены")
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .sheet(item: $selectedReceiptExpense) { exp in
                ReceiptDetailSheet(expense: exp)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showAddGoalSheet) {
                AddFinancialGoalSheet {
                    await loadFinance()
                    showToast("Цель создана")
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .sheet(item: $topupGoalTarget) { goal in
                TopupGoalSheet(goal: goal) {
                    await loadFinance()
                    showToast("Цель пополнена")
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showAddDebtSheet) {
                AddDebtSheet {
                    await loadFinance()
                    showToast("Долг добавлен")
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .confirmationDialog(
                "Удалить трату?",
                isPresented: Binding(
                    get: { expensePendingDelete != nil },
                    set: { if !$0 { expensePendingDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Удалить", role: .destructive) {
                    if let e = expensePendingDelete {
                        Task {
                            try? await APIClient.shared.deleteExpense(id: e.id)
                            expensePendingDelete = nil
                            await loadFinance()
                        }
                    }
                }
                Button("Отмена", role: .cancel) { expensePendingDelete = nil }
            }
            .task { await loadFinance() }
        }
    }

    // MARK: - Subviews

    @ViewBuilder
    private func balanceCard(_ fin: FinanceResponse) -> some View {
        let snap = fin.snapshots.first
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("На карте")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(Formatters.rub(snap?.card_balance ?? 0))
                        .font(.title2.weight(.bold))
                        .monospacedDigit()
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Накопления")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(Formatters.rub(snap?.savings_balance ?? 0))
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.blue)
                        .monospacedDigit()
                }
            }

            Divider()

            if let f = fin.forecast {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Свободно до \(f.payday_label ?? "зарплаты") (\(f.days_left ?? 0) дн.)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(Formatters.rub(f.free_amount ?? 0))
                            .font(.headline.weight(.bold))
                            .foregroundStyle((f.free_amount ?? 0) >= 0 ? .green : .red)
                            .monospacedDigit()
                    }
                    Spacer()
                    Text("\(Formatters.rub(f.per_day ?? 0))/день")
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.blue.opacity(0.14), in: Capsule())
                        .foregroundStyle(.blue)
                        .monospacedDigit()
                }
            }

            HStack {
                Text("Доход за месяц: \(Formatters.rub(fin.income.hospital + fin.income.gigs))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func savingsAccountsSection(_ fin: FinanceResponse) -> some View {
        let accounts = fin.savings_accounts ?? []
        let totalMonthly = accounts.reduce(0.0) { $0 + ($1.monthly_profit ?? 0) }
        let totalDaily = accounts.reduce(0.0) { $0 + ($1.daily_profit ?? 0) }
        let maxSavRate = accounts.map(\.interest_rate).max() ?? 0
        let maxLoanRate = fin.loans.compactMap(\.interest_rate).max() ?? 0

        Section {
            if accounts.isEmpty {
                Text("Добавьте накопительный счёт со ставкой %, чтобы видеть ежедневную и месячную прибыль.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(accounts) { acc in
                    Button {
                        editingSavingsAccount = acc
                        showSavingsSheet = true
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(acc.bank?.isEmpty == false ? "\(acc.name) · \(acc.bank!)" : acc.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text(String(format: "%.1f%%", acc.interest_rate))
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.green.opacity(0.15), in: Capsule())
                                    .foregroundStyle(.green)
                                    .monospacedDigit()
                            }
                            HStack {
                                Text(Formatters.rub(acc.balance))
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(.primary)
                                    .monospacedDigit()
                                Spacer()
                                Text("+\(Formatters.rub(acc.daily_profit ?? 0))/дн · +\(Formatters.rub(acc.monthly_profit ?? 0))/мес")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.green)
                                    .monospacedDigit()
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            Task {
                                try? await APIClient.shared.deleteSavingsAccount(id: acc.id)
                                await loadFinance()
                            }
                        } label: {
                            Label("Удалить", systemImage: "trash")
                        }
                    }
                }

                // Smart Advisor: Savings vs Loan Interest Rate
                if maxSavRate > 0 && maxLoanRate > 0 {
                    HStack(spacing: 8) {
                        Image(systemName: "lightbulb.fill")
                            .foregroundStyle(.yellow)
                        if maxLoanRate > maxSavRate {
                            Text(String(format: "Выгоднее гасить кредит (%.1f%% > %.1f%% на накопительном).", maxLoanRate, maxSavRate))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text(String(format: "Выгоднее копить на счёте (%.1f%% ≥ %.1f%% по кредиту).", maxSavRate, maxLoanRate))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Button {
                editingSavingsAccount = nil
                showSavingsSheet = true
            } label: {
                Label("Добавить накопительный счёт", systemImage: "plus.circle")
                    .font(.subheadline.weight(.medium))
            }
        } header: {
            if totalMonthly > 0 {
                Text("Накопительные счета · +\(Formatters.rub(totalMonthly))/мес (+\(Formatters.rub(totalDaily))/дн)")
            } else {
                Text("Накопительные счета")
            }
        }
    }

    @ViewBuilder
    private func loansSection(_ fin: FinanceResponse) -> some View {
        let grouped = Dictionary(grouping: fin.loans) { loan -> String in
            let title = (loan.loan_title ?? "").trimmingCharacters(in: .whitespaces)
            return title.isEmpty ? loan.loan_name : "\(loan.loan_name) · \(title)"
        }
        let sortedKeys = grouped.keys.sorted()

        Section {
            Button {
                showLoanScannerSheet = true
            } label: {
                Label("Загрузить график со скриншотов / выписки (ИИ)", systemImage: "doc.viewfinder")
                    .font(.subheadline.weight(.semibold))
            }

            if let progressList = fin.loansProgressList.isEmpty ? nil : fin.loansProgressList {
                ForEach(progressList) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(item.bank).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("Осталось \(Formatters.rub(item.effectiveRemaining))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        ProgressView(value: min(1.0, max(0.0, (item.percent ?? 0) / 100.0)))
                            .tint(.orange)
                    }
                    .padding(.vertical, 2)
                }
            }

            if sortedKeys.isEmpty {
                Text("Активных платежей нет").foregroundStyle(.secondary)
            } else {
                ForEach(sortedKeys, id: \.self) { groupName in
                    let groupLoans = (grouped[groupName] ?? []).sorted { $0.due_date < $1.due_date }
                    let sumLeft = groupLoans.reduce(0.0) { $0 + $1.amount }
                    let rate = groupLoans.compactMap(\.interest_rate).first(where: { $0 > 0 }) ?? 0

                    DisclosureGroup {
                        ForEach(groupLoans) { loan in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Formatters.shortRuDate(loan.due_date))
                                        .font(.subheadline.weight(.medium))
                                        .monospacedDigit()
                                    Text("Тапните, чтобы изменить сумму")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                Spacer()
                                Text(Formatters.rub(loan.amount))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.orange)
                                    .monospacedDigit()
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                editingLoanPayment = loan
                            }
                            .swipeActions(edge: .leading) {
                                Button {
                                    Task {
                                        payHaptic += 1
                                        try? await APIClient.shared.payLoan(id: loan.id)
                                        await loadFinance()
                                        showToast("Платёж отмечен оплаченным")
                                    }
                                } label: {
                                    Label("Оплачено", systemImage: "checkmark.circle.fill")
                                }
                                .tint(.green)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    Task {
                                        try? await APIClient.shared.deleteLoan(id: loan.id)
                                        await loadFinance()
                                    }
                                } label: {
                                    Label("Удалить", systemImage: "trash")
                                }
                            }
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(groupName)
                                    .font(.subheadline.weight(.semibold))
                                HStack(spacing: 6) {
                                    Text("\(groupLoans.count) плат.")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    if rate > 0 {
                                        Text(String(format: "%.1f%%", rate))
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.orange)
                                    }
                                }
                            }
                            Spacer()
                            Text(Formatters.rub(sumLeft))
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.orange)
                                .monospacedDigit()
                        }
                    }
                }
            }
        } header: {
            Text("Кредиты и рассрочки (\(fin.loans.count))")
        }
    }

    // MARK: - Actions

    private func loadFinance() async {
        loadError = nil
        do {
            let res = try await APIClient.shared.fetchFinance()
            await MainActor.run {
                self.finance = res
                self.loadError = nil
            }
        } catch APIError.unauthorized {
            await MainActor.run { appState.handleUnauthorized() }
        } catch {
            await MainActor.run {
                self.loadError = error.localizedDescription
            }
        }
    }

    private func processReceipt(qr: String?, imageData: Data?) async {
        showToast("Обработка чека…")
        do {
            let res = try await APIClient.shared.scanReceipt(qrRaw: qr, imageData: imageData)
            await loadFinance()
            showToast("Чек: \(res.merchant ?? "Покупка") · \(Formatters.rub(res.amount ?? 0))")
        } catch {
            showToast("Ошибка: \(error.localizedDescription)")
        }
    }

    private func showToast(_ text: String) {
        withAnimation { toastMessage = text }
        Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            await MainActor.run { withAnimation { toastMessage = nil } }
        }
    }
}

struct UpdateBalanceSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onSaved: () async -> Void
    @State private var cardText: String
    @State private var savingsText: String
    @State private var note: String = ""

    init(currentCard: Double, currentSavings: Double, onSaved: @escaping () async -> Void) {
        self.onSaved = onSaved
        _cardText = State(initialValue: String(format: "%.0f", currentCard))
        _savingsText = State(initialValue: String(format: "%.0f", currentSavings))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Текущие остатки") {
                    TextField("На карте (₽)", text: $cardText).keyboardType(.decimalPad).monospacedDigit()
                    TextField("Накопления (₽)", text: $savingsText).keyboardType(.decimalPad).monospacedDigit()
                    TextField("Заметка", text: $note)
                }
            }
            .navigationTitle("Обновить баланс")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        Task {
                            let c = Double(cardText.replacingOccurrences(of: ",", with: ".")) ?? 0
                            let s = Double(savingsText.replacingOccurrences(of: ",", with: ".")) ?? 0
                            try? await APIClient.shared.addSnapshot(cardBalance: c, savingsBalance: s, note: note)
                            await onSaved()
                            await MainActor.run { dismiss() }
                        }
                    }
                }
            }
        }
    }
}

struct ReceiptDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let expense: ExpenseItem
    @State private var transferStatus: String?
    @State private var isTransferring: Bool = false

    var body: some View {
        NavigationStack {
            List {
                Section("Чек") {
                    LabeledContent("Дата", value: Formatters.shortRuDate(expense.expense_date))
                    LabeledContent("Категория", value: expense.category)
                    LabeledContent("Сумма", value: Formatters.rub(expense.amount))
                        .monospacedDigit()
                }
                Section("Позиции (\(expense.parsedReceiptItems.count))") {
                    ForEach(expense.parsedReceiptItems) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).font(.subheadline)
                                if let qty = item.quantity {
                                    Text("Кол-во: \(String(format: "%.2g", qty))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if let s = item.sum {
                                Text(Formatters.rub(s))
                                    .font(.subheadline.weight(.semibold))
                                    .monospacedDigit()
                            }
                        }
                    }
                }
                if !expense.parsedReceiptItems.isEmpty {
                    Section {
                        Button {
                            Task {
                                isTransferring = true
                                do {
                                    let cnt = try await APIClient.shared.transferReceiptToHealth(items: expense.parsedReceiptItems)
                                    transferStatus = "Перенесено в КБЖУ: \(cnt) поз."
                                } catch {
                                    transferStatus = "Ошибка: \(error.localizedDescription)"
                                }
                                isTransferring = false
                            }
                        } label: {
                            HStack {
                                Label("Отправить продукты в дневник КБЖУ", systemImage: "flame.fill")
                                if isTransferring { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(isTransferring)

                        if let transferStatus {
                            Text(transferStatus)
                                .font(.footnote)
                                .foregroundStyle(.green)
                        }
                    }
                }
            }
            .navigationTitle("Позиции чека 🧾")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } }
            }
        }
    }
}
