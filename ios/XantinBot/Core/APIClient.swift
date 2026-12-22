import Foundation
import WidgetKit

enum APIError: LocalizedError {
    case invalidURL
    case unauthorized(String)
    case serverError(Int, String)
    case decodingError(String)
    case networkError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Некорректный адрес сервера"
        case .unauthorized(let msg):
            return msg.isEmpty ? "Требуется вход по PIN-коду" : msg
        case .serverError(_, let msg):
            return msg.isEmpty ? "Ошибка сервера" : msg
        case .decodingError(let msg):
            return "Ошибка разбора ответа: \(msg)"
        case .networkError(let msg):
            return "Нет связи с сервером: \(msg)"
        }
    }
}

final class APIClient {
    static let shared = APIClient()

    private let session: URLSession
    private let decoder: JSONDecoder

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 18
        cfg.timeoutIntervalForResource = 35
        cfg.httpCookieAcceptPolicy = .never // We inject Keychain session cookie manually
        cfg.httpShouldSetCookies = false
        self.session = URLSession(configuration: cfg)
        self.decoder = JSONDecoder()
    }

    var isAuthenticated: Bool {
        KeychainStore.loadSessionToken() != nil
    }

    // MARK: - Low-level HTTP

    private func buildURL(path: String, query: [URLQueryItem] = []) throws -> URL {
        let base = SharedCache.baseURLString
        guard var components = URLComponents(string: base + path) else {
            throw APIError.invalidURL
        }
        if !query.isEmpty {
            components.queryItems = query
        }
        guard let url = components.url else {
            throw APIError.invalidURL
        }
        return url
    }

    private func performRaw(
        method: String,
        path: String,
        query: [URLQueryItem] = [],
        body: [String: Any]? = nil,
        allowStatus409: Bool = false
    ) async throws -> (Data, HTTPURLResponse) {
        let url = try buildURL(path: path, query: query)
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("XantinBot-iOS/1.0", forHTTPHeaderField: "User-Agent")

        if let token = KeychainStore.loadSessionToken() {
            req.setValue("xantin_session=\(token)", forHTTPHeaderField: "Cookie")
        }

        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw APIError.networkError(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIError.networkError("Пустой ответ сервера")
        }

        if http.statusCode == 401 {
            let errMsg = extractErrorMessage(from: data) ?? "Сессия истекла"
            if path != "/api/auth/login" {
                KeychainStore.clearSessionToken()
            }
            throw APIError.unauthorized(errMsg)
        }

        if allowStatus409 && http.statusCode == 409 {
            return (data, http)
        }

        guard (200..<300).contains(http.statusCode) else {
            let errMsg = extractErrorMessage(from: data) ?? "HTTP \(http.statusCode)"
            throw APIError.serverError(http.statusCode, errMsg)
        }

        return (data, http)
    }

    private func request<T: Decodable>(
        _ type: T.Type,
        method: String = "GET",
        path: String,
        query: [URLQueryItem] = [],
        body: [String: Any]? = nil,
        allowStatus409: Bool = false
    ) async throws -> T {
        let (data, _) = try await performRaw(
            method: method,
            path: path,
            query: query,
            body: body,
            allowStatus409: allowStatus409
        )
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decodingError(error.localizedDescription)
        }
    }

    private func extractErrorMessage(from data: Data) -> String? {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let err = json["error"] as? String {
            return err
        }
        return nil
    }

    private func reloadWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - Auth

    func login(login: String = "", pin: String) async throws {
        var payload: [String: String] = ["password": pin, "pin": pin]
        let trimmedLogin = login.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedLogin.isEmpty {
            payload["login"] = trimmedLogin
        }
        let (_, http) = try await performRaw(
            method: "POST",
            path: "/api/auth/login",
            body: payload
        )
        // Extract xantin_session from Set-Cookie header
        var extractedToken: String?
        if let url = http.url {
            let headers = http.allHeaderFields.reduce(into: [String: String]()) { acc, pair in
                if let k = pair.key as? String, let v = pair.value as? String {
                    acc[k] = v
                }
            }
            let cookies = HTTPCookie.cookies(withResponseHeaderFields: headers, for: url)
            if let match = cookies.first(where: { $0.name == "xantin_session" }) {
                extractedToken = match.value
            } else if let rawSetCookie = headers["Set-Cookie"] ?? headers["set-cookie"] {
                if let range = rawSetCookie.range(of: "xantin_session=") {
                    let tail = rawSetCookie[range.upperBound...]
                    extractedToken = String(tail.prefix(while: { $0 != ";" }))
                }
            }
        }
        guard let token = extractedToken, !token.isEmpty else {
            throw APIError.serverError(500, "Сервер не вернул токен сессии")
        }
        KeychainStore.saveSessionToken(token)
        reloadWidgets()
    }

    func logout() async {
        _ = try? await performRaw(method: "POST", path: "/api/auth/logout")
        KeychainStore.clearSessionToken()
        SharedCache.clearAllCache()
        reloadWidgets()
    }

    // MARK: - Dashboard

    func fetchDashboard(date: String? = nil) async throws -> DashboardResponse {
        var query: [URLQueryItem] = []
        if let date { query.append(URLQueryItem(name: "date", value: date)) }
        let res = try await request(DashboardResponse.self, path: "/api/dashboard", query: query)
        if date == nil || date == Formatters.todayISO() {
            SharedCache.save(res, forKey: "dashboard")
            reloadWidgets()
        }
        return res
    }

    // MARK: - Study

    func fetchStudy() async throws -> StudyResponse {
        let res = try await request(StudyResponse.self, path: "/api/study")
        SharedCache.save(res, forKey: "study")
        return res
    }

    func addStudyTask(subjectKey: String, subjectName: String, classType: String, title: String, dueDate: String) async throws {
        _ = try await request(
            OkResponse.self,
            method: "POST",
            path: "/api/study/tasks",
            body: [
                "subject_key": subjectKey,
                "subject_name": subjectName,
                "class_type": classType,
                "title": title,
                "due_date": dueDate
            ]
        )
        reloadWidgets()
    }

    func toggleStudyTask(id: Int) async throws {
        _ = try await request(OkResponse.self, method: "POST", path: "/api/study/tasks/\(id)/toggle")
        reloadWidgets()
    }

    func deleteStudyTask(id: Int) async throws {
        _ = try await request(OkResponse.self, method: "DELETE", path: "/api/study/tasks/\(id)")
        reloadWidgets()
    }

    func addSkip(subject: String, reason: String, skipDate: String, note: String = "") async throws {
        _ = try await request(
            OkResponse.self,
            method: "POST",
            path: "/api/study/skip",
            body: [
                "subject": subject,
                "reason": reason,
                "skip_date": skipDate,
                "note": note
            ]
        )
    }

    func deleteSkip(id: Int) async throws {
        _ = try await request(OkResponse.self, method: "DELETE", path: "/api/study/skip/\(id)")
    }

    func updateBRS(subjectKey: String, currentPoints: Double, targetPoints: Double) async throws {
        _ = try await request(
            OkResponse.self,
            method: "POST",
            path: "/api/study/brs",
            body: [
                "subject_key": subjectKey,
                "current_points": currentPoints,
                "target_points": targetPoints
            ]
        )
    }

    func addClass(
        dayOfWeek: Int,
        weekType: String,
        startTime: String,
        endTime: String,
        subject: String,
        classType: String,
        room: String
    ) async throws {
        _ = try await request(
            OkResponse.self,
            method: "POST",
            path: "/api/study/class",
            body: [
                "day_of_week": dayOfWeek,
                "week_type": weekType,
                "start_time": startTime,
                "end_time": endTime,
                "subject": subject,
                "class_type": classType,
                "room": room
            ]
        )
        reloadWidgets()
    }

    func editClass(
        id: Int,
        dayOfWeek: Int,
        weekType: String,
        startTime: String,
        endTime: String,
        subject: String,
        classType: String,
        room: String
    ) async throws {
        _ = try await request(
            OkResponse.self,
            method: "PUT",
            path: "/api/study/class/\(id)",
            body: [
                "day_of_week": dayOfWeek,
                "week_type": weekType,
                "start_time": startTime,
                "end_time": endTime,
                "subject": subject,
                "class_type": classType,
                "room": room
            ]
        )
        reloadWidgets()
    }

    func deleteClass(id: Int) async throws {
        _ = try await request(OkResponse.self, method: "DELETE", path: "/api/study/class/\(id)")
        reloadWidgets()
    }

    func updateSemester(startDate: String, endDate: String) async throws {
        _ = try await request(
            OkResponse.self,
            method: "POST",
            path: "/api/study/semester",
            body: [
                "semester_start_date": startDate,
                "semester_end_date": endDate
            ]
        )
    }

    func saveSubjectNote(subjectKey: String, classType: String = "", note: String) async throws {
        _ = try await request(
            OkResponse.self,
            method: "POST",
            path: "/api/study/subject-note",
            body: [
                "subject_key": subjectKey,
                "class_type": classType,
                "note": note
            ]
        )
    }

    // MARK: - Work

    func fetchWork(month: String? = nil) async throws -> WorkResponse {
        var query: [URLQueryItem] = []
        if let month { query.append(URLQueryItem(name: "month", value: month)) }
        let res = try await request(WorkResponse.self, path: "/api/work", query: query)
        if month == nil || month == Formatters.monthParam(Date()) {
            SharedCache.save(res, forKey: "work")
        }
        return res
    }

    func addShift(
        shiftDate: String,
        shiftType: String,
        startTime: String,
        endTime: String,
        note: String,
        force: Bool = false,
        markSkips: Bool = false,
        skipReason: String = "excused"
    ) async throws -> ShiftOverlapResponse {
        let res = try await request(
            ShiftOverlapResponse.self,
            method: "POST",
            path: "/api/work/shift",
            body: [
                "shift_date": shiftDate,
                "shift_type": shiftType,
                "start_time": startTime,
                "end_time": endTime,
                "note": note,
                "force": force,
                "mark_skips": markSkips,
                "skip_reason": skipReason
            ],
            allowStatus409: true
        )
        if res.ok == true { reloadWidgets() }
        return res
    }

    func deleteShift(id: Int) async throws {
        _ = try await request(OkResponse.self, method: "DELETE", path: "/api/work/shift/\(id)")
        reloadWidgets()
    }

    func autofillShifts(
        startDate: String,
        pattern: String,
        startTime: String,
        endTime: String,
        note: String
    ) async throws -> AutofillResponse {
        let res = try await request(
            AutofillResponse.self,
            method: "POST",
            path: "/api/work/autofill",
            body: [
                "start_date": startDate,
                "pattern": pattern,
                "start_time": startTime,
                "end_time": endTime,
                "note": note,
                "skip_existing": true
            ]
        )
        reloadWidgets()
        return res
    }

    func addGig(gigDate: String, platform: String, amount: Double, note: String = "") async throws {
        _ = try await request(
            OkResponse.self,
            method: "POST",
            path: "/api/work/gig",
            body: [
                "gig_date": gigDate,
                "platform": platform,
                "amount": amount,
                "note": note,
                "force": true
            ]
        )
        reloadWidgets()
    }

    func addShiftTemplate(name: String, startTime: String, endTime: String, color: String = "#3b82f6") async throws {
        _ = try await request(
            OkResponse.self,
            method: "POST",
            path: "/api/work/templates",
            body: [
                "name": name,
                "start_time": startTime,
                "end_time": endTime,
                "color": color
            ]
        )
    }

    func deleteShiftTemplate(id: Int) async throws {
        _ = try await request(OkResponse.self, method: "DELETE", path: "/api/work/templates/\(id)")
    }

    func addSalaryPayout(
        payoutDate: String,
        expectedAmount: Double,
        actualAmount: Double,
        note: String = ""
    ) async throws -> PayoutResultResponse {
        let res = try await request(
            PayoutResultResponse.self,
            method: "POST",
            path: "/api/work/payout",
            body: [
                "payout_date": payoutDate,
                "expected_amount": expectedAmount,
                "actual_amount": actualAmount,
                "note": note
            ]
        )
        reloadWidgets()
        return res
    }

    // MARK: - Finance

    func fetchFinance() async throws -> FinanceResponse {
        let res = try await request(FinanceResponse.self, path: "/api/finance")
        SharedCache.save(res, forKey: "finance")
        return res
    }

    func addExpense(amount: Double, category: String, note: String, date: String? = nil) async throws {
        var body: [String: Any] = [
            "amount": amount,
            "category": category,
            "note": note
        ]
        if let date { body["expense_date"] = date }
        _ = try await request(OkResponse.self, method: "POST", path: "/api/finance/expenses", body: body)
        reloadWidgets()
    }

    func deleteExpense(id: Int) async throws {
        _ = try await request(OkResponse.self, method: "DELETE", path: "/api/finance/expenses/\(id)")
        reloadWidgets()
    }

    func addSnapshot(cardBalance: Double, savingsBalance: Double, note: String = "") async throws {
        _ = try await request(
            OkResponse.self,
            method: "POST",
            path: "/api/finance/snapshot",
            body: [
                "card_balance": cardBalance,
                "savings_balance": savingsBalance,
                "note": note
            ]
        )
        reloadWidgets()
    }

    func payLoan(id: Int) async throws {
        _ = try await request(OkResponse.self, method: "POST", path: "/api/finance/loans/\(id)/pay")
        reloadWidgets()
    }

    func deleteLoan(id: Int) async throws {
        _ = try await request(OkResponse.self, method: "DELETE", path: "/api/finance/loans/\(id)")
        reloadWidgets()
    }

    func editLoanPayment(
        id: Int,
        amount: Double,
        dueDate: String,
        interestRate: Double,
        loanName: String? = nil,
        loanTitle: String? = nil
    ) async throws {
        var body: [String: Any] = [
            "amount": amount,
            "due_date": dueDate,
            "interest_rate": interestRate
        ]
        if let loanName { body["loan_name"] = loanName }
        if let loanTitle { body["loan_title"] = loanTitle }
        _ = try await request(OkResponse.self, method: "PUT", path: "/api/finance/loans/\(id)", body: body)
        reloadWidgets()
    }

    func addCustomLoanPayments(
        loanName: String,
        loanTitle: String,
        interestRate: Double,
        payments: [ParsedLoanPayment]
    ) async throws -> Int {
        let payload = payments.map { ["due_date": $0.due_date, "amount": $0.amount] }
        let res = try await request(
            OkResponse.self,
            method: "POST",
            path: "/api/finance/loans",
            body: [
                "loan_name": loanName,
                "loan_title": loanTitle,
                "interest_rate": interestRate,
                "payments": payload
            ]
        )
        reloadWidgets()
        return res.count ?? payments.count
    }

    func scanLoanSchedule(
        images: [Data],
        statementText: String = "",
        loanName: String = "",
        loanTitle: String = "",
        save: Bool = false
    ) async throws -> LoanScheduleScanResponse {
        var body: [String: Any] = [
            "save": save,
            "loan_name": loanName,
            "loan_title": loanTitle
        ]
        if !images.isEmpty {
            body["images"] = images.prefix(6).map { $0.base64EncodedString() }
        }
        if !statementText.isEmpty {
            body["text"] = statementText
        }
        let res = try await request(LoanScheduleScanResponse.self, method: "POST", path: "/api/finance/loans/scan-schedule", body: body)
        if save { reloadWidgets() }
        return res
    }

    // MARK: - Savings Accounts

    func addSavingsAccount(
        name: String,
        bank: String,
        balance: Double,
        interestRate: Double,
        payoutDay: Int,
        capitalize: Bool
    ) async throws {
        _ = try await request(
            OkResponse.self,
            method: "POST",
            path: "/api/finance/savings",
            body: [
                "name": name,
                "bank": bank,
                "balance": balance,
                "interest_rate": interestRate,
                "payout_day": payoutDay,
                "capitalize": capitalize
            ]
        )
    }

    func updateSavingsAccount(
        id: Int,
        name: String,
        bank: String,
        balance: Double,
        interestRate: Double,
        payoutDay: Int,
        capitalize: Bool
    ) async throws {
        _ = try await request(
            OkResponse.self,
            method: "PUT",
            path: "/api/finance/savings/\(id)",
            body: [
                "name": name,
                "bank": bank,
                "balance": balance,
                "interest_rate": interestRate,
                "payout_day": payoutDay,
                "capitalize": capitalize
            ]
        )
    }

    func deleteSavingsAccount(id: Int) async throws {
        _ = try await request(OkResponse.self, method: "DELETE", path: "/api/finance/savings/\(id)")
    }

    // MARK: - Yandex Pay Screenshots & Receipt to Health

    func scanYandexPayScreenshots(images: [Data]) async throws -> YandexPayScanResponse {
        let res = try await request(
            YandexPayScanResponse.self,
            method: "POST",
            path: "/api/finance/yandex-pay-scan",
            body: ["images": images.prefix(6).map { $0.base64EncodedString() }]
        )
        reloadWidgets()
        return res
    }

    func undoImportBatch(batchId: String) async throws {
        _ = try await request(OkResponse.self, method: "DELETE", path: "/api/finance/import-batch/\(batchId)")
        reloadWidgets()
    }

    func transferReceiptToHealth(items: [ReceiptLineItem]) async throws -> Int {
        let payload = items.map { ["name": $0.name, "grams": 150.0] }
        let res = try await request(
            OkResponse.self,
            method: "POST",
            path: "/api/finance/receipt-to-health",
            body: ["items": payload]
        )
        reloadWidgets()
        return res.count ?? 0
    }

    func addFinancialGoal(title: String, targetAmount: Double, currentAmount: Double = 0) async throws {
        _ = try await request(
            OkResponse.self,
            method: "POST",
            path: "/api/finance/goal",
            body: [
                "title": title,
                "target_amount": targetAmount,
                "current_amount": currentAmount
            ]
        )
        reloadWidgets()
    }

    func topupGoal(id: Int, amount: Double, syncSnapshot: Bool = false) async throws {
        _ = try await request(
            OkResponse.self,
            method: "POST",
            path: "/api/finance/goal/\(id)/topup",
            body: ["amount": amount, "sync_snapshot": syncSnapshot]
        )
        reloadWidgets()
    }

    func addDebt(
        debtorName: String,
        debtorUsername: String = "",
        amount: Double,
        issuedDate: String? = nil,
        dueDate: String,
        note: String = ""
    ) async throws {
        var body: [String: Any] = [
            "debtor_name": debtorName,
            "debtor_username": debtorUsername,
            "amount": amount,
            "due_date": dueDate,
            "note": note
        ]
        if let issuedDate { body["issued_date"] = issuedDate }
        _ = try await request(OkResponse.self, method: "POST", path: "/api/debts", body: body)
        reloadWidgets()
    }

    func closeDebt(id: Int) async throws {
        _ = try await request(OkResponse.self, method: "POST", path: "/api/debts/\(id)/close")
    }

    func scanReceipt(qrRaw: String? = nil, imageData: Data? = nil) async throws -> ReceiptScanResponse {
        var body: [String: Any] = [:]
        if let qrRaw, !qrRaw.isEmpty { body["qr_raw"] = qrRaw }
        if let imageData { body["image_b64"] = imageData.base64EncodedString() }
        let res = try await request(ReceiptScanResponse.self, method: "POST", path: "/api/finance/receipt-scan", body: body)
        reloadWidgets()
        return res
    }

    // MARK: - Health

    func fetchHealth(date: String? = nil) async throws -> HealthResponse {
        var query: [URLQueryItem] = []
        if let date { query.append(URLQueryItem(name: "date", value: date)) }
        let res = try await request(HealthResponse.self, path: "/api/health", query: query)
        if date == nil || date == Formatters.todayISO() {
            SharedCache.save(res, forKey: "health")
            reloadWidgets()
        }
        return res
    }

    @discardableResult
    func addWater(deltaMl: Int, date: String? = nil) async throws -> WaterResponse {
        var body: [String: Any] = ["delta_ml": deltaMl]
        if let date { body["log_date"] = date }
        let res = try await request(WaterResponse.self, method: "POST", path: "/api/health/water", body: body)
        // Optimistically update cached dashboard water for instant widget display
        if var cachedDash = SharedCache.load(DashboardResponse.self, forKey: "dashboard") {
            let h = cachedDash.health_today
            let updatedHealth = DashboardHealth(
                steps: h.steps,
                water_ml: res.water_ml,
                activity_note: h.activity_note,
                sleep_start: h.sleep_start,
                sleep_end: h.sleep_end,
                sleep_hours: h.sleep_hours,
                sleep_is_manual: h.sleep_is_manual,
                food: h.food
            )
            cachedDash = DashboardResponse(
                today: cachedDash.today,
                real_today: cachedDash.real_today,
                day_name: cachedDash.day_name,
                day_timer: cachedDash.day_timer,
                weather: cachedDash.weather,
                forecast: cachedDash.forecast,
                week: cachedDash.week,
                settings: cachedDash.settings,
                classes_today: cachedDash.classes_today,
                upcoming_tasks: cachedDash.upcoming_tasks,
                shifts_today: cachedDash.shifts_today,
                shift_duties: cachedDash.shift_duties,
                gigs_today: cachedDash.gigs_today,
                events_today: cachedDash.events_today,
                skip_stats: cachedDash.skip_stats,
                month_summary: cachedDash.month_summary,
                snapshot: cachedDash.snapshot,
                active_goals: cachedDash.active_goals,
                upcoming_loans: cachedDash.upcoming_loans,
                active_debts: cachedDash.active_debts,
                health_today: updatedHealth
            )
            SharedCache.save(cachedDash, forKey: "dashboard")
        }
        reloadWidgets()
        return res
    }

    func logSteps(steps: Int, date: String? = nil) async throws {
        var body: [String: Any] = ["steps": steps]
        if let date { body["log_date"] = date }
        _ = try await request(OkResponse.self, method: "POST", path: "/api/health/steps", body: body)
        reloadWidgets()
    }

    func logWeight(kg: Double, date: String? = nil) async throws {
        var body: [String: Any] = ["weight_kg": kg]
        if let date { body["log_date"] = date }
        _ = try await request(OkResponse.self, method: "POST", path: "/api/health/weight", body: body)
    }

    func deleteWeight(id: Int) async throws {
        _ = try await request(OkResponse.self, method: "DELETE", path: "/api/health/weight/\(id)")
    }

    func startSleep() async throws {
        _ = try await request(OkResponse.self, method: "POST", path: "/api/health/sleep/start")
        reloadWidgets()
    }

    func logSleep(start: String, end: String, date: String? = nil) async throws {
        var body: [String: Any] = ["sleep_start": start, "sleep_end": end]
        if let date { body["log_date"] = date }
        _ = try await request(OkResponse.self, method: "POST", path: "/api/health/sleep", body: body)
        reloadWidgets()
    }

    @discardableResult
    func wakeSleep() async throws -> SleepWakeResponse {
        let res = try await request(SleepWakeResponse.self, method: "POST", path: "/api/health/sleep/wake")
        reloadWidgets()
        return res
    }

    func searchFood(query: String) async throws -> [FoodSearchItem] {
        let res = try await request(
            FoodSearchResponse.self,
            path: "/api/health/food/search",
            query: [URLQueryItem(name: "q", value: query)]
        )
        return res.items
    }

    func recentFood() async throws -> [FoodSearchItem] {
        let res = try await request(FoodSearchResponse.self, path: "/api/health/food/recent")
        return res.items
    }

    func repeatYesterdayFood(date: String? = nil) async throws -> Int {
        var body: [String: Any] = [:]
        if let date { body["log_date"] = date }
        let res = try await request(OkResponse.self, method: "POST", path: "/api/health/food/repeat-yesterday", body: body)
        reloadWidgets()
        return res.count ?? 0
    }

    func lookupBarcode(code: String) async throws -> BarcodeResponse {
        let digits = code.filter(\.isNumber)
        guard digits.count >= 6 else { throw APIError.invalidURL }
        return try await request(BarcodeResponse.self, path: "/api/health/barcode/\(digits)")
    }

    func addFood(
        name: String,
        grams: Double,
        kcal100: Double,
        protein100: Double,
        fat100: Double,
        carbs100: Double,
        barcode: String = "",
        date: String? = nil
    ) async throws {
        var body: [String: Any] = [
            "name": name,
            "grams": grams,
            "kcal_100g": kcal100,
            "protein_100g": protein100,
            "fat_100g": fat100,
            "carbs_100g": carbs100,
            "barcode": barcode,
            "save_item": true
        ]
        if let date { body["log_date"] = date }
        _ = try await request(OkResponse.self, method: "POST", path: "/api/health/food", body: body)
        reloadWidgets()
    }

    func editFood(
        id: Int,
        foodName: String,
        grams: Double,
        kcal: Double,
        protein: Double,
        fat: Double,
        carbs: Double
    ) async throws {
        _ = try await request(
            OkResponse.self,
            method: "PUT",
            path: "/api/health/food/\(id)",
            body: [
                "food_name": foodName,
                "grams": grams,
                "kcal": kcal,
                "protein": protein,
                "fat": fat,
                "carbs": carbs
            ]
        )
        reloadWidgets()
    }

    func deleteFood(id: Int) async throws {
        _ = try await request(OkResponse.self, method: "DELETE", path: "/api/health/food/\(id)")
        reloadWidgets()
    }

    func updateHealthProfile(
        heightCm: Double,
        weightKg: Double,
        age: Int,
        gender: String,
        activityLevel: Double,
        calorieDeficit: Int,
        stepsGoal: Int
    ) async throws {
        _ = try await request(
            OkResponse.self,
            method: "POST",
            path: "/api/health/profile",
            body: [
                "height_cm": heightCm,
                "weight_kg": weightKg,
                "age": age,
                "gender": gender,
                "activity_level": activityLevel,
                "calorie_deficit": calorieDeficit,
                "steps_goal": stepsGoal
            ]
        )
        reloadWidgets()
    }

    func addFoodCombo(
        name: String,
        totalGrams: Double,
        totalKcal: Double,
        totalProtein: Double,
        totalFat: Double,
        totalCarbs: Double
    ) async throws {
        _ = try await request(
            OkResponse.self,
            method: "POST",
            path: "/api/health/combos",
            body: [
                "name": name,
                "total_grams": totalGrams,
                "total_kcal": totalKcal,
                "total_protein": totalProtein,
                "total_fat": totalFat,
                "total_carbs": totalCarbs
            ]
        )
    }

    func deleteFoodCombo(id: Int) async throws {
        _ = try await request(OkResponse.self, method: "DELETE", path: "/api/health/combos/\(id)")
    }

    func applyFoodCombo(id: Int, date: String? = nil) async throws {
        var body: [String: Any] = [:]
        if let date { body["log_date"] = date }
        _ = try await request(OkResponse.self, method: "POST", path: "/api/health/combos/\(id)/apply", body: body)
        reloadWidgets()
    }

    func analyzeFoodPhoto(imageData: Data, description: String = "") async throws -> AIFoodEstimate {
        let res = try await request(
            AIFoodResponse.self,
            method: "POST",
            path: "/api/health/ai-food",
            body: [
                "image_b64": imageData.base64EncodedString(),
                "mime_type": "image/jpeg",
                "description": description
            ]
        )
        guard let est = res.estimate else {
            throw APIError.serverError(400, "ИИ не смог распознать блюдо")
        }
        return est
    }

    // MARK: - Settings & Integrations

    func fetchSettings() async throws -> SettingsResponse {
        try await request(SettingsResponse.self, path: "/api/settings")
    }

    func updateSettings(_ fields: [String: Any]) async throws {
        _ = try await request(OkResponse.self, method: "POST", path: "/api/settings", body: fields)
        reloadWidgets()
    }

    func updateCredentials(login: String?, password: String?, fullName: String?) async throws {
        var body: [String: Any] = [:]
        if let login { body["login"] = login }
        if let password, !password.isEmpty { body["password"] = password }
        if let fullName { body["full_name"] = fullName }
        _ = try await request(OkResponse.self, method: "POST", path: "/api/settings/credentials", body: body)
    }

    func regenerateSyncKey() async throws -> SyncKeyResponse {
        try await request(SyncKeyResponse.self, method: "POST", path: "/api/settings/sync-key/regenerate")
    }

    func saveFnsToken(token: String) async throws {
        _ = try await request(OkResponse.self, method: "POST", path: "/api/settings/fns", body: ["token": token])
    }

    func deleteFnsToken() async throws {
        _ = try await request(OkResponse.self, method: "DELETE", path: "/api/settings/fns")
    }

    func regenerateVoiceToken() async throws -> VoiceTokenResponse {
        try await request(VoiceTokenResponse.self, method: "POST", path: "/api/voice/token/regenerate")
    }

    func connectYandexMusic(token: String) async throws {
        _ = try await request(OkResponse.self, method: "POST", path: "/api/music/connect", body: ["token": token])
    }

    func syncYandexMusic() async throws {
        _ = try await request(OkResponse.self, method: "POST", path: "/api/music/sync")
    }

    func disconnectYandexMusic() async throws {
        _ = try await request(OkResponse.self, method: "DELETE", path: "/api/music/disconnect")
    }

    func exportData(format: String) async throws -> Data {
        let (data, _) = try await performRaw(
            method: "GET",
            path: "/api/export",
            query: [URLQueryItem(name: "format", value: format)]
        )
        return data
    }

    // MARK: - Admin

    func fetchAdminUsers() async throws -> AdminUsersResponse {
        try await request(AdminUsersResponse.self, path: "/api/admin/users")
    }

    func createAdminInvite(note: String, expiresDays: Int = 7) async throws -> AdminCreateInviteResponse {
        try await request(
            AdminCreateInviteResponse.self,
            method: "POST",
            path: "/api/admin/invites",
            body: ["note": note, "expires_days": expiresDays]
        )
    }

    func deleteAdminInvite(code: String) async throws {
        _ = try await request(OkResponse.self, method: "DELETE", path: "/api/admin/invites/\(code)")
    }

    func toggleAdminBan(userId: Int) async throws {
        _ = try await request(OkResponse.self, method: "POST", path: "/api/admin/users/\(userId)/ban")
    }

    func deleteAdminUser(userId: Int) async throws {
        _ = try await request(OkResponse.self, method: "DELETE", path: "/api/admin/users/\(userId)")
    }

    // MARK: - Shift Checklist & AI Assistant

    func toggleShiftChecklist(taskKey: String, workDate: String) async throws {
        _ = try await request(
            OkResponse.self,
            method: "POST",
            path: "/api/work/checklist/toggle",
            body: ["task_key": taskKey, "work_date": workDate]
        )
    }

    func assignShiftDuty(
        taskKey: String,
        personName: String,
        wardNumber: String,
        points: Int,
        workDate: String
    ) async throws {
        _ = try await request(
            OkResponse.self,
            method: "POST",
            path: "/api/work/checklist/assign",
            body: [
                "task_key": taskKey,
                "person_name": personName,
                "ward_number": wardNumber,
                "points": points,
                "work_date": workDate
            ]
        )
    }

    func unassignShiftDuty(id: Int) async throws {
        _ = try await request(OkResponse.self, method: "DELETE", path: "/api/work/checklist/assign/\(id)")
    }

    func aiQuickInput(text: String) async throws -> AIQuickInputResponse {
        let res = try await request(
            AIQuickInputResponse.self,
            method: "POST",
            path: "/api/ai/quick-input",
            body: ["text": text]
        )
        reloadWidgets()
        return res
    }

    func fetchWeeklyDigest() async throws -> String {
        let res = try await request(
            AIWeeklyDigestResponse.self,
            method: "POST",
            path: "/api/ai/weekly-digest"
        )
        guard let text = res.digest, !text.isEmpty else {
            throw APIError.serverError(500, res.error ?? "Не удалось сформировать дайджест")
        }
        return text
    }
}
