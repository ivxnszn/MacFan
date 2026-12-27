import Foundation

/// The fan of the pocket machine. It turns as fast as the real ones and stands
/// still when they do.
struct FanScene: PixelScene {
    struct State: Equatable, Sendable {
        /// Fan speed now, from 0 to 1.
        var speed = 0.0
    }

    static let side = 36
    private static let blades = 7.0

    private(set) var state: State
    private var turn = 0.15

    init(_ state: State) { self.state = state }

    var isMoving: Bool { state.speed > 0 }

    mutating func show(_ next: State) { state = next }

    /// Less than half a blade a frame, or the eye sees it turn backwards.
    mutating func advance() {
        guard isMoving else { return }
        turn = (turn + 0.1 + min(1, state.speed) * 0.32).truncatingRemainder(dividingBy: 1)
    }

    mutating func settle() {}

    func draw(width: Int, height: Int) -> PixelBitmap {
        let middle = Double(min(width, height) - 1) / 2, scale = 17.5 / max(1, middle)
        let hub = PixelBitmap.word(0xff6a3d), well = PixelBitmap.word(0x1c1b2b), rim = PixelBitmap.word(0x4a4670)
        let edge = PixelBitmap.word(0xffffff), blade = PixelBitmap.word(0xc9c4f2), gap = PixelBitmap.word(0x2c2a44)
        var picture = PixelBitmap(width: width, height: height, fill: 0x1c1b2b)
        for y in 0..<height {
            for x in 0..<width {
                let across = (Double(x) - Double(width - 1) / 2) * scale, down = (Double(y) - Double(height - 1) / 2) * scale
                let radius = hypot(across, down)
                guard radius <= 17.6 else { continue }
                let angle = atan2(down, across) / (.pi * 2) * Self.blades + radius * 0.075 - turn
                let phase = angle - angle.rounded(.down)
                let color = switch radius {
                case ..<4: hub
                case ..<5.2: well
                case 16.4...: rim
                default: phase < 0.14 ? edge : phase < 0.5 ? blade : gap
                }
                picture.put(x, y, word: color)
            }
        }
        return picture
    }
}
