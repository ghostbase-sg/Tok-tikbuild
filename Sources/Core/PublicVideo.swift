import Foundation
import CoreFoundation

/// Metadata for a public video the caller has already checked for export
/// permission. A share link or a result from a provider cannot grant it.
struct PublicVideo: Equatable, Sendable {
    let id: String
    let url: URL
    private let duration: Double?

    init?(postID: String,shareLink: URL,duration: Double?) {
        guard (1...20).contains(postID.utf8.count), let value = UInt64(postID),
              value > 0, String(value) == postID,
              let canonical = Self.canonical(shareLink,id:postID) else { return nil }
        if let duration, !duration.isFinite || duration <= 0 { return nil }
        self.id = postID
        self.url = canonical
        self.duration = duration
    }

    // Rebuild a full post URL from the two validated path components. Never
    // forward a short link, query, fragment, or other text from the share sheet.
    private static func canonical(_ link: URL,id: String) -> URL? {
        guard link.baseURL == nil, MyPost.allowed(link), let host = link.host?.lowercased(),
              ["www.tiktok.com","tiktok.com","m.tiktok.com"].contains(host),
              let components = URLComponents(url:link,resolvingAgainstBaseURL:false),
              components.percentEncodedHost?.lowercased() == host else { return nil }
        var path = components.percentEncodedPath
        if path.hasSuffix("/") { path.removeLast() }
        let parts = path.split(separator:"/",omittingEmptySubsequences:false)
        guard parts.count == 4, parts[0].isEmpty, parts[2] == "video", parts[3] == id,
              parts[1].first == "@", (2...40).contains(parts[1].utf8.count),
              !parts[1].hasSuffix("."), parts[1].dropFirst().utf8.allSatisfy({
                  (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 95 || $0 == 46
              }) else { return nil }
        return URL(string:"https://www.tiktok.com"+path)
    }

    private typealias Object = [String:Any]
    private struct Format: Hashable {
        let width, height, bitrate, bytes: Int
        var area: Int { width * height }
        func fits(_ size: VideoSize) -> Bool {
            if size == .source { return true }
            return min(width,height) <= (size == .hd720 ? 720:1080)
                && max(width,height) <= (size == .hd720 ? 1280:1920)
        }
    }

    private static func number(_ value: Any?) -> Int? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        return n as? Int
    }
    private static func marked(_ object: Object) -> Bool {
        for key in ["watermark","hasWatermark","isWatermarked","watermarked","watermarkType"] {
            guard let marker = object[key] else { continue }
            if let value = marker as? NSNumber, value == 0 { continue }
            if let text = marker as? String, ["false","0","none"].contains(text.lowercased()) { continue }
            return true
        }
        return false
    }
    private static func format(_ item: Object) -> Format? {
        // "download" is the ordinary file. Only accept explicit resolution
        // labels on MP4 video variants, never the default download or audio.
        guard !marked(item), let quality = (item["quality"] as? String)?.lowercased(),
              quality.last == "p", let pixels = Int(quality.dropLast()), quality == "\(pixels)p",
              (item["container"] as? String)?.lowercased() == "mp4",
              (item["mimeType"] as? String)?.lowercased() == "video/mp4",
              let width = number(item["width"]), (1...16384).contains(width),
              let height = number(item["height"]), (1...16384).contains(height),
              pixels == height || pixels == width,
              let rate = number(item["bitrate"]), (1...1_000_000_000).contains(rate),
              let bytes = number(item["size"]), (12...1_073_741_824).contains(bytes) else { return nil }
        return Format(width:width,height:height,bitrate:rate,bytes:bytes)
    }
    static func file(_ raw: String) -> URL? {
        guard raw.utf8.count <= 8192, !raw.contains("\\"), let file = URL(string:raw),
              MyPost.allowed(file), file.fragment == nil, let host = file.host?.lowercased(),
              !["tiktok.com","www.tiktok.com","m.tiktok.com","vm.tiktok.com","vt.tiktok.com"].contains(host),
              let components = URLComponents(url:file,resolvingAgainstBaseURL:false),
              components.percentEncodedHost?.lowercased() == host else { return nil }
        let path = components.path.lowercased()
        guard path.count > 1, !path.contains("/@"), !path.contains("watermark"),
              !path.contains("/audio/"), !path.contains("/music/"),
              !["mp3","m4a","aac","wav","mpd","m3u8","html","jpg","png","webp"].contains(file.pathExtension.lowercased())
        else { return nil }
        for pair in components.queryItems ?? [] {
            let key = pair.name.lowercased()
            if ["wm","watermark","watermark_type","is_watermark","has_watermark"].contains(key),
               !["0","false","none"].contains(pair.value?.lowercased() ?? "") { return nil }
        }
        return file
    }

    func choices(from data: Data,size: VideoSize) throws -> [MediaSource] {
        guard data.count <= 512 * 1024 else { throw JTError.tooLarge }
        guard let root = (try? JSONSerialization.jsonObject(with:data)) as? Object,
              let success = root["ok"] as? NSNumber, CFGetTypeID(success) == CFBooleanGetTypeID() else { throw JTError.invalid }
        guard success.boolValue else { throw JTError.unavailable }
        guard let post = root["data"] as? Object, post["source"] as? String == "tiktok",
              post["id"] as? String == id, let raw = post["url"] as? String, raw.utf8.count <= 8192,
              let page = URL(string:raw), Self.canonical(page,id:id)?.absoluteString.lowercased() == url.absoluteString.lowercased(),
              let media = post["media"] as? [Object] else { throw JTError.invalid }
        guard media.count == 1, let video = media.first, video["type"] as? String == "video",
              !Self.marked(post), !Self.marked(video) else { throw JTError.unavailable }
        if let milliseconds = video["durationMs"], !(milliseconds is NSNull) {
            guard let ms = Self.number(milliseconds), ms > 0 else { throw JTError.invalid }
            if let duration, abs(Double(ms)/1000-duration) > 1.5 { throw JTError.invalid }
        }
        guard let variants = video["variants"] as? [Any] else { throw JTError.unavailable }
        guard variants.count <= 64 else { throw JTError.tooLarge }
        var groups: [Format:[URL]] = [:]
        var order: [Format] = []
        var excluded = Set<URL>()
        var seen = Set<URL>()
        for case let item as Object in variants {
            guard let raw = item["url"] as? String, let file = Self.file(raw) else { continue }
            guard let format = Self.format(item) else {
                if Self.marked(item) || (item["quality"] as? String)?.lowercased() == "download" { excluded.insert(file) }
                continue
            }
            guard seen.insert(file).inserted else { continue }
            if groups[format] == nil { order.append(format) }
            groups[format,default:[]].append(file)
        }
        order.sort {
            if $0.fits(size) != $1.fits(size) { return $0.fits(size) }
            if $0.area != $1.area { return $0.area > $1.area }
            if $0.bitrate != $1.bitrate { return $0.bitrate > $1.bitrate }
            return $0.bytes > $1.bytes
        }
        var choices: [MediaSource] = []
        for format in order {
            let urls = (groups[format] ?? []).filter { !excluded.contains($0) }.map(\.absoluteString)
            if let file = MediaSource(urls,kind:.video) { choices.append(file) }
            if choices.count == 3 { break }
        }
        guard !choices.isEmpty else { throw JTError.unavailable }
        return choices
    }
}
