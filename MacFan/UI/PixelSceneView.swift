import AppKit
import SwiftUI

enum PixelImage {
    static func cgImage(from bitmap: PixelBitmap) -> CGImage? {
        guard let provider = CGDataProvider(data: bitmap.pixels.withUnsafeBytes { Data($0) } as CFData) else { return nil }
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
        let rows = PixelSprites.fan[abs(frame) % PixelSprites.fan.count]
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

/// A moving picture. It animates in AppKit, so a frame never rebuilds a SwiftUI
/// view, and its clock runs only while something in the picture moves.
struct PixelSceneView<Picture: PixelScene>: NSViewRepresentable {
    let state: Picture.State
    /// The side of one pixel, in points.
    let pixel: CGFloat
    /// A click that no one in the picture answered, from the top left, in points.
    var onClick: ((CGPoint) -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ type: Picture.Type, state: Picture.State, pixel: CGFloat, onClick: ((CGPoint) -> Void)? = nil) {
        self.state = state
        self.pixel = pixel
        self.onClick = onClick
    }

    private var isStill: Bool {
        reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled || UITestScenario.keepsStill
    }

    func makeNSView(context: Context) -> PixelSceneLayerView {
        PixelSceneLayerView(scene: Picture(state), pixel: pixel)
    }

    func updateNSView(_ view: PixelSceneLayerView, context: Context) {
        view.onClick = onClick
        view.show(state, as: Picture.self, isStill: isStill)
    }
}

final class PixelSceneLayerView: NSView {
    private static let framesPerSecond = 10.0

    private var scene: any PixelScene
    private let pixel: CGFloat
    private var isStill = true
    private var timer: Timer?
    private var drawnSize = CGSize.zero
    var onClick: ((CGPoint) -> Void)?

    init(scene: any PixelScene, pixel: CGFloat) {
        self.scene = scene
        self.pixel = pixel
        super.init(frame: .zero)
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

    func show<Picture: PixelScene>(_ state: Picture.State, as type: Picture.Type, isStill: Bool) {
        guard var next = scene as? Picture else { return }
        let changed = next.state != state || isStill != self.isStill || drawnSize == .zero
        guard changed else { return }
        if next.state != state { next.show(state) }
        if isStill { next.settle() }
        scene = next
        self.isStill = isStill
        updateTimer()
        draw()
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
        if bounds.size != drawnSize { draw() }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if !isStill, scene.touch(x: Int(point.x / pixel), y: Int((bounds.height - point.y) / pixel)) {
            updateTimer()
        } else if let onClick {
            onClick(CGPoint(x: point.x, y: bounds.height - point.y))
        } else {
            super.mouseDown(with: event)
        }
    }

    /// Under the title bar a press would move the window instead of answering.
    override var mouseDownCanMoveWindow: Bool { onClick == nil }

    @objc private func visibilityChanged(_ notification: Notification) {
        guard notification.object as? NSWindow === window else { return }
        updateTimer()
    }

    /// Covered, minimized or closed windows cost nothing, and neither does a
    /// picture at rest. Leaving the window also ends the timer.
    private func updateTimer() {
        let shouldRun = !isStill && scene.isMoving && window?.occlusionState.contains(.visible) == true
        guard shouldRun != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard shouldRun else { return }
        let timer = Timer(timeInterval: 1 / Self.framesPerSecond, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        scene.advance()
        draw()
        if !scene.isMoving { updateTimer() }
    }

    private func draw() {
        let width = Int((bounds.width / pixel).rounded(.up)), height = Int((bounds.height / pixel).rounded())
        guard width > 0, height > 0 else { return }
        drawnSize = bounds.size
        let image = PixelImage.cgImage(from: scene.draw(width: width, height: height))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contentsScale = 1 / pixel
        layer?.contents = image
        CATransaction.commit()
    }
}
