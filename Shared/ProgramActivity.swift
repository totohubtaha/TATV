import ActivityKit
import Foundation

/// A programme followed on the Lock Screen and in the Dynamic Island. The system counts the time, so it needs no updates.
struct ProgramActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var start: Date
        var end: Date
    }
    var channel: String
    var itemID: String
    var arabic: Bool
    var accent: [Double]
}
