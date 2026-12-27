import Foundation

/// A picture in memory. One pixel is one 32-bit word whose bytes are red,
/// green, blue and alpha, so painting a pixel is one assignment.
struct PixelBitmap: Equatable, Sendable {
    let width: Int
    let height: Int
    private(set) var pixels: [UInt32]

    init(width: Int, height: Int, fill hex: UInt32) {
        self.width = width
        self.height = height
        pixels = [UInt32](repeating: Self.word(hex), count: width * height)
    }

    /// 0xRRGGBB as an opaque pixel. Every Mac is little-endian.
    @inline(__always)
    static func word(_ hex: UInt32) -> UInt32 {
        0xff00_0000 | (hex & 0xff) << 16 | (hex & 0xff00) | (hex >> 16) & 0xff
    }

    @inline(__always)
    mutating func put(_ x: Int, _ y: Int, word: UInt32) {
        guard x >= 0, y >= 0, x < width, y < height else { return }
        pixels[y * width + x] = word
    }

    mutating func sprite(_ rows: [String], x: Int, y: Int, inks: [Character: UInt32]) {
        for (row, line) in rows.enumerated() {
            for (column, character) in line.enumerated() {
                if let ink = inks[character] { put(x + column, y + row, word: Self.word(ink)) }
            }
        }
    }

    subscript(x: Int, y: Int) -> UInt32 { pixels[y * width + x] }
}

/// A picture that moves. The view owns the clock: it calls `advance` on every
/// tick while `isMoving`, and stops the clock otherwise.
protocol PixelScene: Sendable {
    associatedtype State: Equatable & Sendable

    init(_ state: State)
    var state: State { get }
    var isMoving: Bool { get }
    mutating func show(_ state: State)
    mutating func advance()
    /// Ends every transition at once, for a picture that must not move.
    mutating func settle()
    mutating func draw(width: Int, height: Int) -> PixelBitmap
    /// A click on one pixel of the last picture. True when something answered.
    mutating func touch(x: Int, y: Int) -> Bool
}

extension PixelScene {
    mutating func touch(x: Int, y: Int) -> Bool { false }
}
