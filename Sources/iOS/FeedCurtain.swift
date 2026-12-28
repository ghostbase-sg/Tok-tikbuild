import UIKit
import SwiftUI

@MainActor
private struct FeedStep {
    private static var skipped = 0
    private static var lastSkip: CFTimeInterval = 0
    private let list: UIScrollView
    private let cell: UIView
    private let next: IndexPath

    init?(_ view: UIView) {
        guard let cell = Visible.cell(view), let list = cell.ancestor(UIScrollView.self),
              list.bounds.height > 260, cell.bounds.height > list.bounds.height * 0.70 else { return nil }
        self.list = list
        self.cell = cell
        func nextPath(_ path: IndexPath?,_ count: Int,_ items: (Int) -> Int) -> IndexPath? {
            guard let path, path.section < count else { return nil }
            if path.item + 1 < items(path.section) { return IndexPath(item:path.item+1,section:path.section) }
            for section in (path.section+1)..<count where items(section) > 0 { return IndexPath(item:0,section:section) }
            return nil
        }
        let target: IndexPath?
        if let table = list as? UITableView, let row = cell as? UITableViewCell {
            target = nextPath(table.indexPath(for:row),table.numberOfSections,table.numberOfRows(inSection:))
        } else if let grid = list as? UICollectionView, let row = cell as? UICollectionViewCell {
            target = nextPath(grid.indexPath(for:row),grid.numberOfSections,grid.numberOfItems(inSection:))
        } else { return nil }
        guard let target else { return nil }
        next = target
    }

    static func centered(_ view: UIView) -> Bool {
        guard let window = view.window, view.displayed, UIApplication.shared.applicationState == .active else { return false }
        let frame = view.convert(view.bounds,to:window)
        guard frame.contains(CGPoint(x:window.bounds.midX,y:window.bounds.midY)) else { return false }
        guard let cell = Visible.cell(view), let list = cell.ancestor(UIScrollView.self) else { return true }
        return !list.isTracking && !list.isDragging && !list.isDecelerating &&
            abs(cell.convert(cell.bounds,to:list).midY-list.bounds.midY) < list.bounds.height * 0.22
    }

    func advance(manual: Bool) -> Bool {
        guard FeedStep.centered(cell), Host.instance.presented == nil,
              cell.window?.isKeyWindow == true, list.presenter?.presentedViewController == nil else { return false }
        let now = CACurrentMediaTime()
        if now - Self.lastSkip > 2 || manual { Self.skipped = 0 }
        guard Self.skipped < 10 else { return false }
        var vc = list.presenter
        while let parent = vc, !matches(parent,"AWENewFeedTableViewController") { vc = parent.parent }
        if let vc, let current = obj(vc,"currentCell"), current !== cell { return false }
        if let vc, JTNextFeedCell(vc,cell) {
            // Let the feed service update playback, selection and pagination.
        } else if let table = list as? UITableView {
            table.scrollToRow(at:next,at:.middle,animated:false)
        } else if let grid = list as? UICollectionView {
            grid.scrollToItem(at:next,at:.centeredVertically,animated:false)
        } else { return false }
        Self.skipped += 1
        Self.lastSkip = now
        return true
    }
}

@MainActor
private final class FeedPause: NSObject {
    private static var pending: FeedPause?
    private weak var root: UIView?
    private weak var controller: NSObject?
    private weak var model: NSObject?
    private weak var player: NSObject?
    private let hadModel: Bool
    private let postID: String?
    private var allowResume = false
    private var revision = 0

    init(_ controller: NSObject,_ player: NSObject,in root: UIView) {
        self.root = root
        self.controller = controller
        self.model = obj(controller,"model")
        hadModel = model != nil
        postID = string(model,"itemID")
        self.player = player
        super.init()
        NotificationCenter.default.addObserver(self,selector:#selector(invalidate),
            name:UIApplication.willResignActiveNotification,object:nil)
    }

    @objc private func invalidate() {
        player = nil
        if Self.pending === self { Self.pending = nil }
    }

    func release(allowResume: Bool,afterPrompt: Bool) {
        guard player != nil, UIApplication.shared.applicationState == .active else { return }
        self.allowResume = allowResume
        revision &+= 1
        Self.pending = self
        Self.finish(delay:afterPrompt ? 0.38:0.08)
    }

