import UIKit

/// Route only an explicit save of the currently displayed feed video. The
/// item, channel, player and export must all refer to the same publication.
@MainActor
enum NativeVideoSave {
    private static weak var question:UIAlertController?
    private static var acceptingStandard = false

    private static func sharePanel(_ source:UIView?) -> UIViewController? {
        var controller = source?.presenter
        while let vc = controller {
            if matches(vc,"TTKNShareBasePanelViewController") || matches(vc,"TTKShareBasePanelController") { return vc }
            controller = vc.parent
        }
        let top = Host.instance.top
        return matches(top,"TTKNShareBasePanelViewController") || matches(top,"TTKShareBasePanelController") ? top:nil
    }

    private static func dismiss(_ panel:UIViewController?) {
        guard let panel, !panel.isBeingDismissed, panel.presentedViewController == nil else { return }
        if let button = obj(panel,"closeButton") as? UIButton, button.window != nil,
           button.isEnabled, button.allControlEvents.contains(.touchUpInside) {
            button.sendActions(for:.touchUpInside)
        } else if panel.presentingViewController != nil {
            panel.dismiss(animated:!UIAccessibility.isReduceMotionEnabled)
        }
    }

    private static func differentKind(_ post:NSObject) -> Bool {
        obj(post,"photoAlbum") != nil || yes(post,"isStory") || yes(post,"isPhotoClip") ||
            yes(post,"isAdsOrPseudoAds") || yes(post,"isDraft") || yes(post,"isLive")
    }

    private static func regularVideo(_ post:NSObject) -> Bool {
        matches(post,"AWEAwemeModel") && matches(obj(post,"video"),"AWEVideoModel") && !differentKind(post)
    }

    private static func models(_ sender:NSObject,hold:Bool) -> [NSObject] {
        let context = obj(sender,hold ? "shareContext":"context")
        let info = obj(context,"awemeInfo")
        let options = hold ? nil:obj(sender,"downloadOptions")
        var items = [NSObject]()
        for candidate in [obj(context,"aweme"),obj(info,"fromAweme"),obj(options,"awemeModel"),
                          hold ? obj(sender,"model"):nil].compactMap({$0}) {
            if matches(candidate,"AWEAwemeModel"), !items.contains(where:{ $0 === candidate }) { items.append(candidate) }
        }
        return items
    }

