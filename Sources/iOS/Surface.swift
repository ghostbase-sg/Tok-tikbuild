import UIKit
import SwiftUI

@MainActor
enum TabLayout {
    static var me: String?
    static var names: [String] = []
    // The settings sheet can obscure the original root. Look for an existing bar
    // without forcing off-screen controllers to load or walking every feed cell.
    static func discover() -> UIView? {
        if let current = Host.instance.tabs, current.window != nil,
           let buttons = obj(current,"buttons") as? [UIView], (2...8).contains(buttons.count) {
            names = titles(buttons)
            return current
        }
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }.flatMap { $0.windows }
        guard let window = windows.first(where:{ $0.isKeyWindow }),
              let root = window.rootViewController?.viewIfLoaded else { return nil }
        var queue: [UIView] = [root]
        var index = 0
        while index < queue.count && index < 320 {
            let view = queue[index]
            index += 1
            if matches(view,"TTKTabBar"), view.window === window,
               let buttons = obj(view,"buttons") as? [UIView], (2...8).contains(buttons.count) {
                names = titles(buttons)
                return view
            }
            if view is UIScrollView || view is UIImageView || view is UILabel ||
               view is UITextField || view is JTDecoration { continue }
            queue.append(contentsOf:view.subviews.prefix(min(32,max(0,320-queue.count))))
        }
        return nil
    }
    static weak var lastTapped:UIView?
    static var topNames: [String] = []
    private static var lastTap = 0.0
    static func tapped(_ item: NSObject) {
        let config = Model.shared.config
        guard config[.dock], let button = item as? UIView, button.displayed,
              number(button,"isEnabledClick")?.boolValue != false else { return }
        lastTapped = button
        let now = ProcessInfo.processInfo.systemUptime
        if config[.tabHaptics], now-lastTap > 0.16 {
            lastTap = now
            UISelectionFeedbackGenerator().selectionChanged()
        }
        if config[.tabIndicator] || (config.tabIcons ?? .original) != .original,
           let bar = Host.instance.tabs, button.isDescendant(of:bar) {
            DispatchQueue.main.async { [weak bar] in
                if let bar, bar.window != nil { Host.instance.receive(bar,"tabs") }
            }
        }
    }
    static func signature(_ bar: UIView) -> String {
        guard let buttons = obj(bar,"buttons") as? [UIView], (2...8).contains(buttons.count) else { return "empty" }
        let config = Model.shared.config
        let icons = config[.noTitles] || (config.tabIcons ?? .original) != .original || (config.barScale ?? 1) != 1
        // layoutSubviews can arrive for every frame of a transition. Do not
        // stringify rectangles or include x/width, which we can change ourselves.
        var result = Hasher()
        func include(_ object:NSObject?) { result.combine(object.map(ObjectIdentifier.init)) }
        func bounds(_ view:UIView) {
            result.combine(view.bounds.origin.x)
            result.combine(view.bounds.origin.y)
            result.combine(view.bounds.width)
            result.combine(view.bounds.height)
        }
        bounds(bar)
        result.combine(bar.traitCollection.userInterfaceStyle.rawValue)
        if config[.glass] { result.combine(yes(bar,"isLiquidGlassTabBarChromeEnabled")) }
        if config[.noTitles] || !config[.hiddenTabs].isEmpty { result.combine(UIAccessibility.isVoiceOverRunning) }
        if let parent = buttons.first?.superview {
            let safe = parent.safeAreaInsets
            include(parent)
            bounds(parent)
            result.combine(safe.left)
            result.combine(safe.right)
            result.combine(parent.effectiveUserInterfaceLayoutDirection.rawValue)
        }
        for button in buttons {
            include(button)
            result.combine(button.bounds.isEmpty)
            result.combine(button.superview === buttons.first?.superview)
            if let content = obj(button,"contentView") {
                include(content)
                let label = obj(content,"textLabel") as? UILabel
                include(label)
                if let title = label?.text { result.combine(title.prefix(100)) }
                if icons {
                    // The content view can outlive both image slots when TikTok
                    // changes the selected tab or rebuilds a regional tab.
                    for key in ["imageView","selectedImageView"] {
                        let slot = obj(content,key) as? UIImageView
                        include(slot)
                        result.combine(slot?.bounds.isEmpty)
                    }
                }
            }
        }
        return String(result.finalize())
    }
    static func title(_ item: UIView) -> String? {
        if let label = obj(obj(item,"contentView"),"textLabel") as? UILabel,
           let name = label.text, !normal(name).isEmpty { return name }
        let labels = Visible.nodes(item,budget:40).compactMap { $0 as? UILabel }
        let title = labels.compactMap(\.text).first { !$0.isEmpty && !Recognition.numeric($0) }
        return title ?? item.accessibilityLabel?.components(separatedBy:",").first
    }
}

