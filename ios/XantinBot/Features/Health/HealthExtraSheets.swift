import SwiftUI

// MARK: - Health Profile & Macros Sheet

struct HealthProfileSheet: View {
    let metrics: BodyMetrics
    let currentStepsGoal: Int
    let onSaved: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var heightText: String
    @State private var weightText: String
    @State private var ageText: String
    @State private var gender: String
    @State private var activityLevel: Double
    @State private var calorieDeficit: Int
    @State private var stepsGoalText: String
    @State private var isSaving: Bool = false
    @State private var errorMsg: String?

    private let activityOptions: [(label: String, value: Double)] = [
        ("Сидячий (1.2)", 1.2),
        ("Лёгкая активность (1.375)", 1.375),
        ("Умеренная (1.55)", 1.55),
        ("Высокая (1.725)", 1.725),
        ("Экстремальная (1.9)", 1.9),
    ]

    init(metrics: BodyMetrics, currentStepsGoal: Int, onSaved: @escaping () async -> Void) {
        self.metrics = metrics
        self.currentStepsGoal = currentStepsGoal
        self.onSaved = onSaved
        _heightText = State(initialValue: String(format: "%.0f", metrics.height_cm))
        _weightText = State(initialValue: String(format: "%.1f", metrics.weight_kg))
        _ageText = State(initialValue: "\(metrics.age)")
        _gender = State(initialValue: metrics.gender == "female" ? "female" : "male")
        _activityLevel = State(initialValue: metrics.activity_level)
        _calorieDeficit = State(initialValue: metrics.calorie_deficit)
        _stepsGoalText = State(initialValue: "\(currentStepsGoal)")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Текущие расчёты") {
                    LabeledContent("ИМТ (BMI)", value: String(format: "%.1f", metrics.bmi))
                    LabeledContent("Базовый обмен (BMR)", value: "\(metrics.bmr) ккал")
                    LabeledContent("Расход в день (TDEE)", value: "\(metrics.tdee) ккал")
                    LabeledContent("Цель КБЖУ", value: "\(metrics.target_kcal) ккал · Б \(metrics.target_protein) / Ж \(metrics.target_fat) / У \(metrics.target_carbs)")
                        .font(.caption)
                }

                Section("Параметры тела") {
                    Picker("Пол", selection: $gender) {
                        Text("Мужской").tag("male")
                        Text("Женский").tag("female")
                    }
                    .pickerStyle(.segmented)

                    HStack {
                        Text("Рост (см)")
                        Spacer()
                        TextField("178", text: $heightText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                            .frame(width: 90)
                    }
                    HStack {
                        Text("Вес (кг)")
                        Spacer()
                        TextField("75.0", text: $weightText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                            .frame(width: 90)
                    }
                    HStack {
                        Text("Возраст (лет)")
                        Spacer()
                        TextField("20", text: $ageText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numberPad)
                            .frame(width: 90)
                    }
                }

                Section("Активность и цель") {
                    Picker("Активность", selection: $activityLevel) {
                        ForEach(activityOptions, id: \.value) { opt in
                            Text(opt.label).tag(opt.value)
                        }
                    }

                    Stepper("Дефицит / профицит: \(calorieDeficit > 0 ? "−\(calorieDeficit)" : "+\(abs(calorieDeficit))") ккал", value: $calorieDeficit, in: -1000...1000, step: 50)
                        .font(.subheadline)

                    HStack {
                        Text("Цель шагов в день")
                        Spacer()
                        TextField("12500", text: $stepsGoalText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numberPad)
                            .frame(width: 90)
                    }
                }

                if let errorMsg {
                    Section {
                        Text(errorMsg).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Профиль КБЖУ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "…" : "Сохранить") {
                        Task { await save() }
                    }
                    .disabled(isSaving)
                }
            }
        }
    }

    private func parseDouble(_ s: String, fallback: Double) -> Double {
        Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) ?? fallback
    }

    private func save() async {
        isSaving = true
        errorMsg = nil
        do {
            try await APIClient.shared.updateHealthProfile(
                heightCm: parseDouble(heightText, fallback: metrics.height_cm),
                weightKg: parseDouble(weightText, fallback: metrics.weight_kg),
                age: Int(ageText.trimmingCharacters(in: .whitespaces)) ?? metrics.age,
                gender: gender,
                activityLevel: activityLevel,
                calorieDeficit: calorieDeficit,
                stepsGoal: Int(stepsGoalText.trimmingCharacters(in: .whitespaces)) ?? currentStepsGoal
            )
            await onSaved()
            dismiss()
        } catch {
            errorMsg = error.localizedDescription
        }
        isSaving = false
    }
}

// MARK: - Add Food Combo Sheet

