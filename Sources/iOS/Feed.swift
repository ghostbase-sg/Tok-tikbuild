import UIKit

extension Effect {
    func feed(_ owner: NSObject,_ view: UIView,revealed: Bool = false) {
        let model = obj(owner,"model")
        let post = matches(model,"AWEAwemeModel") ? model:nil
        guard post != nil || FeedSignals.supportedCard(owner) else { return }
        toolPost = model
        feedRoot = view
        identity = string(post,"itemID")
        let config = Model.shared.config
        let focus = config[.focusMode] && PostTools.focus
        var nodes: [UIView]?
        func visible() -> [UIView] {
            if let nodes { return nodes }
            let result = Visible.nodes(view,budget:config.wantsOverlays || focus ? 550:320)
            nodes = result
            return result
        }
        if !revealed {
            let reason = config.filtersFeed ? FeedSignals.reason(owner,post:post,views:visible):nil
            if !keepsReveal(view,reason:reason), let reason {
                filtered = true
                filterPost(view,reason:reason)
                return
            }
        }
        if config[.noRefresh] || config.wantsOverlays || focus {
            applyOverlays(config.wantsOverlays || focus ? visible():[],view,focus:focus)
        }
        guard !awaitingCenter, let post, identity != nil else { return }
        if config.customHeader { header(view) }
        let menu = postTools(view,post:post)
        if !focus && (config[.date] || config[.region]), !yes(post,"isLive") {
            var parts: [String] = []
            if config[.date], let value = number(post,"createTime")?.doubleValue, value.isFinite, value > 0 {
                parts.append(PostDate.format(value))
            }
            if config[.region], let region = string(post,"region"), region.count == 2, region.allSatisfy(\.isLetter) {
                let locale = Locale(identifier:Model.shared.ru ? "ru":"en")
                if let title = locale.localizedString(forRegionCode:region.uppercased()) { parts.append(title) }
            }
            if !parts.isEmpty {
                let label = stamp(parts.joined(separator:" · "),in:view)
                let offset = menu && config[.toolsOnLeft] ? 62.0:14.0
                label.frame.origin = CGPoint(x:offset,y:view.safeAreaInsets.top+66)
                label.frame.size.width = min(label.frame.width,max(1,view.bounds.width-offset-54))
            }
        }
        if config.wantsPlayer {
            later(0.12) { [weak view] effect,item in
                guard let view, view.displayed, obj(item,"model") === post else { return }
                effect.attachPlayer(view,post:post)
            }
        }
    }
    func stamp(_ text: String,in root: UIView) -> Badge {
        let label = Badge()
        label.text = "  " + text + "  "
        label.font = .monospacedDigitSystemFont(ofSize:11,weight:.semibold)
        label.backgroundColor = UIColor.black.withAlphaComponent(0.60)
        label.textColor = .white
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.7
        label.layer.cornerRadius = 6
        label.layer.cornerCurve = .continuous
        label.clipsToBounds = true
        label.sizeToFit()
        label.frame.size = CGSize(width:min(label.bounds.width,max(0,root.bounds.width-12)),height:21)
        install(label,in:root)
        return label
    }
    private func overlayRole(_ view: UIView) -> Flag? {
        switch NSStringFromClass(type(of:view)) {
        case "AWEPlayInteractionAuthorUserNameButton","AWEPlayInteractionAuthorView": return .author
        case "AWEPlayInteractionDescriptionLabel","AWEPlayInteractionDescriptionTailLabel": return .description
        case "AWEPlayInteractionMusicView": return .hideDisc
        case "AWEAwemeMusicInfoView": return .music
        case "AWEPlayInteractionUserAvatarView": return .hideAvatar
        case "AWEPlayInteractionFollowPromptView": return .hideFollow
        case "TTKRepostButtonView": return .hideRepost
        case "TTKFeedBottomPOIView","TTKFeedBottomPOINewRefactorView","TTKFeedBottomPOIRefactorView",
             "TTKFeedPOIBannerView": return .hideLocation
        default:
            guard view is UIControl || view.isAccessibilityElement else { return nil }
            let title = Visible.title(view)
            guard !title.isEmpty, title.utf8.count < 300 else { return nil }
            return Recognition.overlay(title)
        }
    }
    private func avatarControls(_ view:UIView,focus:Bool) {
        let config = Model.shared.config
        if focus || (config[.hideAvatar] && config[.hideFollow]) { hide(view); return }
        let follow = ["followIconView","followCompleteIconView","followAnimationView","followPromptView"]
            .compactMap { obj(view,$0) as? UIView }.filter { $0.isDescendant(of:view) }
        if config[.hideFollow] { for child in follow { hide(child) } }
        if config[.hideAvatar] {
            for key in ["userAvatarView","liveMarkView","userAvatarLinkIcon","friendLabel"] {
                guard let child = obj(view,key) as? UIView, child.isDescendant(of:view),
                      !follow.contains(where:{ $0.isDescendant(of:child) }) else { continue }
                hide(child)
            }
        }
    }

