import Foundation

extension VideoSize {
    // Use the same bounds for selecting a rendition, labeling the menu,
    // deciding if a resize is needed and checking its actual output.
    fileprivate func scale(width: Double,height: Double) -> Double {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return 0 }
        let short = min(width,height), long = max(width,height)
        switch self {
        case .source: return 1
        case .hd1080: return min(1,1080/short,1920/long)
        case .hd720: return min(1,720/short,1280/long)
        }
    }

    func fits(width: Double,height: Double) -> Bool { scale(width:width,height:height) == 1 }
}

/// A complete file belonging to the current post. This never assembles
/// segments, changes a URL, or grants permission to export the post.
struct DirectVideo: Equatable, Sendable {
    enum Origin: Int, Sendable { case h264, primary, quality, dedicated }
    let file: MediaSource
    let origin: Origin
    let width: Int
    let height: Int
    let bitrate: Int
    let bytes: Int

    static func allows(_ url: URL,excluding ordinary: Set<URL> = []) -> Bool {
        guard MyPost.allowed(url), !ordinary.contains(url), url.fragment == nil, url.baseURL == nil,
              let parts = URLComponents(url:url,resolvingAgainstBaseURL:false),
              let host = url.host?.lowercased(), parts.percentEncodedHost?.lowercased() == host,
              !["tiktok.com","www.tiktok.com","m.tiktok.com","vm.tiktok.com","vt.tiktok.com"].contains(host)
        else { return false }
        let path = parts.path.lowercased()
        guard path.count > 1, !path.contains("/@"), !path.contains("watermark"),
              !path.contains("/audio/"), !path.contains("/music/"), !path.contains("/preview/"),
              !["m3u8","mpd","m4s","ts","m4a","aac","mp3","jpg","jpeg","png","webp","avif","html","json"]
                .contains(url.pathExtension.lowercased()) else { return false }
        for item in parts.queryItems ?? [] {
            let name = item.name.lowercased()
            let value = item.value?.lowercased() ?? ""
            switch name {
            case "wm","watermark","watermark_type","is_watermark","has_watermark","logo_type":
                if !["0","none","false"].contains(value) { return false }
            case "mime_type","mime","format":
                if value.hasPrefix("audio") || value.contains("mpegurl") || value.contains("dash") ||
                    value.hasPrefix("image") || value == "m3u8" || value == "mpd" { return false }
            default: break
            }
        }
        return true
    }

    init?(_ urls: [String],origin: Origin,width: Int = 0,height: Int = 0,bitrate: Int = 0,
          bytes: Int = 0,requiresAudio: Bool = false,excluding: Set<URL> = []) {
        guard (0...16384).contains(width), (0...16384).contains(height),
              (0...1_073_741_824).contains(bytes) else { return nil }
        guard let source = MediaSource(urls,kind:.video,requiresAudio:requiresAudio,accept:{
            Self.allows($0,excluding:excluding)
        }) else { return nil }
        self.file = source
        self.origin = origin
        self.width = width
        self.height = height
        self.bitrate = (1...1_000_000_000).contains(bitrate) ? bitrate:0
        self.bytes = bytes
    }

    // Consider both orientations. For a capped export, prefer a rendition
    // already at the target size over re-encoding a much larger source.
    private func rank(_ size: VideoSize) -> (Int,Int,Int,Int,Int) {
        let scale = size.scale(width:Double(width),height:Double(height))
        let pixels = Int((Double(width * height) * scale * scale).rounded())
        return (pixels,scale == 1 ? 1:0,bitrate,bytes,origin.rawValue)
    }

    static func ordered(_ options: [Self],permission: PostPermission,size: VideoSize) -> [Self] {
        guard permission.clean else { return [] }
        // A URL also listed as the dedicated copy must retain that role,
        // even if an alternate encoding advertises higher dimensions for it.
        // A legitimately silent dedicated file may be saved as-is.
        let dedicated = Set(options.lazy.filter { $0.origin == .dedicated }.flatMap { $0.file.mirrors })
        let distinct = options.compactMap { candidate -> Self? in
            guard candidate.origin != .dedicated, !dedicated.isDisjoint(with:candidate.file.mirrors) else { return candidate }
            return Self(candidate.file.mirrors.map(\.absoluteString),origin:candidate.origin,
                        width:candidate.width,height:candidate.height,bitrate:candidate.bitrate,bytes:candidate.bytes,
                        requiresAudio:candidate.file.requiresAudio,excluding:dedicated)
        }
        let sorted = distinct.enumerated().map { (index:$0.offset,video:$0.element,rank:$0.element.rank(size)) }
            .sorted { $0.rank != $1.rank ? $0.rank > $1.rank:$0.index < $1.index }
        var seen = Set<URL>()
        var unique: [Self] = []
        for option in sorted {
            let video = option.video
            let count = seen.count
            seen.formUnion(video.file.mirrors)
            if seen.count > count { unique.append(video) }
        }
        // Keep the explicit download as a last resort even on a post
        // offering many different encodings of the same high resolution.
        var selected = Array(unique.prefix(6))
        if selected.count == 6, !selected.contains(where:{ $0.origin == .dedicated }),
           let alternative = unique.first(where:{ $0.origin == .dedicated }) {
            selected[5] = alternative
        }
        return selected
    }
}
