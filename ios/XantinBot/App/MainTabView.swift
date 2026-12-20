import CoreSpotlight
import SwiftUI

struct MainTabView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var state = appState

        TabView(selection: $state.selectedTab) {
            DashboardView()
                .tabItem {
                    Label("Главная", systemImage: "house.fill")
                }
                .tag(MainTab.dashboard)

            StudyView()
                .tabItem {
                    Label("Учёба", systemImage: "graduationcap.fill")
                }
                .tag(MainTab.study)

            WorkView()
                .tabItem {
                    Label("Работа", systemImage: "cross.case.fill")
                }
                .tag(MainTab.work)

            FinanceView()
                .tabItem {
                    Label("Финансы", systemImage: "creditcard.fill")
                }
                .tag(MainTab.finance)

            HealthView()
                .tabItem {
                    Label("Здоровье", systemImage: "figure.walk")
                }
                .tag(MainTab.health)
        }
        .sensoryFeedback(.selection, trigger: state.selectedTab)
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            if let uid = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
               let target = SpotlightIndexer.targetTab(forUniqueIdentifier: uid) {
                state.selectedTab = target
            }
        }
        .sheet(isPresented: $state.showSettings) {
            SettingsView()
                .environment(appState)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }
}