    // Only the component's own controls are needed during mounting. Do not
    // wait for its parent cell to be centered or enumerate an offscreen feed.
    func initialOverlay(_ element:NSObject) {
        func conceal(_ node:NSObject?,_ names:[String]) {
            for name in names {
                if let target = obj(node,name) as? UIView { hide(target) }
            }
        }
        switch role {
        case "feedAuthor": conceal(element,["authorButton","authorView"])
        case "feedDisc": conceal(element,["musicView"])
        case "feedSound": conceal(element,["musicInfoView"])
        case "feedCaption":
            if let manager = obj(element,"viewManager"), matches(manager,"AWEPlayInteractionDescriptionViewManagerV2") {
                conceal(manager,["loadedDescriptionLabel","descriptionLabelView"])
            }
        case "feedAvatar":
            if let view = obj(element,"userAvatarView") as? UIView { avatarControls(view,focus:false) }
        case "feedPOI": conceal(element,["retagPOIView","createPOIView"])
        default: break
        }
    }

    private func applyOverlays(_ views:[UIView],_ cell: UIView,focus: Bool) {
        let config = Model.shared.config
        if config[.noRefresh], let list = cell.ancestor(UIScrollView.self),
           let refresh = list.refreshControl, !refresh.isRefreshing, refresh.isEnabled {
            refresh.isEnabled = false
            rollback.append { [weak refresh] in refresh?.isEnabled = true }
        }
        for view in views {
            guard view !== cell, view.bounds.height < cell.bounds.height * 0.5 else { continue }
            if focus && matches(view,"AWEFeedVideoButton") { hide(view); continue }
            if matches(view,"AWEPlayInteractionUserAvatarView") {
                avatarControls(view,focus:focus)
                continue
            }
            guard let role = overlayRole(view) else { continue }
            if focus { hide(view); continue }
            if matches(view,"AWEFeedVideoButton") {
                // A preference can be enabled after this element has mounted.
                // Its localized accessibility title is only a fallback on that card.
                FeedButtons.identify(view,as:role)
                continue
            }
            if let count = Recognition.counter(for:role) {
                let close = view.subviews + (view.superview?.subviews ?? []).filter {
                    abs($0.center.x-view.center.x) < 22 && abs($0.frame.minY-view.frame.maxY) < 22
                }
                if config[count] {
                    for case let label as UILabel in close where Recognition.numeric(label.text ?? "") { hide(label) }
                }
                if config[role] {
                    if !config[count], view.subviews.contains(where:{ $0 is UILabel && Recognition.numeric(Visible.title($0)) }),
                       let icon = (view as? UIButton)?.imageView ?? view.subviews.compactMap({$0 as? UIImageView}).first {
                        hide(icon)
                    } else { hide(view) }
                }
            } else if config[role] { hide(view) }
        }
    }
    func cover(_ cell: UIView) {
        guard let model = obj(cell,"model"), let stat = obj(model,"statistics"),
              cell.bounds.width > 54, cell.bounds.height > 60 else { return }
        let locale = Locale(identifier:Model.shared.ru ? "ru":"en")
        let fields = [("diggCount","heart.fill",tr("Лайки","Likes")),
                      ("commentCount","bubble.right.fill",tr("Комментарии","Comments")),
                      ("shareCount","arrowshape.turn.up.right.fill",tr("Отправки","Shares"))]
        let text = NSMutableAttributedString(string:"  ")
        var spoken: [String] = []
        for (key,symbol,title) in fields {
            guard let count = number(stat,key)?.int64Value, count >= 0,
                  let image = UIImage(systemName:symbol,withConfiguration:UIImage.SymbolConfiguration(pointSize:9,weight:.medium))
            else { continue }
            let icon = NSTextAttachment()
            icon.image = image.withTintColor(.white,renderingMode:.alwaysOriginal)
            icon.bounds = CGRect(x:0,y:-1,width:10,height:9)
            text.append(NSAttributedString(attachment:icon))
            let value = count.formatted(.number.locale(locale).notation(.compactName).precision(.fractionLength(0...1)))
            text.append(NSAttributedString(string:" \(value)  "))
            spoken.append("\(title) \(count.formatted(.number.locale(locale)))")
        }
        guard !spoken.isEmpty else { return }
        // Keep the host's pinned, private, sponsored and subscriber badges visible.
        var top: CGFloat = 5
        for key in ["topLabel","collabTag","privacyIconImageView","adsOnlyTag","subOnlyVideoTag","recentFollowingNewTag"] {
            guard let badge = obj(cell,key) as? UIView, badge.isDescendant(of:cell), badge.displayed else { continue }
            let frame = badge.convert(badge.bounds,to:cell)
            if frame.minY < 34 { top = max(top,frame.maxY+4) }
        }
        guard top + 23 < cell.bounds.height - 26 else { return }
        let label = stamp("",in:cell)
        label.font = .monospacedDigitSystemFont(ofSize:10,weight:.semibold)
        label.attributedText = text
        label.accessibilityLabel = spoken.joined(separator:", ")
        label.isAccessibilityElement = true
        label.sizeToFit()
        label.frame = CGRect(x:5,y:top,width:min(label.bounds.width,cell.bounds.width-10),height:21)
    }
}
