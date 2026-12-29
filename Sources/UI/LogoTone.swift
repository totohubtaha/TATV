import SwiftUI

/// Redraws a logo in one dark tone, like a watermark: light parts stay strong and coloured plates turn faint.
enum LogoTone {
    private static let tone = (r: 150.0, g: 163.0, b: 184.0)
    static let color = Color(red: tone.r / 255, green: tone.g / 255, blue: tone.b / 255)

    static func draw(_ image: CGImage) -> UIImage? {
        let (w, h) = (image.width, image.height)
        guard w > 1, h > 1, let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let raw = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let p = raw.bindMemory(to: UInt8.self, capacity: w * h * 4)
        func alpha(_ i: Int) -> Double { Double(p[i * 4 + 3]) / 255 }
        func light(_ i: Int) -> Double {
            let a = Double(p[i * 4 + 3])
            return a == 0 ? 0 : min(1, (0.2126 * Double(p[i * 4]) + 0.7152 * Double(p[i * 4 + 1]) + 0.0722 * Double(p[i * 4 + 2])) / a)
        }
        // The range of brightness, leaving out the extreme 2% at each end.
        var counts = [Int](repeating: 0, count: 256), total = 0
        for i in 0..<(w * h) where alpha(i) > 0.5 { counts[Int(light(i) * 255)] += 1; total += 1 }
        guard total > 0 else { return nil }
        func level(_ share: Double) -> Double {
            var sum = 0
            for (v, n) in counts.enumerated() { sum += n; if Double(sum) >= share * Double(total) { return Double(v) / 255 } }
            return 1
        }
        let (low, high) = (level(0.02), level(0.98))
        // A logo saved on a plain white or black sheet loses the sheet.
        let corners = [0, w - 1, (h - 1) * w, h * w - 1]
        let sheet = light(corners[0])
        let boxed = corners.allSatisfy { alpha($0) > 0.9 && abs(light($0) - sheet) < 0.06 } && (sheet > 0.85 || sheet < 0.08) && high - low > 0.18
        let reach = max(high - sheet, sheet - low, 0.01)
        for i in 0..<(w * h) {
            let a = alpha(i)
            var strength = 1.0
            if boxed { strength = min(1, abs(light(i) - sheet) / reach * 1.25) } else if high - low > 0.18 { strength = 0.26 + 0.74 * min(max((light(i) - low) / (high - low), 0), 1) }
            let out = a * strength * 0.92
            p[i * 4] = UInt8(tone.r * out); p[i * 4 + 1] = UInt8(tone.g * out); p[i * 4 + 2] = UInt8(tone.b * out); p[i * 4 + 3] = UInt8(255 * out)
        }
        return context.makeImage().map { UIImage(cgImage: $0) }
    }
}
