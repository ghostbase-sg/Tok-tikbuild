import UIKit
import UIKit.UIGestureRecognizerSubclass
import SwiftUI
import AVFoundation

// The signal never wins a gesture and does not retain coordinates, controls or text.
final class InteractionEnd: UIGestureRecognizer {
    var callback: (() -> Void)?
    override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent) {
        var view = touches.first?.view
        while let node = view {
            if node is UITextField || node is UITextView || node is UISearchBar || node is TimeBar {
                state = .failed
                return
            }
            view = node.superview
        }
    }
    override func touchesEnded(_ touches:Set<UITouch>,with event:UIEvent) { state = .failed; callback?() }
    override func touchesCancelled(_ touches:Set<UITouch>,with event:UIEvent) { state = .failed; callback?() }
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}
final class GuardButton: UIButton, JTDecoration {}
final class Veil: UIView, JTDecoration {}
final class BarPanel: UIView, JTDecoration {}

@MainActor
final class Surface {
    weak var window: UIWindow?
    private var trigger: InteractionEnd?
    private var generation = 0
    private var rollback: [() -> Void] = []
    private var shown = NSMapTable<UIView,NSNumber>.weakToStrongObjects()
    private var expanded = NSMapTable<UIControl,NSNumber>.weakToStrongObjects()
    private weak var lastPlayer: AVPlayer?
    private let rate = RateControl()
    private let dock = DockController()
    private var busy = false
    init(_ window: UIWindow) { self.window = window }

