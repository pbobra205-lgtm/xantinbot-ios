import PhotosUI
import SwiftUI

// MARK: - Savings Account Sheet (Add / Edit with live auto-profit preview)

struct SavingsAccountSheet: View {
    @Environment(\.dismiss) private var dismiss
    let existing: SavingsAccount?
    let onSaved: () async -> Void

    @State private var name: String
    @State private var bank: String
    @State private var balanceText: String
    @State private var rateText: String
    @State private var payoutDay: Int
    @State private var capitalize: Bool
    @State private var isSaving: Bool = false

    init(existing: SavingsAccount? = nil, onSaved: @escaping () async -> Void) {
        self.existing = existing
        self.onSaved = onSaved
        _name = State(initialValue: existing?.name ?? "Накопительный счёт")
        _bank = State(initialValue: existing?.bank ?? "")
        _balanceText = State(initialValue: existing.map { String(format: "%.0f", $0.balance) } ?? "")
        _rateText = State(initialValue: existing.map { String(format: "%.1f", $0.interest_rate) } ?? "16.0")
        _payoutDay = State(initialValue: existing?.payout_day ?? 1)
        _capitalize = State(initialValue: existing?.isCapitalized ?? true)
    }

    private var balance: Double {
        Double(balanceText.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    private var rate: Double {
        Double(rateText.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    private var dailyProfit: Double {
        balance * (rate / 100.0) / 365.0
    }

    private var monthlyProfit: Double {
        balance * (rate / 100.0) / 12.0
    }

    private var yearlyProfit: Double {
        let r = rate / 100.0
        guard r > 0 else { return 0 }
        return capitalize ? balance * (pow(1.0 + r / 12.0, 12.0) - 1.0) : balance * r
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Параметры счёта") {
                    TextField("Название (напр. Подушка)", text: $name)
                    TextField("Банк (напр. Т-Банк / Сбер)", text: $bank)
                    TextField("Сумма на счёте (₽)", text: $balanceText)
                        .keyboardType(.decimalPad)
                        .monospacedDigit()
                    TextField("Ставка (% годовых)", text: $rateText)
                        .keyboardType(.decimalPad)
                        .monospacedDigit()
                    Stepper("День выплаты: \(payoutDay)-е число", value: $payoutDay, in: 1...28)
                        .monospacedDigit()
                    Toggle("Ежемесячная капитализация", isOn: $capitalize)
                }

                Section("Расчёт прибыли") {
                    LabeledContent("В день", value: "+\(Formatters.rub(dailyProfit))")
                        .foregroundStyle(.green)
                        .monospacedDigit()
                    LabeledContent("В месяц", value: "+\(Formatters.rub(monthlyProfit))")
                        .foregroundStyle(.green)
                        .monospacedDigit()
                    LabeledContent("За год", value: "+\(Formatters.rub(yearlyProfit))")
                        .font(.headline)
                        .foregroundStyle(.green)
                        .monospacedDigit()
                }
            }
            .navigationTitle(existing == nil ? "Новый счёт" : "Изменить счёт")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        Task { await save() }
                    }
                    .disabled(isSaving || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func save() async {
        isSaving = true
        if let existing {
            try? await APIClient.shared.updateSavingsAccount(
                id: existing.id,
                name: name,
                bank: bank,
                balance: balance,
                interestRate: rate,
                payoutDay: payoutDay,
                capitalize: capitalize
            )
        } else {
            try? await APIClient.shared.addSavingsAccount(
                name: name,
                bank: bank,
                balance: balance,
                interestRate: rate,
                payoutDay: payoutDay,
                capitalize: capitalize
            )
        }
        await onSaved()
        await MainActor.run { dismiss() }
    }
}

// MARK: - Edit Single Loan Month Payment (flexible monthly amounts + % rate)

struct EditLoanPaymentSheet: View {
    @Environment(\.dismiss) private var dismiss
    let loan: LoanPayment
    let onSaved: () async -> Void

    @State private var amountText: String
    @State private var rateText: String
    @State private var dueDate: Date
    @State private var loanTitle: String
    @State private var isSaving: Bool = false

    init(loan: LoanPayment, onSaved: @escaping () async -> Void) {
        self.loan = loan
        self.onSaved = onSaved
        _amountText = State(initialValue: String(format: "%.2f", loan.amount))
        _rateText = State(initialValue: String(format: "%.1f", loan.interest_rate ?? 0))
        _dueDate = State(initialValue: Formatters.parseISODate(loan.due_date) ?? Date())
        _loanTitle = State(initialValue: loan.loan_title ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(loan.loan_name) {
                    TextField("Сумма платежа в этом месяце (₽)", text: $amountText)
                        .keyboardType(.decimalPad)
                        .monospacedDigit()
                    DatePicker("Дата списания", selection: $dueDate, displayedComponents: .date)
                    TextField("Ставка кредита (% годовых)", text: $rateText)
                        .keyboardType(.decimalPad)
                        .monospacedDigit()
                    TextField("Название / цель кредита", text: $loanTitle)
                }
            }
            .navigationTitle("Изменить платёж")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        Task {
                            guard let amt = Double(amountText.replacingOccurrences(of: ",", with: ".")), amt > 0 else { return }
                            let rate = Double(rateText.replacingOccurrences(of: ",", with: ".")) ?? 0
                            isSaving = true
                            try? await APIClient.shared.editLoanPayment(
                                id: loan.id,
                                amount: amt,
                                dueDate: Formatters.isoDate(dueDate),
                                interestRate: rate,
                                loanName: loan.loan_name,
                                loanTitle: loanTitle
                            )
                            await onSaved()
                            await MainActor.run { dismiss() }
                        }
                    }
                    .disabled(isSaving)
                }
            }
        }
    }
}