    static func take(_ controller: NSObject,in root: UIView) -> FeedPause? {
        guard let pending, pending.root === root, pending.controller === controller,
              !pending.hadModel || pending.model != nil, obj(controller,"model") === pending.model,
              string(pending.model,"itemID") == pending.postID,
              let player = pending.player, obj(controller,"videoController") === player else { return nil }
        Self.pending = nil
        return pending
    }

    // A replacement may take over our pause. Only a deliberate reveal or a
    // change of filter can start the very same video in the foreground.
    static func finish(delay: Double = 0.08) {
        guard let pending, Host.instance.presented == nil else { return }
        let revision = pending.revision
        DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak pending] in
            guard let pending, Self.pending === pending, pending.revision == revision,
                  Host.instance.presented == nil else { return }
            Self.pending = nil
            guard let root = pending.root, let controller = pending.controller, let player = pending.player,
                  !pending.hadModel || pending.model != nil, obj(controller,"model") === pending.model,
                  string(pending.model,"itemID") == pending.postID, obj(controller,"videoController") === player,
                  (controller as? UIViewController)?.viewIfLoaded === root,
                  let window = root.window, window.isKeyWindow, FeedStep.centered(root) else { return }
            if let replacement = root.subviews.compactMap({$0 as? FeedCurtain}).first {
                if replacement.pause == nil { replacement.pause = pending }
                return
            }
            let center = CGPoint(x:window.bounds.midX,y:window.bounds.midY)
            guard pending.allowResume, Host.instance.post == nil || Host.instance.post === controller,
                  let front = window.hitTest(center,with:nil), front.isDescendant(of:root) else { return }
            _ = JTFilteredPlayback(controller,true)
        }
    }
}

@MainActor
private final class FeedReveal {
    // Effects survive changes to the speed, layout and menu, but are retired
    // when the cell leaves the feed. A one-time choice has the same lifetime.
    static var active: NSMapTable<Effect,FeedReveal>?
    weak var root: UIView?
    let postID: String
    let reason: String
    init(_ effect: Effect,view: UIView,id: String,reason: String) {
        root = view
        postID = id
        self.reason = reason
        if Self.active == nil {
            Self.active = NSMapTable(keyOptions:[.weakMemory,.objectPointerPersonality],valueOptions:.strongMemory)
        }
        Self.active?.setObject(self,forKey:effect)
    }
}

// Feed gestures can be installed above the cell. Consume their taps and long
// presses only on the cover, leaving both its own controls and feed pans intact.
@MainActor
private final class CoverTouch: UILongPressGestureRecognizer {
    override func canPrevent(_ other: UIGestureRecognizer) -> Bool {
        guard let view, let ancestor = other.view, ancestor !== view,
              view.isDescendant(of:ancestor) else { return false }
        return other is UITapGestureRecognizer || other is UILongPressGestureRecognizer
    }
}

// Most covers fit without a second scroll view intercepting a feed swipe.
// Only enable scrolling when large Dynamic Type or landscape needs it.
private final class CoverViewport: UIScrollView {
    override func layoutSubviews() {
        super.layoutSubviews()
        let overflow = contentSize.height > bounds.height + 1
        if overflow != isScrollEnabled { isScrollEnabled = overflow }
    }
}

@MainActor
private final class FeedCurtain: UIView, JTDecoration {
    private weak var effect: Effect?
    private weak var controller: NSObject?
    private weak var model: NSObject?
    private weak var root: UIView?
    var pause: FeedPause?
    private let original = Model.shared.config
    private var revealed = false
    private let hadModel: Bool
    private let postID: String?
    private let revision: Int
    private let reason: String
    private let creator: String?
    private weak var question: UIAlertController?
    private weak var headingLabel: UILabel?
    private var acceptingException = false
    private let skipButton = Control(type:.custom)
    private let viewport = CoverViewport()
    private var automatic: Bool
    private var advancing = false

