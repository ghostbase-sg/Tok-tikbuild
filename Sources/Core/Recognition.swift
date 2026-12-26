import Foundation

enum Recognition {
    static func command(_ value: String, inComments: Bool) -> Flag? {
        switch normal(value) {
        case "like","нравится","поставить лайк": return inComments ? .likeComment:.likeVideo
        case "like video","лайк видео","нравится видео": return .likeVideo
        case "like comment","лайк комментария","нравится комментарий": return .likeComment
        case "follow","подписаться": return .follow
        case "unfollow","отписаться": return .unfollow
        case "repost","сделать репост","репост": return .repost
        case "post comment","send comment","отправить комментарий","опубликовать комментарий": return .comment
        case "send video","отправить видео": return .send
        case "add to favorites","add to favourites","добавить в избранное","в избранное": return .favorite
        default: return nil
        }
    }

    static func feed(_ labels: [String]) -> FeedItem {
        var item = FeedItem(labels:labels,kinds:[])
        for raw in labels {
            let value = normal(raw)
            switch value {
            case "ad","sponsored","реклама","спонсировано","promoted": item.kinds.insert(.ads)
            case "live","смотреть эфир","прямой эфир","watch live": item.kinds.insert(.live)
            case "tiktok shop","shop now","buy now","купить сейчас": item.kinds.insert(.shop)
            case "ai-generated","ai-generated content","creator labeled as ai-generated",
                 "создано с помощью ии","контент, созданный ии","создано ии": item.kinds.insert(.ai)
            case "suggested accounts","people you may know","рекомендуемые аккаунты","возможно, вы знакомы": item.kinds.insert(.accounts)
            case "reposted","сделан репост","репосты друзей","friends reposted": item.kinds.insert(.reposts)
            default:
                if value.hasSuffix(" reposted") || value.hasSuffix(" сделал репост") || value.hasSuffix(" сделала репост") {
                    item.kinds.insert(.reposts)
                    if let first = value.split(separator:" ").first, first.hasPrefix("@") { item.reposter = String(first) }
                } else if value.hasPrefix("репост от @") {
                    item.kinds.insert(.reposts)
                    item.reposter = value.split(separator:" ").last.map(String.init)
                } else if isHandle(value) && item.author == nil { item.author = value }
            }
        }
        return item
    }
    static func isHandle(_ s: String) -> Bool {
        guard s.hasPrefix("@"), (2...40).contains(s.count) else { return false }
        return s.dropFirst().allSatisfy { $0.isLetter || $0.isNumber || $0 == "." || $0 == "_" }
    }
    static func overlay(_ text: String) -> Flag? {
        let value = normal(text)
        if isHandle(value) { return .author }
        switch String(value.prefix(while:{ $0 != "," })) {
        case "like","нравится","like video","лайк","unlike","убрать лайк": return .likes
        case "comments","комментарии","open comments","открыть комментарии": return .comments
        case "favorites","favourites","избранное","добавить в избранное","add to favorites": return .saves
        case "share","поделиться","отправить": return .shares
        case "description","описание видео","video description","описание публикации","caption": return .description
        case "sound","звук","оригинальный звук","original sound": return .music
        case "author","автор": return .author
        default: return nil
        }
    }
    static func counter(for button: Flag) -> Flag? {
        switch button {
        case .likes: return .likeCount
        case .comments: return .commentCount
        case .saves: return .saveCount
        case .shares: return .shareCount
        default: return nil
        }
    }
    static func numeric(_ text: String) -> Bool {
        let s = normal(text)
        return s.count <= 14 && s.contains(where:\.isNumber) && s.allSatisfy { $0.isNumber || "kmbмк., тыс".contains($0) }
    }
}
extension Settings {
    var filtersFeed: Bool {
        !enabled.isDisjoint(with:[.ads,.live,.shop,.ai,.accounts,.reposts]) ||
        !self[.words].isEmpty || !self[.tags].isEmpty || !self[.authors].isEmpty
    }
    var changesFeed: Bool {
        filtersFeed || customHeader || speed != 1 || !enabled.isDisjoint(with:[
            .noDouble,.noRefresh,.progress,.pip,.background,.stopStories,.date,.region,.links,
            .saveMedia,.saveAudio,.saveImages,.likes,.comments,.saves,.shares,.author,.music,
            .description,.likeCount,.commentCount,.saveCount,.shareCount])
    }
    var customHeader: Bool {
        self[.hideSearch] || self[.hideTako] || self[.hideLive] || !self[.topTabs].isEmpty || self[.oled]
    }
    var changesComments: Bool {
        !enabled.isDisjoint(with:[.copyText,.searchComments,.expand,.blockMedia,.saveImages,.noShift]) ||
            !self[.commentWords].isEmpty || !self[.blockedImages].isEmpty || opacity < 1
    }
    var changesChat: Bool { self[.keepText] || self[.lockChats] || self[.exactTime] }
}