extension Effect {
    func header(_ root:UIView) {
        let c = Model.shared.config
        if c[.oled] { oled(root) }
        guard role != "profileSurface" else { return }
        let hidden = Set(c[.topTabs].map(TokTab.key))
        guard c[.hideTako] || c[.hideLive] || c[.hideSearch] || !hidden.isEmpty else { return }
        if role == "header", let owner {
            if c[.hideSearch] {
                for key in ["searchEntranceView","searchEntranceBar"] {
                    if let button = obj(owner,key) as? UIView, button.isDescendant(of:root) { hide(button) }
                }
            }
            if let tabs = obj(owner,"tabControl") as? UIView, tabs.isDescendant(of:root) {
                topTabs(tabs,hidden:hidden)
            }
        }
        let range = CGRect(x:0,y:0,width:root.bounds.width,height:root.safeAreaInsets.top+104)
        var queue = [root]
        var cursor = 0
        while cursor < queue.count && cursor < 370 {
            let item = queue[cursor]
            cursor += 1
            if item.isHidden || item.alpha < 0.02 || item is JTDecoration || item is UITextField ||
                item is UITextView || item is UIImageView || item.bounds.isEmpty { continue }
            let name = NSStringFromClass(type(of:item))
            if c[.hideTako], ["TTKSearchFixedRightTakoEntranceView","TTKSearchSuspensionTakoEntranceView",
                              "TTKSearchKeyboardTakoEntranceView"].contains(name) { hide(item); continue }
            let atTop = range.intersects(item.convert(item.bounds,to:root))
            if atTop && name == "TikTokFeedTabControl" {
                if role != "header" || obj(owner,"tabControl") !== item { topTabs(item,hidden:hidden) }
                continue
            }
            if atTop && item.bounds.height < 95 {
                if c[.hideSearch], ["TTKSearchEntranceButton","TTKSearchEntranceBar","TTKFeedDetailSearchButton",
                                    "TTKFeedPadTabCornerSearchBarView"].contains(name) { hideCorner(item); continue }
                if c[.hideLive], name == "AWELiveFeedEntranceView" { hideCorner(item); continue }
            }
            if item.bounds.height < 95, item is UIControl || item.isAccessibilityElement {
                let key = Visible.key(item)
                if c[.hideTako], ["tako","tiktok tako","ask tako","спросить tako"].contains(key) {
                    hide(item)
                    continue
                }
                if atTop && (c[.hideSearch] && TokTab.key(key) == "search" || c[.hideLive] && TokTab.key(key) == "live") {
                    hideCorner(item)
                    continue
                }
            }
            if item is UILabel || (!atTop && !c[.hideTako]) { continue }
            queue.append(contentsOf:item.subviews.reversed().prefix(max(0,370-queue.count)))
        }
    }

