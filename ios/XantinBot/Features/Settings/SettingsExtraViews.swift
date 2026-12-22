import SwiftUI
import UIKit

// MARK: - Profile, Study & Salary Settings

struct ProfileSettingsView: View {
    let settings: UserSettings
    let onSaved: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var universityName: String
    @State private var workplaceName: String
    @State private var hourlyRateText: String
    @State private var baseSalaryText: String
    @State private var nightCoeffText: String
    @State private var fixedBonusText: String
    @State private var hoursNormText: String
    @State private var ndflEnabled: Bool
    @State private var advanceDay: Int
    @State private var salaryDay: Int
    @State private var savingsPercentText: String
    @State private var stepsGoalText: String
    @State private var caloriesGoalText: String
    @State private var isSaving: Bool = false
    @State private var statusMsg: String?
    @State private var errorMsg: String?

    init(settings: UserSettings, onSaved: @escaping () async -> Void) {
        self.settings = settings
        self.onSaved = onSaved
        _universityName = State(initialValue: settings.university_name ?? "")
        _workplaceName = State(initialValue: settings.workplace_name ?? "")
        _hourlyRateText = State(initialValue: String(format: "%.2f", settings.hourly_rate ?? 334.25))
        _baseSalaryText = State(initialValue: String(format: "%.0f", settings.base_salary ?? 0))
        _nightCoeffText = State(initialValue: String(format: "%.2f", settings.night_coeff ?? 1.0))
        _fixedBonusText = State(initialValue: String(format: "%.0f", settings.fixed_bonus ?? 0))
        _hoursNormText = State(initialValue: String(format: "%.0f", settings.monthly_hours_norm ?? 160))
        _ndflEnabled = State(initialValue: (settings.ndfl_enabled ?? 1) != 0)
        _advanceDay = State(initialValue: max(1, min(31, settings.advance_day ?? 25)))
        _salaryDay = State(initialValue: max(1, min(31, settings.salary_day ?? 10)))
        _savingsPercentText = State(initialValue: String(format: "%.0f", settings.savings_percent ?? 20))
        _stepsGoalText = State(initialValue: "\(settings.steps_goal ?? 12500)")
        _caloriesGoalText = State(initialValue: "\(settings.calories_goal ?? 2200)")
    }

    var body: some View {
        Form {
            Section("Учёба и работа") {
                TextField("Университет", text: $universityName)
                TextField("Место работы", text: $workplaceName)
            }

            Section("Зарплата и смены") {
                labeledField("Ставка в час (₽)", text: $hourlyRateText, keyboard: .decimalPad)
                labeledField("Оклад (₽)", text: $baseSalaryText, keyboard: .decimalPad)
                labeledField("Ночной коэфф.", text: $nightCoeffText, keyboard: .decimalPad)
                labeledField("Фикс. премия (₽)", text: $fixedBonusText, keyboard: .decimalPad)
                labeledField("Норма часов/мес", text: $hoursNormText, keyboard: .decimalPad)
                Toggle("Вычитать НДФЛ 13%", isOn: $ndflEnabled)
                Stepper("День аванса: \(advanceDay)-е число", value: $advanceDay, in: 1...31)
                Stepper("День зарплаты: \(salaryDay)-е число", value: $salaryDay, in: 1...31)
                labeledField("Откладывать с ЗП (%)", text: $savingsPercentText, keyboard: .decimalPad)
            }

            Section("Цели здоровья") {
                labeledField("Цель шагов/день", text: $stepsGoalText, keyboard: .numberPad)
                labeledField("Цель калорий/день", text: $caloriesGoalText, keyboard: .numberPad)
            }

            if let statusMsg {
                Section {
                    Text(statusMsg).font(.footnote).foregroundStyle(.green)
                }
            }
            if let errorMsg {
                Section {
                    Text(errorMsg).font(.footnote).foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("Профиль и ЗП")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(isSaving ? "…" : "Сохранить") {
                    Task { await save() }
                }
                .disabled(isSaving)
            }
        }
    }

    @ViewBuilder
    private func labeledField(_ title: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("", text: text)
                .multilineTextAlignment(.trailing)
                .keyboardType(keyboard)
                .frame(width: 110)
        }
    }

    private func parseDouble(_ s: String) -> Double? {
        Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
    }

