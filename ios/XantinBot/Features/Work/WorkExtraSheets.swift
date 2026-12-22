import SwiftUI

// MARK: - Add Salary Payout Sheet

struct AddPayoutSheet: View {
    let defaultExpected: Double
    let onSaved: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var payoutDate: Date = Date()
    @State private var expectedText: String
    @State private var actualText: String = ""
    @State private var note: String = ""
    @State private var isSaving: Bool = false
    @State private var errorMsg: String?
    @State private var resultSummary: PayoutResultResponse?

    init(defaultExpected: Double = 0, onSaved: @escaping () async -> Void) {
        self.defaultExpected = defaultExpected
        self.onSaved = onSaved
        _expectedText = State(initialValue: defaultExpected > 0 ? String(format: "%.0f", defaultExpected) : "")
    }

    var body: some View {
        NavigationStack {
            Form {
                if let res = resultSummary {
                    Section("Выплата сохранена") {
                        if let label = res.window_label, !label.isEmpty {
                            LabeledContent("Окно", value: label)
                        }
                        if let reserve = res.loans_reserve, reserve > 0 {
                            LabeledContent("Резерв на кредиты (15 дн.)", value: Formatters.rub(reserve))
                        }
                        if let sav = res.recommended_savings, sav > 0 {
                            LabeledContent("Рекомендуем отложить", value: Formatters.rub(sav))
                                .foregroundStyle(.green)
                        }
                        if let budget = res.living_budget {
                            LabeledContent("Свободно на жизнь", value: Formatters.rub(budget))
                                .fontWeight(.semibold)
                        }
                    }

                    Section {
                        Button("Готово") { dismiss() }
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    Section("Выплата зарплаты / аванса") {
                        DatePicker("Дата выплаты", selection: $payoutDate, displayedComponents: .date)
                        TextField("Фактически получено (₽)", text: $actualText)
                            .keyboardType(.decimalPad)
                        TextField("Ожидалось (₽, опционально)", text: $expectedText)
                            .keyboardType(.decimalPad)
                        TextField("Комментарий (аванс / ЗП)", text: $note)
                    }

                    if let errorMsg {
                        Section {
                            Text(errorMsg).font(.footnote).foregroundStyle(.red)
                        }
                    }
                }
            }
            .navigationTitle("Зафиксировать выплату")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if resultSummary == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Отмена") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(isSaving ? "…" : "Сохранить") {
                            Task { await save() }
                        }
                        .disabled(isSaving || parseDouble(actualText) <= 0)
                    }
                }
            }
        }
    }

    private func parseDouble(_ s: String) -> Double {
        Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) ?? 0
    }

    private func save() async {
        let actual = parseDouble(actualText)
        guard actual > 0 else { return }
        let expected = parseDouble(expectedText)
        isSaving = true
        errorMsg = nil
        do {
            let res = try await APIClient.shared.addSalaryPayout(
                payoutDate: Formatters.isoDate(payoutDate),
                expectedAmount: expected,
                actualAmount: actual,
                note: note.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            await onSaved()
            if res.in_salary_window == true {
                resultSummary = res
            } else {
                dismiss()
            }
        } catch {
            errorMsg = error.localizedDescription
        }
        isSaving = false
    }
}

// MARK: - Shift Templates Sheet

struct ShiftTemplatesSheet: View {
    let templates: [ShiftTemplate]
    let onChanged: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String = ""
    @State private var startTime: String = "09:00"
    @State private var endTime: String = "21:00"
    @State private var selectedColor: String = "#3b82f6"
    @State private var isSaving: Bool = false
    @State private var errorMsg: String?

    private let colorPresets: [(label: String, hex: String, color: Color)] = [
        ("Синий", "#3b82f6", .blue),
        ("Оранжевый", "#f59e0b", .orange),
        ("Индиго", "#6366f1", .indigo),
        ("Зелёный", "#10b981", .green),
        ("Розовый", "#ec4899", .pink),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("Новый шаблон") {
                    TextField("Название (например, Сутки пост 1)", text: $name)
                    HStack {
                        Text("Начало")
                        Spacer()
                        TextField("09:00", text: $startTime)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numbersAndPunctuation)
                            .frame(width: 80)
                    }
                    HStack {
                        Text("Конец")
                        Spacer()
                        TextField("21:00", text: $endTime)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numbersAndPunctuation)
                            .frame(width: 80)
                    }
                    HStack(spacing: 12) {
                        Text("Цвет")
                        Spacer()
                        ForEach(colorPresets, id: \.hex) { preset in
                            Button {
                                selectedColor = preset.hex
                            } label: {
                                Circle()
                                    .fill(preset.color)
                                    .frame(width: 24, height: 24)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(.primary, lineWidth: selectedColor == preset.hex ? 2.5 : 0)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Button {
                        Task { await addTemplate() }
                    } label: {
                        Label(isSaving ? "Сохранение…" : "Добавить шаблон", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(isSaving || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                if let errorMsg {
                    Section {
                        Text(errorMsg).font(.footnote).foregroundStyle(.red)
                    }
                }

                Section("Сохранённые шаблоны (\(templates.count))") {
                    if templates.isEmpty {
                        Text("Шаблонов пока нет")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(templates) { tpl in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tpl.name).font(.subheadline.weight(.medium))
                                    Text("\(tpl.start_time)–\(tpl.end_time)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                                Spacer()
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    Task {
                                        try? await APIClient.shared.deleteShiftTemplate(id: tpl.id)
                                        await onChanged()
                                    }
                                } label: {
                                    Label("Удалить", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Шаблоны смен")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
        }
    }

    private func addTemplate() async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSaving = true
        errorMsg = nil
        do {
            try await APIClient.shared.addShiftTemplate(
                name: trimmed,
                startTime: startTime.trimmingCharacters(in: .whitespaces),
                endTime: endTime.trimmingCharacters(in: .whitespaces),
                color: selectedColor
            )
            name = ""
            await onChanged()
        } catch {
            errorMsg = error.localizedDescription
        }
        isSaving = false
    }
}
