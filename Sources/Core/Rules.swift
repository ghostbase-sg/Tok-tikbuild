import Foundation

enum JTError: Error { case invalid, tooLarge, missing, unavailable }
enum Flag: String, CaseIterable, Codable {
    case ghost, profiles, posts, active, read
    case keepText, markRead, exactTime, lockChats, saveAudio, saveImages, date, region, links, pip, copyText, searchComments, blockMedia, noShift
    case ads, live, shop, ai, accounts, reposts, noRefresh, noDouble
    case likeVideo, likeComment, follow, unfollow, repost, comment, send, favorite
    case background, progress, remember, expand, stopStories, profileStats
    case dock, glass, centered, noTitles, oled, hideTako, hideSearch, hideLive
    case likes, comments, saves, shares, author, description, music
    case likeCount, commentCount, saveCount, shareCount
    case toolsOnLeft, copyCaption, filterShortcuts, focusMode, speedMenu
    case holdFiltered, exactWords, voiceNotes, commentAuthors, commentTime
    case tabIndicator, tabHaptics, hideDisc, hideFollow, hideAvatar, hideRepost, hideLocation
    // Dependent switches need their parent and explanatory text. A backup
    // must not be able to consume a quick-access slot with an invisible row.
    var canPin: Bool {
        ![Flag.profiles,.posts,.read,.active,.glass,.centered,.noTitles,.tabIndicator,.tabHaptics,.toolsOnLeft].contains(self)
    }
}
enum Group: String, CaseIterable {
    case myHandle, words, tags, authors, exceptions, commentWords, blockedImages, topTabs, hiddenTabs, tabOrder
    case alwaysShow, mutedCommenters
}
enum AvatarStyle: String, Codable, CaseIterable { case system, circle, square, soft, cookie, custom }
enum TabIcons: String, Codable, CaseIterable { case original, outline, solid }
enum LocaleChoice: String, Codable, CaseIterable { case auto, ru, en }
enum Tint: String, Codable, CaseIterable { case rose, blue, mint, violet, amber }
enum SaveTo: String, Codable, CaseIterable { case photos, files, share }
enum VideoSize: String, Codable, CaseIterable { case source, hd1080, hd720 }

struct Settings: Codable, Equatable {
    let schema: Int
    var language: LocaleChoice = .auto
    var enabled = Set<Flag>()
    var lists: [String:[String]] = [:]
    var accent: Tint = .rose
    var mine: AvatarStyle = .system
    var others: AvatarStyle = .system
    var myRadius = 0.30
    var otherRadius = 0.30
    var opacity = 1.0
    var speed = 1.0
    // Absent keys keep the behaviour of an existing installation or a v1 backup.
    var saveTo: SaveTo?
    var videoSize: VideoSize?
    var minSeconds: Int?
    var maxSeconds: Int?
    var barScale: Double?
    var barSpacing: Double?
    var tabIcons: TabIcons?
    var toolPosition: Double?
    var progressWidth: Double?
    var customColor: Int?
    var pinned: [Flag]?

