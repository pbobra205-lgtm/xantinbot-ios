import Foundation

// MARK: - Shared / Common

struct WeekInfo: Codable, Hashable {
    let code: String
    let label: String
    let number: Int
}

struct WeatherInfo: Codable, Hashable {
    let city: String?
    let icon: String?
    let desc: String?
    let temp: Int?
    let feels_like: Int?
    let wind_kmh: Int?
    let hint: String?
}

struct SalaryForecast: Codable, Hashable {
    let next_payday: String?
    let payday_label: String?
    let days_left: Int?
    let loans_until_payday: Double?
    let loans_count: Int?
    let card_balance: Double?
    let has_snapshot: Bool?
    let free_amount: Double?
    let per_day: Double?
}

struct UserSettings: Codable, Hashable {
    let semester_start_date: String?
    let semester_end_date: String?
    let hourly_rate: Double?
    let base_salary: Double?
    let savings_percent: Double?
    let steps_goal: Int?
    let calories_goal: Int?
    let workplace_name: String?
    let university_name: String?
    let advance_day: Int?
    let salary_day: Int?
    let ndfl_enabled: Int?
    let night_coeff: Double?
    let fixed_bonus: Double?
    let monthly_hours_norm: Double?
    let height_cm: Double?
    let weight_kg: Double?
    let age: Int?
    let gender: String?
    let activity_level: Double?
    let calorie_deficit: Int?
    let voice_token_active: Bool?
    let voice_token_prefix: String?
    let ym_connected: Bool?
    let fns_connected: Bool?
}

struct ClassItem: Codable, Identifiable, Hashable {
    let id: Int
    let day_of_week: Int
    let week_type: String
    let start_time: String
    let end_time: String
    let subject: String
    let class_type: String?
    let room: String?
}

struct StudyTask: Codable, Identifiable, Hashable {
    let id: Int
    let subject_key: String?
    let subject_name: String?
    let class_type: String?
    let title: String
    let due_date: String?
    let is_done: Int?

    var isDoneBool: Bool { (is_done ?? 0) != 0 }
}

struct WorkShift: Codable, Identifiable, Hashable {
    let id: Int
    let shift_date: String
    let shift_type: String?
    let start_time: String
    let end_time: String
    let hours: Double
    let hourly_rate: Double?
    let earnings: Double
    let note: String?
}

struct SideGig: Codable, Identifiable, Hashable {
    let id: Int
    let gig_date: String
    let platform: String
    let start_time: String?
    let end_time: String?
    let amount: Double
    let note: String?
}

struct EventItem: Codable, Identifiable, Hashable {
    let id: Int
    let title: String
    let event_dt: String
    let description: String?
}

struct SkipStats: Codable, Hashable {
    let excused: Int?
    let truancy: Int?
    let total: Int?
}

struct MonthSummary: Codable, Hashable {
    let hospital_hours: Double?
    let hospital_earnings: Double?
    let gigs_earnings: Double?
    let payouts_actual: Double?
}

struct AccountSnapshot: Codable, Identifiable, Hashable {
    let id: Int?
    let snapshot_date: String?
    let card_balance: Double
    let savings_balance: Double
    let note: String?
}

struct FinancialGoal: Codable, Identifiable, Hashable {
    let id: Int
    let title: String
    let target_amount: Double
    let current_amount: Double
    let is_completed: Int?

    var progress: Double {
        guard target_amount > 0 else { return 0 }
        return min(1.0, max(0.0, current_amount / target_amount))
    }
}

struct LoanPayment: Codable, Identifiable, Hashable {
    let id: Int
    let loan_name: String
    let loan_title: String?
    let due_date: String
    let amount: Double
    let interest_rate: Double?
    let is_paid: Int?
}

struct SavingsAccount: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let bank: String?
    let balance: Double
    let interest_rate: Double
    let payout_day: Int?
    let capitalize: Int?
    let daily_profit: Double?
    let monthly_profit: Double?
    let yearly_profit: Double?

    var isCapitalized: Bool { (capitalize ?? 1) != 0 }
}

