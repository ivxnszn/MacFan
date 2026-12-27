import Foundation

/// The figures of a liquid-crystal screen, five dots by seven. `#` is a dot.
enum DotDigits {
    static let columns = 5
    static let rows = 7

    /// Every dot of the matrix, which shows through faintly when it is off.
    static func pattern(_ character: Character) -> [String]? {
        switch character {
        case "0": [".###.", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."]
        case "1": ["..#..", ".##..", "#.#..", "..#..", "..#..", "..#..", "#####"]
        case "2": [".###.", "#...#", "....#", "..##.", ".#...", "#....", "#####"]
        case "3": [".###.", "#...#", "....#", "..##.", "....#", "#...#", ".###."]
        case "4": ["...#.", "..##.", ".#.#.", "#..#.", "#####", "...#.", "...#."]
        case "5": ["#####", "#....", "####.", "....#", "....#", "#...#", ".###."]
        case "6": ["..##.", ".#...", "#....", "####.", "#...#", "#...#", ".###."]
        case "7": ["#####", "....#", "...#.", "..#..", ".#...", ".#...", ".#..."]
        case "8": [".###.", "#...#", "#...#", ".###.", "#...#", "#...#", ".###."]
        case "9": [".###.", "#...#", "#...#", ".####", "....#", "...#.", ".##.."]
        case "—", "−", "-": [".....", ".....", ".....", ".###.", ".....", ".....", "....."]
        default: nil
        }
    }

    /// The text set to the right of a fixed number of places, as such a screen
    /// does. Nil is an empty place.
    static func places(_ text: String, count: Int) -> [[String]?] {
        let figures: [[String]?] = text.compactMap(pattern).suffix(count).map(\.self)
        return [[String]?](repeating: nil, count: count - figures.count) + figures
    }
}
