import AppKit
import SwiftUI

enum IslandImage {
    static func cgImage(from bitmap: IslandEngine.Bitmap) -> CGImage? {
        let width = bitmap.width
        let height = bitmap.height
        let data = Data(bitmap.pixels)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    static func nsImage(from bitmap: IslandEngine.Bitmap, pointScale: Int = IslandEngine.pixelScale) -> NSImage {
        guard let cgImage = cgImage(from: bitmap) else {
            return NSImage(size: NSSize(width: bitmap.width * pointScale, height: bitmap.height * pointScale))
        }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: bitmap.width * pointScale, height: bitmap.height * pointScale))
        image.cacheMode = .never
        return image
    }
}

/// The island animates in AppKit so an 8 fps frame does not rebuild the popover.
struct IslandCanvas: View {
    let state: IslandEngine.State
    var animated: Bool
    var displayHeight: CGFloat = CGFloat(IslandEngine.height * IslandEngine.pixelScale)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var mood = 0
    @State private var keyboardNotice = false

    var body: some View {
        let motionOff = reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled || !animated
        IslandAnimationRepresentable(
            state: drawnState,
            motionOff: motionOff,
            keyboardNotice: keyboardNotice,
            onTap: {
                mood = IslandSecrets.nextMood(mood)
                IslandEncounterJournal.record("salamander")
            },
            onKeyboardNotice: {
                keyboardNotice = true
                mood = 2
            }
        )
        .frame(
            width: CGFloat(IslandEngine.width * IslandEngine.pixelScale),
            height: displayHeight
        )
        .accessibilityLabel(accessibilityText)
    }

    private var drawnState: IslandEngine.State {
        var drawn = state
        drawn.salamanderMood = mood
        return drawn
    }

    private var accessibilityText: String {
        if state.stale || state.cpuCelsius == nil {
            return LocalizedCopy.text("Island unavailable, sensor silent or reading stale")
        }
        let temp = Int((state.cpuCelsius ?? 0).rounded())
        let pressure = state.thermalPressure ? LocalizedCopy.text("macOS reports thermal pressure") : LocalizedCopy.text("no thermal pressure reported")
        return LocalizedCopy.format("Volcanic island, CPU %d degrees, %@", temp, pressure)
    }
}

private struct IslandAnimationRepresentable: NSViewRepresentable {
    var state: IslandEngine.State
    var motionOff: Bool
    var keyboardNotice: Bool
    var onTap: () -> Void
    var onKeyboardNotice: () -> Void

    func makeNSView(context: Context) -> IslandAnimationView {
        let view = IslandAnimationView()
        view.onTap = onTap
        view.onKeyboardNotice = onKeyboardNotice
        view.apply(state: state, motionOff: motionOff, keyboardNotice: keyboardNotice)
        return view
    }

    func updateNSView(_ view: IslandAnimationView, context: Context) {
        view.onTap = onTap
        view.onKeyboardNotice = onKeyboardNotice
        view.apply(state: state, motionOff: motionOff, keyboardNotice: keyboardNotice)
    }
}

final class IslandAnimationView: NSView {
    var onTap: (() -> Void)?
    var onKeyboardNotice: (() -> Void)?

    private var state = IslandEngine.State.previewMute
    private var motionOff = true
    private var keyboardNotice = false
    private var timer: Timer?
    private var lastFrame = -1
    private var lastState: IslandEngine.State?
    private let caption = NSTextField(labelWithString: "")
    private var noticeObserver: NSObjectProtocol?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.magnificationFilter = .nearest
        layer?.minificationFilter = .nearest
        caption.font = .systemFont(ofSize: 11)
        caption.textColor = NSColor.secondaryLabelColor
        caption.alignment = .center
        caption.isHidden = true
        caption.translatesAutoresizingMaskIntoConstraints = false
        addSubview(caption)
        NSLayoutConstraint.activate([
            caption.centerXAnchor.constraint(equalTo: centerXAnchor),
            caption.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4)
        ])
        noticeObserver = NotificationCenter.default.addObserver(
            forName: .macFanSalamanderNoticed,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.onKeyboardNotice?()
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    required init?(coder: NSCoder) {
        nil
    }

    deinit {
        timer?.invalidate()
        if let noticeObserver {
            NotificationCenter.default.removeObserver(noticeObserver)
        }
    }

    override var isFlipped: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateTimer()
        drawCurrentFrame(force: true)
    }

    override func mouseDown(with event: NSEvent) {
        onTap?()
    }

    func apply(state: IslandEngine.State, motionOff: Bool, keyboardNotice: Bool) {
        let stateChanged = state != self.state
        let motionChanged = motionOff != self.motionOff
        self.state = state
        self.motionOff = motionOff
        self.keyboardNotice = keyboardNotice
        if motionChanged { updateTimer() }
        if stateChanged || motionChanged { drawCurrentFrame(force: true) }
        updateCaption()
    }

    private func updateTimer() {
        timer?.invalidate()
        timer = nil
        guard window != nil, !motionOff else { return }
        let timer = Timer(timeInterval: 1.0 / 8.0, repeats: true) { [weak self] _ in
            self?.drawCurrentFrame(force: false)
        }
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func drawCurrentFrame(force: Bool) {
        let frame = motionOff ? 0 : Int(Date().timeIntervalSinceReferenceDate * 8)
        guard force || frame != lastFrame || state != lastState else {
            updateCaption()
            return
        }
        lastFrame = frame
        lastState = state
        layer?.contents = IslandImage.cgImage(from: IslandEngine.render(state, frame: frame))
        updateCaption()
    }

    private func updateCaption() {
        let show = keyboardNotice || IslandSecrets.isElevenEleven(.now)
        caption.stringValue = show ? LocalizedCopy.text("The salamander noticed.") : ""
        caption.isHidden = !show
    }
}

extension IslandEngine.State {
    static func live(
        snapshot: ThermalSnapshot,
        memoryPressure: Double?,
        thermalStateRaw: Int?,
        listeningPortCount: Int? = nil
    ) -> IslandEngine.State {
        let fans = snapshot.fans
        let rpm = fans.isEmpty ? nil : fans.map(\.actualRPM).reduce(0, +) / Double(fans.count)
        let maxRPM = fans.map(\.maximumRPM).max()
        let stale = snapshot.displayTemperature == nil
        return IslandEngine.State(
            cpuCelsius: snapshot.displayTemperature?.celsius,
            fanRPM: rpm,
            fanMaximumRPM: maxRPM,
            memoryPressure: memoryPressure,
            listeningPortCount: listeningPortCount,
            thermalPressure: ThermalStatusCopy.reportsPressure(thermalStateRaw: thermalStateRaw),
            stale: stale,
            hasFan: !fans.isEmpty,
            salamanderMood: 0
        )
    }
}
