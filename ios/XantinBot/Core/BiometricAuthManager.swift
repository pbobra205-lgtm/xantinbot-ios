import Foundation
import LocalAuthentication
import Observation

@Observable
final class BiometricAuthManager {
    static let shared = BiometricAuthManager()

    var isUnlocked: Bool = true
    var lastError: String?

    var isEnabled: Bool {
        get { SharedCache.faceIDEnabled }
        set { SharedCache.faceIDEnabled = newValue }
    }

    var biometryName: String {
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err) else {
            return "Код-пароль"
        }
        switch ctx.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return "Биометрия"
        }
    }

    private init() {
        if SharedCache.faceIDEnabled && APIClient.shared.isAuthenticated {
            isUnlocked = false
        }
    }

    func lockIfEnabled() {
        if isEnabled && APIClient.shared.isAuthenticated {
            isUnlocked = false
        }
    }

    @MainActor
    @discardableResult
    func authenticate() async -> Bool {
        guard isEnabled else {
            isUnlocked = true
            return true
        }
        let context = LAContext()
        context.localizedCancelTitle = "Отмена"
        var error: NSError?

        let policy: LAPolicy = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
            ? .deviceOwnerAuthenticationWithBiometrics
            : .deviceOwnerAuthentication

        do {
            let success = try await context.evaluatePolicy(
                policy,
                localizedReason: "Подтвердите личность для входа в XantinBot"
            )
            self.isUnlocked = success
            self.lastError = nil
            return success
        } catch {
            self.isUnlocked = false
            self.lastError = error.localizedDescription
            return false
        }
    }
}
