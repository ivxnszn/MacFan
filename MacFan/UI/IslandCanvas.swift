import AppKit
import SwiftUI

enum IslandImage {
    static func cgImage(from bitmap: IslandEngine.Bitmap) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bitmap.pixels) as CFData) else { return nil }
        return CGImage(
            width: bitmap.width,
            height: bitmap.height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bitmap.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    /// The menu-bar fan. A template image, so macOS picks the right contrast.
    static func menuBarFan(frame: Int) -> NSImage {
        let rows = IslandSprites.fan[abs(frame) % IslandSprites.fan.count]
        let pixel: CGFloat = 2, side = CGFloat(rows.count) * pixel
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            NSColor.black.setFill()
            for (y, row) in rows.enumerated() {
                for (x, character) in row.enumerated() where character == "#" {
                    NSRect(x: CGFloat(x) * pixel, y: CGFloat(y) * pixel, width: pixel, height: pixel).fill()
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// The living island. It is as wide as its container and always the same
/// height, and it animates in AppKit so a frame never rebuilds a SwiftUI view.
struct IslandCanvas: View {
    static let height = CGFloat(IslandEngine.height * IslandEngine.pixelScale)

    let state: IslandEngine.State
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var celebratesUntil = Date.distantPast

    var body: some View {
        IslandAnimation(
            state: state,
            isStill: reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled || UITestScenario.keepsStill,
            celebratesUntil: celebratesUntil
        )
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .overlay(alignment: .bottomTrailing) {
            if celebratesUntil > .now {
                Text(LocalizedCopy.text("The salamander noticed."))
                    .font(.pixel(19))
                    .foregroundStyle(PixelTheme(mood: state.mood).bright)
                    .padding(12)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .macFanSalamanderNoticed)) { _ in
            celebratesUntil = Date().addingTimeInterval(12)
        }
        .task(id: celebratesUntil) {
            // Ends the caption even if no reading arrives in the meantime.
            let remaining = celebratesUntil.timeIntervalSinceNow
            guard remaining > 0 else { return }
            try? await Task.sleep(for: .seconds(remaining))
            if !Task.isCancelled { celebratesUntil = .distantPast }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(description)
    }

    private var description: String {
        guard state.mood != .silent, let celsius = state.cpuCelsius else {
            return LocalizedCopy.text("Volcanic island, grey because the temperature sensor is silent")
        }
        let pressure = LocalizedCopy.text(state.thermalPressure ? "macOS reports thermal pressure" : "no thermal pressure reported")
        return LocalizedCopy.format("Volcanic island, CPU at %@, %@", TemperatureUnit.current.degreesWithUnit(celsius), pressure)
    }
}

private struct IslandAnimation: NSViewRepresentable {
    let state: IslandEngine.State
    let isStill: Bool
    let celebratesUntil: Date

    func makeNSView(context: Context) -> IslandView { IslandView() }

    func updateNSView(_ view: IslandView, context: Context) {
        view.apply(state: state, isStill: isStill, celebratesUntil: celebratesUntil)
    }
}

final class IslandView: NSView {
    private static let framesPerSecond = 8.0

    private var renderer = IslandRenderer()
    private var motion = IslandEngine.Motion()
    private var state = IslandEngine.State.previewMute
    private var isStill = true
    private var celebratesUntil = Date.distantPast
    private var timer: Timer?
    private var drawnWidth = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.magnificationFilter = .nearest
        layer?.minificationFilter = .nearest
        layer?.contentsGravity = .left
        layer?.masksToBounds = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(visibilityChanged),
            name: NSWindow.didChangeOcclusionStateNotification,
            object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func apply(state: IslandEngine.State, isStill: Bool, celebratesUntil: Date) {
        let changed = state != self.state || celebratesUntil != self.celebratesUntil
        self.state = state
        self.celebratesUntil = celebratesUntil
        if isStill != self.isStill {
            self.isStill = isStill
            updateTimer()
        }
        if changed || drawnWidth == 0 { draw() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateTimer()
        draw()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        draw()
    }

    override func layout() {
        super.layout()
        if sceneWidth != drawnWidth { draw() }
    }

    override func mouseDown(with event: NSEvent) {
        let clicked = convert(event.locationInWindow, from: nil)
        let point = CGPoint(x: clicked.x, y: bounds.height - clicked.y)
        let scale = CGFloat(IslandEngine.pixelScale)
        let home = IslandEngine.salamanderFrame(width: sceneWidth)
        guard !isStill, home.x.contains(Int(point.x / scale)), home.y.contains(Int(point.y / scale)) else {
            super.mouseDown(with: event)
            return
        }
        motion.sinceGreeting = 0
        draw()
    }

    @objc private func visibilityChanged(_ notification: Notification) {
        guard notification.object as? NSWindow === window else { return }
        updateTimer()
    }

    /// Covered, minimized or closed windows cost nothing. Leaving the window
    /// also ends the timer.
    private func updateTimer() {
        let shouldRun = !isStill && window?.occlusionState.contains(.visible) == true
        guard shouldRun != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard shouldRun else { return }
        let timer = Timer(timeInterval: 1 / Self.framesPerSecond, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.03
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        motion.advance(state)
        draw()
    }

    private var sceneWidth: Int { Int((bounds.width / CGFloat(IslandEngine.pixelScale)).rounded(.up)) }

    private func draw() {
        let width = sceneWidth
        guard width > 0 else { return }
        drawnWidth = width
        let now = Date()
        motion.celebrating = !isStill && (now < celebratesUntil || IslandSecrets.isElevenEleven(now))
        let image = IslandImage.cgImage(from: renderer.render(state, motion: motion, width: width))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contentsScale = 1 / CGFloat(IslandEngine.pixelScale)
        layer?.contents = image
        CATransaction.commit()
    }
}

extension IslandEngine.State {
    @MainActor
    static func live(thermal: ThermalLiveState, memoryPercent: Double?, listeningPortCount: Int) -> IslandEngine.State {
        let fans = thermal.snapshot.fans
        return IslandEngine.State(
            cpuCelsius: thermal.measuredCPUCelsius,
            fanRPM: thermal.snapshot.averageActualRPM,
            fanMaximumRPM: fans.map(\.maximumRPM).max(),
            memoryPressure: memoryPercent.map { $0 / 100 },
            listeningPortCount: listeningPortCount,
            thermalPressure: thermal.isUnderPressure,
            hasFan: !fans.isEmpty,
            mood: thermal.mood
        )
    }
}
