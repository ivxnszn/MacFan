import Foundation

/// Marketing names for Apple silicon model identifiers. Unknown IDs fall back
/// to the raw identifier plus the CPU brand so a new Mac is never blank.
enum MacModelCatalog {
    static let models: [String: (base: String, year: String)] = [
        // MacBook Pro 14/16" Nov 2023 (M3 family)
        "Mac15,3": ("MacBook Pro 14\"", "2023"),
        "Mac15,6": ("MacBook Pro 14\"", "2023"),
        "Mac15,7": ("MacBook Pro 16\"", "2023"),
        "Mac15,8": ("MacBook Pro 14\"", "2023"),
        "Mac15,9": ("MacBook Pro 16\"", "2023"),
        "Mac15,10": ("MacBook Pro 14\"", "2023"),
        "Mac15,11": ("MacBook Pro 16\"", "2023"),
        // MacBook Air
        "Mac15,12": ("MacBook Air 13\"", "2024"),
        "Mac15,13": ("MacBook Air 15\"", "2024"),
        "Mac14,2": ("MacBook Air 13\"", "2022"),
        "Mac14,15": ("MacBook Air 15\"", "2023"),
        "Mac16,12": ("MacBook Air 13\"", "2025"),
        "Mac16,13": ("MacBook Air 15\"", "2025"),
        "Mac17,3": ("MacBook Air 13\"", "2026"),
        "Mac17,4": ("MacBook Air 15\"", "2026"),
        "MacBookAir10,1": ("MacBook Air 13\"", "2020"),
        // MacBook Pro M4 / M5 / M6
        "Mac16,1": ("MacBook Pro 14\"", "2024"),
        "Mac16,6": ("MacBook Pro 14\"", "2024"),
        "Mac16,8": ("MacBook Pro 14\"", "2024"),
        "Mac16,5": ("MacBook Pro 16\"", "2024"),
        "Mac16,7": ("MacBook Pro 16\"", "2024"),
        "Mac17,2": ("MacBook Pro 14\"", "2025"),
        "Mac17,7": ("MacBook Pro 14\"", "2026"),
        "Mac17,9": ("MacBook Pro 14\"", "2026"),
        "Mac17,6": ("MacBook Pro 16\"", "2026"),
        "Mac17,8": ("MacBook Pro 16\"", "2026"),
        "Mac17,11": ("MacBook Pro 14\"", "2026"),
        "Mac17,13": ("MacBook Pro 14\"", "2026"),
        "Mac17,10": ("MacBook Pro 16\"", "2026"),
        "Mac17,12": ("MacBook Pro 16\"", "2026"),
        "Mac18,1": ("MacBook Pro 14\"", "2026"),
        // iMac
        "Mac15,4": ("iMac 24\"", "2023"),
        "Mac15,5": ("iMac 24\"", "2023"),
        "Mac16,2": ("iMac 24\"", "2024"),
        "Mac16,3": ("iMac 24\"", "2024"),
        "Mac18,2": ("iMac 24\"", "2026"),
        // Desktops
        "Mac14,3": ("Mac mini", "2023"),
        "Mac14,12": ("Mac mini", "2023"),
        "Mac16,10": ("Mac mini", "2024"),
        "Mac16,11": ("Mac mini", "2024"),
        "Mac17,16": ("Mac mini", "2026"),
        "Mac18,5": ("Mac mini", "2026"),
        "Mac14,13": ("Mac Studio", "2023"),
        "Mac14,14": ("Mac Studio", "2023"),
        "Mac13,1": ("Mac Studio", "2022"),
        "Mac13,2": ("Mac Studio", "2022"),
        "Mac15,14": ("Mac Studio", "2025"),
        "Mac16,9": ("Mac Studio", "2025"),
        "Mac17,14": ("Mac Studio", "2026"),
        "Mac17,15": ("Mac Studio", "2026"),
        "Macmini9,1": ("Mac mini", "2020"),
        // MacBook Pro M2 2023 / M1 2021
        "Mac14,5": ("MacBook Pro 14\"", "2023"),
        "Mac14,6": ("MacBook Pro 16\"", "2023"),
        "Mac14,9": ("MacBook Pro 14\"", "2023"),
        "Mac14,10": ("MacBook Pro 16\"", "2023"),
        "Mac14,7": ("MacBook Pro 13\"", "2022"),
        "MacBookPro18,1": ("MacBook Pro 16\"", "2021"),
        "MacBookPro18,2": ("MacBook Pro 16\"", "2021"),
        "MacBookPro18,3": ("MacBook Pro 14\"", "2021"),
        "MacBookPro18,4": ("MacBook Pro 14\"", "2021"),
        "MacBookPro17,1": ("MacBook Pro 13\"", "2020")
    ]

    static func friendlyName(model: String, cpuBrand: String) -> String {
        let chip = cpuBrand.replacingOccurrences(of: "Apple ", with: "")
        if let (base, year) = models[model] {
            return "\(base) \(chip) \(year)"
        }
        if chip.isEmpty || chip == model {
            return model
        }
        return "\(model) (\(chip))"
    }
}
