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

/// Only file-specific identifiers are comparable across addresses. A post
/// or video ID (including AWEURLModel.URI) can cover multiple encodings.
struct VideoExclusions: Sendable {
    private var urls = Set<URL>()
    private var objects = Set<String>()
    private var ids = Set<String>()
    private(set) var hashes = Set<String>()

    static func digest(_ value: String?) -> String? {
        guard let value, [32,40,64].contains(value.utf8.count),
              value.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }),
              value.contains(where:{ $0 != "0" }) else { return nil }
        return value.lowercased()
    }

    private static func identifier(_ value: String?) -> String? {
        guard let value, (8...256).contains(value.utf8.count), value.contains(where:{ $0 != "0" }) else { return nil }
        return value
    }

    // A named CDN object can be served by several edges and with a new
    // expiry. Never compare a generic playback endpoint or a short filename.
    private static func objectPath(_ path: String) -> String? {
        let parts = path.split(separator:"/")
        guard let last = parts.last else { return nil }
        let name = last.prefix(while:{ $0 != "." })
        let namedMovie = last.hasSuffix(".mp4") || last.hasSuffix(".mov")
        guard name.count >= 16 || (name.count >= 8 && (namedMovie || name.contains(where:\.isNumber))) else { return nil }
        if let index = parts.firstIndex(where:{ $0 == "tos" || $0.hasPrefix("tos-") }) {
            return parts[index...].joined(separator:"/")
        }
        return parts.joined(separator:"/")
    }

    mutating func record(_ links: [String],fileHash: String? = nil,fileID: String? = nil) {
        if let hash = Self.digest(fileHash) { hashes.insert(hash) }
        if let id = Self.identifier(fileID) { ids.insert(id) }
        for raw in links where !raw.isEmpty && raw.utf8.count <= 8192 {
            guard let url = URL(string:raw), MyPost.allowed(url), urls.insert(url).inserted,
                  let parts = URLComponents(url:url,resolvingAgainstBaseURL:false) else { continue }
            if let path = Self.objectPath(parts.path) { objects.insert(path) }
            for item in parts.queryItems ?? [] {
                switch item.name.lowercased() {
                case "file_id","fileid":
                    if let id = Self.identifier(item.value) { ids.insert(id) }
                case "file_hash","filehash","file_md5","md5":
                    if let hash = Self.digest(item.value) { hashes.insert(hash) }
                default: break
                }
            }
        }
    }

    func contains(fileHash: String? = nil,fileID: String? = nil) -> Bool {
        if let hash = Self.digest(fileHash), hashes.contains(hash) { return true }
        if let id = Self.identifier(fileID), ids.contains(id) { return true }
        return false
    }

    fileprivate func contains(_ url: URL,path: String) -> Bool {
        if urls.contains(url) { return true }
        if !objects.isEmpty, let path = Self.objectPath(path), objects.contains(path) { return true }
        return false
    }
}

/// A complete file belonging to the current post. This never assembles
/// segments, changes a URL, or grants permission to export the post.
struct DirectVideo: Equatable, Sendable {
    enum Origin: Int, Sendable { case fallback, h264, primary, quality, dedicated }
    private(set) var file: MediaSource
    let origin: Origin
    let width: Int
    let height: Int
    let bitrate: Int
    let bytes: Int
    private let fileHash: String?
    private let explicit: Bool

    enum Assessment { case denied, unsupported, ordinary, unknown, clean }

    static func logo(_ value: String?) -> Assessment {
        guard let value else { return .unknown }
        switch normal(value) {
        case "": return .unknown
        case "0","none","false","no_logo","nologo","no_watermark","without_watermark": return .clean
        default: return .ordinary
        }
    }

    static func assess(_ url: URL,excluding ordinary: VideoExclusions) -> Assessment {
        guard MyPost.allowed(url), url.fragment == nil, url.baseURL == nil,
              let parts = URLComponents(url:url,resolvingAgainstBaseURL:false),
              let host = url.host?.lowercased(), parts.percentEncodedHost?.lowercased() == host,
              !["tiktok.com","www.tiktok.com","m.tiktok.com","vm.tiktok.com","vt.tiktok.com"].contains(host)
        else { return .denied }
        if ordinary.contains(url,path:parts.path) { return .ordinary }
        let path = parts.path.lowercased()
        if path.contains("watermark") || path.split(separator:"/").contains("playwm") { return .ordinary }
        guard path.count > 1, !path.contains("/@"),
              !path.contains("/audio/"), !path.contains("/music/"), !path.contains("/preview/"),
              !["m3u8","mpd","m4s","ts","m4a","aac","mp3","jpg","jpeg","png","webp","avif","html","json"]
                .contains(url.pathExtension.lowercased()) else { return .unsupported }
        var result = Assessment.unknown
        for item in parts.queryItems ?? [] {
            switch item.name.lowercased() {
            case "wm","watermark","water_mark","watermark_type","watermarktype","is_watermark",
                 "iswatermark","has_watermark","haswatermark","with_watermark","logo_type","logotype":
                guard logo(item.value) == .clean else { return .ordinary }
                result = .clean
            case "file_id","fileid":
                if ordinary.contains(fileID:item.value) { return .ordinary }
            case "file_hash","filehash","file_md5","md5":
                if ordinary.contains(fileHash:item.value) { return .ordinary }
            case "mime_type","mime","format":
                let value = item.value?.lowercased() ?? ""
                if value.hasPrefix("audio") || value.contains("mpegurl") || value.contains("dash") ||
                    value.hasPrefix("image") || value == "m3u8" || value == "mpd" { return .unsupported }
            default: break
            }
        }
        return result
    }