struct AddFoodComboSheet: View {
    let onSaved: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String = ""
    @State private var gramsText: String = "300"
    @State private var kcalText: String = ""
    @State private var proteinText: String = ""
    @State private var fatText: String = ""
    @State private var carbsText: String = ""
    @State private var isSaving: Bool = false
    @State private var errorMsg: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Комбо-набор") {
                    TextField("Название (например, Завтрак: овсянка + яйца)", text: $name)
                    HStack {
                        Text("Общий вес (г)")
                        Spacer()
                        TextField("300", text: $gramsText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                            .frame(width: 90)
                    }
                    HStack {
                        Text("Калории (ккал)")
                        Spacer()
                        TextField("500", text: $kcalText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                            .frame(width: 90)
                    }
                    HStack {
                        Text("Белки (г)")
                        Spacer()
                        TextField("30", text: $proteinText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                            .frame(width: 90)
                    }
                    HStack {
                        Text("Жиры (г)")
                        Spacer()
                        TextField("15", text: $fatText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                            .frame(width: 90)
                    }
                    HStack {
                        Text("Углеводы (г)")
                        Spacer()
                        TextField("55", text: $carbsText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                            .frame(width: 90)
                    }
                }

                if let errorMsg {
                    Section {
                        Text(errorMsg).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Новое комбо")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "…" : "Сохранить") {
                        Task { await save() }
                    }
                    .disabled(isSaving || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func parseDouble(_ s: String) -> Double {
        Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) ?? 0
    }

    private func save() async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSaving = true
        errorMsg = nil
        do {
            try await APIClient.shared.addFoodCombo(
                name: trimmed,
                totalGrams: max(1, parseDouble(gramsText)),
                totalKcal: max(0, parseDouble(kcalText)),
                totalProtein: max(0, parseDouble(proteinText)),
                totalFat: max(0, parseDouble(fatText)),
                totalCarbs: max(0, parseDouble(carbsText))
            )
            await onSaved()
            dismiss()
        } catch {
            errorMsg = error.localizedDescription
        }
        isSaving = false
    }
}

// MARK: - Edit Food Diary Entry Sheet

struct EditFoodEntrySheet: View {
    let entry: FoodDiaryEntry
    let onSaved: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var gramsText: String
    @State private var kcalText: String
    @State private var proteinText: String
    @State private var fatText: String
    @State private var carbsText: String
    @State private var isSaving: Bool = false
    @State private var errorMsg: String?

    init(entry: FoodDiaryEntry, onSaved: @escaping () async -> Void) {
        self.entry = entry
        self.onSaved = onSaved
        _name = State(initialValue: entry.food_name)
        _gramsText = State(initialValue: String(format: "%.0f", entry.grams))
        _kcalText = State(initialValue: String(format: "%.0f", entry.kcal))
        _proteinText = State(initialValue: String(format: "%.1f", entry.protein))
        _fatText = State(initialValue: String(format: "%.1f", entry.fat))
        _carbsText = State(initialValue: String(format: "%.1f", entry.carbs))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Запись в дневнике") {
                    TextField("Название", text: $name)
                    HStack {
                        Text("Граммы")
                        Spacer()
                        TextField("100", text: $gramsText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                            .frame(width: 90)
                    }
                    HStack {
                        Text("Ккал")
                        Spacer()
                        TextField("0", text: $kcalText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                            .frame(width: 90)
                    }
                    HStack {
                        Text("Белки (г)")
                        Spacer()
                        TextField("0", text: $proteinText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                            .frame(width: 90)
                    }
                    HStack {
                        Text("Жиры (г)")
                        Spacer()
                        TextField("0", text: $fatText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                            .frame(width: 90)
                    }
                    HStack {
                        Text("Углеводы (г)")
                        Spacer()
                        TextField("0", text: $carbsText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                            .frame(width: 90)
                    }
                }

                if let errorMsg {
                    Section {
                        Text(errorMsg).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Редактировать блюдо")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "…" : "Сохранить") {
                        Task { await save() }
                    }
                    .disabled(isSaving || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func parseDouble(_ s: String) -> Double {
        Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) ?? 0
    }

    private func save() async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSaving = true
        errorMsg = nil
        do {
            try await APIClient.shared.editFood(
                id: entry.id,
                foodName: trimmed,
                grams: max(1, parseDouble(gramsText)),
                kcal: max(0, parseDouble(kcalText)),
                protein: max(0, parseDouble(proteinText)),
                fat: max(0, parseDouble(fatText)),
                carbs: max(0, parseDouble(carbsText))
            )
            await onSaved()
            dismiss()
        } catch {
            errorMsg = error.localizedDescription
        }
        isSaving = false
    }
}
