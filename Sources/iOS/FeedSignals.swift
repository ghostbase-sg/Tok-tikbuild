
import UIKit

@MainActor
enum FeedSignals {
    // Explain the matched rule without repeating a word the person muted.
    static func explanation(_ reason: String) -> String {
        let config = Model.shared.config
        func length(_ seconds: Int) -> String {
            if seconds < 60 { return tr("\(seconds) с","\(seconds) sec") }
            if seconds % 60 == 0 { return tr("\(seconds/60) мин","\(seconds/60) min") }
            return tr("\(seconds/60) мин \(seconds%60) с","\(seconds/60) min \(seconds%60) sec")
        }
        switch reason {
        case "minSeconds":
            let value = length(config.minSeconds ?? 0)
            return tr("Видео короче \(value)","This video is shorter than \(value)")
        case "maxSeconds":
            let value = length(config.maxSeconds ?? 0)
            return tr("Видео длиннее \(value)","This video is longer than \(value)")
        case Group.words.rawValue: return tr("В описании есть слово или фраза из вашего списка","The caption matches a word or phrase you filtered")
        case Group.tags.rawValue: return tr("В публикации есть скрытый хештег","This post uses a hashtag you filtered")
        case Group.authors.rawValue: return tr("Этот автор в списке скрытых","This creator is on your hidden list")
        default:
            guard let flag = Flag(rawValue:reason) else { return tr("Сработал фильтр ленты","Matched a feed filter") }
            return tr("Включён фильтр «\(flag.title)»","Filtered by “\(flag.title)”")
        }
    }

    static func supportedCard(_ controller: NSObject) -> Bool {
        matches(controller,"TTKLivePreviewPageBaseViewController") || matches(controller,"TTKFeedUserRecommendCardViewController")
            || matches(controller,"TTKUserRecommendContainerViewController")
    }

    // Most filters can be evaluated without walking the view tree. In particular,
    // a caption containing “LIVE” or “Ad” is not a live preview or a paid label.
    static func reason(_ owner: NSObject,post: NSObject?,views: () -> [UIView]) -> String? {
        let rules = Model.shared.rules
        let config = rules.config
        var item = FeedItem(labels:[],kinds:[])
        if matches(owner,"TTKLivePreviewPageBaseViewController") { item.kinds.insert(.live) }
        if matches(owner,"TTKFeedUserRecommendCardViewController") || matches(owner,"TTKUserRecommendContainerViewController") {
            item.kinds.insert(.accounts)
        }
        guard let post else { return rules.reason(item) }
        if !rules.allowed.isEmpty || !rules.authors.isEmpty {
            item.author = PostTools.author(post)
            if let author = item.author, rules.allowed.contains(account(author)) { return nil }
        }
        let duration = (config.minSeconds ?? 0) > 0 || (config.maxSeconds ?? 0) > 0
        if config[.live] || duration, yes(post,"isLive") { item.kinds.insert(.live) }
        if duration, !item.kinds.contains(.live), obj(post,"photoAlbum") == nil, !yes(post,"isStory") {
            item.duration = number(obj(post,"video"),"durationS")?.doubleValue
        }
        if config[.ads], ["isAds","isAdsOrPseudoAds","isSoftAds","isCPCAd","isBiddingAdVideo","isNoAccountAd"]
            .contains(where:{ yes(post,$0) }) { item.kinds.insert(.ads) }
        if config[.accounts], yes(post,"isUserRecommendBigCard") || yes(post,"isRecommendUserCard") {
            item.kinds.insert(.accounts)
        }
        if config[.shop], commerce(post) { item.kinds.insert(.shop) }
        if config[.ai], generated(post) { item.kinds.insert(.ai) }
        if config[.reposts] {
            if let id = string(post,"repostFeedRecallUserID"), id != "0", id.allSatisfy(\.isNumber) {
                item.reposterID = id
                item.kinds.insert(.reposts)
            }
            if yes(post,"isRepost") { item.kinds.insert(.reposts) }
        }
        if !rules.words.isEmpty || !rules.tags.isEmpty {
            if let caption = string(post,"descriptionString") { item.labels.append(caption) }
            if let caption = string(post,"captionWithLineBreaks"), caption != item.labels.first { item.labels.append(caption) }
            if !rules.tags.isEmpty {
                for (field,key) in [("textExtras","hashtagName"),("challengeList","challengeName")] {
                    guard let extras = obj(post,field) as? NSArray else { continue }
                    for case let extra as NSObject in extras.prefix(64) {
                        if let tag = string(extra,key), !tag.isEmpty, tag.utf8.count <= 400 {
                            item.labels.append(tag.hasPrefix("#") ? tag:"#"+tag)
                        }
                    }
                }
            }
        }
        if let match = rules.reason(item) { return match }
        guard !config.enabled.isDisjoint(with:[.ads,.live,.reposts,.ai,.shop,.accounts]) else { return nil }
        let caption = string(post,"descriptionString")
        var badges: [String] = []
        for view in views() {
            if config[.reposts], matches(view,"TTKUpvoteBubbleScrollerView") {
                repostBubble(view,post:post,item:&item)
            }
            guard view is UILabel || view is UIButton, view.bounds.height <= 88,
                  !(view.superview is UIButton && view is UILabel) else { continue }
            let title = Visible.title(view)
            guard !title.isEmpty, title != caption, title.utf8.count <= 240 else { continue }
            switch NSStringFromClass(type(of:view)) {
            case "AWEPlayInteractionAuthorUserNameButton","AWEPlayInteractionDescriptionLabel",
                 "AWEPlayInteractionDescriptionTailLabel","AWEPlayInteractionAuthorView": continue
            default: break
            }
            // The globally visible LIVE entry and profile's online badge do not
            // describe the kind of post currently playing.
            if title.uppercased() == "LIVE" { continue }
            badges.append(title)
        }
        let visible = Recognition.feed(badges)
        if visible.kinds.isEmpty && item.reposters.isEmpty && !item.kinds.contains(.reposts) { return nil }
        item.kinds.formUnion(visible.kinds)
        item.reposter = visible.reposter
        return rules.reason(item)
    }