    init(_ effect: Effect,in view: UIView,reason: String) {
        self.effect = effect
        self.revision = effect.revision
        self.reason = reason
        postID = effect.identity
        controller = effect.owner
        let item = obj(effect.owner,"model")
        model = item
        hadModel = item != nil
        if let item, matches(item,"AWEAwemeModel"), let id = effect.identity,
           id != "0", id != "-1", let handle = PostTools.author(item),
           !Model.shared.rules.allowed.contains(account(handle)) { creator = handle }
        else { creator = nil }
        root = view
        automatic = !Model.shared.config[.holdFiltered]
        super.init(frame:view.bounds)
        autoresizingMask = [.flexibleWidth,.flexibleHeight]
        backgroundColor = original[.oled] ? .black:UIColor(white:0.065,alpha:1)
        overrideUserInterfaceStyle = .dark
        accessibilityViewIsModal = true
        accessibilityIdentifier = "JerkTok.filteredPost"
        let shield = CoverTouch(target:self,action:#selector(touchCover(_:)))
        shield.minimumPressDuration = 0
        shield.cancelsTouchesInView = false
        shield.delaysTouchesBegan = false
        shield.delaysTouchesEnded = false
        addGestureRecognizer(shield)
        let symbol = UIImageView(image:UIImage(systemName:"eye.slash.fill",withConfiguration:
            UIImage.SymbolConfiguration(pointSize:34,weight:.medium)))
        symbol.contentMode = .center
        symbol.tintColor = .secondaryLabel
        symbol.isAccessibilityElement = false
        let heading = label(tr("Публикация скрыта","Post hidden"),size:21,weight:700)
        headingLabel = heading
        heading.accessibilityTraits.insert(.header)
        let subtitle = label(FeedSignals.explanation(reason),size:15,weight:400)
        subtitle.textColor = .secondaryLabel
        let show = Control(type:.custom)
        button(show,tr("Показать один раз","Show once"),primary:true)
        show.accessibilityHint = tr("Открывает эту публикацию, сохраняя фильтры.","Reveals this post and keeps your filters.")
        button(skipButton,tr("Дальше","Skip"),primary:false)
        skipButton.accessibilityHint = tr("Переход к следующей публикации.","Moves to the next post.")
        onRelease(show) { $0.reveal() }
        onRelease(skipButton) { $0.advance(manual:true) }
        let stack = UIStackView(arrangedSubviews:[symbol,heading,subtitle,show,skipButton])
        if let creator {
            let allow = Control(type:.custom)
            button(allow,tr("Всегда показывать \(creator)","Always show \(creator)"),primary:false)
            allow.backgroundColor = .clear
            allow.accessibilityIdentifier = "JerkTok.alwaysShowCreator"
            allow.accessibilityHint = tr("Откроется подтверждение исключения для этого автора.",
                                         "Asks before making an exception for this creator.")
            onRelease(allow) { $0.offerException() }
            stack.addArrangedSubview(allow)
        }
        stack.axis = .vertical
        stack.spacing = 9
        stack.setCustomSpacing(16,after:symbol)
        stack.setCustomSpacing(24,after:subtitle)
        stack.translatesAutoresizingMaskIntoConstraints = false
        viewport.translatesAutoresizingMaskIntoConstraints = false
        viewport.contentInsetAdjustmentBehavior = .never
        viewport.delaysContentTouches = false
        viewport.alwaysBounceVertical = false
        addSubview(viewport)
        viewport.addSubview(stack)
        let layout = viewport.contentLayoutGuide
        let frame = viewport.frameLayoutGuide
        let width = stack.widthAnchor.constraint(equalToConstant:328)
        width.priority = .defaultHigh
        let center = layout.heightAnchor.constraint(equalTo:frame.heightAnchor)
        center.priority = .defaultLow
        NSLayoutConstraint.activate([
            viewport.topAnchor.constraint(equalTo:safeAreaLayoutGuide.topAnchor),
            viewport.bottomAnchor.constraint(equalTo:safeAreaLayoutGuide.bottomAnchor),
            viewport.leadingAnchor.constraint(equalTo:leadingAnchor),viewport.trailingAnchor.constraint(equalTo:trailingAnchor),
            layout.widthAnchor.constraint(equalTo:frame.widthAnchor),
            layout.heightAnchor.constraint(greaterThanOrEqualTo:frame.heightAnchor),center,
            stack.centerXAnchor.constraint(equalTo:layout.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo:layout.centerYAnchor),
            stack.topAnchor.constraint(greaterThanOrEqualTo:layout.topAnchor,constant:12),
            stack.bottomAnchor.constraint(lessThanOrEqualTo:layout.bottomAnchor,constant:-12),
            stack.widthAnchor.constraint(lessThanOrEqualTo:safeAreaLayoutGuide.widthAnchor,constant:-36),width
        ])
        skipButton.isHidden = FeedStep(view) == nil
    }
    required init?(coder: NSCoder) { nil }

    @objc private func touchCover(_ gesture: CoverTouch) {
        if gesture.state == .began { automatic = false }
    }

    private func onRelease(_ button: Control,_ run: @escaping (FeedCurtain) -> Void) {
        button.addAction(UIAction { [weak self] _ in
            self?.automatic = false
            // The outer feed can still be tracking the finger during
            // touchUpInside. Resolve after UIKit finishes that touch.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.ready else { return }
                run(self)
            }
        },for:.touchUpInside)
    }

