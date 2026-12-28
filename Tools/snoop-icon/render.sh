#!/bin/zsh
# Render the Snoop icon SVGs into every asset catalogue (macOS only).
set -euo pipefail
cd "${0:A:h}/../.."
png() { # svg, side, output: an opaque PNG, as Apple requires for app icons
  swift - "$1" "$2" "$3" <<'SWIFT'
import AppKit
let a = CommandLine.arguments, side = Int(a[2])!
let image = NSImage(contentsOfFile: a[1])!
let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.interpolationQuality = .high
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
try NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: a[3]))
SWIFT
}
icon=Tools/snoop-icon/icon.svg
ios=StrandiOS/Resources/Assets.xcassets
png $icon 1024 $ios/AppIcon.appiconset/icon_1024.png
png Tools/snoop-icon/icon-navy.svg 1024 $ios/AppIcon-Navy.appiconset/icon_1024.png
cp $ios/AppIcon.appiconset/icon_1024.png NOOPWatch/Assets.xcassets/AppIcon.appiconset/AppIcon1024.png
mac=Strand/Resources/Assets.xcassets/AppIcon.appiconset
for side in 16 32 128 256 512; do
  png $icon $side $mac/icon_${side}x${side}.png
  png $icon $((side * 2)) "$mac/icon_${side}x${side}@2x.png"
done
