import SwiftUI

// MARK: - NOOP visual foundation
//
// These tokens describe the visual treatment used by NOOP's existing views. They deliberately
// contain no navigation, state, or domain semantics: screens keep their current hierarchy and data
// bindings, while cards, gauges, typography, and chrome share one maintainable source of truth.

public enum NoopVisualStyle {
    // Neutral, low-chroma surfaces sampled from the supplied dark-mode reference.
    public static let canvas = Color(light: "#F3F4F6", dark: "#1D1E23")
    public static let surface = Color(light: "#FFFFFF", dark: "#2A2C34")
    public static let surfaceTop = Color(light: "#FFFFFF", dark: "#30323B")
    public static let surfaceBottom = Color(light: "#F4F5F7", dark: "#282A31")
    public static let inset = Color(light: "#E8E9ED", dark: "#23252C")

    /// Fill for a control or a metadata chip sitting on a card (secondary buttons, source badges). Needs
    /// its own step: `surfaceTop` is white on light, so it would vanish into the card.
    public static let control = Color(light: "#E8E9ED", dark: "#3A3D47")

    /// The selected segment of a segmented control, one step off the `inset` track.
    public static let segmentSelected = Color(light: "#FFFFFF", dark: "#3D404B")

    public static let border = Color(light: "#D8DAE0", dark: "#373A44")
    public static let borderHighlight = Color(light: "#FFFFFF", dark: "#4B4E59")
    public static let divider = Color(light: "#E4E5E9", dark: "#383A43")

    public static let primaryText = Color(light: "#17181C", dark: "#F7F7FA")
    public static let secondaryText = Color(light: "#555861", dark: "#C3C4CA")
    public static let tertiaryText = Color(light: "#7D808A", dark: "#7D7F88")

    public static let mint = Color(light: "#149A78", dark: "#69DDB8")
    public static let mintDeep = Color(light: "#0D765C", dark: "#13A982")
    public static let mintGlow = Color(light: "#38C99E", dark: "#54E6BD")

    public static let cardRadius: CGFloat = 16
    public static let compactRadius: CGFloat = 12
    public static let pillRadius: CGFloat = 999
    public static let pagePadding: CGFloat = 16
    public static let cardPadding: CGFloat = 16
    public static let itemGap: CGFloat = 12
    public static let sectionGap: CGFloat = 26
}

/// Shared card/panel treatment: one flat, theme-aware fill. The card reads off the step between
/// `surface` and `canvas`, so there is no rim, gradient or shadow to tune per screen.
///
/// `tint` and `elevated` stay in the signature because screens still pass them, but they no longer
/// paint: a metric's colour belongs to its value or its chart, not to the box around it.
public struct NoopPanelSurface: View {
    public var tint: Color?
    public var cornerRadius: CGFloat
    public var elevated: Bool
    public var surfaceOpacity: Double

    public init(
        tint: Color? = nil,
        cornerRadius: CGFloat = NoopVisualStyle.cardRadius,
        elevated: Bool = false,
        surfaceOpacity: Double = 1
    ) {
        self.tint = tint
        self.cornerRadius = cornerRadius
        self.elevated = elevated
        self.surfaceOpacity = surfaceOpacity
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(NoopVisualStyle.surface)
            .opacity(surfaceOpacity)
    }
}

/// Shared edge-to-edge chrome for sheet and split-view headers. Unlike a card it has no
/// rounded outline, but it uses the same surface fill and the divider token.
public struct NoopChromeSurface: View {
    public init() {}

    public var body: some View {
        NoopVisualStyle.surface
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(NoopVisualStyle.divider)
                .frame(height: 0.5)
        }
    }
}

public extension View {
    func noopPanel(
        tint: Color? = nil,
        cornerRadius: CGFloat = NoopVisualStyle.cardRadius,
        elevated: Bool = false,
        surfaceOpacity: Double = 1
    ) -> some View {
        background {
            NoopPanelSurface(
                tint: tint,
                cornerRadius: cornerRadius,
                elevated: elevated,
                surfaceOpacity: surfaceOpacity
            )
        }
    }
}

// MARK: - Text field

public extension View {
    /// The app's text field: plain text on a flat control fill, instead of the platform border that
    /// draws pure black on a dark card.
    func noopTextField() -> some View {
        textFieldStyle(.plain)
            .padding(.horizontal, NoopMetrics.space3)
            .padding(.vertical, NoopMetrics.space2)
            .background(NoopVisualStyle.control, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