    private func topTabs(_ control:UIView,hidden:Set<String>) {
        guard let items = obj(control,"itemList") as? [UIView], (1...24).contains(items.count) else { return }
        let pairs = items.compactMap { item -> (UIView,String)? in
            guard item.isDescendant(of:control), matches(item,"TikTokFeedTabItemControl"),
                  let name = string(item,"title") ?? (obj(item,"titleLabel") as? UILabel)?.text,
                  !name.isEmpty else { return nil }
            return (item,String(name.prefix(100)))
        }
        if !pairs.isEmpty { TabLayout.topNames = TokTab.unique(pairs.map { $0.1 }) }
        let c = Model.shared.config
        let requested = Array(hidden.union(c.hiddenHeaderButtons))
        let effective = TokTab.hidden(requested,among:pairs.map { $0.1 })
        let remove = pairs.filter { effective.contains(TokTab.key($0.1)) }
        guard !remove.isEmpty, remove.count < pairs.count else { return }
        for (item,_) in remove {
            if let indicator = obj(control,"indicatorView") as? UIView, indicator.isDescendant(of:control),
               item.convert(item.bounds,to:control).containsHorizontally(indicator.convert(indicator.bounds,to:control).midX) {
                hide(indicator)
            }
            hide(item)
        }
    }
    private func hideCorner(_ item:UIView) {
        var candidate = item.superview
        for _ in 0..<4 {
            guard let parent = candidate, parent.bounds.height < 96 else { break }
            if matches(parent,"TTKFeedTabCornerItemView") { hide(parent); return }
            candidate = parent.superview
        }
        hide(item)
    }

    private func oled(_ root:UIView) {
        guard root.traitCollection.userInterfaceStyle == .dark else { return }
        var queue = [root]
        var cursor = 0
        let width = root.bounds.width * 0.88
        while cursor < queue.count && cursor < 80 {
            let target = queue[cursor]
            cursor += 1
            guard target.bounds.width >= width, !target.isHidden, target.alpha > 0.1,
                  !(target is UIControl || target is UIImageView || target is UIVisualEffectView ||
                    target is UICollectionViewCell || target is UITableViewCell || target is UILabel ||
                    target is JTDecoration || target is UITextView) else { continue }
            queue.append(contentsOf:target.subviews.prefix(min(24,max(0,80-queue.count))))
            guard let original = target.backgroundColor else { continue }
            var red:CGFloat = 0, green:CGFloat = 0, blue:CGFloat = 0, alpha:CGFloat = 0
            guard original.resolvedColor(with:target.traitCollection).getRed(&red,green:&green,blue:&blue,alpha:&alpha),
                  alpha >= 0.95, max(red,green,blue) <= 0.22, max(red,green,blue) > 0.005,
                  max(red,green,blue)-min(red,green,blue) <= 0.043 else { continue }
            let black = UIColor { traits in
                traits.userInterfaceStyle == .dark ? .black:original.resolvedColor(with:traits)
            }
            target.backgroundColor = black
            rollback.append { [weak target] in
                if target?.backgroundColor === black { target?.backgroundColor = original }
            }
        }
    }

