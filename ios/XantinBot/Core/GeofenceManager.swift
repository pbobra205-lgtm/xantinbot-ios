import CoreLocation
import Foundation
import Observation
import UserNotifications

@Observable
final class GeofenceManager: NSObject, CLLocationManagerDelegate {
    static let shared = GeofenceManager()

    private let manager = CLLocationManager()
    private let enabledKey = "xantin_geofence_enabled"

    // Default Saint Petersburg coordinates:
    // ГПБ №3 им. Скворцова-Степанова (Фермское ш., 36)
    static let hospitalCoord = CLLocationCoordinate2D(latitude: 59.9972, longitude: 30.2896)
    // БГТУ «ВОЕНМЕХ» (1-я Красноармейская ул., 1)
    static let universityCoord = CLLocationCoordinate2D(latitude: 59.9163, longitude: 30.3168)

    var isEnabled: Bool {
        get { SharedCache.sharedDefaults.bool(forKey: enabledKey) }
        set {
            SharedCache.sharedDefaults.set(newValue, forKey: enabledKey)
            if newValue {
                enableMonitoring()
            } else {
                disableMonitoring()
            }
        }
    }

    var authorizationStatusText: String {
        switch manager.authorizationStatus {
        case .authorizedAlways: return "Активно (всегда)"
        case .authorizedWhenInUse: return "Только при использовании"
        case .denied, .restricted: return "Запрещено в Настройках"
        default: return "Не запрошено"
        }
    }

    private override init() {
        super.init()
        manager.delegate = self
        if isEnabled {
            registerRegions()
        }
    }

    func enableMonitoring() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestAlwaysAuthorization()
        } else {
            registerRegions()
        }
    }

    func disableMonitoring() {
        for region in manager.monitoredRegions {
            manager.stopMonitoring(for: region)
        }
    }

    private func registerRegions() {
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        disableMonitoring()

        let hospital = CLCircularRegion(
            center: Self.hospitalCoord,
            radius: 180,
            identifier: "xantin_geo_hospital"
        )
        hospital.notifyOnEntry = true
        hospital.notifyOnExit = false

        let university = CLCircularRegion(
            center: Self.universityCoord,
            radius: 180,
            identifier: "xantin_geo_university"
        )
        university.notifyOnEntry = true
        university.notifyOnExit = false

        manager.startMonitoring(for: hospital)
        manager.startMonitoring(for: university)
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if isEnabled && (manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse) {
            registerRegions()
        }
    }

    func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        let content = UNMutableNotificationContent()
        content.sound = .default

        if region.identifier == "xantin_geo_hospital" {
            content.title = "Вы в ГПБ №3"
            content.body = "Откройте XantinBot для чек-листа смены и запуска Live Activity."
        } else if region.identifier == "xantin_geo_university" {
            content.title = "Вы в БГТУ «ВОЕНМЕХ»"
            content.body = "Проверьте аудиторию следующей пары и дедлайны в XantinBot."
        } else {
            return
        }

        let req = UNNotificationRequest(
            identifier: "xantin_geo_notif_\(region.identifier)_\(Int(Date().timeIntervalSince1970))",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(req)
    }
}
