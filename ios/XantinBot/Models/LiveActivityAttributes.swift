import ActivityKit
import Foundation

struct XantinLiveActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var mode: String        // "shift", "class", "sleep"
        var title: String
        var subtitle: String
        var startDate: Date
        var endDate: Date
        var metricText: String
    }

    var activityTag: String
}
