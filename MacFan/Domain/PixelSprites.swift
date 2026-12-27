import Foundation

/// Hand-drawn pixels. Each character is one pixel; `.` is transparent.
enum PixelSprites {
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

    /// The other half of its stride.
    static let salamanderStride = Array(salamander.prefix(6)) + [
        "..##oo####ooo##......",
        ".#oo#.....#oo#.......",
        ".###.......####......"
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
