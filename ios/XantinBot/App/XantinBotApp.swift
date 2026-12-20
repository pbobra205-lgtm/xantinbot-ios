import SwiftUI

@main
struct XantinBotApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var appState = AppState()
    @State private var biometric = BiometricAuthManager.shared

    var body: some Scene {
        WindowGroup {
            ZStack {
                if !appState.isAuthenticated {
                    LoginView()
                        .environment(appState)
                } else if biometric.isEnabled && !biometric.isUnlocked {
                    LockScreenView(biometric: biometric)
                        .transition(.opacity)
                } else {
                    MainTabView()
                        .environment(appState)
                }

                // Privacy blur in iOS app switcher
                if scenePhase != .active && appState.isAuthenticated && biometric.isEnabled {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .ignoresSafeArea()
                        .overlay {
                            VStack(spacing: 12) {
                                Image(systemName: "lock.shield.fill")
                                    .font(.system(size: 44))
                                    .foregroundStyle(.secondary)
                                Text("XantinBot")
                                    .font(.headline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                }
            }
            .preferredColorScheme(appState.preferredColorScheme)
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .background {
                    biometric.lockIfEnabled()
                } else if newPhase == .active && appState.isAuthenticated && biometric.isEnabled && !biometric.isUnlocked {
                    Task { await biometric.authenticate() }
                }
            }
            .task {
                if appState.isAuthenticated && biometric.isEnabled && !biometric.isUnlocked {
                    await biometric.authenticate()
                }
            }
        }
    }
}

// MARK: - Lock Screen

struct LockScreenView: View {
    let biometric: BiometricAuthManager

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "faceid")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(.tint)
            VStack(spacing: 6) {
                Text("XantinBot защищён")
                    .font(.title2.weight(.bold))
                Text("Разблокируйте с помощью \(biometric.biometryName)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let err = biometric.lastError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }
            Button {
                Task { await biometric.authenticate() }
            } label: {
                Label("Разблокировать", systemImage: "lock.open.fill")
                    .font(.headline)
                    .frame(maxWidth: 260)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }
}

// MARK: - PIN Login Screen

struct LoginView: View {
    @Environment(AppState.self) private var appState
    @State private var pin: String = ""
    @State private var serverURL: String = SharedCache.baseURLString
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?
    @State private var showServerField: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "sparkles.rectangle.stack.fill")
                            .font(.system(size: 48))
                            .foregroundStyle(.tint)
                        Text("XantinBot")
                            .font(.largeTitle.weight(.bold))
                        Text("Введите PIN-код для входа")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .listRowBackground(Color.clear)
                }

                Section("Авторизация") {
                    SecureField("PIN-код", text: $pin)
                        .keyboardType(.numberPad)
                        .textContentType(.password)
                        .monospacedDigit()

                    if showServerField {
                        TextField("URL сервера", text: $serverURL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(.subheadline)
                    }
                }

                Section {
                    Button {
                        Task { await submitLogin() }
                    } label: {
                        HStack {
                            Spacer()
                            if isLoading {
                                ProgressView()
                            } else {
                                Text("Войти")
                                    .font(.headline)
                            }
                            Spacer()
                        }
                    }
                    .disabled(pin.trimmingCharacters(in: .whitespaces).isEmpty || isLoading)
                }

                Section {
                    Button(showServerField ? "Скрыть адрес сервера" : "Изменить адрес сервера") {
                        withAnimation { showServerField.toggle() }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Вход")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func submitLogin() async {
        isLoading = true
        errorMessage = nil
        SharedCache.baseURLString = serverURL
        do {
            try await APIClient.shared.login(pin: pin.trimmingCharacters(in: .whitespaces))
            await MainActor.run {
                appState.isAuthenticated = true
                isLoading = false
            }
        } catch {
            await MainActor.run {
                errorMessage = error.localizedDescription
                isLoading = false
            }
        }
    }
}
