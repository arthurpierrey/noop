import SwiftUI

// MARK: - BrandMark — the Snoop logo mark
//
// Two eyes peeking over an edge: "to snoop" is to have a nosy look around, and the eyes are the two
// "o"s of the name. Used on onboarding, as the default avatar and in the macOS sidebar. Same drawing as
// the app icon (`Tools/snoop-icon/icon.svg`), cropped to a disc; every length is that file's, on its
// 1024-unit canvas, so the two stay in step. Flat by design: no gradient, shadow or glow.

public struct BrandMark: View {

    /// Edge length of the square mark; everything scales from this.
    public var size: CGFloat

    public init(size: CGFloat = 120) {
        self.size = size
    }

    public var body: some View {
        Canvas { context, canvas in
            let unit = canvas.width / 1024
            func disc(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: (x - radius) * unit, y: (y - radius) * unit,
                                       width: radius * 2 * unit, height: radius * 2 * unit))
            }
            context.clip(to: disc(512, 512, 512))
            context.fill(Path(CGRect(origin: .zero, size: canvas)), with: .color(Color(hex: "#FFCB47")))
            for x: CGFloat in [322, 702] {
                context.fill(disc(x, 560, 178), with: .color(.white))
                context.fill(disc(x + 66, 496, 80), with: .color(Color(hex: "#14161B")))
            }
            context.fill(Path(CGRect(x: 0, y: 590 * unit, width: canvas.width, height: 434 * unit)),
                         with: .color(Color(hex: "#2B2F3A")))
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Snoop"))
        .accessibilityAddTraits(.isImage)
    }
}

#if DEBUG
#Preview("BrandMark — sizes") {
    VStack(spacing: 40) {
        BrandMark(size: 120)
        HStack(spacing: 28) {
            BrandMark(size: 72)
            BrandMark(size: 44)
            BrandMark(size: 28)
        }
    }
    .padding(48)
    .frame(width: 420, height: 460)
    .background(StrandPalette.surfaceBase)
    .preferredColorScheme(.dark)
}
#endif
