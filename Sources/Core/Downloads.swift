import Foundation

/// A source is one file with interchangeable mirrors supplied by TikTok.
/// Different renditions must never be treated as mirrors of each other.
struct MediaSource: Equatable, Sendable {
    enum Kind: String, Sendable { case video, image, voice }
    enum Priority { case preferred, fallback, reject }
    let mirrors: [URL]
    let kind: Kind
    let requiresAudio: Bool
    init?(_ candidates: [String],kind: Kind,requiresAudio: Bool = false,priority: (URL) -> Priority = { _ in .preferred }) {
        var unique = Set<URL>()
        var urls: [URL] = [], fallback: [URL] = []
        // A post can repeat every URL in the primary array before exposing
        // the first usable origin. Bound the raw input and the attempts
        // separately so duplicates never consume a network attempt.
        for raw in candidates.prefix(100) {
            guard !raw.isEmpty, raw.utf8.count <= 8192, let url = URL(string:raw),
                  unique.insert(url).inserted, MyPost.allowed(url) else { continue }
            switch priority(url) {
            case .preferred: urls.append(url)
            case .fallback: if fallback.count < 4 { fallback.append(url) }
            case .reject: continue
            }
            if urls.count == 4 { break }
        }
        urls.append(contentsOf:fallback.prefix(4-urls.count))
        guard !urls.isEmpty else { return nil }
        mirrors = urls
        self.kind = kind
        self.requiresAudio = kind == .video && requiresAudio
    }
    static func fileType(_ bytes: [UInt8],kind: Kind) -> String? {
        guard bytes.count >= 12 else { return nil }
        let box = String(decoding:bytes[4..<8],as:UTF8.self)
        let brand = String(decoding:bytes[8..<12],as:UTF8.self)
        let images = ["heic","heix","hevc","hevx","mif1","msf1","avif","avis"]
        switch kind {
        case .image:
            if bytes.starts(with:[0xff,0xd8,0xff]) { return "jpg" }
            if bytes.starts(with:[137,80,78,71,13,10,26,10]) { return "png" }
            if bytes.starts(with:"GIF8".utf8) { return "gif" }
            if bytes.starts(with:"RIFF".utf8), brand == "WEBP" { return "webp" }
            if box == "ftyp", images.contains(brand) { return brand.hasPrefix("avi") ? "avif":"heic" }
        case .video:
            if box == "ftyp", !images.contains(brand), !brand.hasPrefix("M4A") {
                return brand == "qt  " ? "mov":"mp4"
            }
        case .voice:
            if box == "ftyp", !images.contains(brand) { return "m4a" }
            if bytes.starts(with:"#!AMR".utf8) { return "amr" }
            if bytes.starts(with:"OggS".utf8) { return "ogg" }
            if bytes.starts(with:"RIFF".utf8), brand == "WAVE" { return "wav" }
            if bytes.starts(with:"ID3".utf8) { return "mp3" }
            if bytes[0] == 255, bytes[1] & 0xe0 == 0xe0 { return bytes[1] & 6 == 0 ? "aac":"mp3" }
        }
        return nil
    }
}

struct PostPermission: Equatable {
    let save: Bool
    let clean: Bool
    let audio: Bool
    init(allow: Bool?,restriction: Int?,blocked: Bool,clean: Bool?,creatorMark: Bool?,audio: Bool?) {
        save = allow == true && restriction == 0 && !blocked
        self.clean = save && clean == true && creatorMark == false
        self.audio = save && audio == true
    }
}

extension Settings {
    var extraPostActions: Bool {
        !enabled.isDisjoint(with:[.saveAudio,.saveImages,.copyCaption,.filterShortcuts,.focusMode,.speedMenu,.links])
    }
    // The menu itself needs the post hook only; attach to the player when a
    // non-default rate is actually chosen.
    var wantsPlayer: Bool { speed != 1 || !enabled.isDisjoint(with:[.progress,.pip,.background]) }
    var customTabs: Bool { self[.dock] }
    var wantsOverlays: Bool {
        !enabled.isDisjoint(with:[.likes,.comments,.saves,.shares,.author,.music,.description,.likeCount,
                                 .commentCount,.saveCount,.shareCount,.hideDisc,.hideFollow,.hideAvatar,.hideRepost,.hideLocation])
    }
}