// MARK: - AI Loan Schedule Scanner (Screenshots or Bank Statement Text -> Editable Payments)

struct LoanScheduleScannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onSaved: (Int) async -> Void

    @State private var selectedPhotos: [PhotosPickerItem] = []
    @State private var loadedImages: [Data] = []
    @State private var statementText: String = ""
    @State private var loanName: String = ""
    @State private var loanTitle: String = ""
    @State private var rateText: String = ""
    @State private var parsedPayments: [ParsedLoanPayment] = []

    @State private var isAnalyzing: Bool = false
    @State private var isSaving: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("1. Скриншоты или выписка из банка") {
                    PhotosPicker(
                        selection: $selectedPhotos,
                        maxSelectionCount: 6,
                        matching: .images
                    ) {
                        Label(
                            loadedImages.isEmpty
                                ? "Выбрать скриншоты графика (до 6 шт.)"
                                : "Выбрано скриншотов: \(loadedImages.count)",
                            systemImage: "photo.on.rectangle.angled"
                        )
                    }

                    TextField("Или вставьте текст выписки / графика", text: $statementText, axis: .vertical)
                        .lineLimit(3...6)

                    Button {
                        Task { await runAnalysis() }
                    } label: {
                        HStack {
                            Spacer()
                            if isAnalyzing {
                                ProgressView().padding(.trailing, 6)
                                Text("ИИ распознаёт график…")
                            } else {
                                Label("Распознать график через ИИ", systemImage: "sparkles")
                                    .font(.headline)
                            }
                            Spacer()
                        }
                    }
                    .disabled(isAnalyzing || (loadedImages.isEmpty && statementText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }

                if !parsedPayments.isEmpty {
                    Section("2. Проверьте параметры кредита") {
                        TextField("Банк", text: $loanName)
                        TextField("Название кредита", text: $loanTitle)
                        TextField("Ставка (% годовых)", text: $rateText)
                            .keyboardType(.decimalPad)
                            .monospacedDigit()
                    }

                    Section("3. Платежи по месяцам (\(parsedPayments.count))") {
                        ForEach($parsedPayments) { $item in
                            HStack {
                                Text(Formatters.shortRuDate(item.due_date))
                                    .font(.subheadline)
                                    .monospacedDigit()
                                    .frame(width: 78, alignment: .leading)
                                TextField("Сумма", value: $item.amount, format: .number)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .monospacedDigit()
                                Text("₽")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .onDelete { offsets in
                            parsedPayments.remove(atOffsets: offsets)
                        }
                    }
                }
            }
            .navigationTitle("График кредита (ИИ)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } }
                if !parsedPayments.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Записать (\(parsedPayments.count))") {
                            Task { await saveParsed() }
                        }
                        .disabled(isSaving)
                    }
                }
            }
            .onChange(of: selectedPhotos) { _, items in
                Task {
                    var datas: [Data] = []
                    for item in items.prefix(6) {
                        if let d = try? await item.loadTransferable(type: Data.self) {
                            datas.append(d)
                        }
                    }
                    await MainActor.run { self.loadedImages = datas }
                }
            }
        }
    }

    private func runAnalysis() async {
        isAnalyzing = true
        errorMessage = nil
        do {
            let res = try await APIClient.shared.scanLoanSchedule(
                images: loadedImages,
                statementText: statementText,
                loanName: loanName,
                loanTitle: loanTitle,
                save: false
            )
            await MainActor.run {
                self.loanName = res.loan_name ?? "Кредит"
                self.loanTitle = res.loan_title ?? ""
                self.rateText = (res.interest_rate ?? 0) > 0 ? String(format: "%.1f", res.interest_rate ?? 0) : ""
                self.parsedPayments = res.payments ?? []
                if self.parsedPayments.isEmpty {
                    self.errorMessage = "ИИ не нашёл дат и сумм платежей. Попробуйте более чёткий скриншот."
                }
                self.isAnalyzing = false
            }
        } catch {
            await MainActor.run {
                self.errorMessage = error.localizedDescription
                self.isAnalyzing = false
            }
        }
    }

    private func saveParsed() async {
        isSaving = true
        let rate = Double(rateText.replacingOccurrences(of: ",", with: ".")) ?? 0
        do {
            let cnt = try await APIClient.shared.addCustomLoanPayments(
                loanName: loanName.isEmpty ? "Кредит" : loanName,
                loanTitle: loanTitle,
                interestRate: rate,
                payments: parsedPayments
            )
            await onSaved(cnt)
            await MainActor.run { dismiss() }
        } catch {
            await MainActor.run {
                self.errorMessage = error.localizedDescription
                self.isSaving = false
            }
        }
    }
}