    func avatar(_ root:UIView) {
        let c = Model.shared.config
        guard let avatar = owner, let image = obj(avatar,"avatarImageView") as? UIImageView,
              image.isDescendant(of:root), !image.bounds.isEmpty else { return }
        let user = obj(avatar,"user")
        let me:Bool?
        if let uid = string(user,"userID"), uid != "0", let known = TabLayout.me { me = uid == known }
        else if let handle = string(user,"uniqueIDForShow"), let manual = c[.myHandle].first {
            me = account(handle) == account(manual)
        } else { me = nil }
        guard me != nil || c.mine == c.others && (c.mine != .custom || c.myRadius == c.otherRadius) else { return }
        let own = me == true
        let kind = own ? c.mine:c.others
        guard kind != .system else { return }
        if kind == .circle, image.layer.cornerRadius >= min(image.bounds.width,image.bounds.height)*0.5,
           image.clipsToBounds { return }
        let shape = AvatarShape(kind:kind,radius:own ? c.myRadius:c.otherRadius)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard style(image,shape:shape) else { return }
        if image !== root {
            var parent = image.superview
            for _ in 0..<6 {
                guard let container = parent else { break }
                let radius = container.layer.cornerRadius
                if radius > min(container.bounds.width,container.bounds.height)*0.4,
                   container.clipsToBounds, container.bounds.width <= image.bounds.width*1.35 {
                    container.layer.cornerRadius = 0
                    rollback.append { [weak container] in
                        if container?.layer.cornerRadius == 0 { container?.layer.cornerRadius = radius }
                    }
                }
                if container === root { break }
                parent = container.superview
            }
        }
        guard kind != .circle else { return }
        for ring in Visible.nodes(root,budget:65) {
            if matches(ring,"TTKAvatarRingView") { storyRing(ring,shape:shape) }
            if matches(ring,"TTKAvatarLiveBreathLampRingView") { liveRing(ring,shape:shape) }
        }
    }
    private func style(_ view:UIImageView,shape:AvatarShape) -> Bool {
        let prior = view.layer.mask
        if prior == nil, shape.kind != .cookie, abs(view.bounds.width-view.bounds.height) < 0.5 {
            // The common square avatar slot can clip its own content and border.
            // Avoid an offscreen mask and a second stroked layer on every cell.
            let layer = view.layer
            let oldRadius = layer.cornerRadius, oldCurve = layer.cornerCurve
            let oldClip = layer.masksToBounds
            let radius:CGFloat
            switch shape.kind {
            case .circle: radius = view.bounds.width*0.5
            case .soft: radius = view.bounds.width*0.24
            case .custom: radius = view.bounds.width*CGFloat(min(0.5,max(0,shape.radius)))
            case .square: radius = 0
            default: return false
            }
            let curve:CALayerCornerCurve = shape.kind == .soft ? .continuous:.circular
            layer.cornerRadius = radius
            layer.cornerCurve = curve
            layer.masksToBounds = true
            rollback.append { [weak layer] in
                guard let layer else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                defer { CATransaction.commit() }
                if layer.cornerRadius == radius { layer.cornerRadius = oldRadius }
                if layer.cornerCurve == curve { layer.cornerCurve = oldCurve }
                if layer.masksToBounds && !oldClip { layer.masksToBounds = false }
            }
            return true
        }
        if let prior {
            guard prior is CAShapeLayer, prior.animationKeys()?.isEmpty != false, prior.sublayers?.isEmpty != false else { return false }
        }
        let mask = CAShapeLayer()
        mask.frame = view.bounds
        mask.path = shape.path(in:mask.bounds).cgPath
        mask.contentsScale = max(1,view.traitCollection.displayScale)
        let oldRadius = view.layer.cornerRadius
        let border = view.layer.borderWidth
        let borderColor = view.layer.borderColor
        view.layer.cornerRadius = 0
        view.layer.mask = mask
        var line: CAShapeLayer?
        if border > 0, let borderColor {
            let stroke = CAShapeLayer()
            stroke.frame = view.bounds
            stroke.path = shape.path(in:stroke.bounds.insetBy(dx:border/2,dy:border/2)).cgPath
            stroke.fillColor = nil
            stroke.strokeColor = borderColor
            stroke.lineWidth = border
            view.layer.borderWidth = 0
            view.layer.addSublayer(stroke)
            line = stroke
        }
        rollback.append { [weak view] in
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            line?.removeFromSuperlayer()
            guard let layer = view?.layer else { return }
            if layer.mask === mask { layer.mask = prior }
            if layer.cornerRadius == 0 { layer.cornerRadius = oldRadius }
            if layer.borderWidth == 0 && border > 0 { layer.borderWidth = border }
        }
        return true
    }