struct DebtItem: Codable, Identifiable, Hashable {
    let id: Int
    let debtor_name: String
    let debtor_username: String?
    let amount: Double
    let issued_date: String?
    let due_date: String
    let note: String?
}

struct FoodTotals: Codable, Hashable {
    let kcal: Double?
    let protein: Double?
    let fat: Double?
    let carbs: Double?
}

struct DashboardHealth: Codable, Hashable {
    let steps: Int
    let water_ml: Int
    let activity_note: String?
    let sleep_start: String?
    let sleep_end: String?
    let sleep_hours: Double
    let sleep_is_manual: Int?
    let food: FoodTotals?
}

// MARK: - Dashboard

struct ShiftDutyAssignment: Codable, Identifiable, Hashable {
    let id: Int
    let person_name: String
    let ward_number: String?
    let points: Int?
}

struct ShiftDutyItem: Codable, Identifiable, Hashable {
    var id: String { key }
    let key: String
    let time: String?
    let label: String
    let done: Bool
    let max_people: Int?
    let assignments: [ShiftDutyAssignment]?
}

struct ShiftDutyGroup: Codable, Hashable {
    let title: String
    let general: String?
    let items: [ShiftDutyItem]
}

struct ShiftDutyPersonSummary: Codable, Identifiable, Hashable {
    var id: String { "\(person_name)-\(ward_number ?? "")" }
    let person_name: String
    let ward_number: String?
    let points: Int
    let tasks_count: Int
}

struct RecentDutyPerson: Codable, Identifiable, Hashable {
    var id: String { "\(person_name)-\(ward_number ?? "")" }
    let person_name: String
    let ward_number: String?
}

struct ShiftDutiesPayload: Codable, Hashable {
    let post1: ShiftDutyGroup?
    let post2: ShiftDutyGroup?
    let routine: ShiftDutyGroup?
    let people_summary: [ShiftDutyPersonSummary]?
    let recent_people: [RecentDutyPerson]?
}

struct DashboardResponse: Codable {
    let today: String
    let real_today: String
    let day_name: String
    let day_timer: String
    let weather: WeatherInfo?
    let forecast: SalaryForecast?
    let week: WeekInfo
    let settings: UserSettings?
    let classes_today: [ClassItem]
    let upcoming_tasks: [StudyTask]
    let shifts_today: [WorkShift]
    let shift_duties: ShiftDutiesPayload?
    let gigs_today: [SideGig]
    let events_today: [EventItem]
    let skip_stats: SkipStats?
    let month_summary: MonthSummary?
    let snapshot: AccountSnapshot?
    let active_goals: [FinancialGoal]
    let upcoming_loans: [LoanPayment]
    let active_debts: [DebtItem]
    let health_today: DashboardHealth
}

// MARK: - Study

struct AttendanceOverall: Codable, Hashable {
    let total_planned: Int
    let excused: Int
    let truancy: Int
    let effective: Int
    let attended: Int
    let percent: Double
}

struct AttendanceSubtype: Codable, Hashable, Identifiable {
    var id: String { class_type }
    let class_type: String
    let total_planned: Int
    let excused: Int
    let truancy: Int
    let effective: Int
    let attended: Int
    let percent: Double
    let note: String?
}

struct AttendanceSubject: Codable, Hashable, Identifiable {
    var id: String { key }
    let key: String
    let name: String
    let total_planned: Int
    let excused: Int
    let truancy: Int
    let effective: Int
    let attended: Int
    let percent: Double
    let points: Int
    let can_skip_80: Int
    let can_skip_60: Int
    let note: String?
    let subtypes: [AttendanceSubtype]?
}

struct AttendanceReport: Codable {
    let semester_start: String?
    let semester_end: String?
    let overall: AttendanceOverall
    let subjects: [AttendanceSubject]
}

struct ClassSkip: Codable, Identifiable, Hashable {
    let id: Int
    let class_id: Int?
    let skip_date: String
    let subject: String
    let reason: String
    let note: String?
}

struct BRSScore: Codable, Hashable {
    let subject_key: String
    let current_points: Double
    let target_points: Double
}