    func configure() {
        let config = Model.shared.config
        guard Host.supported, config.needsHost, let window else { stop(); return }
        if trigger == nil {
            let g = InteractionEnd(target:nil,action:nil)
            g.cancelsTouchesInView = false
            g.delaysTouchesBegan = false
            g.delaysTouchesEnded = false
            g.callback = { [weak self] in self?.schedule() }
            window.addGestureRecognizer(g)
            trigger = g
        }
        schedule()
    }
    func stop() {
        generation += 1
        if let g = trigger { window?.removeGestureRecognizer(g); trigger = nil }
        revert()
        rate.restore(); lastPlayer = nil; dock.remove()
        shown.removeAllObjects(); expanded.removeAllObjects()
    }
    func schedule() {
        guard trigger != nil, !busy, Host.instance.presented == nil else { return }
        generation += 1
        let tick = generation
        for delay in [0.12,0.72] {
            DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak self] in
                guard let self, self.generation == tick else { return }
                self.refresh()
            }
        }
    }
    private func revert() {
        for undo in rollback.reversed() { undo() }
        rollback.removeAll(keepingCapacity:true)
    }
    private func refresh() {
        guard !busy, let window, window.isKeyWindow, window.windowScene?.activationState == .foregroundActive,
              Host.instance.presented == nil, var controller = window.rootViewController else { return }
        while let child = controller.presentedViewController { controller = child }
        guard !(controller is UIAlertController), !controller.isBeingDismissed,
              let root = controller.viewIfLoaded, root.window != nil else { return }
        busy = true
        defer { busy = false }
        let model = Model.shared
        let config = model.config
        guard config.needsHost else { stop(); return }
        UIView.performWithoutAnimation {
            revert()
            if config[.dock] { dock.apply(in:controller,config:config) } else { dock.remove() }
            if config[.dock], config.enabled.isSubset(of:[.dock,.glass,.centered,.noTitles,.remember,.background]),
               config.mine == .system, config.others == .system, !config.changesFeed, !config.changesComments,
               config[.topTabs].isEmpty {
                rate.restore(); lastPlayer = nil
                return
            }
            let elements = Visible.nodes(root)
            if config[.oled], root.traitCollection.userInterfaceStyle == .dark {
                for view in elements where view === root || view is UITableView || view is UICollectionView {
                    guard let c = view.backgroundColor?.resolvedColor(with:view.traitCollection) else { continue }
                    var w: CGFloat = 0, a: CGFloat = 0
                    if c.getWhite(&w,alpha:&a), w > 0, w < 0.18, a > 0.95 { background(view,.black) }
                }
            }
            decorate(elements,root:root,config:config)
            if config[.profileStats] { profileStats(elements,root:root) }
            if config[.stopStories], elements.contains(where:{
                ($0 is UIButton || $0.isAccessibilityElement) &&
                ["story","stories","история","истории","close story","закрыть историю"].contains(Visible.key($0))
            }), let queue = Visible.player(elements)?.1 as? AVQueuePlayer, queue.actionAtItemEnd == .advance {
                queue.actionAtItemEnd = .pause
                rollback.append { [weak queue] in if queue?.actionAtItemEnd == .pause { queue?.actionAtItemEnd = .advance } }
            }
            let discussion = config.changesComments || config[.likeComment] || config[.likeVideo] ?
                Visible.commentsRoot(elements):nil
            if !config.enabled.isDisjoint(with:Panel.confirm.flags) {
                confirm(elements,discussion:discussion,config:config,owner:controller)
            }
            if config.changesComments, let list = discussion { comments(list,model:model) }
            var player: AVPlayer?
            if config.changesFeed, let cell = feedCell(in:elements,root:root) {
                player = feed(cell,model:model)
            }
            if lastPlayer !== player { rate.restore() }
            lastPlayer = player
            if let player { rate.apply(config.speed,to:player) }
        }
    }

    private func background(_ view: UIView,_ color: UIColor) {
        let old = view.backgroundColor
        view.backgroundColor = color
        rollback.append { [weak view] in if view?.backgroundColor == color { view?.backgroundColor = old } }
    }
    private func hide(_ view: UIView) {
        guard view.alpha > 0.01 else { return }
        let old = view.alpha
        view.alpha = 0
        rollback.append { [weak view] in if view?.alpha == 0 { view?.alpha = old } }
    }
    private func cover(_ view: UIView, title: String, fingerprint: Int) {
        guard shown.object(forKey:view)?.intValue != fingerprint, view.bounds.height > 32 else { return }
        let cover = Veil(frame:view.bounds)
        cover.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        cover.backgroundColor = .secondarySystemBackground
        let button = UIButton(type:.system)
        var style = UIButton.Configuration.tinted()
        style.image = UIImage(systemName:"eye")
        style.imagePadding = 7
        style.cornerStyle = .capsule
        style.title = tr("Показать","Reveal") + " · " + title
        button.configuration = style
        button.tintColor = UIColor(Model.shared.config.accent.color)
        button.addAction(UIAction { [weak self,weak cover,weak view] _ in
            if let view { self?.shown.setObject(NSNumber(value:fingerprint),forKey:view) }
            cover?.removeFromSuperview()
        },for:.touchUpInside)
        cover.addSubview(button)
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.centerXAnchor.constraint(equalTo:cover.centerXAnchor),
            button.centerYAnchor.constraint(equalTo:cover.centerYAnchor),
            button.widthAnchor.constraint(lessThanOrEqualTo:cover.widthAnchor,constant:-10)
        ])
        view.addSubview(cover)
        rollback.append { [weak cover] in cover?.removeFromSuperview() }
    }

    private func feedCell(in elements: [UIView], root: UIView) -> UIView? {
        let center = CGPoint(x:root.bounds.midX,y:root.bounds.midY)
        for v in elements where v is UICollectionViewCell || v is UITableViewCell {
            guard v.bounds.width >= root.bounds.width * 0.82, v.bounds.height >= root.bounds.height * 0.55,
                  v.convert(v.bounds,to:root).contains(center) else { continue }
            let parts = Visible.nodes(v,budget:320)
            let buttons = Set(parts.compactMap { ($0 is UIControl || $0.isAccessibilityElement) ? Recognition.overlay(Visible.title($0)):nil })
            if buttons.intersection([.likes,.comments,.shares,.saves]).count >= 2 ||
                (v.superview as? UIScrollView)?.isPagingEnabled == true && Visible.player(parts) != nil { return v }
        }
        return nil
    }
    private func feed(_ cell: UIView, model: Model) -> AVPlayer? {
        let config = model.config
        let views = Visible.nodes(cell,budget:450)
        let labels = views.filter { $0 is UILabel || $0 is UIButton || $0.isAccessibilityElement }.map { String(Visible.title($0).prefix(4096)) }
        let item = Recognition.feed(labels)
        if let reason = model.rules.reason(item) {
            let title = Flag(rawValue:reason)?.title ?? Group(rawValue:reason)?.title ?? tr("Фильтр","Filter")
            cover(cell,title:title,fingerprint:labels.hashValue)
        }
        if config[.noRefresh] {
            var parent = cell.superview
            while let v = parent {
                if let list = v as? UIScrollView, let refresh = list.refreshControl, !refresh.isRefreshing {
                    list.refreshControl = nil
                    rollback.append { [weak list] in if list?.refreshControl == nil { list?.refreshControl = refresh } }
                    break
                }
                parent = v.superview
            }
        }
        for view in views {
            if config[.noDouble] {
                for case let tap as UITapGestureRecognizer in view.gestureRecognizers ?? []
                    where tap.numberOfTapsRequired == 2 && tap.numberOfTouchesRequired == 1 && tap.isEnabled {
                    tap.isEnabled = false
                    rollback.append { [weak tap] in tap?.isEnabled = true }
                }
            }
            guard view !== cell, view.bounds.height < cell.bounds.height * 0.5,
                  let role = Recognition.overlay(Visible.title(view)) else { continue }
            if let count = Recognition.counter(for:role) {
                if config[count] {
                    let close = view.subviews + (view.superview?.subviews ?? []).filter {
                        abs($0.center.x-view.center.x) < 22 && abs($0.frame.minY-view.frame.maxY) < 22
                    }
                    for case let label as UILabel in close where Recognition.numeric(label.text ?? "") { hide(label) }
                }
                if config[role] {
                    if let button = view as? UIButton, let image = button.imageView, !config[count],
                       view.subviews.contains(where:{ $0 is UILabel && Recognition.numeric(Visible.title($0)) }) {
                        hide(image)
                    } else { hide(view) }
                }
            } else if config[role] { hide(view) }
        }
        guard config[.progress] || config.speed != 1, let (_,player) = Visible.player(views) else { return nil }
        if config[.progress] {
            let bar = TimeBar(player)
            bar.tintColor = UIColor(config.accent.color)
            bar.frame = CGRect(x:15,y:cell.bounds.height-cell.safeAreaInsets.bottom-40,width:cell.bounds.width-30,height:38)
            bar.autoresizingMask = [.flexibleWidth,.flexibleTopMargin]
            cell.addSubview(bar)
            rollback.append { [weak bar] in bar?.stop(); bar?.removeFromSuperview() }
        }
        return player
    }

    private func comments(_ list: UIScrollView, model: Model) {
        let config = model.config
        if config.opacity < 1 { background(list,(list.backgroundColor ?? .systemBackground).withAlphaComponent(config.opacity)) }
        var expandedOne = false
        for cell in Visible.commentRows(list) {
            let row = Visible.nodes(cell,budget:100)
            let content = Visible.text(row) ?? ""
            let picture = config[.blockedImages].isEmpty ? nil : Visible.sticker(row).flatMap { Visible.imageID($0) }
            if model.rules.rejectComment(content) || (picture.map { config[.blockedImages].contains($0) } ?? false) {
                cover(cell,title:Panel.discussion.title,fingerprint:(content+(picture ?? "")).hashValue)
                continue
            }
            guard config[.expand], !expandedOne else { continue }
            for case let button as UIButton in row where button.isEnabled && button.allControlEvents.contains(.touchUpInside) {
                let key = Visible.key(button)
                guard key.hasPrefix("view replies") || key.hasPrefix("показать ответы") ||
                      (key.hasPrefix("view ") && key.hasSuffix(" replies")) else { continue }
                let identity = content.hashValue
                guard expanded.object(forKey:button)?.intValue != identity else { continue }
                expanded.setObject(NSNumber(value:identity),forKey:button)
                expandedOne = true
                button.sendActions(for:.touchUpInside)
                break
            }
        }
    }

    private func confirm(_ elements: [UIView],discussion: UIScrollView?,config: Settings,owner: UIViewController) {
        for case let button as UIButton in elements where button.isEnabled && !button.isSelected && button.isUserInteractionEnabled {
            let isReply = discussion.map { button.isDescendant(of:$0) } ?? false
            let label = Visible.key(button)
            guard button.allControlEvents.contains(.touchUpInside), button.bounds.height >= 20,
                  let flag = Recognition.command(label,inComments:isReply), config[flag] else { continue }
            let shield = GuardButton(frame:button.bounds)
            shield.autoresizingMask = [.flexibleWidth,.flexibleHeight]
            shield.accessibilityLabel = button.accessibilityLabel ?? button.currentTitle
            let row = Visible.cell(button)
            shield.addAction(UIAction { [weak owner,weak button,weak self,weak shield,weak row] _ in
                guard let owner, owner.presentedViewController == nil else { return }
                let message = UIAlertController(title:flag.title + "?",message:nil,preferredStyle:.alert)
                message.addAction(UIAlertAction(title:tr("Отмена","Cancel"),style:.cancel))
                message.addAction(UIAlertAction(title:tr("Подтвердить","Confirm"),style:.default) { _ in
                    guard let button, let shield, shield.superview === button,
                          button.window != nil, button.isEnabled, !button.isSelected, !button.isHidden,
                          Visible.cell(button) === row, Visible.key(button) == label, Model.shared.config[flag] else { return }
                    button.sendActions(for:.touchUpInside)
                    self?.schedule()
                })
                owner.present(message,animated:true)
            },for:.touchUpInside)
            button.addSubview(shield)
            rollback.append { [weak shield] in shield?.removeFromSuperview() }
        }
    }

    private func decorate(_ elements: [UIView],root: UIView,config: Settings) {
        let custom = config.mine != .system || config.others != .system
        let tabs = Set(config[.topTabs].map(normal))
        let top = !tabs.isEmpty || config[.hideSearch] || config[.hideLive]
        guard top || custom || config[.hideTako] else { return }
        for v in elements where v.bounds.height < 210 && v.bounds.width < 280 {
            if let image = v as? UIImageView, custom,
               image.bounds.width > 22, abs(image.bounds.width-image.bounds.height) < 2 {
                let key = Visible.key(image)
                if ["your profile picture","your avatar","ваше фото профиля","ваша аватарка","ваш аватар"].contains(key) {
                    style(image,kind:config.mine,radius:config.myRadius)
                } else if key.hasPrefix("profile picture of ") || key.hasPrefix("фото профиля @") ||
                            key.hasSuffix("'s profile picture") || key.hasPrefix("аватар @") {
                    style(image,kind:config.others,radius:config.otherRadius)
                }
            }
            guard v is UIButton || v is UILabel || v.isAccessibilityElement else { continue }
            let value = Visible.key(v)
            if config[.hideTako], ["tako","tiktok tako","ask tako","спросить tako"].contains(value) { hide(v); continue }
            guard top, v.convert(v.bounds,to:root).maxY <= root.safeAreaInsets.top+100 else { continue }
            if (config[.hideSearch] && ["поиск","search"].contains(value)) ||
                (config[.hideLive] && ["live","эфиры","прямые эфиры"].contains(value)) || tabs.contains(value) {
                hide(v)
            }
        }
    }
    private func style(_ view: UIImageView,kind: AvatarStyle,radius: Double) {
        guard kind != .system, view.layer.mask == nil else { return }
        let shape = AvatarShape(kind:kind,radius:radius)
        let mask = CAShapeLayer()
        mask.path = shape.path(in:view.bounds).cgPath
        let oldRadius = view.layer.cornerRadius
        let border = view.layer.borderWidth
        let borderColor = view.layer.borderColor
        view.layer.cornerRadius = 0
        view.layer.mask = mask
        var line: CAShapeLayer?
        if border > 0, let borderColor {
            let stroke = CAShapeLayer()
            stroke.path = shape.path(in:view.bounds.insetBy(dx:border/2,dy:border/2)).cgPath
            stroke.fillColor = nil
            stroke.strokeColor = borderColor
            stroke.lineWidth = border
            view.layer.borderWidth = 0
            view.layer.addSublayer(stroke)
            line = stroke
        }
        rollback.append { [weak view] in
            line?.removeFromSuperlayer()
            guard let layer = view?.layer else { return }
            if layer.mask === mask { layer.mask = nil }
            if layer.cornerRadius == 0 { layer.cornerRadius = oldRadius }
            if layer.borderWidth == 0 && border > 0 { layer.borderWidth = border }
        }
    }
    private func profileStats(_ elements:[UIView],root:UIView) {
        let headings = Set(elements.filter { $0 is UILabel || $0 is UIButton }.map { Visible.key($0) })
        guard !headings.isDisjoint(with:["followers","подписчики","подписчиков"]),
              !headings.isDisjoint(with:["following","подписки"]) else { return }
        for case let cell as UICollectionViewCell in elements where cell.bounds.width > 84 &&
            cell.bounds.width < root.bounds.width * 0.6 && cell.bounds.height > 100 {
            let views = Visible.nodes(cell,budget:65)
            guard views.contains(where:{ $0 is UIImageView && $0.bounds.width > cell.bounds.width * 0.7 }) else { continue }
            let fields = views.filter { $0 is UILabel || $0.isAccessibilityElement }.map { String(Visible.title($0).prefix(256)) }
            let stats = Recognition.statistics(fields)
            guard !stats.isEmpty else { continue }
            let box = Veil(frame:CGRect(x:4,y:5,width:cell.bounds.width-8,height:CGFloat(stats.count)*18+6))
            box.isUserInteractionEnabled = false
            box.backgroundColor = UIColor.black.withAlphaComponent(0.58)
            box.layer.cornerRadius = 9
            var y: CGFloat = 3
            for icon in ["play.fill","heart.fill","bubble.left.fill"] {
                guard let value = stats[icon] else { continue }
                let mark = UIImageView(image:UIImage(systemName:icon))
                mark.frame = CGRect(x:7,y:y+3,width:12,height:12)
                mark.contentMode = .scaleAspectFit
                mark.tintColor = .white
                let text = UILabel(frame:CGRect(x:24,y:y,width:box.bounds.width-29,height:18))
                text.text = value
                text.font = .monospacedDigitSystemFont(ofSize:12,weight:.semibold)
                text.textColor = .white
                text.adjustsFontSizeToFitWidth = true
                box.addSubview(mark)
                box.addSubview(text)
                y += 18
            }
            cell.contentView.addSubview(box)
            rollback.append { [weak box] in box?.removeFromSuperview() }
        }
    }
}