    private func save() async {
        isSaving = true
        statusMsg = nil
        errorMsg = nil
        var fields: [String: Any] = [
            "university_name": universityName.trimmingCharacters(in: .whitespacesAndNewlines),
            "workplace_name": workplaceName.trimmingCharacters(in: .whitespacesAndNewlines),
            "ndfl_enabled": ndflEnabled,
            "advance_day": advanceDay,
            "salary_day": salaryDay,
        ]
        if let v = parseDouble(hourlyRateText) { fields["hourly_rate"] = v }
        if let v = parseDouble(baseSalaryText) { fields["base_salary"] = v }
        if let v = parseDouble(nightCoeffText) { fields["night_coeff"] = v }
        if let v = parseDouble(fixedBonusText) { fields["fixed_bonus"] = v }
        if let v = parseDouble(hoursNormText) { fields["monthly_hours_norm"] = v }
        if let v = parseDouble(savingsPercentText) { fields["savings_percent"] = v }
        if let v = Int(stepsGoalText.trimmingCharacters(in: .whitespaces)) { fields["steps_goal"] = v }
        if let v = Int(caloriesGoalText.trimmingCharacters(in: .whitespaces)) { fields["calories_goal"] = v }

        do {
            try await APIClient.shared.updateSettings(fields)
            await onSaved()
            statusMsg = "Настройки сохранены"
        } catch {
            errorMsg = error.localizedDescription
        }
        isSaving = false
    }
}

// MARK: - Account Credentials (Login / Password / Name)

struct AccountCredentialsView: View {
    let user: SettingsUserInfo?
    let onSaved: () async -> Void

    @State private var fullName: String
    @State private var login: String
    @State private var newPassword: String = ""
    @State private var confirmPassword: String = ""
    @State private var isSaving: Bool = false
    @State private var statusMsg: String?
    @State private var errorMsg: String?

    init(user: SettingsUserInfo?, onSaved: @escaping () async -> Void) {
        self.user = user
        self.onSaved = onSaved
        _fullName = State(initialValue: user?.full_name ?? "")
        _login = State(initialValue: user?.login ?? "")
    }

