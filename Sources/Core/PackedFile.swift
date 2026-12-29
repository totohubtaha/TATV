import Foundation

/// Keeps a bundled file from being usable outside the app, as the typeface's licence asks.
enum PackedFile {
    static func transform(_ data: Data) -> Data {
        var state: UInt64 = 0x7441_5456_2D66_6F6E
        var out = [UInt8](data)
        var i = 0
        while i < out.count {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
            for shift in 0..<8 where i + shift < out.count { out[i + shift] ^= UInt8(truncatingIfNeeded: z >> (UInt64(shift) * 8)) }
            i += 8
        }
        return Data(out)
    }
}
