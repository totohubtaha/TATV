import Foundation

/// How sharp and how bright a video is, from the file itself, the panel, or its name.
struct VideoFacts: Hashable, Sendable {
    enum Range: String, Sendable { case hdr = "HDR", hdr10 = "HDR10", hlg = "HLG", dolby = "Dolby Vision" }
    var width = 0
    var height = 0
    var range: Range?
    var sound: String?

    /// Films are often cropped, so either side may say it.
    var isUHD: Bool { width >= 3200 || height >= 1900 }
    var isSharp: Bool { isUHD || range != nil }
    var badges: [String] { [isUHD ? "4K" : width >= 1800 || height >= 1000 ? "FHD" : width >= 1200 || height >= 700 ? "HD" : nil, range?.rawValue, sound].compactMap { $0 } }

    init() {}
    init(name: String) {
        // Libraries hold tens of thousands of names, and nearly all of them say nothing.
        guard Self.mayTell(name) else { return }
        let words = Set(ChannelNames.words(name))
        if !words.isDisjoint(with: ["4k", "uhd", "2160p"]) { (width, height) = (3840, 2160) }
        if words.contains("dovi") || words.contains("dv") && (isUHD || words.contains("hdr")) || words.contains("dolby") && words.contains("vision") { range = .dolby }
        else if words.contains("hdr10") || words.contains("hdr10plus") { range = .hdr10 } else if words.contains("hlg") { range = .hlg } else if words.contains("hdr") { range = .hdr }
    }
    private static func mayTell(_ name: String) -> Bool {
        let hints: [[UInt8]] = ["4k", "uhd", "2160", "hdr", "dovi", "dolby", "hlg"].map { Array($0.utf8) }
        let bytes = name.utf8.map { $0 >= 65 && $0 <= 90 ? $0 + 32 : $0 }
        for i in bytes.indices { for h in hints where bytes[i] == h[0] && i + h.count <= bytes.count && bytes[i..<i + h.count].elementsEqual(h) { return true } }
        // Small raised letters such as ⁴ᴷ.
        return name.unicodeScalars.contains { $0.value == 0x2074 || $0.value == 0x1D41 }
    }
    /// The "video" and "audio" parts of a title's details, which panels copy from ffprobe.
    init(info: [String: Any]) {
        let video = info["video"] as? [String: Any] ?? [:], audio = info["audio"] as? [String: Any] ?? [:]
        (width, height) = (J.int(video["width"]), J.int(video["height"]))
        let tag = J.str(video["codec_tag_string"]).lowercased(), extra = (video["side_data_list"] as? [[String: Any]] ?? []).map { J.str($0["side_data_type"]).lowercased() }
        if ["dvh1", "dvhe", "dav1"].contains(tag) || extra.contains(where: { $0.contains("dovi") || $0.contains("dolby") }) { range = .dolby } else {
            switch J.str(video["color_transfer"]).lowercased() { case "smpte2084": range = .hdr10; case "arib-std-b67": range = .hlg; default: break }
        }
        let channels = J.int(audio["channels"])
        if J.str(audio["profile"]).lowercased().contains("atmos") { sound = "Atmos" } else if channels >= 8 { sound = "7.1" } else if channels >= 6 { sound = "5.1" }
    }
    /// Keeps what is known here and fills the gaps from a weaker source.
    func merged(_ other: VideoFacts) -> VideoFacts {
        var out = self
        if width <= 0 && height <= 0 { (out.width, out.height) = (other.width, other.height) }
        if range == nil || range == .hdr && other.range != nil { out.range = other.range ?? range }
        if sound == nil { out.sound = other.sound }
        return out
    }
}