    private func label(_ title: String,size: CGFloat,weight: Int) -> UILabel {
        let v = UILabel()
        v.text = title
        v.font = TypeScale.text(size,weight:weight)
        v.adjustsFontForContentSizeCategory = true
        v.textAlignment = .center
        v.numberOfLines = 0
        return v
    }

    private func button(_ button: Control,_ title: String,primary: Bool) {
        let c = Model.shared.config
        button.backgroundColor = primary ? UIColor(c.tint):.tertiarySystemFill
        button.setTitleColor(primary ? UIColor(c.contrastOnTint):.white,for:.normal)
        button.setTitleColor((primary ? UIColor(c.contrastOnTint):UIColor.white).withAlphaComponent(0.55),for:.highlighted)
        button.setTitle(title,for:.normal)
        button.titleLabel?.font = TypeScale.text(16,weight:600)
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.titleLabel?.lineBreakMode = .byWordWrapping
        button.titleLabel?.numberOfLines = 0
        button.titleLabel?.textAlignment = .center
        button.layer.cornerRadius = 12
        button.layer.cornerCurve = .continuous
        let height = button.heightAnchor.constraint(greaterThanOrEqualToConstant:48)
        height.priority = .defaultHigh
        height.isActive = true
        button.accessibilityIdentifier = primary ? "JerkTok.showPost":"JerkTok.skipPost"
    }

    private var samePost: Bool {
        guard let controller, let root, root === (controller as? UIViewController)?.viewIfLoaded else { return false }
        return (!hadModel || model != nil) && obj(controller,"model") === model &&
            (postID == nil || string(model,"itemID") == postID)
    }

    private var ready: Bool {
        guard !advancing, let root, superview === root, samePost, effect?.revision == revision,
              FeedStep.centered(root), let window = root.window, window.isKeyWindow,
              Host.instance.presented == nil else { return false }
        return true
    }