    init() { schema = 1 }
    subscript(_ f: Flag) -> Bool {
        get { enabled.contains(f) }
        set { if newValue { enabled.insert(f) } else { enabled.remove(f) } }
    }
    subscript(_ g: Group) -> [String] {
        get { lists[g.rawValue] ?? [] }
        set {
            var seen = Set<String>()
            let items = newValue.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && $0.count <= 160 && seen.insert(normal($0)).inserted }
            lists[g.rawValue] = Array(items.prefix(500))
        }
    }
    var wantsPrivacy: [Flag] { self[.ghost] ? [.profiles,.posts,.active,.read].filter { self[$0] } : [] }
    static func decode(_ data: Data) throws -> Settings {
        guard data.count <= 1_048_576 else { throw JTError.tooLarge }
        let decoder = JSONDecoder()
        let s: Self
        do {
            s = try decoder.decode(Self.self,from:data)
        } catch {
            // Only retire the two switches that became built in. Preserve
            // the rest of a Build 4 configuration and reject unknown flags.
            guard var object = try JSONSerialization.jsonObject(with:data) as? [String:Any] else { throw error }
            let retired: Set<String> = ["saveMedia","quickSave"]
            var migrated = false
            for name in ["enabled","pinned"] {
                guard let flags = object[name] as? [String], !retired.isDisjoint(with:flags) else { continue }
                let keep = flags.filter { !retired.contains($0) }
                if keep.isEmpty && name == "pinned" { object.removeValue(forKey:name) }
                else { object[name] = keep }
                migrated = true
            }
            guard migrated else { throw error }
            s = try decoder.decode(Self.self,from:JSONSerialization.data(withJSONObject:object))
        }
        guard s.schema == 1, (0.25...3).contains(s.speed),
              (0.15...1).contains(s.opacity), (0...0.5).contains(s.myRadius),
              (0...0.5).contains(s.otherRadius),
              (0...3600).contains(s.minSeconds ?? 0),
              (0...3600).contains(s.maxSeconds ?? 0),
              (s.maxSeconds ?? 0) == 0 || (s.maxSeconds ?? 0) >= (s.minSeconds ?? 0),
              (0.75...1.3).contains(s.barScale ?? 1), (0.6...1).contains(s.barSpacing ?? 1),
              (0...1).contains(s.toolPosition ?? 0), (1...6).contains(s.progressWidth ?? 2),
              (0...0xffffff).contains(s.customColor ?? 0),
              s.pinned?.allSatisfy(\.canPin) != false,
              (s.pinned?.count ?? 0) <= 5, Set(s.pinned ?? []).count == (s.pinned?.count ?? 0) else { throw JTError.invalid }
        for (k,v) in s.lists {
            guard let g = Group(rawValue:k), v.count <= 500 else { throw JTError.invalid }
            var clean = Settings()
            clean[g] = v
            guard clean[g] == v else { throw JTError.invalid }
        }
        return s
    }
    func encode() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let d = try e.encode(self)
        guard d.count <= 1_048_576 else { throw JTError.tooLarge }
        return d
    }
}

func normal(_ text: String) -> String {
    text.precomposedStringWithCompatibilityMapping
        .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
}
func account(_ t: String) -> String { String(normal(t).drop(while: { $0 == "@" })) }

struct FeedItem {
    var labels: [String]
    var author: String?
    var reposter: String?
    var kinds: Set<Flag>
    var duration: Double? = nil
    var reposterID: String? = nil
    var reposters: [String] = []
}

