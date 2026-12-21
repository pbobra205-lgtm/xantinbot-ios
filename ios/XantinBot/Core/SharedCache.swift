import Foundation

enum AppThemeOption: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Система"
        case .light: return "Светлая"
        case .dark: return "Тёмная"
        }
    }
}

enum SharedCache {
    static let appGroupID = "group.bbf1e3181bd63fd1.1"
    static let defaultBaseURL = "https://purely-brawny-hare.cloudpub.ru"

    private static let baseURLKey = "xantin_base_url"
    private static let themeKey = "xantin_theme_option"
    private static let faceIDKey = "xantin_face_id_enabled"
    private static let notifLoansKey = "xantin_notif_loans"
    private static let notifShiftsKey = "xantin_notif_shifts"
    private static let notifEveningKey = "xantin_notif_evening"

    static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    private static var cacheDirectory: URL {
        var dir: URL
        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            dir = groupURL.appendingPathComponent("Cache", isDirectory: true)
        } else {
            dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("XantinBotCache", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try? dir.setResourceValues(resourceValues)
        return dir
    }

    static func normalizedHTTPSBaseURL(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard var comps = URLComponents(string: trimmed),
              comps.scheme?.lowercased() == "https",
              let host = comps.host, !host.isEmpty else {
            return nil
        }
        comps.query = nil
        comps.fragment = nil
        return comps.url?.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    static var baseURLString: String {
        get {
            if let stored = sharedDefaults.string(forKey: baseURLKey),
               let valid = normalizedHTTPSBaseURL(stored) {
                return valid
            }
            return defaultBaseURL
        }
        set {
            if let valid = normalizedHTTPSBaseURL(newValue) {
                sharedDefaults.set(valid, forKey: baseURLKey)
            } else {
                sharedDefaults.set(defaultBaseURL, forKey: baseURLKey)
            }
        }
    }

    static var themeOption: AppThemeOption {
        get {
            AppThemeOption(rawValue: sharedDefaults.string(forKey: themeKey) ?? "system") ?? .system
        }
        set {
            sharedDefaults.set(newValue.rawValue, forKey: themeKey)
        }
    }

    static var faceIDEnabled: Bool {
        get { sharedDefaults.bool(forKey: faceIDKey) }
        set { sharedDefaults.set(newValue, forKey: faceIDKey) }
    }

    static var notifyLoans: Bool {
        get { sharedDefaults.object(forKey: notifLoansKey) as? Bool ?? true }
        set { sharedDefaults.set(newValue, forKey: notifLoansKey) }
    }

    static var notifyShifts: Bool {
        get { sharedDefaults.object(forKey: notifShiftsKey) as? Bool ?? true }
        set { sharedDefaults.set(newValue, forKey: notifShiftsKey) }
    }

    static var notifyEveningHealth: Bool {
        get { sharedDefaults.object(forKey: notifEveningKey) as? Bool ?? true }
        set { sharedDefaults.set(newValue, forKey: notifEveningKey) }
    }

    // MARK: - Stale-While-Revalidate JSON Cache

    static func save<T: Encodable>(_ value: T, forKey key: String) {
        let url = cacheDirectory.appendingPathComponent("\(key).json")
        if let data = try? JSONEncoder().encode(value) {
            let opts: Data.WritingOptions = (key == "dashboard")
                ? [.atomic]
                : [.atomic, .completeFileProtection]
            try? data.write(to: url, options: opts)
        }
    }

    static func load<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
        let url = cacheDirectory.appendingPathComponent("\(key).json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func clearAllCache() {
        let fm = FileManager.default
        if let files = try? fm.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: nil) {
            for f in files {
                try? fm.removeItem(at: f)
            }
        }
    }
}