    static func allows(_ url: URL,excluding ordinary: VideoExclusions = .init()) -> Bool {
        switch assess(url,excluding:ordinary) {
        case .unknown,.clean: return true
        default: return false
        }
    }

    init?(_ urls: [String],origin: Origin,width: Int = 0,height: Int = 0,bitrate: Int = 0,
          bytes: Int = 0,requiresAudio: Bool = false,excluding: VideoExclusions = .init(),
          fileHash: String? = nil,fileID: String? = nil,logoType: String? = nil) {
        guard (0...16384).contains(width), (0...16384).contains(height),
              (0...1_073_741_824).contains(bytes), !excluding.contains(fileHash:fileHash,fileID:fileID),
              Self.logo(logoType) != .ordinary else { return nil }
        var explicit = origin == .dedicated || Self.logo(logoType) == .clean
        guard let source = MediaSource(urls,kind:.video,requiresAudio:requiresAudio,priority:{
            switch Self.assess($0,excluding:excluding) {
            case .clean: explicit = true; return .preferred
            case .unknown: return .fallback
            default: return .reject
            }
        }) else { return nil }
        self.file = source
        self.origin = origin
        self.width = width
        self.height = height
        self.bitrate = (1...1_000_000_000).contains(bitrate) ? bitrate:0
        self.bytes = bytes
        self.fileHash = VideoExclusions.digest(fileHash)
        self.explicit = explicit
    }

    // Consider both orientations. For a capped export, prefer a rendition
    // already at the target size over re-encoding a much larger source.
    private func outputPixels(_ size: VideoSize) -> Int {
        let scale = size.scale(width:Double(width),height:Double(height))
        return Int((Double(width * height) * scale * scale).rounded())
    }

    private func rank(_ size: VideoSize,best: Int) -> (Int,Int,Int,Int,Int,Int) {
        let pixels = outputPixels(size)
        // Do not equate a missing size on a stated clean copy
        // with a zero-resolution file. At equivalent
        // output sizes, a stated clean source outranks bitrate estimates.
        let trust = origin == .dedicated ? 2:(explicit ? 1:0)
        let fit = size.fits(width:Double(width),height:Double(height)) ? 1:0
        return (pixels == 0 && explicit && origin != .fallback ? best:pixels,trust,fit,bitrate,bytes,origin.rawValue)
    }

    static func ordered(_ options: [Self],permission: PostPermission,size: VideoSize) -> [Self] {
        guard permission.clean else { return [] }
        // A URL also listed as the dedicated copy must retain that role,
        // even if an alternate encoding advertises higher dimensions for it.
        // A legitimately silent dedicated file may be saved as-is.
        var official = options.filter { $0.origin == .dedicated }
        for index in official.indices {
            guard let hash = official[index].fileHash else { continue }
            let extra = options.filter { $0.origin != .dedicated && $0.fileHash == hash }.flatMap { $0.file.mirrors }
            if !extra.isEmpty, let file = MediaSource((official[index].file.mirrors+extra).map(\.absoluteString),kind:.video,
                                                       requiresAudio:official[index].file.requiresAudio) {
                official[index].file = file
            }
        }
        let dedicated = Set(official.flatMap { $0.file.mirrors })
        let distinct = official + options.compactMap { candidate -> Self? in
            guard candidate.origin != .dedicated else { return nil }
            if let hash = candidate.fileHash, official.contains(where:{ $0.fileHash == hash }) { return nil }
            guard !dedicated.isDisjoint(with:candidate.file.mirrors) else { return candidate }
            var split = candidate
            guard let file = MediaSource(candidate.file.mirrors.map(\.absoluteString),kind:.video,
                                         requiresAudio:candidate.file.requiresAudio,
                                         priority:{ dedicated.contains($0) ? .reject:.preferred }) else { return nil }
            split.file = file
            return split
        }
        let best = distinct.map { $0.outputPixels(size) }.max() ?? 0
        let sorted = distinct.enumerated().map { (index:$0.offset,video:$0.element,rank:$0.element.rank(size,best:best)) }
            .sorted { $0.rank != $1.rank ? $0.rank > $1.rank:$0.index < $1.index }
        var seen = Set<URL>()
        var unique: [Self] = []
        for option in sorted {
            let video = option.video
            if let hash = video.fileHash, let index = unique.firstIndex(where:{ $0.fileHash == hash }) {
                let existing = unique[index].file
                if let merged = MediaSource((existing.mirrors+video.file.mirrors).map(\.absoluteString),kind:.video,
                                            requiresAudio:existing.requiresAudio) {
                    unique[index].file = merged
                    seen.formUnion(merged.mirrors)
                }
                continue
            }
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