@MainActor
final class DockController {
    private weak var panel: BarPanel?
    private weak var host: UIHostingController<DockView>?
    private var old: [(UIView,CGFloat)] = []

    private func find(_ vc: UIViewController) -> UITabBarController? {
        if let tab = vc as? UITabBarController { return tab }
        for child in vc.children where child.viewIfLoaded?.window != nil {
            if let result = find(child) { return result }
        }
        return nil
    }
    func apply(in controller: UIViewController,config: Settings) {
        guard let tab = find(controller), let source = tab.tabBar.items, !tab.tabBar.isHidden,
              let pages = tab.viewControllers, pages.count == source.count, source.count > 1, source.count <= 5,
              source.allSatisfy({ $0.isEnabled && !($0.title ?? "").isEmpty }),
              tab.tabBar.bounds.height >= 44 else { remove(); return }
        let original = source.enumerated().map { DockItem(id:$0.offset,name:$0.element.title ?? "",image:$0.element.image) }
        let items = ordered(original,config)
        let content = DockView(items:items,selected:tab.selectedIndex,config:config) { [weak tab,weak self] index in
            guard let tab, let views = tab.viewControllers, views.indices.contains(index) else { return }
            if tab.delegate?.tabBarController?(tab,shouldSelect:views[index]) == false { return }
            tab.selectedIndex = index
            tab.delegate?.tabBarController?(tab,didSelect:views[index])
            self?.apply(in:tab,config:Model.shared.config)
        }
        if let host, let panel, panel.superview === tab.tabBar {
            host.rootView = content
            tab.tabBar.bringSubviewToFront(panel)
            return
        }
        remove()
        let bar = tab.tabBar
        let controls = bar.subviews.compactMap { $0 as? UIControl }
        guard controls.count == source.count else { return }
        old = controls.map { ($0,$0.alpha) }
        controls.forEach { $0.alpha = 0 }
        let panel = BarPanel(frame:CGRect(x:0,y:0,width:bar.bounds.width,height:min(54,bar.bounds.height)))
        panel.autoresizingMask = [.flexibleWidth]
        let host = UIHostingController(rootView:content)
        tab.addChild(host)
        host.view.frame = panel.bounds
        host.view.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        host.view.backgroundColor = .clear
        panel.addSubview(host.view)
        bar.addSubview(panel)
        host.didMove(toParent:tab)
        self.panel = panel
        self.host = host
    }
    func remove() {
        host?.willMove(toParent:nil)
        host?.view.removeFromSuperview()
        host?.removeFromParent()
        panel?.removeFromSuperview()
        old.forEach { $0.0.alpha = $0.1 }
        old.removeAll()
    }
}
