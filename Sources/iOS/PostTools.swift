import UIKit

@MainActor
enum PostTools {
    static var focus = false

    static func style(_ button:Control,symbol:String,points:CGFloat = 23) {
        let config = UIImage.SymbolConfiguration(pointSize:points,weight:.semibold)
        button.tintColor = .white
        button.backgroundColor = .clear
        button.setImage(UIImage(systemName:symbol,withConfiguration:config),for:.normal)
        // Shadow the glyph alone. The 44-point target is invisible on video.
        let layer = button.imageView?.layer
        layer?.masksToBounds = false
        layer?.shadowColor = UIColor.black.cgColor
        layer?.shadowOpacity = 0.55
        layer?.shadowRadius = 2
        layer?.shadowOffset = CGSize(width:0,height:1)
    }
    static func offersMenu(for post:NSObject,hasButton:Bool,config:Settings) -> Bool {
        hasButton || config.extraPostActions ||
            (!yes(post,"isLive") && !yes(post,"isAds") && obj(post,"video") != nil)
    }

    static var speeds: [Double] { (1...12).map { Double($0)/4 } }
    static func speedTitle(_ rate: Double) -> String {
        rate.formatted(.number.locale(Locale(identifier:Model.shared.ru ? "ru":"en")).precision(.fractionLength(0...2))) + "×"
    }
    static func viewingActions(hasVideo:Bool,focused:Bool,filter:UIMenu? = nil,
                               toggle:@escaping (NSObject,UIView) -> Void,_ make:Media.Action) -> [UIMenuElement] {
        let config = Model.shared.config
        var items = [UIMenuElement]()
        if config[.speedMenu] && hasVideo {
            let rates = PostTools.speeds.map { rate in
                let action = make(PostTools.speedTitle(rate),"speedometer") { _,area in
                    Model.shared.config.speed = rate
                    Notice.show(tr("Скорость ","Playback speed ") + PostTools.speedTitle(rate),in:area)
                }
                action.state = abs(config.speed-rate) < 0.001 ? .on:.off
                return action
            }
            items.append(UIMenu(title:tr("Скорость","Speed")+" · "+PostTools.speedTitle(config.speed),
                                image:UIImage(systemName:"speedometer"),children:rates))
        }
        if config[.focusMode] {
            items.append(make(focused ? tr("Вернуть интерфейс","Show controls"):tr("Чистый экран","Clear display"),
                              focused ? "eye":"eye.slash",toggle))
        }
        if let filter { items.append(filter) }
        items.append(make(tr("Настройки JerkTok","JerkTok settings"),"slider.horizontal.3") { _,_ in
            DispatchQueue.main.async { Host.instance.present() }
        })
        return items
    }
    static func author(_ post: NSObject) -> String? {
        guard let raw = string(obj(post,"author"),"uniqueIDForShow") else { return nil }
        let name = "@" + account(raw)
        return Recognition.isHandle(name) ? name:nil
    }
    static func filter(_ post: NSObject,_ action: Media.Action) -> UIMenu? {
        var items: [UIMenuElement] = []
        func toggle(_ key: String,group: Group,label: String,remove: String,symbol: String) {
            let config = Model.shared.config
            func canonical(_ s: String) -> String {
                group == .tags ? String(normal(s).drop(while:{ $0 == "#" })):account(s)
            }
            let exists = config[group].contains { canonical($0) == canonical(key) }
            items.append(action((exists ? remove:label) + " " + key,exists ? "arrow.uturn.backward":symbol) { _,view in
                var c = Model.shared.config
                guard exists == c[group].contains(where:{ canonical($0) == canonical(key) }) else {
                    Notice.show(tr("Фильтры изменились. Откройте меню ещё раз","Filters changed. Reopen the menu"),in:view)
                    return
                }
                let affected: [Group] = group == .tags ? [.tags]:[.authors,.alwaysShow]
                let previous = affected.map { c.lists[$0.rawValue] }
                if exists {
                    c[group].removeAll { canonical($0) == canonical(key) }
                } else {
                    guard c[group].count < 500 else {
                        Notice.show(tr("В списке уже 500 правил","This list already has 500 rules"),in:view)
                        return
                    }
                    c[group].append(key)
                    if group == .authors || group == .alwaysShow {
                        let other: Group = group == .authors ? .alwaysShow:.authors
                        c[other].removeAll { account($0) == account(key) }
                    }
                }
                Model.shared.config = c
                guard Model.shared.config == c else { return }
                let expected = affected.map { c.lists[$0.rawValue] }
                guard expected != previous else { return }
                let text = exists ? tr("Правило удалено","Rule removed"):tr("Правило добавлено","Rule added")
                Notice.show(text,in:view,undo:{
                    var live = Model.shared.config
                    guard affected.map({ live.lists[$0.rawValue] }) == expected else {
                        Notice.show(tr("Фильтры уже изменены","Filters have changed"))
                        return
                    }
                    for (group,values) in zip(affected,previous) { live.lists[group.rawValue] = values }
                    Model.shared.config = live
                    if Model.shared.config == live { Notice.show(tr("Изменение отменено","Change undone")) }
                })
            })
        }
        if let handle = author(post) {
            toggle(handle,group:.authors,label:tr("Скрыть","Hide"),remove:tr("Вернуть","Unhide"),symbol:"person.crop.circle.badge.minus")
            toggle(handle,group:.alwaysShow,label:tr("Всегда показывать","Always show"),remove:tr("Убрать исключение","Remove exception for"),symbol:"star")
        }
        var tags = Set<String>()
        for text in (string(post,"descriptionString") ?? "").prefix(5000).split(separator:"#",omittingEmptySubsequences:false).dropFirst() {
            let tag = String(text.prefix { $0.isLetter || $0.isNumber || $0 == "_" })
            guard !tag.isEmpty, tag.count <= 100, tags.insert(normal(tag)).inserted else { continue }
            toggle("#" + tag,group:.tags,label:tr("Скрыть","Hide"),remove:tr("Вернуть","Unhide"),symbol:"number")
            if tags.count == 12 { break }
        }
        if items.isEmpty { return nil }
        return UIMenu(title:tr("Фильтры ленты","Feed filters"),image:UIImage(systemName:"line.3.horizontal.decrease.circle"),children:items)
    }
}

