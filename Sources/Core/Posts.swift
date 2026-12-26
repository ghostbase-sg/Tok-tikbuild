import Foundation

struct MyPost: Identifiable {
    let id = UUID()
    let title: String
    let timestamp: String
    let location: String
    let country: String
    let likes: String
    let assets: [URL]

    static func allowed(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(),
              !url.absoluteString.contains("\\"), url.user == nil, url.password == nil, url.port == nil,
              url.absoluteString.utf8.count <= 8192 else { return false }
        return ["tiktok.com","tiktokcdn.com","tiktokv.com","tiktokcdn-us.com"].contains { host == $0 || host.hasSuffix("."+$0) }
    }
    static func parse(_ data: Data) throws -> [MyPost] {
        typealias Dict = [String:Any]
        guard data.count <= 32*1024*1024 else { throw JTError.tooLarge }
        guard let root = try JSONSerialization.jsonObject(with:data) as? Dict else { throw JTError.invalid }
        var branch = root
        for key in ["Posts and Profile","Post","Posts","Video","Публикации"] {
            if let nested = branch[key] as? Dict { branch = nested }
        }
        let keys = ["PostList","Posts","VideoList","Videos","Публикации"]
        guard let rows = keys.compactMap({ branch[$0] as? [Dict] }).first, rows.count <= 50000 else {
            throw JTError.missing
        }
        var items: [MyPost] = []
        for row in rows {
            func string(_ keys: [String]) -> String {
                for key in keys {
                    if let s = row[key] as? String { return String(s.prefix(2000)) }
                    if let n = row[key] as? NSNumber { return n.stringValue }
                }
                return ""
            }
            let date = string(["Date","Дата"])
            guard !date.isEmpty else { continue }
            var urls:[URL] = []
            for key in ["Posted Video Download Link","VideoLink","Link","PhotoLinks","Cover Image","Ссылка"] {
                let v = row[key]
                let raw: [String] = (v as? [String]) ?? ((v as? String).map { [$0] } ?? [])
                for s in raw.prefix(100) {
                    if let url = URL(string:s), allowed(url), !urls.contains(url), urls.count < 100 { urls.append(url) }
                }
            }
            items.append(MyPost(title:string(["Title","Caption","Название"]),timestamp:date,
                                location:string(["Location","Местоположение"]),country:string(["Country","Страна"]),
                                likes:string(["Received Likes num","LikeCount","Likes","Like(s)","Лайки"]),assets:urls))
        }
        guard !items.isEmpty else { throw JTError.missing }
        return items
    }
}