struct StudyResponse: Codable {
    let today: String
    let settings: UserSettings?
    let week: WeekInfo
    let classes: [ClassItem]
    let skips: [ClassSkip]
    let skip_stats: SkipStats?
    let attendance: AttendanceReport
    let brs_scores: [String: BRSScore]?
    let tasks: [StudyTask]
}

// MARK: - Work

struct ShiftTemplate: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let start_time: String
    let end_time: String
    let color: String?
}

struct SalaryPayout: Codable, Identifiable, Hashable {
    let id: Int
    let payout_date: String
    let period_label: String?
    let expected_amount: Double?
    let actual_amount: Double
    let recommended_savings: Double?
    let note: String?
}

struct SalaryCalc: Codable, Hashable {
    let gross: Double
    let fixed_bonus: Double
    let ndfl_enabled: Bool
    let net_estimate: Double
    let hours_norm: Double
}

struct WorkResponse: Codable {
    let month: String
    let settings: UserSettings?
    let templates: [ShiftTemplate]
    let shifts: [WorkShift]
    let gigs: [SideGig]
    let payouts: [SalaryPayout]
    let salary_calc: SalaryCalc
}

struct ShiftOverlapResponse: Codable {
    let ok: Bool?
    let overlap: Bool?
    let conflicts: [ClassItem]?
    let id: Int?
    let hours: Double?
    let earnings: Double?
}

struct AutofillResponse: Codable {
    let ok: Bool
    let count: Int
    let created_ids: [Int]
}

// MARK: - Finance

struct FinanceIncome: Codable, Hashable {
    let hospital: Double
    let gigs: Double
    let payouts: Double
}

struct LoanBankProgress: Codable, Identifiable, Hashable {
    var id: String { bank }
    var bank: String
    let paid_count: Int?
    let total_count: Int?
    let paid_amount: Double?
    let total_amount: Double?
    let remaining_amount: Double?
    let percent: Double?

    var effectiveRemaining: Double {
        if let rem = remaining_amount { return rem }
        return max(0, (total_amount ?? 0) - (paid_amount ?? 0))
    }

    enum CodingKeys: String, CodingKey {
        case bank, loan_name, paid_count, total_count, paid_amount, total_amount, remaining_amount, percent
    }

    init(
        bank: String,
        paid_count: Int?,
        total_count: Int?,
        paid_amount: Double?,
        total_amount: Double?,
        remaining_amount: Double?,
        percent: Double?
    ) {
        self.bank = bank
        self.paid_count = paid_count
        self.total_count = total_count
        self.paid_amount = paid_amount
        self.total_amount = total_amount
        self.remaining_amount = remaining_amount
        self.percent = percent
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.bank = (try? c.decode(String.self, forKey: .bank))
            ?? (try? c.decode(String.self, forKey: .loan_name))
            ?? "Кредит"
        self.paid_count = try? c.decode(Int.self, forKey: .paid_count)
        self.total_count = try? c.decode(Int.self, forKey: .total_count)
        self.paid_amount = try? c.decode(Double.self, forKey: .paid_amount)
        self.total_amount = try? c.decode(Double.self, forKey: .total_amount)
        self.remaining_amount = try? c.decode(Double.self, forKey: .remaining_amount)
        self.percent = try? c.decode(Double.self, forKey: .percent)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(bank, forKey: .bank)
        try c.encodeIfPresent(paid_count, forKey: .paid_count)
        try c.encodeIfPresent(total_count, forKey: .total_count)
        try c.encodeIfPresent(paid_amount, forKey: .paid_amount)
        try c.encodeIfPresent(total_amount, forKey: .total_amount)
        try c.encodeIfPresent(remaining_amount, forKey: .remaining_amount)
        try c.encodeIfPresent(percent, forKey: .percent)
    }
}

struct ExpenseItem: Codable, Identifiable, Hashable {
    let id: Int
    let expense_date: String
    let category: String
    let amount: Double
    let note: String?
    let receipt_items_json: String?

    var parsedReceiptItems: [ReceiptLineItem] {
        guard let raw = receipt_items_json, !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let items = try? JSONDecoder().decode([ReceiptLineItem].self, from: data) else {
            return []
        }
        return items
    }
}

