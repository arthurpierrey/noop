import Foundation

/// How a session is tapped through. Nothing here changes a number a set saves.
enum LiftSessionPrefs {
    /// One tap per set: a tap marks the set done, with no tap to start it first. Off by default, because
    /// starting each set is what lets a session time the set and the rest before it.
    static let oneTapKey = "lift.oneTapSets"

    /// A notification on this device when a rest ends. Off by default; turning it on asks for permission.
    static let restAlertKey = "lift.restAlert"

    static func restAlert(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: restAlertKey)
    }

    static func oneTapSets(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: oneTapKey)
    }
}