    var body: some View {
        Form {
            Section("Учётная запись") {
                TextField("Имя", text: $fullName)
                TextField("Логин (латиница, от 3 символов)", text: $login)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Section("Смена пароля / PIN") {
                SecureField("Новый пароль (от 4 символов)", text: $newPassword)
                SecureField("Повторите пароль", text: $confirmPassword)
            }

            if let statusMsg {
                Section {
                    Text(statusMsg).font(.footnote).foregroundStyle(.green)
                }
            }
            if let errorMsg {
                Section {
                    Text(errorMsg).font(.footnote).foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("Логин и пароль")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(isSaving ? "…" : "Сохранить") {
                    Task { await save() }
                }
                .disabled(isSaving)
            }
        }
    }

    private func save() async {
        statusMsg = nil
        errorMsg = nil
        if !newPassword.isEmpty && newPassword != confirmPassword {
            errorMsg = "Пароли не совпадают"
            return
        }
        isSaving = true
        do {
            try await APIClient.shared.updateCredentials(
                login: login.trimmingCharacters(in: .whitespacesAndNewlines),
                password: newPassword.isEmpty ? nil : newPassword,
                fullName: fullName.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            newPassword = ""
            confirmPassword = ""
            await onSaved()
            statusMsg = "Данные аккаунта обновлены"
        } catch {
            errorMsg = error.localizedDescription
        }
        isSaving = false
    }
}

// MARK: - Admin Panel (Users & Invites)

struct AdminPanelView: View {
    @State private var data: AdminUsersResponse?
    @State private var isLoading: Bool = true
    @State private var errorMsg: String?
    @State private var statusMsg: String?
    @State private var inviteNote: String = ""
    @State private var inviteDays: Int = 7
    @State private var userPendingDelete: AdminUserItem?

    var body: some View {
        List {
            if let errorMsg {
                Section {
                    Text(errorMsg).font(.footnote).foregroundStyle(.red)
                }
            }
            if let statusMsg {
                Section {
                    Text(statusMsg).font(.footnote).foregroundStyle(.blue)
                }
            }

            Section("Создать инвайт") {
                TextField("Заметка (для кого)", text: $inviteNote)
                Stepper("Срок: \(inviteDays) дн.", value: $inviteDays, in: 1...90)
                Button {
                    Task { await createInvite() }
                } label: {
                    Label("Создать приглашение", systemImage: "link.badge.plus")
                }
            }

            if let data {
                Section("Пользователи (\(data.users.count))") {
                    ForEach(data.users) { u in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(u.full_name.isEmpty ? (u.login.isEmpty ? "ID \(u.user_id)" : u.login) : u.full_name)
                                        .font(.subheadline.weight(.semibold))
                                    if u.is_admin {
                                        Text("Админ")
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.blue.opacity(0.15), in: Capsule())
                                    }
                                    if u.is_banned {
                                        Text("Бан")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.red)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.red.opacity(0.15), in: Capsule())
                                    }
                                }
                                if !u.login.isEmpty {
                                    Text("@\(u.login) · ID \(u.user_id)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                        }
                        .swipeActions(edge: .trailing) {
                            if !u.is_admin {
                                Button(role: .destructive) {
                                    userPendingDelete = u
                                } label: {
                                    Label("Удалить", systemImage: "trash")
                                }
                                Button {
                                    Task {
                                        try? await APIClient.shared.toggleAdminBan(userId: u.user_id)
                                        await load()
                                    }
                                } label: {
                                    Label(u.is_banned ? "Разбанить" : "Бан", systemImage: u.is_banned ? "checkmark.shield" : "hand.raised.fill")
                                }
                                .tint(u.is_banned ? .green : .orange)
                            }
                        }
                    }
                }

                Section("Инвайты (\(data.invites.count))") {
                    if data.invites.isEmpty {
                        Text("Приглашений нет").foregroundStyle(.secondary)
                    } else {
                        ForEach(data.invites) { inv in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(inv.note?.isEmpty == false ? inv.note! : inv.code)
                                        .font(.subheadline.weight(.medium))
                                    if let usedLogin = inv.used_by_login, !usedLogin.isEmpty {
                                        Text("Использован: \(usedLogin)")
                                            .font(.caption)
                                            .foregroundStyle(.green)
                                    } else {
                                        Text("Код: \(inv.code)")
                                            .font(.caption.monospaced())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if let url = inv.url, !url.isEmpty, inv.used_by == nil {
                                    Button {
                                        UIPasteboard.general.string = url
                                        statusMsg = "Ссылка скопирована"
                                    } label: {
                                        Image(systemName: "doc.on.doc")
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    Task {
                                        try? await APIClient.shared.deleteAdminInvite(code: inv.code)
                                        await load()
                                    }
                                } label: {
                                    Label("Удалить", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            } else if isLoading {
                Section {
                    ProgressView("Загрузка…").frame(maxWidth: .infinity)
                }
            }
        }
        .navigationTitle("Админ-панель")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
        .confirmationDialog(
            "Удалить пользователя?",
            isPresented: Binding(
                get: { userPendingDelete != nil },
                set: { if !$0 { userPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Удалить навсегда", role: .destructive) {
                if let u = userPendingDelete {
                    Task {
                        try? await APIClient.shared.deleteAdminUser(userId: u.user_id)
                        userPendingDelete = nil
                        await load()
                    }
                }
            }
            Button("Отмена", role: .cancel) { userPendingDelete = nil }
        }
    }

    private func load() async {
        isLoading = true
        errorMsg = nil
        do {
            data = try await APIClient.shared.fetchAdminUsers()
        } catch {
            errorMsg = error.localizedDescription
        }
        isLoading = false
    }

    private func createInvite() async {
        do {
            let res = try await APIClient.shared.createAdminInvite(
                note: inviteNote.trimmingCharacters(in: .whitespacesAndNewlines),
                expiresDays: inviteDays
            )
            if let url = res.invite?.url, !url.isEmpty {
                UIPasteboard.general.string = url
                statusMsg = "Инвайт создан и скопирован в буфер"
            } else {
                statusMsg = "Инвайт создан"
            }
            inviteNote = ""
            await load()
        } catch {
            errorMsg = error.localizedDescription
        }
    }
}

// MARK: - Native Share Sheet for Exported Files

struct ExportShareSheet: UIViewControllerRepresentable {
    let fileURL: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