struct ExpenseCategorySummary: Codable, Identifiable, Hashable {
    var id: String { category }
    let category: String
    let total: Double
    let count: Int?
}

struct ExpensesSummary: Codable, Hashable {
    let total: Double?
    let by_category: [ExpenseCategorySummary]?
}

struct ParsedLoanPayment: Codable, Identifiable, Hashable {
    var id: String { "\(due_date)-\(amount)" }
    var due_date: String
    var amount: Double
}

struct LoanScheduleScanResponse: Codable {
    let ok: Bool?
    let loan_name: String?
    let loan_title: String?
    let interest_rate: Double?
    let payments: [ParsedLoanPayment]?
    let count: Int?
    let saved_count: Int?
    let error: String?
}

struct YandexPayScanResponse: Codable {
    let ok: Bool?
    let batch_id: String?
    let imported: Int?
    let count: Int?
    let skipped_duplicates: Int?
    let total_amount: Double?
    let error: String?

    var importedCount: Int { imported ?? count ?? 0 }
}

struct FinanceResponse: Codable {
    let settings: UserSettings?
    let forecast: SalaryForecast?
    let income: FinanceIncome
    let snapshots: [AccountSnapshot]
    let savings_accounts: [SavingsAccount]?
    let goals: [FinancialGoal]
    let loans: [LoanPayment]
    let loans_progress: [String: LoanBankProgress]?
    let debts: [DebtItem]
    let expenses: [ExpenseItem]
    let expenses_summary: ExpensesSummary?

    var loansProgressList: [LoanBankProgress] {
        guard let dict = loans_progress else { return [] }
        return dict.map { key, val in
            LoanBankProgress(
                bank: key,
                paid_count: val.paid_count,
                total_count: val.total_count,
                paid_amount: val.paid_amount,
                total_amount: val.total_amount,
                remaining_amount: val.remaining_amount,
                percent: val.percent
            )
        }.sorted { $0.bank < $1.bank }
    }
}

struct ReceiptLineItem: Codable, Identifiable, Hashable {
    var id: String { "\(name)-\(sum ?? 0)" }
    let name: String
    let quantity: Double?
    let price: Double?
    let sum: Double?
}

struct ReceiptScanResponse: Codable {
    let ok: Bool?
    let status: String?
    let expense_id: Int?
    let source: String?
    let merchant: String?
    let date: String?
    let time: String?
    let amount: Double?
    let category: String?
    let items: [ReceiptLineItem]?
}

// MARK: - Health

struct BodyMetrics: Codable, Hashable {
    let height_cm: Double
    let weight_kg: Double
    let age: Int
    let gender: String
    let activity_level: Double
    let calorie_deficit: Int
    let bmi: Double
    let bmr: Int
    let tdee: Int
    let target_kcal: Int
    let target_protein: Int
    let target_fat: Int
    let target_carbs: Int
}

struct HealthLog: Codable, Hashable {
    let log_date: String?
    let steps: Int?
    let water_ml: Int?
    let activity_note: String?
    let sleep_start: String?
    let sleep_end: String?
    let sleep_hours: Double?
    let sleep_is_manual: Int?
}

struct ActiveSleepSession: Codable, Hashable {
    let started_at: String
}

struct FoodDiaryEntry: Codable, Identifiable, Hashable {
    let id: Int
    let log_date: String
    let food_name: String
    let barcode: String?
    let grams: Double
    let kcal: Double
    let protein: Double
    let fat: Double
    let carbs: Double
}

struct FoodCombo: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let total_grams: Double
    let total_kcal: Double
    let total_protein: Double
    let total_fat: Double
    let total_carbs: Double
}

struct ActivityBonus: Codable, Hashable {
    let extra_kcal: Int
    let extra_water_ml: Int
    let reason: String
}

struct History7Day: Codable, Identifiable, Hashable {
    var id: String { date }
    let date: String
    let label: String
    let day_num: String
    let steps: Int
    let sleep_hours: Double
}

struct WeightLog: Codable, Identifiable, Hashable {
    let id: Int
    let log_date: String
    let weight_kg: Double
}

