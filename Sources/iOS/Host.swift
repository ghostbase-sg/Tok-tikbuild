import UIKit
import SwiftUI

@_cdecl("JerkTokStart")
public func startJerkTok() { DispatchQueue.main.async { Host.instance.start() } }
@_cdecl("JerkTokPresent")
public func showJerkTok() { DispatchQueue.main.async { Host.instance.present() } }

func obj(_ receiver: NSObject?,_ name: String) -> NSObject? { JTValue(receiver,name) as? NSObject }
func number(_ receiver: NSObject?,_ name: String) -> NSNumber? { obj(receiver,name) as? NSNumber }
func yes(_ receiver: NSObject?,_ name: String) -> Bool { number(receiver,name)?.boolValue == true }
func string(_ receiver: NSObject?,_ name: String) -> String? {
    let v = obj(receiver,name)
    guard let s = v as? String ?? (v as? NSNumber)?.stringValue, !s.isEmpty else { return nil }
    return s
}
func matches(_ obj: NSObject?,_ name: String) -> Bool {
    guard let cls = NSClassFromString(name) else { return false }
    return obj?.isKind(of:cls) == true
}

extension UIView {
    var presenter: UIViewController? {
        var item: UIResponder? = self
        while let current = item {
            if let vc = current as? UIViewController { return vc }
            item = current.next
        }
        return nil
    }
    var displayed: Bool {
        guard let window, !bounds.isEmpty else { return false }
        let rect = convert(bounds,to:window)
        var v: UIView? = self
        while let a = v {
            if a.isHidden || a.alpha < 0.02 || (a.clipsToBounds && !a.convert(a.bounds,to:window).intersects(rect)) { return false }
            v = a.superview
        }
        return window.bounds.intersects(rect)
    }
    func ancestor<T: UIView>(_ type: T.Type) -> T? {
        var p = superview
        while let v = p { if let result = v as? T { return result }; p = v.superview }
        return nil
    }
}

final class Badge: UILabel, JTDecoration {}
final class Control: UIButton, JTDecoration {}
final class PanelView: UIView, JTDecoration {}

private final class SettingsHost: UIHostingController<Root> {
    override var preferredStatusBarStyle:UIStatusBarStyle {
        traitCollection.userInterfaceStyle == .dark ? .lightContent:.darkContent
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // A system picker can briefly cover this controller. Only refresh
        // the underlying TikTok views when the settings sheet itself closes.
        guard isBeingDismissed || presentingViewController == nil else { return }
        DispatchQueue.main.async { [weak self] in
            let host = Host.instance
            if host.presented === self { host.presented = nil }
            if host.presented == nil { host.resumeVisible() }
        }
    }
}

@MainActor
final class Effect {
    var rollback: [() -> Void] = []
    weak var owner: NSObject?
    var role = ""
    var revision = 0
    var identity: String?
    weak var toolPost: NSObject?
    weak var feedRoot: UIView?
    weak var toolButton: Control?
    weak var trigger: PostActionTrigger?
    var quickActionTitle: String?
    var checkedTools = false
    var settled = false
    var filtered = false
    var awaitingDisplay = false
    var awaitingCenter = false
    var queued = false
    var reflow: (() -> Void)?
    var retained: AnyObject?
    func install(_ view: UIView, in host: UIView) {
        host.addSubview(view)
        rollback.append { [weak view] in view?.removeFromSuperview() }
    }
    func hide(_ view: UIView) {
        guard !view.isHidden else { return }
        view.isHidden = true
        rollback.append { [weak view] in view?.isHidden = false }
    }
    func undo() {
        revision &+= 1
        for action in rollback.reversed() { action() }
        rollback.removeAll()
        retained = nil
        reflow = nil
        identity = nil
        toolPost = nil
        feedRoot = nil
        toolButton = nil
        trigger = nil
        quickActionTitle = nil
        checkedTools = false
        settled = false
        filtered = false
        awaitingDisplay = false
        awaitingCenter = false
    }
    func later(_ delay: Double,_ call: @escaping (Effect, NSObject) -> Void) {
        let version = revision
        DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak self] in
            guard let self, self.revision == version, let owner = self.owner else { return }
            call(self,owner)
        }
    }
}

