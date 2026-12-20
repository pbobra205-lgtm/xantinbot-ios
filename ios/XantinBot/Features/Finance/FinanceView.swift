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
                    if !fin.goals.isEmpty {
                        Section("Финансовые цели") {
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
                            }
                        }
                    }

                    // Friend Debts
                    if !fin.debts.isEmpty {
                        Section("Долги друзей (\(fin.debts.count))") {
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
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSnapshotSheet = true
                    } label: {
                        Image(systemName: "banknote")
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
    private func loansSection(_ fin: FinanceResponse) -> some View {
        Section("Кредиты и рассрочки (\(fin.loans.count))") {
            let progressList = fin.loansProgressList
            if !progressList.isEmpty {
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

            let visibleLoans = expandAllLoans ? fin.loans : Array(fin.loans.prefix(5))
            if visibleLoans.isEmpty {
                Text("Активных платежей нет").foregroundStyle(.secondary)
            } else {
                ForEach(visibleLoans) { loan in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(loan.loan_title?.isEmpty == false ? "\(loan.loan_name) · \(loan.loan_title!)" : loan.loan_name)
                                .font(.subheadline.weight(.medium))
                            Text(Formatters.shortRuDate(loan.due_date))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Spacer()
                        Text(Formatters.rub(loan.amount))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)
                            .monospacedDigit()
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
                }

                if fin.loans.count > 5 {
                    Button(expandAllLoans ? "Свернуть график" : "Показать все \(fin.loans.count) платежей") {
                        withAnimation { expandAllLoans.toggle() }
                    }
                    .font(.subheadline.weight(.medium))
                }
            }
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
            }
            .navigationTitle("Позиции чека 🧾")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } }
            }
        }
    }
}
