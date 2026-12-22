import SwiftUI

// MARK: - Add / Edit Class Sheet

struct ClassEditorSheet: View {
    let existing: ClassItem?
    let onSaved: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var dayOfWeek: Int
    @State private var weekType: String
    @State private var startTime: String
    @State private var endTime: String
    @State private var subject: String
    @State private var classType: String
    @State private var room: String
    @State private var isSaving: Bool = false
    @State private var errorMsg: String?

    private let classTypes = ["Лекция", "Практика", "Лабораторная", "Семинар", "Физкультура", "Зачёт/Экзамен"]

    init(existing: ClassItem? = nil, onSaved: @escaping () async -> Void) {
        self.existing = existing
        self.onSaved = onSaved
        _dayOfWeek = State(initialValue: existing?.day_of_week ?? 0)
        _weekType = State(initialValue: existing?.week_type ?? "both")
        _startTime = State(initialValue: existing?.start_time ?? "09:00")
        _endTime = State(initialValue: existing?.end_time ?? "10:30")
        _subject = State(initialValue: existing?.subject ?? "")
        _classType = State(initialValue: existing?.class_type ?? "Лекция")
        _room = State(initialValue: existing?.room ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Занятие") {
                    TextField("Предмет", text: $subject)
                    Picker("Тип занятия", selection: $classType) {
                        ForEach(classTypes, id: \.self) { Text($0).tag($0) }
                    }
                    TextField("Аудитория (например, 432*)", text: $room)
                }

                Section("Время и неделя") {
                    Picker("День недели", selection: $dayOfWeek) {
                        ForEach(0..<Formatters.weekdayNamesRu.count, id: \.self) { idx in
                            Text(Formatters.weekdayNamesRu[idx]).tag(idx)
                        }
                    }

                    Picker("Неделя", selection: $weekType) {
                        Text("Каждая").tag("both")
                        Text("Нечётная (A)").tag("odd")
                        Text("Чётная (B)").tag("even")
                    }
                    .pickerStyle(.segmented)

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
                        TextField("10:30", text: $endTime)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numbersAndPunctuation)
                            .frame(width: 80)
                    }
                }

                if let existing {
                    Section {
                        Button("Удалить пару", role: .destructive) {
                            Task {
                                isSaving = true
                                try? await APIClient.shared.deleteClass(id: existing.id)
                                await onSaved()
                                dismiss()
                            }
                        }
                    }
                }

                if let errorMsg {
                    Section {
                        Text(errorMsg).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(existing == nil ? "Новая пара" : "Редактировать пару")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "…" : "Сохранить") {
                        Task { await save() }
                    }
                    .disabled(isSaving || subject.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func save() async {
        let trimmedSubject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSubject.isEmpty else { return }
        isSaving = true
        errorMsg = nil
        do {
            if let existing {
                try await APIClient.shared.editClass(
                    id: existing.id,
                    dayOfWeek: dayOfWeek,
                    weekType: weekType,
                    startTime: startTime.trimmingCharacters(in: .whitespaces),
                    endTime: endTime.trimmingCharacters(in: .whitespaces),
                    subject: trimmedSubject,
                    classType: classType,
                    room: room.trimmingCharacters(in: .whitespaces)
                )
            } else {
                try await APIClient.shared.addClass(
                    dayOfWeek: dayOfWeek,
                    weekType: weekType,
                    startTime: startTime.trimmingCharacters(in: .whitespaces),
                    endTime: endTime.trimmingCharacters(in: .whitespaces),
                    subject: trimmedSubject,
                    classType: classType,
                    room: room.trimmingCharacters(in: .whitespaces)
                )
            }
            await onSaved()
            dismiss()
        } catch {
            errorMsg = error.localizedDescription
        }
        isSaving = false
    }
}

// MARK: - Semester Dates Sheet

struct SemesterDatesSheet: View {
    let initialStart: String?
    let initialEnd: String?
    let onSaved: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var isSaving: Bool = false
    @State private var errorMsg: String?

    init(initialStart: String?, initialEnd: String?, onSaved: @escaping () async -> Void) {
        self.initialStart = initialStart
        self.initialEnd = initialEnd
        self.onSaved = onSaved
        let parsedStart = initialStart.flatMap { Formatters.parseISODate($0) } ?? Date()
        let parsedEnd = initialEnd.flatMap { Formatters.parseISODate($0) }
            ?? Calendar.current.date(byAdding: .month, value: 4, to: parsedStart)
            ?? Date()
        _startDate = State(initialValue: parsedStart)
        _endDate = State(initialValue: parsedEnd)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Границы семестра") {
                    DatePicker("Начало семестра", selection: $startDate, displayedComponents: .date)
                    DatePicker("Конец семестра", selection: $endDate, displayedComponents: .date)
                }

                Section {
                    Text("От даты начала семестра автоматически считаются чётная/нечётная недели (A/B) и прогноз посещаемости.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if let errorMsg {
                    Section {
                        Text(errorMsg).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Даты семестра")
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

    private func save() async {
        isSaving = true
        errorMsg = nil
        do {
            try await APIClient.shared.updateSemester(
                startDate: Formatters.isoDate(startDate),
                endDate: Formatters.isoDate(endDate)
            )
            await onSaved()
            dismiss()
        } catch {
            errorMsg = error.localizedDescription
        }
        isSaving = false
    }
}

// MARK: - Subject Note Sheet

struct SubjectNoteSheet: View {
    let subject: AttendanceSubject
    let onSaved: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var noteText: String
    @State private var isSaving: Bool = false
    @State private var errorMsg: String?

    init(subject: AttendanceSubject, onSaved: @escaping () async -> Void) {
        self.subject = subject
        self.onSaved = onSaved
        _noteText = State(initialValue: subject.note ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(subject.name) {
                    TextEditor(text: $noteText)
                        .frame(minHeight: 140)
                }

                if let errorMsg {
                    Section {
                        Text(errorMsg).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Заметка к предмету")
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

    private func save() async {
        isSaving = true
        errorMsg = nil
        do {
            try await APIClient.shared.saveSubjectNote(
                subjectKey: subject.key,
                classType: "",
                note: noteText.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            await onSaved()
            dismiss()
        } catch {
            errorMsg = error.localizedDescription
        }
        isSaving = false
    }
}