struct MusicWeekSummary: Codable, Hashable {
    let track_of_week: String?
    let top_artists: [String]?
    let active_days: Int?
    let total_minutes: Double?
    let avg_steps_with_music: Int?
    let avg_steps_without_music: Int?
}

struct AIQuickInputResponse: Codable {
    let ok: Bool?
    let count: Int?
    let summary: [String]?
    let error: String?
}

struct AIWeeklyDigestResponse: Codable {
    let ok: Bool?
    let digest: String?
    let error: String?
}

struct HealthResponse: Codable {
    let today: String
    let real_today: String
    let settings: UserSettings?
    let body_metrics: BodyMetrics
    let ai_enabled: Bool
    let log: HealthLog?
    let active_sleep: ActiveSleepSession?
    let diary: [FoodDiaryEntry]
    let totals: FoodTotals
    let combos: [FoodCombo]
    let activity_bonus: ActivityBonus?
    let history_7d: [History7Day]
    let weight_logs: [WeightLog]
    let music_week: MusicWeekSummary?
}

struct FoodSearchItem: Codable, Identifiable, Hashable {
    var id: String { "\(name)-\(barcode ?? "")-\(kcal_100g)" }
    let name: String
    let barcode: String?
    let kcal_100g: Double
    let protein_100g: Double
    let fat_100g: Double
    let carbs_100g: Double
    let source: String?
}

struct FoodSearchResponse: Codable {
    let items: [FoodSearchItem]
}

struct BarcodeResponse: Codable {
    let found: Bool
    let source: String?
    let product: FoodSearchItem?
}

struct AIFoodEstimate: Codable {
    let name: String?
    let grams: Double?
    let kcal_100g: Double?
    let protein_100g: Double?
    let fat_100g: Double?
    let carbs_100g: Double?
    let comment: String?
}

struct AIFoodResponse: Codable {
    let ok: Bool?
    let estimate: AIFoodEstimate?
}

struct WaterResponse: Codable {
    let ok: Bool
    let water_ml: Int
}

struct SleepWakeResponse: Codable {
    let ok: Bool
    let sleep_start: String?
    let sleep_end: String?
    let sleep_hours: Double?
}

// MARK: - Settings

struct IntegrationsInfo: Codable, Hashable {
    let voice_command_url: String?
    let alice_webhook_url: String?
    let ical_url: String?
    let health_sync_url: String?
    let bank_webhook_url: String?
}

struct SettingsUserInfo: Codable, Hashable {
    let user_id: Int
    let login: String?
    let full_name: String?
    let has_password: Bool?
    let is_admin: Bool?
}

struct SettingsResponse: Codable {
    let settings: UserSettings
    let integrations: IntegrationsInfo?
    let user: SettingsUserInfo?
}

struct SyncKeyResponse: Codable {
    let ok: Bool?
    let sync_key: String?
    let ical_url: String?
    let health_sync_url: String?
    let bank_webhook_url: String?
}

struct PayoutResultResponse: Codable {
    let ok: Bool?
    let id: Int?
    let in_salary_window: Bool?
    let window_label: String?
    let loans_reserve: Double?
    let recommended_savings: Double?
    let living_budget: Double?
}

struct AdminUserItem: Codable, Identifiable, Hashable {
    var id: Int { user_id }
    let user_id: Int
    let login: String
    let full_name: String
    let is_admin: Bool
    let is_approved: Bool
    let is_banned: Bool
    let created_at: String?
    let last_activity_at: String?
}

struct AdminInviteItem: Codable, Identifiable, Hashable {
    var id: String { code }
    let code: String
    let note: String?
    let used_by: Int?
    let used_by_login: String?
    let used_by_name: String?
    let created_at: String?
    let used_at: String?
    let expires_at: String?
    let url: String?
}

struct AdminUsersResponse: Codable {
    let users: [AdminUserItem]
    let invites: [AdminInviteItem]
}

struct AdminCreateInviteResponse: Codable {
    let ok: Bool?
    let invite: AdminInviteItem?
}

struct VoiceTokenResponse: Codable {
    let ok: Bool
    let token: String
    let prefix: String
}

struct OkResponse: Codable {
    let ok: Bool?
    let id: Int?
    let count: Int?
    let error: String?
}
