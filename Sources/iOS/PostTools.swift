import UIKit

@MainActor
enum PostTools {
    static var focus = false
    static var speeds: [Double] { (1...12).map { Double($0)/4 } }
    static func speedTitle(_ rate: Double) -> String {
        rate.formatted(.number.locale(Locale(identifier:Model.shared.ru ? "ru":"en")).precision(.fractionLength(0...2))) + "×"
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
                Notice.show(exists ? tr("Правило удалено","Rule removed"):tr("Правило добавлено","Rule added"),in:view)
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
        guard quick || c.extraPostActions else { return false }
        rollback.append { [weak view] in
            if let view { Transfer.postWillChange(view) }
        }
        let button = Control(type:.custom)
        let version = revision
        let postID = identity
        func icon(_ name: String) -> UIImage? {
            UIImage(systemName:name,withConfiguration:UIImage.SymbolConfiguration(pointSize:19,weight:.semibold))
        }
        button.tintColor = .white
        button.accessibilityIdentifier = "sg.ghostbase.jerktok.postTools"
        button.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        button.layer.cornerRadius = 22
        button.layer.borderWidth = 1 / max(1,view.traitCollection.displayScale)
        button.layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor
        let focused = c[.focusMode] && PostTools.focus
        button.setImage(icon(focused ? "eye":(quick ? "arrow.down.to.line":"ellipsis")),for:.normal)
        button.accessibilityLabel = focused ? tr("Показать интерфейс","Show controls"):
            (quickTitle ?? tr("Действия JerkTok","JerkTok actions"))
        if quick || focused { button.accessibilityHint = tr("Удерживайте для меню","Touch and hold for more actions") }
        // A permission sheet may trigger the same post's view lifecycle again.
        // Its new effect revision is fine; recycling the cell for a different
        // model, a different ID or an off-screen post is not.
        let current: Media.Validity = { [weak owner = owner,weak view,weak post] in
            guard let owner, let post, let view, view.displayed, let postID,
                  obj(owner,"model") === post, string(post,"itemID") == postID else { return false }
            // Both the departing and incoming cell can intersect the window.
            if let next = Host.instance.post, next !== owner,
               let nextView = next.viewIfLoaded, nextView.displayed,
               let window = view.window, nextView.window === window,
               nextView.convert(nextView.bounds,to:window).contains(CGPoint(x:window.bounds.midX,y:window.bounds.midY)) {
                return false
            }
            return true
        }
        // A scrolled-away item or recycled cell may not receive a late menu action.
        let resolve: () -> (NSObject,UIView)? = { [weak self,weak view,weak post] in
            guard let self, self.revision == version, self.identity == postID,
                  let post, let view, current() else { return nil }
            return (post,view)
        }
        let reopen = tr("Откройте меню публикации ещё раз","Reopen the post menu")
        let make: Media.Action = { title,symbol,run in
            UIAction(title:title,image:UIImage(systemName:symbol)) { _ in
                guard let (item,area) = resolve() else { Notice.show(reopen); return }
                run(item,area)
            }
        }
        let toggle: (NSObject,UIView) -> Void = { [weak self] _,_ in
            guard let owner = self?.owner else { return }
            PostTools.focus.toggle()
            Host.instance.receive(owner,"post")
        }
        let content = UIDeferredMenuElement.uncached { [weak self] done in
            guard let (post,_) = resolve() else { done([Media.disabled(reopen,icon:"arrow.clockwise")]); return }
            let config = Model.shared.config
            var items = Media.actions(post,owner:self?.owner,stillCurrent:current,make)
            if config[.speedMenu], !yes(post,"isLive"), !yes(post,"isAds"),
               obj(post,"photoAlbum") == nil, obj(post,"video") != nil {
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
            if config[.filterShortcuts], let filter = PostTools.filter(post,make) { items.append(filter) }
            items.append(make(tr("Настройки JerkTok","JerkTok settings"),"slider.horizontal.3") { _,_ in
                DispatchQueue.main.async { Host.instance.present() }
            })
            done(items)
        }
        button.menu = UIMenu(children:[content])
        button.showsMenuAsPrimaryAction = !quick && !focused
        if quick || focused {
            button.addAction(UIAction { _ in
                guard let (post,view) = resolve() else { Notice.show(reopen); return }
                if focused { toggle(post,view) } else { Media.quick(post,from:view,stillCurrent:current) }
            },for:.primaryActionTriggered)
        }
        placeTools(button,in:view,left:c[.toolsOnLeft],position:c.toolPosition ?? 0)
        return true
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