    static func route(_ sender:NSObject,_ action:String,_ next:JTContinuation) {
        let hold = action == "saveLongPress"
        guard !acceptingStandard, UIApplication.shared.applicationState == .active else { next.resume(); return }
        let context = obj(sender,hold ? "shareContext":"context")
        if hold {
            guard matches(sender,"TTKFeedInteractionLongPressPanelManager"), !yes(sender,"isPhtoMode"),
                  yes(sender,"p_shouldShowDownload") else { next.resume(); return }
        } else {
            guard matches(sender,"AWEDownloadShareChannel"), matches(context,"AWEShareContext"),
                  yes(sender,"isShareItemEnabled"), number(sender,"forceDisable")?.boolValue == false else {
                next.resume(); return
            }
        }
        guard !yes(context,"isShareFromCommentLongPress"), !yes(context,"isShareFromAfterPublish"),
              !yes(context,"isShareFromMinis"), !yes(context,"isDownloadPhotoAlbumMergeVideo") else {
            next.resume(); return
        }
        let info = obj(context,"awemeInfo")
        let options = hold ? nil:obj(sender,"downloadOptions")
        let sources = models(sender,hold:hold)
        if let source = sources.first, differentKind(source) { next.resume(); return }
        guard obj(options,"commentModel") == nil else { next.resume(); return }
        let changed = tr("Откройте меню заново на нужном видео.","Reopen the menu on the video you want to save.")
        guard let owner = Host.instance.post, let root = owner.viewIfLoaded, let window = root.window,
              let post = obj(owner,"model"), regularVideo(post), let id = string(post,"itemID"), id != "0" else {
            // A feed share sheet can temporarily detach its player. Never
            // turn loss of the selected feed card into a branded download.
            if hold || (!sources.isEmpty && (yes(context,"isFromSharePanel") || yes(context,"isShareFromLongPress"))) {
                Notice.show(changed)
            } else { next.resume() }
            return
        }
        guard !sources.isEmpty, sources.allSatisfy({ string($0,"itemID") == id }) else {
            Notice.show(changed,in:window)
            return
        }
        let permission = Media.permission(post)
        let valid:Media.Validity = { [weak owner,weak root,weak post,weak window] in
            guard let owner, let root, let post, let window, root.window === window,
                  owner.viewIfLoaded === root, obj(owner,"model") === post, string(post,"itemID") == id,
                  Host.instance.centered(root) else { return false }
            if let other = Host.instance.post, other !== owner, let view = other.viewIfLoaded,
               view.window === window, Host.instance.centered(view) { return false }
            return true
        }
        let source = (obj(next,"sourceView") ?? obj(sender,"shareView")) as? UIView
        let panel = hold ? (obj(sender,"longPressPanelVC") as? UIViewController):sharePanel(source)
        let restricted = Media.audioRestricted(post) || yes(info,"authorIsPrivateAccount") ||
            yes(obj(info,"downloadACLItem"),"shouldMute") || yes(obj(options,"currentACLItem"),"shouldMute") ||
            yes(options,"shouldMuteVideo") ||
            yes(options,"isMaskDownload") || (!hold && yes(sender,"shouldMuteDownload")) ||
            (options != nil && number(options,"allowDownloadWithoutWatermark")?.boolValue != true)

        guard !restricted, permission.clean, sources.allSatisfy({ regularVideo($0) && Media.permission($0).clean }),
              !Media.directFiles(post,permission:permission,firstOnly:true).options.isEmpty else {
            // A prepared action is synchronous. Never replay it after the host
            // has already finished that callback or create a second download.
            guard action != "savePrepared" else { Notice.show(Media.noClean,in:window); return }
            offerStandard(panel:panel,window:window,valid:{ [weak sender] in
                guard let sender, valid() else { return false }
                let current = models(sender,hold:hold)
                return !current.isEmpty && current.allSatisfy({ string($0,"itemID") == id })
            },next:next)
            return
        }
        if hold { JTCloseDownloadPanel(sender) } else { dismiss(panel) }
        let size = Model.shared.config.videoSize ?? .source
        Task { @MainActor [weak root,weak post,weak window] in
            // Some panels animate the player outside the screen center.
            // Revalidate after dismissal, even when the item changed mid-swipe.
            for _ in 0..<10 {
                if valid() { break }
                try? await Task.sleep(nanoseconds:40_000_000)
            }
            guard let root, let post, valid(), UIApplication.shared.applicationState == .active else {
                Notice.show(tr("Видео сменилось. Повторите сохранение.","The video changed. Try saving again."),in:window)
                return
            }
            Media.saveDirect(post,in:root,size:size,stillCurrent:valid)
        }
    }

    // Only the explicit second action may use TikTok's regular, potentially
    // branded file. There is no global fallback or switch to enable clean saves.
    private static func offerStandard(panel:UIViewController?,window:UIWindow,valid:@escaping Media.Validity,next:JTContinuation) {
        guard question == nil else { return }
        guard let parent = panel ?? Host.instance.top, parent.viewIfLoaded?.window != nil,
              !(parent is UIAlertController), parent.presentedViewController == nil,
              !parent.isBeingDismissed, !parent.isBeingPresented else { Notice.show(Media.noClean,in:window); return }
        let alert = UIAlertController(title:Media.noClean,
            message:tr("TikTok предлагает обычную версию. На ней может быть водяной знак.",
                       "TikTok offers its standard copy. It may include a watermark."),preferredStyle:.alert)
        alert.addAction(UIAlertAction(title:tr("Отмена","Cancel"),style:.cancel))
        alert.addAction(UIAlertAction(title:tr("Сохранить версию TikTok","Save TikTok’s copy"),style:.default) { [weak window] _ in
            guard valid() else {
                Notice.show(tr("Видео сменилось. Откройте меню заново.","The video changed. Open the menu again."),in:window)
                return
            }
            acceptingStandard = true
            defer { acceptingStandard = false }
            next.resume()
        })
        question = alert
        parent.present(alert,animated:!UIAccessibility.isReduceMotionEnabled)
    }
}