    private static func commerce(_ post: NSObject) -> Bool {
        if yes(post,"hasProductsOfVSA") || yes(post,"isLiveHasProducts") ||
            obj(post,"feedProductSelectionCardProductInfoModel") != nil { return true }
        if let id = string(obj(post,"productData"),"productID"), id != "0" { return true }
        return (obj(post,"productInfo") as? NSArray)?.count ?? 0 > 0 ||
            (obj(post,"ecImageProductListMap") as? NSDictionary)?.count ?? 0 > 0
    }

    private static func generated(_ post: NSObject) -> Bool {
        let author = obj(post,"aigcInfoModel")
        if yes(author,"createByAI") || (number(author,"aigcLabelType")?.intValue ?? 0) > 0 { return true }
        let label = obj(post,"moderationAigcInfoModel")
        return yes(label,"isShortDramaAIGC") || yes(label,"hasLikelyAIEditedLabel") ||
            (number(label,"moderationAigcLabelType")?.intValue ?? 0) > 0 || yes(obj(post,"textModeInfoModel"),"isAITextMode")
    }

    // Only the current, visible bubble belongs to this post. “You reposted”,
    // an unrelated tutorial, or a stale bubble in a reused cell cannot decide
    // whether somebody on the user's exception list reposted this item.
    private static func repostBubble(_ view: UIView,post: NSObject,item: inout FeedItem) {
        guard let source = [obj(view,"datasource"),obj(view,"delegate")].compactMap({$0})
            .first(where:{ matches($0,"TTKUpvoteBubbleScrollerViewController") && obj($0,"displayView") === view }),
              obj(source,"aweme") === post, !yes(source,"isDisplayingGuideElement"),
              let index = number(view,"displayingIndex")?.intValue, index >= 0,
              let data = obj(source,"dataController"), obj(data,"aweme") === post, !yes(data,"onlyMyUpvote"),
              let list = obj(data,"bubbles") as? NSArray, index < list.count,
              let bubble = list[index] as? NSObject, matches(bubble,"TTKUpvoteBubbleModel"),
              bubble !== obj(data,"repostGuideBubble"), bubble !== obj(data,"myUpvoteBubble") else { return }
        let upvote = obj(bubble,"upvote")
        guard !yes(upvote,"isFake"), !yes(upvote,"isMyNewUpvote") else { return }
        var users: [NSObject] = []
        if let list = obj(bubble,"repostedUsers") as? NSArray {
            users = list.prefix(12).compactMap { $0 as? NSObject }
        }
        if let user = obj(upvote,"user"), item.reposterID == nil || string(user,"userID") == item.reposterID {
            users.append(user)
        }
        for user in users where matches(user,"AWEUserModel") {
            guard let raw = string(user,"uniqueIDForShow") else { continue }
            let handle = "@" + account(raw)
            guard Recognition.isHandle(handle) else { continue }
            if !item.reposters.contains(handle) { item.reposters.append(handle) }
        }
        if !item.reposters.isEmpty { item.kinds.insert(.reposts) }
    }
}
