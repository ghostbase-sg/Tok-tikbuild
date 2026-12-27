import Foundation

enum JTError: Error { case invalid, tooLarge, missing, unavailable }
enum Flag: String, CaseIterable, Codable {
    case ghost, profiles, posts, active, read
    case keepText, markRead, exactTime, lockChats, saveMedia, saveAudio, saveImages, date, region, links, pip, copyText, searchComments, blockMedia, noShift
    case ads, live, shop, ai, accounts, reposts, noRefresh, noDouble
    case likeVideo, likeComment, follow, unfollow, repost, comment, send, favorite
    case background, progress, remember, expand, stopStories, profileStats
    case dock, glass, centered, noTitles, oled, hideTako, hideSearch, hideLive
    case likes, comments, saves, shares, author, description, music
    case likeCount, commentCount, saveCount, shareCount
    case monitorLogin
}
enum Group: String, CaseIterable {
    case myHandle, words, tags, authors, exceptions, commentWords, blockedImages, topTabs, hiddenTabs, tabOrder
}
enum AvatarStyle: String, Codable, CaseIterable { case system, circle, square, soft, cookie, custom }
enum LocaleChoice: String, Codable, CaseIterable { case auto, ru, en }
enum Tint: String, Codable, CaseIterable { case rose, blue, mint, violet, amber }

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
        let s = try JSONDecoder().decode(Self.self, from: data)
        guard s.schema == 1, (0.25...3).contains(s.speed),
              (0.15...1).contains(s.opacity), (0...0.5).contains(s.myRadius),
              (0...0.5).contains(s.otherRadius) else { throw JTError.invalid }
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
        e.outputFormatting = [.sortedKeys, .prettyPrinted]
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
}

struct FilterRules {
    let config: Settings
    let authors: Set<String>, tags: Set<String>, exceptions: Set<String>
    let words: [String], commentWords: [String]
    init(_ s: Settings) {
        config = s
        authors = Set(s[.authors].map(account).filter { !$0.isEmpty })
        tags = Set(s[.tags].map { String(normal($0).drop(while: { $0 == "#" })) }.filter { !$0.isEmpty })
        exceptions = Set(s[.exceptions].map(account))
        words = s[.words].map(normal)
        commentWords = s[.commentWords].map(normal)
    }
    func reason(_ item: FeedItem) -> String? {
        if let name = item.author, authors.contains(account(name)) { return Group.authors.rawValue }
        for type in [Flag.ads,.live,.shop,.ai,.accounts,.reposts] where config[type] && item.kinds.contains(type) {
            if type == .reposts, let who = item.reposter, exceptions.contains(account(who)) { continue }
            if type == .reposts && !exceptions.isEmpty && item.reposter == nil { continue }
            return type.rawValue
        }
        guard !words.isEmpty || !tags.isEmpty else { return nil }
        for text in item.labels {
            let value = normal(text)
            if words.contains(where: { value.contains($0) }) { return Group.words.rawValue }
            if !tags.isEmpty {
                for part in value.split(separator:"#",omittingEmptySubsequences:false).dropFirst() {
                    let tag = String(part.prefix { $0.isLetter || $0.isNumber || $0 == "_" })
                    if tags.contains(tag) { return Group.tags.rawValue }
                }
            }
        }
        return nil
    }
    func rejectComment(_ s: String) -> Bool {
        let key = normal(s)
        return commentWords.contains { key.contains($0) }
    }
}

enum CleanLink {
    private static let tracking: Set<String> = [
        "is_from_webapp","is_copy_url","sender_device","sender_web_id","sender_id","share_app_id",
        "share_item_id","share_link_id","share_iid","share_author_id","_r","_t","tt_from",
        "ttclid","fbclid","gclid","igshid","social_share_type","timestamp","sec_user_id",
        "refer","referer_url","referer_video_id","enter_from","ug_btm"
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
        return ["tiktok.com","tiktokcdn.com","tiktokv.com","tiktokcdn-us.com"].contains { host == $0 || host.hasSuffix("."+$0) }
    }
}