    func present() {
        guard let effect, let root, let controller, samePost else { return }
        pause = FeedPause.take(controller,in:root)
        let observer = NotificationCenter.default
        observer.addObserver(self,selector:#selector(active),name:UIApplication.didBecomeActiveNotification,object:nil)
        observer.addObserver(self,selector:#selector(cancelQuestion),name:UIApplication.willResignActiveNotification,object:nil)
        effect.install(self,in:root)
        effect.rollback.append { [weak self] in self?.retire() }
        advance(manual:false)
        if !advancing, UIAccessibility.isVoiceOverRunning, ready {
            UIAccessibility.post(notification:.layoutChanged,argument:headingLabel)
        }
        for delay in [0.20,0.55,1.10] {
            effect.later(delay) { [weak self] _,_ in self?.advance(manual:false) }
        }
    }

    @objc private func active() {
        guard ready else { return }
        advance(manual:false)
        effect?.later(0.25) { [weak self] _,_ in self?.advance(manual:false) }
    }

    private func advance(manual: Bool) {
        guard ready, question == nil, let root, let controller else { return }
        let step = FeedStep(root)
        skipButton.isHidden = step == nil
        if manual || automatic, let step {
            advancing = true
            if step.advance(manual:manual) {
                automatic = false
                // The native feed can decline a move while it refreshes. Do
                // not queue another skip if the same post stays on screen.
                effect?.later(0.55) { [weak self] _,_ in
                    self?.advancing = false
                    self?.advance(manual:false)
                }
                return
            }
            advancing = false
        }
        if let player = obj(controller,"videoController"), JTFilteredPlayback(controller,false) {
            pause = FeedPause(controller,player,in:root)
        }
    }

    private func reveal() {
        guard ready, question == nil, let root, let controller, let effect else { return }
        automatic = false
        revealed = true
        if let postID, postID != "0", postID != "-1" {
            _ = FeedReveal(effect,view:root,id:postID,reason:reason)
        }
        effect.undo()
        effect.feed(controller,root,revealed:true)
        UIAccessibility.post(notification:.layoutChanged,argument:nil)
    }

    private func offerException() {
        guard ready, question == nil, let creator, let model, PostTools.author(model) == creator,
              let presenter = Host.instance.top, !(presenter is UIAlertController),
              presenter.viewIfLoaded?.window === window, presenter.presentedViewController == nil,
              !presenter.isBeingDismissed else { return }
        automatic = false
        if Model.shared.rules.allowed.contains(account(creator)) { reveal(); return }
        let alert = UIAlertController(
            title:tr("Всегда показывать \(creator)?","Always show \(creator)?"),
            message:tr("Фильтры ленты больше не скроют публикации этого автора. Изменить выбор можно в разделе «Всегда показывать».",
                       "Feed filters will no longer hide posts by this creator. You can change this in Always show these creators."),
            preferredStyle:.alert)
        alert.addAction(UIAlertAction(title:tr("Отмена","Cancel"),style:.cancel) { [weak self] _ in
            self?.question = nil
        })
        alert.addAction(UIAlertAction(title:tr("Всегда показывать","Always show"),style:.default) { [weak self,weak alert] _ in
            guard let self, let alert, self.question === alert, self.ready, let current = self.model,
                  PostTools.author(current) == creator, let root = self.root else { return }
            self.question = nil
            let key = account(creator)
            if Model.shared.rules.allowed.contains(key) { self.reveal(); return }
            var config = Model.shared.config
            guard config[.alwaysShow].count < 500 else {
                Notice.show(tr("В списке уже 500 авторов","This list already has 500 creators"),in:root)
                return
            }
            config[.alwaysShow].append(creator)
            config[.authors].removeAll { account($0) == key }
            self.acceptingException = true
            Model.shared.config = config
            self.acceptingException = false
            guard Model.shared.rules.allowed.contains(key) else { return }
            Notice.show(tr("\(creator) добавлен в «Всегда показывать»","Always showing posts by \(creator)"),in:root)
        })
        question = alert
        presenter.present(alert,animated:true)
    }

    @objc private func cancelQuestion() {
        if let question, question.presentingViewController != nil, !question.isBeingDismissed {
            question.dismiss(animated:false)
        }
        question = nil
    }

    private func retire() {
        NotificationCenter.default.removeObserver(self)
        cancelQuestion()
        guard samePost else { return }
        pause?.release(allowResume:revealed || original != Model.shared.config,afterPrompt:acceptingException)
        pause = nil
    }
}

extension Effect {
    static func resumeFilteredPost() { FeedPause.finish() }
    func keepsReveal(_ view: UIView,reason: String?) -> Bool {
        guard let item = FeedReveal.active?.object(forKey:self) else { return false }
        guard item.root === view, item.postID == identity, Model.shared.config.filtersFeed,
              reason == nil || item.reason == reason else {
            FeedReveal.active?.removeObject(forKey:self)
            return false
        }
        return true
    }
    static func coveredAction(_ sender: NSObject) -> Bool {
        guard let post = Host.instance.post, let root = post.viewIfLoaded,
              root.subviews.contains(where:{ $0 is FeedCurtain && $0.displayed }) else { return false }
        if sender === post { return true }
        if let view = sender as? UIView { return view.isDescendant(of:root) }
        if let vc = sender as? UIViewController { return vc.viewIfLoaded?.isDescendant(of:root) == true }
        guard let current = obj(post,"model") else { return false }
        return obj(sender,"aweme") === current || obj(sender,"model") === current
    }
    func filterPost(_ view: UIView,reason: String) {
        FeedCurtain(self,in:view,reason:reason).present()
    }
}