@MainActor
final class Host: NSObject {
    static let instance = Host()
    static var supported: Bool {
        let info = Bundle.main.infoDictionary
        return info?["CFBundleShortVersionString"] as? String == "48.3.0"
            && info?["CFBundleVersion"] as? String == "483034"
            && NSClassFromString("TTKSettingsViewController") != nil
    }
    private var running = false
    private var settingsRevision = 0
    private var previous: Settings?
    private let effects = NSMapTable<NSObject,Effect>(keyOptions:[.weakMemory,.objectPointerPersonality],valueOptions:.strongMemory)
    weak var presented: UIViewController?
    weak var settingsController: UIViewController?
    weak var post: UIViewController?
    weak var tabs: UIView?
    var top: UIViewController? {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({$0 as? UIWindowScene})
            .first(where:{$0.activationState == .foregroundActive}),
              var vc = scene.windows.first(where:{$0.isKeyWindow})?.rootViewController else { return nil }
        while let child = vc.presentedViewController ?? (vc as? UINavigationController)?.visibleViewController
            ?? (vc as? UITabBarController)?.selectedViewController, child !== vc { vc = child }
        return vc
    }
    func start() {
        // The guest sign-in screen can be reached before the settings class loads.
        // Keep the diagnostic gesture available even if a signer rewrote the version.
        if Bundle.main.infoDictionary?["JerkTokInstallID"] != nil || Self.supported {
            LoginAccess.shared.install()
        }
        guard Self.supported else { return }
        if running {
            if UIApplication.shared.applicationState == .active, presented == nil {
                if let vc = top, matches(vc,"TTKSettingsViewController") { receive(vc,"settings") }
                resumeVisible()
            }
            return
        }
        // Defer a clean install until activation. Existing chat locks must be in
        // place before their first view appears, including on a deep-link launch.
        if UIApplication.shared.applicationState != .active,
           !ChatLock.any, Model.shared.config == Settings() { return }
        running = true
        changed()
        NotificationCenter.default.addObserver(self,selector:#selector(changed),name:.jtChanged,object:nil)
    }
    func present(from parent: UIViewController? = nil) {
        guard presented == nil, let source = parent ?? top, !(source is UIAlertController) else { return }
        #if !targetEnvironment(simulator)
        guard Self.supported else { return }
        #endif
        guard source.viewIfLoaded?.window != nil, source.presentedViewController == nil,
              !source.isBeingDismissed else { return }
        let controller = SettingsHost(rootView:Root())
        controller.modalPresentationStyle = .fullScreen
        presented = controller
        source.present(controller,animated:true)
    }
    private func enabled(_ role: String) -> Bool {
        let c = Model.shared.config
        switch role {
        case "likes","comments","shares","saves":
            guard let f = Flag(rawValue:role), let counter = Recognition.counter(for:f) else { return false }
            return c[f] || c[counter]
        case "feedAuthor": return c[.author]
        case "feedAvatar": return c[.hideAvatar] || c[.hideFollow]
        case "feedDisc": return c[.hideDisc]
        case "feedSound": return c[.music]
        case "feedCaption": return c[.description]
        case "feedPOI": return c[.hideLocation]
        case "post": return true
        case "commentCell": return c.changesCommentCells
        case "commentSection": return c.opacity < 1
        case "discussion": return c.changesComments
        case "commentPhoto": return c[.saveImages]
        case "cover": return c[.profileStats]
        case "chat": return c.changesChat || ChatLock.any
        case "chatPreview": return ChatLock.any || c[.lockChats]
        case "message": return c[.keepText] || c[.exactTime] || c[.voiceNotes]
        case "inbox": return c[.markRead]
        case "privacy","privacyPage": return !c.wantsPrivacy.isEmpty
        case "tabs": return c[.dock]
        case "avatar": return c.mine != .system || c.others != .system
        case "header": return c.customHeader
        case "profileSurface": return c[.saveImages] || c[.oled]
        case "replies": return c[.expand]
        default: return false
        }
    }
    @objc private func changed() {
        let config = Model.shared.config
        let changes = HostChanges(from:previous,to:config)
        previous = config
        var roles = ["settings"]
        let optional = ["privacy","commentCell","commentPhoto","discussion","cover","avatar","header","replies","chat","chatPreview","message","inbox","tabs",
                        "feedAuthor","feedAvatar","feedDisc","feedSound","feedCaption","feedPOI"]
        roles += optional.filter { enabled($0) }
        if FeedButtons.fields.keys.contains(where:enabled) {
            roles += ["likes","comments","shares","saves","buttonLayout"]
        }
        if FeedButtons.fields.keys.contains(where:changes.refreshes) { FeedButtons.refresh() }
        Privacy.shared.sync(config)
        ChatLock.changed()
        if enabled("privacy") { roles.append("privacyPage") }
        // Built-in saving needs the current visible post, but no player
        // hooks, hierarchy scans, file resolution or network on a scroll.
        roles += ["feedCell","settledCell","settledPost","retireFeedCell","post","postChanged"]
        roles += ["saveItem","saveSelected","savePrepared","saveLongPress"]
        if !config[.focusMode] { PostTools.focus = false }
        if config.wantsPlayer { roles.append("player") }
        if config[.progress] { roles += ["progressSource","progressRetire"] }
        else { Playback.progressManager = nil }
        if config[.pip] { roles += ["pipSource","pipRetire"] }
        else { Playback.pipComponent = nil }
        if config[.noDouble] || config[.likeVideo] { roles.append("double") }
        if enabled("avatar") || enabled("profileSurface") { roles += ["account","profile"] }
        if enabled("chat") { roles.append("chatHide") }
        if enabled("message") { roles += ["showMessage","endMessage"] }
        if config[.keepText] { roles += ["inboxDelivery","inboxRecall"] }
        if enabled("commentCell") { roles += ["showComment","endComment"] }
        if enabled("commentSection") { roles += ["commentSection","retire.commentSection"] }
        // A feed-only preference must not install callbacks in every message,
        // profile, avatar or comment cell. Keep reuse paired with each feature.
        let reusable = ["post","message","inbox","chatPreview","avatar","cover","commentCell","commentPhoto","discussion"]
        roles += reusable.filter { roles.contains($0) }.map { "retire." + $0 }
        roles += Panel.confirm.flags.filter { config[$0] }.map(\.rawValue)
        if config[.noRefresh] { roles.append("refresh") }
        if config[.noShift] {
            roles += ["noShift","commentPlayer","commentPanelState","commentTransform","commentPlayerEnd","commentOpening","commentLayout"]
        } else { CommentLayout.reset() }
        if config[.dock] { roles.append("tabTapped") }
        let feedTabs = !config[.topTabs].isEmpty || config[.hideSearch] || config[.hideLive]
        if feedTabs { roles.append("feedTabs") }
        if config[.stopStories] { roles.append("stories") }
        JTConnect(roles, { receiver, role in Host.instance.receive(receiver,role) },
                  { receiver, action, next in
            switch action {
            case "saveSelected","savePrepared","saveLongPress":
                NativeVideoSave.route(receiver,action,next)
            default:
                Confirmations.route(receiver,action,next)
            }
        })
        if changes.refreshes("header") {
            if feedTabs { FeedTabLayout.refresh() } else { FeedTabLayout.reset() }
        }
        let visible = effects.keyEnumerator().allObjects.compactMap { $0 as? NSObject }
        for item in visible {
            guard let state = effects.object(forKey:item) else { continue }
            let role = state.role
            if enabled(role) {
                if !changes.refreshes(role) { continue }
                if role == "tabs" { state.identity = nil }
                receive(item,role)
            } else {
                state.undo()
                effects.removeObject(forKey:item)
            }
        }
        if config.speed == 1 && !config[.progress] && !config[.background] { Playback.restore() }
        discoverVisible()
    }
    // Called only on startup, after a settings change and after dismissing our
    // sheet. Never walk the hierarchy during normal scrolling.
    func discoverVisible() {
        let c = Model.shared.config
        if c[.dock] {
            if tabs?.window == nil { tabs = TabLayout.discover() }
            if let tabs, effects.object(forKey:tabs) == nil { receive(tabs,"tabs") }
        }
        if post?.viewIfLoaded?.displayed != true {
            guard let visible = top, visible !== presented else { return }
            var stack = [visible]
            var budget = 64
            while let controller = stack.popLast(), budget > 0 {
                budget -= 1
                guard let view = controller.viewIfLoaded, view.displayed else { continue }
                if matches(controller,"AWEAwemeBaseViewController"), !isChatAttachment(controller) {
                    if let window = view.window, view.convert(view.bounds,to:window)
                        .contains(CGPoint(x:window.bounds.midX,y:window.bounds.midY)) {
                        post = controller
                        break
                    }
                }
                stack.append(contentsOf:controller.children.prefix(16))
            }
        }
        if let post, post.viewIfLoaded?.displayed == true {
            if c[.noShift] { CommentLayout.prepare(post) }
            if effects.object(forKey:post) == nil { receive(post,"post") }
        }
    }
    func resumeVisible() {
        guard running else { return }
        discoverVisible()
        if Model.shared.config.customHeader { FeedTabLayout.refresh() }
        Effect.resumeFilteredPost()
        for case let item as NSObject in effects.keyEnumerator().allObjects {
            guard let state = effects.object(forKey:item), state.awaitingDisplay, enabled(state.role) else { continue }
            receive(item,state.role)
        }
    }
    private func retire(_ item: NSObject) {
        if Model.shared.config[.noShift], item is UIViewController { CommentLayout.retire(item) }
        effects.object(forKey:item)?.undo()
        effects.removeObject(forKey:item)
        if item === post { post = nil }
    }
    func centered(_ view: UIView?) -> Bool {
        guard let view, let window = view.window, view.displayed else { return false }
        return view.convert(view.bounds,to:window).contains(CGPoint(x:window.bounds.midX,y:window.bounds.midY))
    }
    // Chat-room attachments can inherit the same base controller as posts.
    // Never install public feed actions on an attachment viewer.
    private func isChatAttachment(_ item: NSObject) -> Bool {
        matches(item,"AWEIMChatRoomDMMediaDetailCellController")
            || matches(item,"AWEIMChatRoomLivePhotoDetailCellController")
            || matches(item,"AWEIMChatRoomPictureDetailCellController")
            || matches(item,"AWEIMChatRoomVideoDetailCellController")
            || matches(item,"TTKCanvasPlatformDMPictureDetailCellController")
    }
    private func learnedProfile(_ controller: NSObject) {
        guard let id = string(obj(controller,"user"),"userID"), id != "0", id != TabLayout.me else { return }
        TabLayout.me = id
        guard enabled("avatar") else { return }
        // The current profile often arrives a frame after the avatars.
        // Refresh only live avatar bindings, leaving other feed effects alone.
        for case let avatar as NSObject in effects.keyEnumerator().allObjects {
            guard effects.object(forKey:avatar)?.role == "avatar",
                  let view = obj(avatar,"view") as? UIView, view.displayed else { continue }
            receive(avatar,"avatar")
        }
    }
    func receive(_ item: NSObject,_ role: String) {
        switch role {
        case "likes","comments","shares","saves":
            FeedButtons.attach(item,role:role)
            return
        case "buttonLayout":
            if let button = item as? UIView { FeedButtons.updated(button) }
            return
        case "inboxDelivery","inboxRecall": ChatDelivery.receive(item); return
        case "feedTabs":
            if let control = item as? UIView { FeedTabLayout.update(control) }
            return
        case "commentPlayer","commentPanelState","commentTransform","commentPlayerEnd","commentOpening","commentLayout":
            CommentLayout.receive(item,role)
            return
        case "tabTapped": TabLayout.tapped(item); return
        case "account":
            learnedProfile(item)
            if enabled("profileSurface") { receive(item,"profileSurface") }
            return
        case "profile":
            if yes(item,"isCurrentUser") { learnedProfile(item) }
            if enabled("profileSurface") { receive(item,"profileSurface") }
            return
        case "player": Playback.didPlay(item); return
        case "replies" where enabled("commentSection"):
            receive(item,"commentSection")
            return
        case "progressSource": Playback.progressManager = item; return
        case "progressRetire": Playback.retireProgress(item); return
        case "pipSource": Playback.pipComponent = item; return
        case "pipRetire":
            if Playback.pipComponent === item { Playback.pipComponent = nil }
            return
        case "settings":
            if let vc = item as? UIViewController {
                settingsController = vc
                SettingsRow.install(in:vc)
                settingsRevision &+= 1
                let token = settingsRevision
                // The native refresh can replace its collection after the
                // appearance callback. Reconcile once, never on every layout.
                DispatchQueue.main.asyncAfter(deadline:.now()+0.22) { [weak vc] in
                    guard let vc, self.settingsRevision == token, self.settingsController === vc,
                          vc.viewIfLoaded?.displayed == true else { return }
                    SettingsRow.install(in:vc)
                }
            }
            return
        case "showMessage","endMessage":
            guard let cell = item as? UIView else { return }
            var queue = [cell]
            var left = 60
            while let next = queue.popLast(), left > 0 {
                left -= 1
                if matches(next,"AWEIMMessageBaseCellView") {
                    if role == "showMessage" { receive(next,"message") } else { retire(next) }
                    continue
                }
                if !(next is UILabel || next is UIImageView) { queue.append(contentsOf:next.subviews.prefix(30)) }
            }
            return
        case "showComment","endComment":
            if matches(item,"AWECommentPanelBaseCell") {
                if role == "showComment" { receive(item,"commentCell") } else { retire(item) }
            }
            return
        case "chatHide": if let vc = item as? UIViewController { ChatLock.hide(vc) }; return
        case let ending where ending.hasPrefix("retire."): retire(item); return
        case "feedCell","settledCell":
            if let vc = obj(item,"viewController") as? UIViewController {
                receive(vc,role == "settledCell" ? "settledPost":"post")
            }
            return
        case "retireFeedCell":
            if let vc = obj(item,"viewController") as? UIViewController { retire(vc) }
            return
        case "postChanged":
            if item === post || effects.object(forKey:item)?.role == "post" { receive(item,"post") }
            return
        case "settledPost":
            guard let vc = item as? UIViewController, !isChatAttachment(vc), centered(vc.viewIfLoaded) else { return }
            post = vc
            if Model.shared.config[.noShift] { CommentLayout.prepare(vc) }
            // The same swipe can notify the cell, controller and player.
            // Reconcile late labels once and don't restart a filter curtain.
            if let state = effects.object(forKey:item), state.role == "post" {
                if state.queued { state.settled = true; return }
                if !state.awaitingDisplay, !state.awaitingCenter,
                   let root = vc.viewIfLoaded, root === state.feedRoot {
                    let model = obj(item,"model")
                    if state.toolPost === model, state.identity == string(model,"itemID") {
                        if state.filtered { return }
                        let c = Model.shared.config
                        let lateLabels = !state.settled && (c.filtersFeed || c.wantsOverlays || c.customHeader || PostTools.focus)
                        state.settled = true
                        if !lateLabels, state.checkedTools, let model {
                            let title = Media.quickTitle(model)
                            let expectsButton = title != nil || (c[.focusMode] && PostTools.focus)
                            let expectsMenu = PostTools.offersMenu(for:model,hasButton:expectsButton,config:c)
                            if title == state.quickActionTitle,
                               expectsButton == (state.toolButton?.superview === root),
                               expectsMenu == (state.trigger?.isAttached(to:root) == true) {
                                state.trigger?.refreshAccessibility()
                                return
                            }
                        }
                    }
                }
            }
            receive(item,"post")
            effects.object(forKey:item)?.settled = true
            return
        case "post":
            guard !isChatAttachment(item) else { return }
            if let vc = item as? UIViewController, item !== post,
               !centered(post?.viewIfLoaded) || centered(vc.viewIfLoaded) { post = vc }
        case "tabs":
            if TabLayout.isUpdating(item) { return }
            tabs = item as? UIView
        default: break
        }
        guard enabled(role) else { return }
        if role == "chat", let vc = item as? UIViewController { ChatLock.attach(vc); return }
        if role == "tabs", let bar = item as? UIView {
            let frame = TabLayout.signature(bar)
            if let existing = effects.object(forKey:bar), existing.identity == frame, !existing.awaitingDisplay {
                existing.reflow?()
                return
            }
        }
        let state = effects.object(forKey:item) ?? Effect()
        // Keep the previous post mutations in place until the replacement
        // is ready, so a second display callback never exposes a bare frame.
        if role == "post", state.role == "post" {
            state.revision &+= 1
            // A reused controller can report a new model before it reaches
            // the center. Give this card its own pass for late overlay labels.
            if !state.queued && state.settled {
                let model = obj(item,"model")
                if model !== state.toolPost || state.identity != string(model,"itemID") {
                    state.settled = false
                }
            }
        }
        else { state.undo() }
        state.owner = item
        state.role = role
        effects.setObject(state,forKey:item)
        if role == "chatPreview", let container = item as? UIView { state.chatPreview(container); return }
        if role.hasPrefix("feed") {
            UIView.performWithoutAnimation { state.initialOverlay(item) }
            return
        }
        if role == "tabs", let bar = item as? UIView, bar.window != nil, !bar.bounds.isEmpty {
            state.layoutTabs(bar)
            return
        }
        // The text bubble, its superclass and the list can all report the
        // same display. Resolve only the most recent binding on the next turn.
        guard !state.queued else { return }
        state.queued = true
        DispatchQueue.main.async { [weak state] in
            guard let state else { return }
            state.queued = false
            guard let owner = state.owner, self.effects.object(forKey:owner) === state else { return }
            if state.role == "post" {
                let settled = state.settled
                state.undo()
                state.settled = settled
            }
            self.apply(state,owner,attempt:0)
        }
    }
    private func apply(_ state: Effect,_ item: NSObject,attempt: Int) {
        let ownerView = (item as? UIViewController)?.viewIfLoaded
        var view = item as? UIView ?? ownerView
        if state.role == "avatar" { view = obj(item,"view") as? UIView }
        if state.role == "inbox" { view = (obj(item,"viewController") as? UIViewController)?.viewIfLoaded }
        guard let view, view.displayed else {
            state.awaitingDisplay = true
            if attempt < 2 { state.later(attempt == 0 ? 0.12:0.36) { self.apply($0,$1,attempt:attempt+1) } }
            return
        }
        state.awaitingDisplay = false
        switch state.role {
        case "post":
            state.awaitingCenter = !centered(view)
            if !state.awaitingCenter {
                post = item as? UIViewController
                if Model.shared.config[.noShift] { CommentLayout.prepare(item) }
            }
            state.feed(item,view)
            if state.awaitingCenter {
                // Older photo cells sometimes omit their final display event.
                state.later(0.35) { [weak view] effect,owner in
                    guard effect.awaitingCenter, self.centered(view) else { return }
                    self.receive(owner,"settledPost")
                }
            }
        case "commentCell": state.comment(view)
        case "commentSection":
            state.commentSection(view)
            if Model.shared.config[.expand] { Discussion.expand(view) }
        case "commentPhoto": state.commentPhoto(item,in:view)
        case "discussion": state.discussion(item,view)
        case "replies": Discussion.expand(view)
        case "cover": state.cover(view)
        case "tabs": state.layoutTabs(view)
        case "avatar": state.avatar(view)
        case "header": state.header(view)
        case "profileSurface":
            if Model.shared.config[.oled] { state.header(view) }
            state.avatarDownload(item,in:view)
        case "message": state.message(view)
        case "inbox": state.readAll(item,view)
        case "privacy": Privacy.visit(view)
        case "privacyPage":
            if let table = obj(item,"tableView") as? UITableView {
                if let screen = item as? UIViewController { Privacy.continueNavigation(screen,table) }
                for cell in table.visibleCells where matches(cell,"PNSSwitchCell") { Privacy.visit(cell) }
            }
        default: break
        }
    }
}