struct FilterRules {
    private(set) var config: Settings
    private(set) var authors: Set<String> = [], tags: Set<String> = [], exceptions: Set<String> = []
    private(set) var allowed: Set<String> = [], muted: Set<String> = []
    private(set) var blockedArt: Set<String> = []
    private(set) var hasLegacyArtwork = false
    private(set) var words = KeywordIndex([]), commentWords = KeywordIndex([])
    init(_ s: Settings) {
        config = Settings()
        update(s)
    }
    mutating func update(_ next: Settings) {
        // Adding a creator from the feed should not rebuild either keyword index.
        // The list arrays use copy-on-write, so unchanged lists compare cheaply.
        if config.lists != next.lists {
            func handles(_ group: Group) -> Set<String> {
                Set(next[group].map(account).filter { !$0.isEmpty })
            }
            if config[.authors] != next[.authors] { authors = handles(.authors) }
            if config[.exceptions] != next[.exceptions] { exceptions = handles(.exceptions) }
            if config[.alwaysShow] != next[.alwaysShow] { allowed = handles(.alwaysShow) }
            if config[.mutedCommenters] != next[.mutedCommenters] { muted = handles(.mutedCommenters) }
            if config[.blockedImages] != next[.blockedImages] {
                blockedArt = Set(next[.blockedImages])
                hasLegacyArtwork = blockedArt.contains { $0.count == 64 }
            }
            if config[.tags] != next[.tags] {
                tags = Set(next[.tags].map { String(normal($0).drop(while: { $0 == "#" })) }.filter { !$0.isEmpty })
            }
            if config[.words] != next[.words] { words = KeywordIndex(next[.words]) }
            if config[.commentWords] != next[.commentWords] { commentWords = KeywordIndex(next[.commentWords]) }
        }
        config = next
    }
    func reason(_ item: FeedItem) -> String? {
        if let name = item.author {
            let key = account(name)
            if allowed.contains(key), !key.isEmpty { return nil }
            if authors.contains(key) { return Group.authors.rawValue }
        }
        for type in [Flag.ads,.live,.shop,.ai,.accounts,.reposts] where config[type] && item.kinds.contains(type) {
            if type == .reposts && !exceptions.isEmpty {
                let names = item.reposters + [item.reposter].compactMap { $0 }
                if names.contains(where:{ exceptions.contains(account($0)) }) { continue }
                if let uid = item.reposterID, exceptions.contains(uid) { continue }
                if names.isEmpty && (item.reposterID == nil || !exceptions.allSatisfy({ $0.allSatisfy(\.isNumber) })) { continue }
            }
            return type.rawValue
        }
        if let d = item.duration, d.isFinite, d > 0, !item.kinds.contains(.live) {
            if let min = config.minSeconds, min > 0, d < Double(min) { return "minSeconds" }
            if let max = config.maxSeconds, max > 0, d > Double(max) { return "maxSeconds" }
        }
        guard !words.isEmpty || !tags.isEmpty else { return nil }
        for text in item.labels {
            let value = normal(text)
            if words.matches(value,wholeWords:config[.exactWords]) { return Group.words.rawValue }
            if !tags.isEmpty {
                for part in value.split(separator:"#",omittingEmptySubsequences:false).dropFirst() {
                    let tag = String(part.prefix { $0.isLetter || $0.isNumber || $0 == "_" })
                    if tags.contains(tag) { return Group.tags.rawValue }
                }
            }
        }
        return nil
    }
    func rejectComment(_ s: String,author: String? = nil) -> Bool {
        if let author, muted.contains(account(author)) { return true }
        return !commentWords.isEmpty && commentWords.matches(normal(s),wholeWords:config[.exactWords])
    }
}

enum CleanLink {
    private static let tracking: Set<String> = [
        "is_from_webapp","is_copy_url","sender_device","sender_web_id","sender_id","share_app_id",
        "share_item_id","share_link_id","share_iid","share_author_id","_r","_t","tt_from",
        "ttclid","fbclid","gclid","igshid","social_share_type","timestamp","sec_user_id",
        "refer","referer_url","referer_video_id","enter_from","ug_btm",
        "web_id","share_user_id","share_user_sec_id","share_device_id","share_scene",
        "sender_user_id","sender_user_sec_id","u_code","is_from_webapp_v1",
        "share_from","ugbiz_name","ug_source","utm","_d"
    ]
    static func make(_ input: String) -> URL? {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.utf8.count <= 8192, !s.contains("\\"),
              var c = URLComponents(string:s), c.scheme?.lowercased() == "https",
              let host = c.host?.lowercased(), host == "tiktok.com" || host.hasSuffix(".tiktok.com"),
              c.user == nil, c.password == nil, c.port == nil || c.port == 443 else { return nil }
        if let q = c.percentEncodedQuery {
            let kept = q.split(separator:"&").filter {
                let key = String($0.prefix { $0 != "=" })
                let decoded = (key.removingPercentEncoding ?? key).lowercased()
                return !tracking.contains(decoded) && !decoded.hasPrefix("utm_")
            }
            c.percentEncodedQuery = kept.isEmpty ? nil : kept.joined(separator:"&")
        }
        return c.url
    }
}
enum MyPost {
    static func allowed(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(),
              !url.absoluteString.contains("\\"), url.user == nil, url.password == nil, url.port == nil,
              url.absoluteString.utf8.count <= 8192 else { return false }
        return ["tiktok.com","tiktokcdn.com","tiktokv.com","tiktokcdn-us.com","tiktokcdn-eu.com","tiktokcdn-in.com",
                "tiktokcdn-eu.net","tiktokv.us","tiktokv.eu",
                "byteoversea.com","ibytedtos.com","ibyteimg.com","musical.ly"].contains {
            host == $0 || host.hasSuffix("."+$0)
        }
    }
}
