import SwiftUI

struct StudyView: View {
    @Environment(AppState.self) private var appState
    @State private var study: StudyResponse? = SharedCache.load(StudyResponse.self, forKey: "study")
    @State private var selectedSection: Int = 0 // 0 = Предметы, 1 = Расписание, 2 = Пропуски
    @State private var weekParityFilter: String = "odd" // odd (A) / even (B)
    @State private var skipReasonFilter: String = "all" // all / excused / truancy / work
    @State private var skipSubjectFilter: String = "Все"

    // Sheets
    @State private var showAddTaskSheet: Bool = false
    @State private var preselectedSubjectForTask: AttendanceSubject?
    @State private var showAddSkipSheet: Bool = false
    @State private var preselectedSubjectForSkip: String = ""
    @State private var editingBRSSubject: AttendanceSubject?
    @State private var editingNoteSubject: AttendanceSubject?
    @State private var showAddClassSheet: Bool = false
    @State private var editingClassItem: ClassItem?
    @State private var showSemesterSheet: Bool = false
    @State private var skipPendingDelete: ClassSkip?

    var body: some View {
        NavigationStack {
            List {
                // Overall Attendance Summary Card
                if let s = study {
                    Section {
                        overallAttendanceCard(s)
                            .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                    }

                    // Upcoming Deadlines on top of subjects
                    let openTasks = s.tasks.filter { !$0.isDoneBool }
                    if !openTasks.isEmpty {
                        Section("Ближайшие дедлайны (\(openTasks.count))") {
                            ForEach(openTasks.prefix(6)) { task in
                                HStack {
                                    Button {
                                        Task { await toggleTask(task.id) }
                                    } label: {
                                        Image(systemName: task.isDoneBool ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(task.isDoneBool ? Color.green : Color.secondary)
                                    }
                                    .buttonStyle(.plain)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(task.title)
                                            .font(.subheadline.weight(.medium))
                                        if let subj = task.subject_name, !subj.isEmpty {
                                            Text(subj)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    if let due = task.due_date, !due.isEmpty {
                                        Text(Formatters.shortRuDate(due))
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.orange)
                                            .monospacedDigit()
                                    }
                                }
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        Task { await deleteTask(task.id) }
                                    } label: {
                                        Label("Удалить", systemImage: "trash")
                                    }
                                }
                                .swipeActions(edge: .leading) {
                                    Button {
                                        Task { await toggleTask(task.id) }
                                    } label: {
                                        Label("Готово", systemImage: "checkmark")
                                    }
                                    .tint(.green)
                                }
                            }
                        }
                    }

                    Section {
                        Picker("Раздел", selection: $selectedSection) {
                            Text("Предметы").tag(0)
                            Text("Расписание").tag(1)
                            Text("Пропуски").tag(2)
                        }
                        .pickerStyle(.segmented)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }

                    if selectedSection == 0 {
                        subjectsSection(s)
                    } else if selectedSection == 1 {
                        scheduleSection(s)
                    } else {
                        skipsSection(s)
                    }
                } else {
                    Section {
                        ProgressView("Загрузка данных учёбы…")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Учёба")
            .navigationBarTitleDisplayMode(.large)
            .refreshable {
                await loadStudy()
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            preselectedSubjectForTask = nil
                            showAddTaskSheet = true
                        } label: {
                            Label("Добавить задачу", systemImage: "checklist")
                        }
                        Button {
                            preselectedSubjectForSkip = ""
                            showAddSkipSheet = true
                        } label: {
                            Label("Добавить пропуск", systemImage: "calendar.badge.minus")
                        }
                        Divider()
                        Button {
                            showAddClassSheet = true
                        } label: {
                            Label("Добавить пару", systemImage: "calendar.badge.plus")
                        }
                        Button {
                            showSemesterSheet = true
                        } label: {
                            Label("Даты семестра", systemImage: "calendar")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .task {
                await loadStudy()
            }
            .sheet(isPresented: $showAddTaskSheet) {
                AddStudyTaskSheet(
                    subjectKey: preselectedSubjectForTask?.key ?? "",
                    subjectName: preselectedSubjectForTask?.name ?? ""
                ) {
                    await loadStudy()
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showAddSkipSheet) {
                QuickSkipSheet(
                    defaultDate: Formatters.todayISO(),
                    subjects: study?.attendance.subjects.map(\.name) ?? [],
                    preselectedSubject: preselectedSubjectForSkip
                ) {
                    await loadStudy()
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .sheet(item: $editingBRSSubject) { subj in
                EditBRSSheet(
                    subject: subj,
                    existing: study?.brs_scores?[subj.key]
                ) {
                    await loadStudy()
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .sheet(item: $editingNoteSubject) { subj in
                SubjectNoteSheet(subject: subj) {
                    await loadStudy()
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showAddClassSheet) {
                ClassEditorSheet(existing: nil) {
                    await loadStudy()
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .sheet(item: $editingClassItem) { cls in
                ClassEditorSheet(existing: cls) {
                    await loadStudy()
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showSemesterSheet) {
                SemesterDatesSheet(
                    initialStart: study?.settings?.semester_start_date ?? study?.attendance.semester_start,
                    initialEnd: study?.settings?.semester_end_date ?? study?.attendance.semester_end
                ) {
                    await loadStudy()
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .confirmationDialog(
                "Удалить пропуск?",
                isPresented: Binding(
                    get: { skipPendingDelete != nil },
                    set: { if !$0 { skipPendingDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Удалить", role: .destructive) {
                    if let skip = skipPendingDelete {
                        Task { await deleteSkip(skip.id) }
                    }
                }
                Button("Отмена", role: .cancel) { skipPendingDelete = nil }
            }
        }
    }

    // MARK: - Overall Card

    @ViewBuilder
    private func overallAttendanceCard(_ s: StudyResponse) -> some View {
        let ov = s.attendance.overall
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Общая посещаемость")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(String(format: "%.1f%%", ov.percent))
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(riskColor(ov.percent))
                    .monospacedDigit()
                Text("Посещено \(ov.attended) из \(ov.effective) · Уваж: \(ov.excused) · Прогул: \(ov.truancy)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text("Неделя \(s.week.number)")
                    .font(.caption.weight(.semibold))
                Text(s.week.code == "odd" ? "Нечётная (A)" : "Чётная (B)")
                    .font(.caption2)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.blue.opacity(0.14), in: Capsule())
            }
        }
    }

    // MARK: - Subjects (DisclosureGroup)

    @ViewBuilder
    private func subjectsSection(_ s: StudyResponse) -> some View {
        Section("Предметы (\(s.attendance.subjects.count))") {
            ForEach(s.attendance.subjects) { subj in
                let brs = s.brs_scores?[subj.key]
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 10) {
                        // Explicit skip margin text
                        HStack(spacing: 6) {
                            Image(systemName: subj.can_skip_80 > 0 ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(riskColor(subj.percent))
                            Text(
                                subj.can_skip_80 > 0
                                    ? "Можно пропустить ещё \(subj.can_skip_80) пар до 80%"
                                    : "Запас до 80% исчерпан (до 60%: \(subj.can_skip_60))"
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(riskColor(subj.percent))
                        }

                        // Subtypes breakdown
                        if let subtypes = subj.subtypes, !subtypes.isEmpty {
                            ForEach(subtypes) { sub in
                                HStack {
                                    Text(sub.class_type)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text("\(sub.attended)/\(sub.effective) (\(String(format: "%.0f%%", sub.percent)))")
                                        .font(.caption.weight(.medium))
                                        .monospacedDigit()
                                }
                            }
                        }

                        // BRS tracker
                        HStack {
                            Label("БРС", systemImage: "chart.bar.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            let cur = brs?.current_points ?? 0
                            let tgt = brs?.target_points ?? 60
                            Text("\(Int(cur)) / \(Int(tgt)) б. (посещ. +\(subj.points))")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                            Button("Изм.") {
                                editingBRSSubject = subj
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }

                        if let note = subj.note, !note.isEmpty {
                            Text(note)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                        }

                        // Quick actions
                        HStack(spacing: 8) {
                            Button {
                                preselectedSubjectForTask = subj
                                showAddTaskSheet = true
                            } label: {
                                Label("Задача", systemImage: "plus.circle")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button {
                                preselectedSubjectForSkip = subj.name
                                showAddSkipSheet = true
                            } label: {
                                Label("Пропуск", systemImage: "calendar.badge.minus")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .tint(.orange)
                            .controlSize(.small)

                            Button {
                                editingNoteSubject = subj
                            } label: {
                                Label("Заметка", systemImage: "note.text")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .tint(.purple)
                            .controlSize(.small)
                        }
                    }
                    .padding(.vertical, 6)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(subj.name)
                                .font(.subheadline.weight(.semibold))
                            Text("Можно пропустить: \(subj.can_skip_80) до 80%")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(String(format: "%.1f%%", subj.percent))
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(riskColor(subj.percent))
                            .monospacedDigit()
                    }
                }
            }
        }
    }

    // MARK: - Schedule (ВОЕНМЕХ A/B)

    @ViewBuilder
    private func scheduleSection(_ s: StudyResponse) -> some View {
        Section {
            Picker("Неделя", selection: $weekParityFilter) {
                Text("Нечётная (A)").tag("odd")
                Text("Чётная (B)").tag("even")
            }
            .pickerStyle(.segmented)

            Button {
                showAddClassSheet = true
            } label: {
                Label("Добавить пару в расписание", systemImage: "plus.circle.fill")
                    .font(.subheadline.weight(.medium))
            }
        }

        ForEach(0..<6, id: \.self) { dayIdx in
            let dayClasses = s.classes.filter {
                $0.day_of_week == dayIdx && ($0.week_type == "both" || $0.week_type == weekParityFilter)
            }.sorted { $0.start_time < $1.start_time }

            if !dayClasses.isEmpty {
                Section(Formatters.weekdayNamesRu[dayIdx]) {
                    ForEach(dayClasses) { cls in
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cls.start_time)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.blue)
                                Text(cls.end_time)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .monospacedDigit()
                            .frame(width: 44, alignment: .leading)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(cls.subject)
                                    .font(.subheadline.weight(.medium))
                                Text("\(cls.class_type ?? "Занятие")\(cls.room?.isEmpty == false ? " · \(cls.room!)" : "")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            editingClassItem = cls
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                Task {
                                    try? await APIClient.shared.deleteClass(id: cls.id)
                                    await loadStudy()
                                }
                            } label: {
                                Label("Удалить", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Skips (with filters & planned separation)

    @ViewBuilder
    private func skipsSection(_ s: StudyResponse) -> some View {
        let subjectsList = ["Все"] + Array(Set(s.skips.map(\.subject))).sorted()
        let todayISO = s.today

        let filtered = s.skips.filter { skip in
            let matchSubj = skipSubjectFilter == "Все" || skip.subject == skipSubjectFilter
            let isWork = (skip.note ?? "").lowercased().contains("смен") || (skip.note ?? "").lowercased().contains("работ")
            let matchReason: Bool
            switch skipReasonFilter {
            case "excused": matchReason = skip.reason == "excused"
            case "truancy": matchReason = skip.reason == "truancy"
            case "work": matchReason = isWork
            default: matchReason = true
            }
            return matchSubj && matchReason
        }

        let planned = filtered.filter { $0.skip_date > todayISO }
        let past = filtered.filter { $0.skip_date <= todayISO }

        Section("Фильтры") {
            Picker("Тип", selection: $skipReasonFilter) {
                Text("Все").tag("all")
                Text("Уваж").tag("excused")
                Text("Прогул").tag("truancy")
                Text("Работа").tag("work")
            }
            .pickerStyle(.segmented)

            Picker("Предмет", selection: $skipSubjectFilter) {
                ForEach(subjectsList, id: \.self) { Text($0).tag($0) }
            }
        }

        if !planned.isEmpty {
            Section("Запланированные (\(planned.count))") {
                ForEach(planned) { skipRow($0) }
            }
        }

        Section("Прошедшие (\(past.count))") {
            if past.isEmpty {
                Text("Пропусков не найдено").foregroundStyle(.secondary)
            } else {
                ForEach(past) { skipRow($0) }
            }
        }
    }

    @ViewBuilder
    private func skipRow(_ skip: ClassSkip) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(skip.subject)
                    .font(.subheadline.weight(.medium))
                HStack(spacing: 6) {
                    Text(Formatters.shortRuDate(skip.skip_date))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    if let note = skip.note, !note.isEmpty {
                        Text("· \(note)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            Spacer()
            Text(skip.reason == "excused" ? "Уваж" : "Прогул")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background((skip.reason == "excused" ? Color.blue : Color.red).opacity(0.15), in: Capsule())
                .foregroundStyle(skip.reason == "excused" ? .blue : .red)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                skipPendingDelete = skip
            } label: {
                Label("Удалить", systemImage: "trash")
            }
        }
    }

    // MARK: - Helpers & API

    private func riskColor(_ pct: Double) -> Color {
        if pct >= 80 { return .green }
        if pct >= 60 { return .orange }
        return .red
    }

    private func loadStudy() async {
        do {
            let res = try await APIClient.shared.fetchStudy()
            await MainActor.run {
                self.study = res
                self.weekParityFilter = res.week.code
            }
        } catch APIError.unauthorized {
            await MainActor.run { appState.handleUnauthorized() }
        } catch {}
    }

    private func toggleTask(_ id: Int) async {
        try? await APIClient.shared.toggleStudyTask(id: id)
        await loadStudy()
    }

    private func deleteTask(_ id: Int) async {
        try? await APIClient.shared.deleteStudyTask(id: id)
        await loadStudy()
    }

    private func deleteSkip(_ id: Int) async {
        try? await APIClient.shared.deleteSkip(id: id)
        skipPendingDelete = nil
        await loadStudy()
    }
}

// MARK: - Study Sheets

struct AddStudyTaskSheet: View {
    @Environment(\.dismiss) private var dismiss
    let subjectKey: String
    let subjectName: String
    let onSaved: () async -> Void

    @State private var title: String = ""
    @State private var customSubject: String
    @State private var classType: String = "Лабораторная"
    @State private var hasDueDate: Bool = true
    @State private var dueDate: Date = Calendar.current.date(byAdding: .day, value: 3, to: Date()) ?? Date()
    @State private var isSaving: Bool = false

    init(subjectKey: String, subjectName: String, onSaved: @escaping () async -> Void) {
        self.subjectKey = subjectKey
        self.subjectName = subjectName
        self.onSaved = onSaved
        _customSubject = State(initialValue: subjectName)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Задача / дедлайн") {
                    TextField("Название (напр. Лаба №4)", text: $title)
                    TextField("Предмет", text: $customSubject)
                    Picker("Тип", selection: $classType) {
                        Text("Лабораторная").tag("Лабораторная")
                        Text("Практика").tag("Практика")
                        Text("Курсовая").tag("Курсовая")
                        Text("Экзамен / Зачёт").tag("Экзамен")
                    }
                    Toggle("Указать дедлайн", isOn: $hasDueDate)
                    if hasDueDate {
                        DatePicker("Срок сдачи", selection: $dueDate, displayedComponents: .date)
                    }
                }
            }
            .navigationTitle("Новая задача")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Добавить") { Task { await save() } }
                        .disabled(isSaving || title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func save() async {
        isSaving = true
        try? await APIClient.shared.addStudyTask(
            subjectKey: subjectKey.isEmpty ? customSubject.lowercased() : subjectKey,
            subjectName: customSubject,
            classType: classType,
            title: title.trimmingCharacters(in: .whitespaces),
            dueDate: hasDueDate ? Formatters.isoDate(dueDate) : ""
        )
        await onSaved()
        await MainActor.run { dismiss() }
    }
}

struct EditBRSSheet: View {
    @Environment(\.dismiss) private var dismiss
    let subject: AttendanceSubject
    let existing: BRSScore?
    let onSaved: () async -> Void

    @State private var currentPoints: Double
    @State private var targetPoints: Double

    init(subject: AttendanceSubject, existing: BRSScore?, onSaved: @escaping () async -> Void) {
        self.subject = subject
        self.existing = existing
        self.onSaved = onSaved
        _currentPoints = State(initialValue: existing?.current_points ?? 0)
        _targetPoints = State(initialValue: existing?.target_points ?? 60)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(subject.name) {
                    Stepper("Текущие баллы: \(Int(currentPoints))", value: $currentPoints, in: 0...100, step: 1)
                        .monospacedDigit()
                    Stepper("Цель: \(Int(targetPoints))", value: $targetPoints, in: 20...100, step: 5)
                        .monospacedDigit()
                }
            }
            .navigationTitle("Баллы БРС")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        Task {
                            try? await APIClient.shared.updateBRS(
                                subjectKey: subject.key,
                                currentPoints: currentPoints,
                                targetPoints: targetPoints
                            )
                            await onSaved()
                            await MainActor.run { dismiss() }
                        }
                    }
                }
            }
        }
    }
}
