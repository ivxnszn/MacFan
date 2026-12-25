import Foundation

/// The code-signing requirement the root helper puts on every XPC message.
///
/// MacFan is signed ad hoc, so there is no team to pin. An identifier alone
/// proves nothing: anyone can sign a binary as `local.macfan`. The CDHash names
/// one exact build. The installer records it in the root-owned configuration,
/// and the kernel checks it against the sender's audit token, so a recycled
/// process identifier cannot borrow an earlier approval.
enum HelperClientRequirement {
    static func requirement(identifier: String, cdHash: String) -> String? {
        guard isIdentifier(identifier), isCDHash(cdHash) else { return nil }
        return "identifier \"\(identifier)\" and cdhash H\"\(cdHash)\""
    }

    static func isCDHash(_ value: String) -> Bool {
        value.utf8.count == 40 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private static func isIdentifier(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 46
        }
    }
}
