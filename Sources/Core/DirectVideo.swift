import Foundation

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

    static func allows(_ url: URL) -> Bool {
        guard MyPost.allowed(url), url.fragment == nil, url.baseURL == nil,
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

    init?(_ input: MediaSource?,origin: Origin,width: Int = 0,height: Int = 0,bitrate: Int = 0,
          bytes: Int = 0,requiresAudio: Bool = false,excluding: Set<URL> = []) {
        guard let input, input.kind == .video, (0...16384).contains(width), (0...16384).contains(height),
              (0...1_073_741_824).contains(bytes) else { return nil }
        let accepted = input.mirrors.filter { !excluding.contains($0) && Self.allows($0) }
        guard let source = MediaSource(accepted.map(\.absoluteString),kind:.video,requiresAudio:requiresAudio) else { return nil }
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
        let short = min(width,height), long = max(width,height)
        guard short > 0 else { return (0,0,bitrate,bytes,origin.rawValue) }
        let scale: Double
        switch size {
        case .source: scale = 1
        case .hd1080: scale = min(1,1080/Double(short),1920/Double(long))
        case .hd720: scale = min(1,720/Double(short),1280/Double(long))
        }
        let pixels = Int((Double(short * long) * scale * scale).rounded())
        return (pixels,scale == 1 ? 1:0,bitrate,bytes,origin.rawValue)
    }

    static func ordered(_ options: [Self],permission: PostPermission,size: VideoSize) -> [Self] {
        guard permission.clean else { return [] }
        let sorted = options.enumerated().map { (index:$0.offset,video:$0.element,rank:$0.element.rank(size)) }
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
