import Foundation

/// Hand-drawn pixels. Each character is one pixel; `.` is transparent.
enum IslandSprites {
    static let salamander = [
        "..............####...",
        ".............#oooo#..",
        "##....#######oo*#oo#.",
        "#o#.##oo*oo*ooooooo#.",
        "#oo##oooooooooooo##..",
        ".#oooo*ooo*oooo##....",
        "..###oo####oo##......",
        "....#o#...#oo#.......",
        "....###...####......."
    ]

    static let palm = [
        ".##..##..",
        "##o##o##.",
        "#.#oo#.##",
        "..#o##..#",
        ".##o.#...",
        ".#.o.....",
        "...o.....",
        "..o......",
        "..o......",
        "..o......",
        "..o......"
    ]

    /// The menu-bar fan, in the two positions an eighth of a turn apart.
    static let fan = [
        [
            "....#....",
            "...##....",
            "....##...",
            "#...#....",
            "##.###.##",
            "....#...#",
            "...##....",
            "....##...",
            "....#...."
        ],
        [
            ".........",
            ".##...#..",
            ".##..##..",
            "...##....",
            "...###...",
            "....##...",
            "..##..##.",
            "..#...##.",
            "........."
        ]
    ]
}
