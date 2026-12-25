import CoreGraphics
import Foundation

// Hosted runners start at 1024×768, too small to photograph the dashboard.
// Picks the smallest mode that shows it whole and never fails the build.
//   swift Scripts/ci-widen-display.swift

let display = CGMainDisplayID()
let modes = (CGDisplayCopyAllDisplayModes(display, nil) as? [CGDisplayMode] ?? [])
    .filter { $0.isUsableForDesktopGUI() }
    .sorted { ($0.width, $0.height) < ($1.width, $1.height) }
print("Modes:", modes.map { "\($0.width)x\($0.height)" }.joined(separator: " "))

if let mode = modes.first(where: { $0.width >= 1_440 && $0.height >= 900 }) ?? modes.last {
    // A plain CGDisplaySetDisplayMode is undone as soon as this script exits.
    var change: CGDisplayConfigRef?
    CGBeginDisplayConfiguration(&change)
    CGConfigureDisplayWithDisplayMode(change, display, mode, nil)
    let result = CGCompleteDisplayConfiguration(change, .permanently)
    print("Set \(mode.width)x\(mode.height): \(result == .success ? "done" : "refused (\(result.rawValue))")")
}
print("Now: \(CGDisplayPixelsWide(display))x\(CGDisplayPixelsHigh(display))")
