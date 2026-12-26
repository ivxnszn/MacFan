#if canImport(Darwin)
import Darwin

extension String {
    /// Text that a C function writes into a buffer. Nil when it says it failed.
    static func filled(capacity: Int, by write: (UnsafeMutableBufferPointer<CChar>) -> Bool) -> String? {
        withUnsafeTemporaryAllocation(of: CChar.self, capacity: capacity + 1) { buffer in
            buffer.initialize(repeating: 0)
            // The last byte stays zero, whatever the function does.
            guard let start = buffer.baseAddress,
                  write(UnsafeMutableBufferPointer(start: start, count: capacity)) else { return nil }
            return String(cString: start)
        }
    }

    /// A text value of the kernel, such as "hw.model".
    static func sysctl(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        return filled(capacity: size) { sysctlbyname(name, $0.baseAddress, &size, nil, 0) == 0 }
    }
}
#endif