    private func storyRing(_ ring:UIView,shape:AvatarShape) {
        guard let props = obj(ring,"props"), !yes(ring,"isStoryRingPublishAnimationPlaying") else { return }
        let solid = obj(ring,"commonColorBorder") as? UIView
        let source = obj(ring,"backgroundColorBorder") as? UIView
        let colors = (obj(props,"gradientColors") as? [UIColor]) ?? (obj(source,"colors") as? [UIColor]) ?? []
        let solidColor = solid?.layer.borderColor.map { UIColor(cgColor:$0) }
        let visible = [source,solid].compactMap { $0 }.filter {
            $0.isDescendant(of:ring) && !$0.isHidden && $0.alpha > 0.01 && !$0.bounds.isEmpty
        }
        guard let border = visible.first else { return }
        if let mask = ring.layer.mask {
            // Preserve TikTok's own badge cutout. Do not disturb an external
            // or animated mask which may belong to a loading transition.
            guard mask === obj(ring,"maskSpaceLayer"), mask.animationKeys()?.isEmpty != false else { return }
        }
        let gradientColors = (border === solid || colors.isEmpty) && solidColor != nil ? [solidColor].compactMap { $0 }:colors
        let width = [number(props,"ringWidth")?.doubleValue,number(source,"borderWidth")?.doubleValue,
                     solid.map { Double($0.layer.borderWidth) }].compactMap { $0 }.first { $0.isFinite && $0 > 0 } ?? 0
        let size = min(ring.bounds.width,ring.bounds.height)
        guard !gradientColors.isEmpty, gradientColors.count < 20, width > 0, width < size/4 else { return }
        let gradient = CAGradientLayer()
        gradient.frame = ring.bounds
        gradient.startPoint = CGPoint(x:0.14,y:0.10)
        gradient.endPoint = CGPoint(x:0.86,y:0.90)
        let palette = gradientColors.count == 1 ? gradientColors+gradientColors:gradientColors
        gradient.colors = palette.map { $0.resolvedColor(with:ring.traitCollection).cgColor }
        gradient.opacity = Float(border.alpha)
        let stroke = CAShapeLayer()
        stroke.frame = gradient.bounds
        stroke.path = shape.path(in:stroke.bounds.insetBy(dx:width/2,dy:width/2)).cgPath
        stroke.fillColor = nil
        stroke.strokeColor = UIColor.white.cgColor
        stroke.lineWidth = width
        gradient.mask = stroke
        // Keep the new stroke inside the native ring. A sibling would remain
        // visible after the app hides, fades or detaches a viewed story.
        if ring.clipsToBounds, ring.layer.cornerRadius > 0 {
            let radius = ring.layer.cornerRadius
            ring.layer.cornerRadius = 0
            rollback.append { [weak ring] in
                if ring?.layer.cornerRadius == 0 { ring?.layer.cornerRadius = radius }
            }
        }
        ring.layer.addSublayer(gradient)
        for item in visible { hide(item) }
        rollback.append { [weak gradient] in gradient?.removeFromSuperlayer() }
    }

    private func liveRing(_ ring:UIView,shape:AvatarShape) {
        guard let mask = obj(ring,"markClipLayerForAniamtion") as? CAShapeLayer,
              let original = mask.path, !original.isEmpty,
              let layer = obj(ring,"markColorLayerForAnimation") as? CAGradientLayer,
              mask === layer.mask || mask.superlayer === layer else { return }
        let rect = original.boundingBoxOfPath
        guard rect.width > 8, abs(rect.width-rect.height) <= 2 else { return }
        let replacement:CGPath
        if mask.strokeColor != nil, mask.lineWidth > 0 {
            replacement = shape.path(in:rect).cgPath
        } else if mask.fillRule == .evenOdd {
            let gap = max(1,rect.width*0.042)
            var outer = shape.path(in:rect)
            outer.addPath(shape.path(in:rect.insetBy(dx:gap,dy:gap)))
            replacement = outer.cgPath
        } else { return }
        mask.path = replacement
        rollback.append { [weak mask] in
            guard let mask, mask.path == replacement else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            mask.path = original
            CATransaction.commit()
        }
    }
}

private extension CGRect {
    func containsHorizontally(_ x:CGFloat) -> Bool { x >= minX && x <= maxX }
}