// MARK: - Add Financial Goal Sheet

struct AddFinancialGoalSheet: View {
    let onSaved: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String = ""
    @State private var targetText: String = ""
    @State private var currentText: String = ""
    @State private var isSaving: Bool = false
    @State private var errorMsg: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Новая финансовая цель") {
                    TextField("Название (например, Отпуск / MacBook)", text: $title)
                    TextField("Целевая сумма (₽)", text: $targetText)
                        .keyboardType(.decimalPad)
                    TextField("Уже накоплено (₽, опционально)", text: $currentText)
                        .keyboardType(.decimalPad)
                }

                if let errorMsg {
                    Section {
                        Text(errorMsg).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Новая цель")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "…" : "Создать") {
                        Task { await save() }
                    }
                    .disabled(isSaving || title.trimmingCharacters(in: .whitespaces).isEmpty || parseDouble(targetText) <= 0)
                }
            }
        }
    }

    private func parseDouble(_ s: String) -> Double {
        Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) ?? 0
    }

    private func save() async {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = parseDouble(targetText)
        let current = max(0, parseDouble(currentText))
        guard !trimmed.isEmpty, target > 0 else { return }
        isSaving = true
        errorMsg = nil
        do {
            try await APIClient.shared.addFinancialGoal(
                title: trimmed,
                targetAmount: target,
                currentAmount: current
            )
            await onSaved()
            dismiss()
        } catch {
            errorMsg = error.localizedDescription
        }
        isSaving = false
    }
}

// MARK: - Topup Goal Sheet

struct TopupGoalSheet: View {
    let goal: FinancialGoal
    let onSaved: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var amountText: String = ""
    @State private var syncSnapshot: Bool = false
    @State private var isSaving: Bool = false
    @State private var errorMsg: String?

    var body: some View {
        NavigationStack {
            Form {
                Section(goal.title) {
                    LabeledContent("Прогресс", value: "\(Formatters.rub(goal.current_amount)) / \(Formatters.rub(goal.target_amount))")
                        .font(.subheadline)
                    TextField("Сумма пополнения (₽)", text: $amountText)
                        .keyboardType(.decimalPad)
                    Toggle("Списать с карты в сбережения", isOn: $syncSnapshot)
                }

                if let errorMsg {
                    Section {
                        Text(errorMsg).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Пополнить цель")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "…" : "Пополнить") {
                        Task { await save() }
                    }
                    .disabled(isSaving || parseDouble(amountText) <= 0)
                }
            }
        }
    }

    private func parseDouble(_ s: String) -> Double {
        Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) ?? 0
    }

    private func save() async {
        let amt = parseDouble(amountText)
        guard amt > 0 else { return }
        isSaving = true
        errorMsg = nil
        do {
            try await APIClient.shared.topupGoal(id: goal.id, amount: amt, syncSnapshot: syncSnapshot)
            await onSaved()
            dismiss()
        } catch {
            errorMsg = error.localizedDescription
        }
        isSaving = false
    }
}

// MARK: - Add Debt Sheet

struct AddDebtSheet: View {
    let onSaved: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var debtorName: String = ""
    @State private var debtorUsername: String = ""
    @State private var amountText: String = ""
    @State private var dueDate: Date = Calendar.current.date(byAdding: .day, value: 14, to: Date()) ?? Date()
    @State private var note: String = ""
    @State private var isSaving: Bool = false
    @State private var errorMsg: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Кто должен") {
                    TextField("Имя должника", text: $debtorName)
                    TextField("Контакт / @username (опционально)", text: $debtorUsername)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section("Детали") {
                    TextField("Сумма (₽)", text: $amountText)
                        .keyboardType(.decimalPad)
                    DatePicker("Срок возврата", selection: $dueDate, displayedComponents: .date)
                    TextField("Комментарий", text: $note)
                }

                if let errorMsg {
                    Section {
                        Text(errorMsg).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Новый долг")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "…" : "Добавить") {
                        Task { await save() }
                    }
                    .disabled(isSaving || debtorName.trimmingCharacters(in: .whitespaces).isEmpty || parseDouble(amountText) <= 0)
                }
            }
        }
    }

    private func parseDouble(_ s: String) -> Double {
        Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) ?? 0
    }

    private func save() async {
        let name = debtorName.trimmingCharacters(in: .whitespacesAndNewlines)
        let amt = parseDouble(amountText)
        guard !name.isEmpty, amt > 0 else { return }
        isSaving = true
        errorMsg = nil
        do {
            try await APIClient.shared.addDebt(
                debtorName: name,
                debtorUsername: debtorUsername.trimmingCharacters(in: .whitespacesAndNewlines),
                amount: amt,
                dueDate: Formatters.isoDate(dueDate),
                note: note.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            await onSaved()
            dismiss()
        } catch {
            errorMsg = error.localizedDescription
        }
        isSaving = false
    }
}