/// A two-finger tap does not replace TikTok's tap, hold or swipe. Only the
/// shortcut's own long press cancels its primary action.
@MainActor
final class PostActionTrigger: NSObject, UIGestureRecognizerDelegate {
    private weak var button:Control?
    private weak var tap:UITapGestureRecognizer?
    private weak var hold:UILongPressGestureRecognizer?
    private weak var accessibilityTarget:UIView?
    private weak var accessibilityAction:UIAccessibilityCustomAction?
    private var hadAccessibilityActions = false
    private let open:() -> Void
    init(in view:UIView,button:Control?,open:@escaping () -> Void) {
        self.button = button
        self.open = open
        super.init()
        let tap = UITapGestureRecognizer(target:self,action:#selector(tapped))
        tap.numberOfTouchesRequired = 2
        tap.allowedTouchTypes = [NSNumber(value:UITouch.TouchType.direct.rawValue)]
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false
        tap.cancelsTouchesInView = false
        tap.delegate = self
        view.addGestureRecognizer(tap)
        self.tap = tap
        if let button {
            let press = UILongPressGestureRecognizer(target:self,action:#selector(longPressed(_:)))
            press.minimumPressDuration = 0.36
            press.cancelsTouchesInView = true
            button.addGestureRecognizer(press)
            hold = press
        }
        if button == nil && !view.isAccessibilityElement {
            for event in [UIAccessibility.voiceOverStatusDidChangeNotification,
                          UIAccessibility.switchControlStatusDidChangeNotification] {
                NotificationCenter.default.addObserver(self,selector:#selector(refreshAccessibility),name:event,object:nil)
            }
        }
        refreshAccessibility()
    }
    func isAttached(to view:UIView) -> Bool { tap?.view === view }
    // A non-accessible container is not a VoiceOver stop. Prefer Share or an
    // existing media control without converting the post into a single element.
    static func accessibleControl(in view:UIView) -> UIView? {
        var fallback:UIView?
        for v in Visible.nodes(view,budget:340) where v !== view && v.isAccessibilityElement &&
            (v is UIControl || v.accessibilityTraits.contains(.button)) {
            if let control = v as? UIControl, !control.isEnabled { continue }
            guard !v.accessibilityElementsHidden && v.displayed else { continue }
            switch Recognition.overlay(Visible.title(v)) {
            case .shares: return v
            case .comments,.likes,.saves: if fallback == nil { fallback = v }
            default: break
            }
        }
        return fallback
    }
    @objc func refreshAccessibility() {
        guard let view = tap?.view else { return }
        let target:UIView?
        if let button { target = button }
        else if view.isAccessibilityElement { target = view }
        else if UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning {
            target = Self.accessibleControl(in:view)
        } else { target = nil }
        if let target, target === accessibilityTarget, let action = accessibilityAction,
           target.accessibilityCustomActions?.contains(where:{ $0 === action }) == true { return }
        removeAccessibilityAction()
        guard let target else { return }
        let more = UIAccessibilityCustomAction(name:tr("Действия с публикацией","Post actions")) { [weak self] _ in
            guard let self else { return false }
            self.open()
            return true
        }
        hadAccessibilityActions = target.accessibilityCustomActions != nil
        target.accessibilityCustomActions = (target.accessibilityCustomActions ?? []) + [more]
        accessibilityTarget = target
        accessibilityAction = more
    }
    func detach() {
        if let tap { tap.view?.removeGestureRecognizer(tap) }
        if let hold { hold.view?.removeGestureRecognizer(hold) }
        NotificationCenter.default.removeObserver(self)
        removeAccessibilityAction()
    }
    private func removeAccessibilityAction() {
        if let target = accessibilityTarget, let action = accessibilityAction,
           var actions = target.accessibilityCustomActions, actions.contains(where:{ $0 === action }) {
            actions.removeAll { $0 === action }
            target.accessibilityCustomActions = !hadAccessibilityActions && actions.isEmpty ? nil:actions
        }
        accessibilityTarget = nil
        accessibilityAction = nil
    }
    @objc private func tapped() { open() }
    @objc private func longPressed(_ press:UILongPressGestureRecognizer) {
        guard press.state == .began else { return }
        button?.cancelTracking(with:nil)
        open()
    }
    func gestureRecognizer(_ gestureRecognizer:UIGestureRecognizer,shouldReceive touch:UITouch) -> Bool {
        var next = touch.view
        while let v = next, v !== gestureRecognizer.view {
            if v is UIControl || v is UITextView || v is JTDecoration { return false }
            next = v.superview
        }
        return true
    }
    func gestureRecognizer(_ gestureRecognizer:UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other:UIGestureRecognizer) -> Bool {
        other is UIPanGestureRecognizer || other is UIPinchGestureRecognizer
    }
}

extension Effect {
    // Keep the control inside the current safe area on rotation and when
    // switching playback modes. No layout callbacks in the scroll path.
    func placeTools(_ button: Control,in view: UIView,left: Bool,position: Double) {
        let fraction = CGFloat(min(1,max(0,position)))
        button.translatesAutoresizingMaskIntoConstraints = false
        let safe = view.safeAreaLayoutGuide
        install(button,in:view)
        let side = left ? button.leftAnchor.constraint(equalTo:safe.leftAnchor,constant:10)
                        : button.rightAnchor.constraint(equalTo:safe.rightAnchor,constant:-10)
        let vertical: NSLayoutConstraint
        if fraction == 0 {
            vertical = button.topAnchor.constraint(equalTo:safe.topAnchor,constant:55)
        } else if fraction == 1 {
            vertical = button.topAnchor.constraint(equalTo:safe.bottomAnchor,constant:-155)
        } else {
            let guide = UILayoutGuide()
            view.addLayoutGuide(guide)
            rollback.append { [weak view,weak guide] in
                if let view, let guide, guide.owningView === view { view.removeLayoutGuide(guide) }
            }
            NSLayoutConstraint.activate([
                guide.leftAnchor.constraint(equalTo:safe.leftAnchor),
                guide.topAnchor.constraint(equalTo:safe.topAnchor),
                guide.widthAnchor.constraint(equalToConstant:0),
                guide.heightAnchor.constraint(equalTo:safe.heightAnchor,multiplier:fraction)
            ])
            vertical = button.topAnchor.constraint(equalTo:guide.bottomAnchor,constant:55-fraction*210)
        }
        vertical.priority = .defaultHigh
        let floor = button.bottomAnchor.constraint(lessThanOrEqualTo:safe.bottomAnchor,constant:-6)
        let ceiling = button.topAnchor.constraint(greaterThanOrEqualTo:safe.topAnchor,constant:6)
        floor.priority = .init(990)
        ceiling.priority = .init(991)
        NSLayoutConstraint.activate([
            side,vertical,ceiling,floor,
            button.widthAnchor.constraint(equalToConstant:44),
            button.heightAnchor.constraint(equalToConstant:44)
        ])
    }
    @discardableResult
    func postTools(_ view: UIView,post: NSObject) -> Bool {
        let c = Model.shared.config
        let quickTitle = Media.quickTitle(post)
        let quick = quickTitle != nil
        let focused = c[.focusMode] && PostTools.focus
        quickActionTitle = quickTitle
        checkedTools = true
        // Even when a video cannot be saved, its menu can explain the
        // restriction without placing another button over the frame.
        guard PostTools.offersMenu(for:post,hasButton:quick || focused,config:c) else { return false }
        rollback.append { [weak view] in
            if let view { Transfer.postWillChange(view) }
        }
        let version = revision
        let postID = identity
        // A permission sheet may trigger the same post's view lifecycle again.
        // Its new effect revision is fine; recycling the cell for a different
        // model, a different ID or an off-screen post is not.
        let current: Media.Validity = { [weak owner = owner,weak view,weak post] in
            guard let owner, let post, let view, let postID, Host.instance.centered(view),
                  (owner as? UIViewController)?.viewIfLoaded === view,
                  obj(owner,"model") === post, string(post,"itemID") == postID else { return false }
            // Both the departing and incoming cell can intersect the window.
            if let next = Host.instance.post, next !== owner,
               let nextView = next.viewIfLoaded, nextView.window === view.window, Host.instance.centered(nextView) {
                return false
            }
            return true
        }
        // Old gestures must die with their button. Once a sheet is open, a
        // new bind *of this exact item* is fine (e.g. player became ready).
        let resolve: (Bool) -> (NSObject,UIView)? = { [weak self,weak view,weak post] fromSheet in
            guard let self, let post, let view, self.identity == postID,
                  self.toolPost === post, self.feedRoot === view, self.checkedTools,
                  !self.filtered, !self.awaitingCenter, !self.awaitingDisplay,
                  (fromSheet || self.revision == version), current() else { return nil }
            return (post,view)
        }
        let reopen = tr("Откройте меню публикации ещё раз","Reopen the post menu")
        let make: Media.Action = { title,symbol,run in
            UIAction(title:title,image:UIImage(systemName:symbol)) { _ in
                guard let (item,area) = resolve(true) else { Notice.show(reopen); return }
                run(item,area)
            }
        }
        let toggle: (NSObject,UIView) -> Void = { [weak self] _,_ in
            guard let owner = self?.owner else { return }
            PostTools.focus.toggle()
            Host.instance.receive(owner,"post")
        }
        let open = { [weak self] in
            guard let (post,container) = resolve(false) else { Notice.show(reopen); return }
            let config = Model.shared.config
            var items = Media.actions(post,owner:self?.owner,stillCurrent:current,make)
            let hasVideo = config[.speedMenu] && !yes(post,"isLive") && !yes(post,"isAds")
                && obj(post,"photoAlbum") == nil && obj(post,"video") != nil
            let filter = config[.filterShortcuts] ? PostTools.filter(post,make):nil
            items += PostTools.viewingActions(hasVideo:hasVideo,focused:focused,filter:filter,toggle:toggle,make)
            PostActionSheet.present(items,from:container,stillCurrent:current)
        }
        if quick || focused {
            let button = Control(type:.custom)
            button.accessibilityIdentifier = "sg.ghostbase.jerktok.postTools"
            PostTools.style(button,symbol:focused ? "eye":"arrow.down.to.line",points:focused ? 21:24)
            button.accessibilityLabel = focused ? tr("Показать интерфейс","Show controls"):quickTitle
            button.accessibilityHint = tr("Удерживайте для меню","Touch and hold for more actions")
            button.addAction(UIAction { _ in
                guard let (post,view) = resolve(false) else { Notice.show(reopen); return }
                if focused { toggle(post,view) } else { Media.quick(post,from:view,stillCurrent:current) }
            },for:.primaryActionTriggered)
            placeTools(button,in:view,left:c[.toolsOnLeft],position:c.toolPosition ?? 0)
            toolButton = button
        }
        let trigger = PostActionTrigger(in:view,button:toolButton,open:open)
        self.trigger = trigger
        rollback.append { trigger.detach() }
        return toolButton != nil
    }

    func avatarDownload(_ profile: NSObject,in view: UIView) {
        guard Model.shared.config[.saveImages], let user = obj(profile,"user") else { return }
        let own = matches(profile,"TTKProfileHomeViewController") || yes(profile,"isCurrentUser")
        guard Media.profileAvatar(user,own:own) != nil else { return }
        let button = Control(type:.custom)
        button.tintColor = .label
        button.backgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(0.94)
        button.layer.cornerRadius = 22
        button.frame = CGRect(x:14,y:view.safeAreaInsets.top+54,width:44,height:44)
        button.autoresizingMask = [.flexibleRightMargin,.flexibleBottomMargin]
        button.setImage(UIImage(systemName:"arrow.down.circle"),for:.normal)
        button.accessibilityLabel = tr("Сохранить аватар","Save profile picture")
        button.menu = UIMenu(children:[UIAction(title:tr("Сохранить аватар","Save profile picture"),
                image:UIImage(systemName:"person.crop.circle")) { [weak profile,weak user,weak button] _ in
            guard let button, button.displayed, let user, obj(profile,"user") === user,
                  let file = Media.profileAvatar(user,own:own) else { return }
            let current: Media.Validity = { [weak profile,weak user,weak button] in
                guard let user, button?.displayed == true, Model.shared.config[.saveImages],
                      obj(profile,"user") === user else { return false }
                return Media.profileAvatar(user,own:own) == file
            }
            Transfer.start([file],from:button,stillCurrent:current)
        }])
        button.showsMenuAsPrimaryAction = true
        install(button,in:view)
    }
}
