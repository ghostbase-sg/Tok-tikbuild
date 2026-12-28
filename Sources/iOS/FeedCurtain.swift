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

    func release(allowResume: Bool) {
        guard player != nil, UIApplication.shared.applicationState == .active else { return }
        self.allowResume = allowResume
        Self.pending = self
        Self.finish()
    }

    // A replacement may take over our pause. Only a deliberate reveal or a
    // change of filter can start the very same video in the foreground.
    static func finish() {
        guard let pending, Host.instance.presented == nil else { return }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.08) { [weak pending] in
            guard let pending, Self.pending === pending, Host.instance.presented == nil else { return }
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
private final class FeedCurtain: UIView, JTDecoration {
    private weak var effect: Effect?
    private weak var controller: NSObject?
    private weak var model: NSObject?
    private weak var root: UIView?
    var pause: FeedPause?
    private let original = Model.shared.config
    private var revealed = false
    private let hadModel: Bool
    private let skipButton = Control(type:.custom)
    private var automatic: Bool

    init(_ effect: Effect,in view: UIView,reason: String) {
        self.effect = effect
        controller = effect.owner
        model = obj(effect.owner,"model")
        hadModel = model != nil
        root = view
        automatic = !Model.shared.config[.holdFiltered]
        super.init(frame:view.bounds)
        autoresizingMask = [.flexibleWidth,.flexibleHeight]
        backgroundColor = UIColor(white:0.065,alpha:1)
        overrideUserInterfaceStyle = .dark
        accessibilityViewIsModal = true
        accessibilityIdentifier = "JerkTok.filteredPost"
        let symbol = UIImageView(image:UIImage(systemName:"eye.slash.fill",withConfiguration:
            UIImage.SymbolConfiguration(pointSize:35,weight:.medium)))
        symbol.contentMode = .center
        symbol.tintColor = .secondaryLabel
        let heading = label(tr("Публикация скрыта","Post hidden"),size:21,weight:700)
        let text = Flag(rawValue:reason)?.title ?? Group(rawValue:reason)?.title ??
            (reason == "minSeconds" ? tr("Короче выбранной длины","Shorter than your minimum"):
                tr("Длиннее выбранной длины","Longer than your maximum"))
        let subtitle = label(text,size:15,weight:400)
        subtitle.textColor = .secondaryLabel
        let show = Control(type:.custom)
        button(show,tr("Показать","Show post"),primary:false)
        button(skipButton,tr("Дальше","Skip"),primary:true)
        show.addAction(UIAction { [weak self] _ in self?.reveal() },for:.touchUpInside)
        skipButton.addAction(UIAction { [weak self] _ in self?.advance(manual:true) },for:.touchUpInside)
        let actions = UIStackView(arrangedSubviews:[show,skipButton])
        actions.distribution = .fillEqually
        actions.spacing = 12
        actions.axis = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .vertical:.horizontal
        let stack = UIStackView(arrangedSubviews:[symbol,heading,subtitle,actions])
        stack.axis = .vertical
        stack.spacing = 5
        stack.setCustomSpacing(16,after:symbol)
        stack.setCustomSpacing(22,after:subtitle)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        let width = stack.widthAnchor.constraint(equalToConstant:328)
        width.priority = .defaultHigh
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo:safeAreaLayoutGuide.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo:safeAreaLayoutGuide.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo:safeAreaLayoutGuide.widthAnchor,constant:-36),width
        ])
        skipButton.isHidden = FeedStep(view) == nil
    }
    required init?(coder: NSCoder) { nil }

    private func label(_ title: String,size: CGFloat,weight: Int) -> UILabel {
        let v = UILabel()
        v.text = title
        v.font = TypeScale.text(size,weight:weight)
        v.adjustsFontForContentSizeCategory = true
        v.textAlignment = .center
        v.numberOfLines = 2
        v.adjustsFontSizeToFitWidth = true
        v.minimumScaleFactor = 0.75
        return v
    }

    private func button(_ button: Control,_ title: String,primary: Bool) {
        let c = Model.shared.config
        button.backgroundColor = primary ? UIColor(c.tint):.tertiarySystemFill
        button.setTitleColor(primary ? UIColor(c.contrastOnTint):.white,for:.normal)
        button.setTitle(title,for:.normal)
        button.titleLabel?.font = TypeScale.text(16,weight:600)
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.titleLabel?.minimumScaleFactor = 0.7
        button.layer.cornerRadius = 12
        button.layer.cornerCurve = .continuous
        let height = button.heightAnchor.constraint(greaterThanOrEqualToConstant:48)
        height.priority = .defaultHigh
        height.isActive = true
        button.accessibilityIdentifier = primary ? "JerkTok.skipPost":"JerkTok.showPost"
    }

    private var samePost: Bool {
        guard let controller, let root, root === (controller as? UIViewController)?.viewIfLoaded else { return false }
        return (!hadModel || model != nil) && obj(controller,"model") === model
    }

    func present() {
        guard let effect, let root, samePost else { return }
        effect.install(self,in:root)
        effect.rollback.append { [weak self] in self?.retire() }
        advance(manual:false)
        for delay in [0.20,0.55,1.10] {
            effect.later(delay) { [weak self] _,_ in self?.advance(manual:false) }
        }
    }

    private func advance(manual: Bool) {
        guard let root, let controller, superview === root, samePost, FeedStep.centered(root) else { return }
        let step = FeedStep(root)
        skipButton.isHidden = step == nil
        if manual || automatic, step?.advance(manual:manual) == true {
            automatic = false
            return
        }
        if let player = obj(controller,"videoController"), JTFilteredPlayback(controller,false) {
            pause = FeedPause(controller,player,in:root)
        }
    }

    private func reveal() {
        guard let root, let controller, let effect, superview === root, samePost else { return }
        automatic = false
        revealed = true
        effect.undo()
        effect.feed(controller,root,revealed:true)
        UIAccessibility.post(notification:.layoutChanged,argument:nil)
    }

    private func retire() {
        guard samePost else { return }
        pause?.release(allowResume:revealed || original != Model.shared.config)
        pause = nil
    }
}

extension Effect {
    static func resumeFilteredPost() { FeedPause.finish() }
    func filterPost(_ view: UIView,reason: String) {
        FeedCurtain(self,in:view,reason:reason).present()
    }
}
