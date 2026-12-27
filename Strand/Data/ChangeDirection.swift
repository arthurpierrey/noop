import Foundation

/// Which way a change reads once it has been formatted. A chip takes its sign, arrow and colour from
/// this rather than from the raw difference, so a move too small to print is not shown as "−0" in the
/// colour of a decline. Twin of Android `changeSign`.
enum ChangeDirection: Equatable {
    case up, down, unchanged

    /// - Parameter format: renders a magnitude exactly as the chip prints it.
    init(_ delta: Double, format: (Double) -> String) {
        if delta == 0 || !delta.isFinite || format(abs(delta)) == format(0) {
            self = .unchanged
        } else {
            self = delta > 0 ? .up : .down
        }
    }

    /// The prefix printed before the magnitude. Empty when nothing moved.
    var sign: String {
        switch self {
        case .up:        return "+"
        case .down:      return "−"
        case .unchanged: return ""
        }
    }

    /// The arrow used by the behaviour-effect cards.
    var arrow: String {
        switch self {
        case .up:        return "↑"
        case .down:      return "↓"
        case .unchanged: return "→"
        }
    }

    /// The two formats most chips use.
    static func wholeNumber(_ magnitude: Double) -> String { "\(Int(magnitude.rounded()))" }
    static func oneDecimal(_ magnitude: Double) -> String { String(format: "%.1f", locale: AppLanguage.displayNumberLocale, magnitude) }
}
