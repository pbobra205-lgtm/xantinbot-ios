import Foundation
import Observation
import SwiftUI

enum MainTab: Int, CaseIterable, Hashable {
    case dashboard = 0
    case study = 1
    case work = 2
    case finance = 3
    case health = 4
}

@Observable
final class AppState {
    var isAuthenticated: Bool = APIClient.shared.isAuthenticated
    var selectedTab: MainTab = .dashboard
    var themeOption: AppThemeOption = SharedCache.themeOption {
        didSet { SharedCache.themeOption = themeOption }
    }
    var showSettings: Bool = false

    var preferredColorScheme: ColorScheme? {
        switch themeOption {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    func handleUnauthorized() {
        KeychainStore.clearSessionToken()
        isAuthenticated = false
    }

    func logout() async {
        await APIClient.shared.logout()
        await MainActor.run {
            self.isAuthenticated = false
            self.showSettings = false
        }
    }
}
