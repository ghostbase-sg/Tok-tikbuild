import UIKit

extension Settings {
    var hiddenHeaderButtons:Set<String> {
        var result = Set<String>()
        if self[.hideLive] { result.insert("live") }
        if self[.hideSearch] { result.insert("search") }
        return result
    }
}

extension TabIcons {
    var title:String {
        switch self {
        case .original: return tr("Оригинал","Original")
        case .outline: return tr("Контур","Outline")
        case .solid: return tr("Заливка","Solid")
        }
    }

    func symbol(_ raw:String) -> String? {
        guard self != .original else { return nil }
        let name:String
        switch TokTab.key(raw) {
        case "home": name = "house"
        case "friends": name = "person.2"
        case "inbox": name = "tray"
        case "profile": name = "person.crop.circle"
        case "shop": name = "bag"
        case "explore": name = "safari"
        case "following","subscriptions": name = "person.2.circle"
        case "for you": name = "play.rectangle"
        case "nearby": name = "map"
        case "sports": name = "sportscourt"
        default: return nil
        }
        return self == .solid ? name+".fill":name
    }
}

/// Persist a stable name when the same tab has different EN/RU labels.
/// Region-specific tabs that we don't recognize retain their original title.
enum TokTab {
    static func key(_ raw:String) -> String {
        switch normal(raw) {
        case "главная","домой","дом","home","главное": return "home"
        case "друзья","friends": return "friends"
        case "входящие","сообщения","inbox","messages": return "inbox"
        case "профиль","я","profile","me": return "profile"
        case "+","создать","добавить видео","создать видео","создать публикацию","отправить видео",
             "create","create a video","create post","create a post","post","upload","record": return "+"
        case "магазин","tiktok shop","shop": return "shop"
        case "интересное","explore","discover","обзор","найти": return "explore"
        case "подписки","following": return "following"
        case "для вас","рекомендации","for you","for you page": return "for you"
        case "местное","рядом","nearby","местные": return "nearby"
        case "эфиры","live","прямые эфиры": return "live"
        case "подписка","subscriptions": return "subscriptions"
        case "поиск","search": return "search"
        case "спорт","sports": return "sports"
        case "stem","наука": return "stem"
        default: return normal(raw)
        }
    }
    static func title(_ raw:String) -> String {
        switch key(raw) {
        case "home": return tr("Главная","Home")
        case "friends": return tr("Друзья","Friends")
        case "inbox": return tr("Входящие","Inbox")
        case "profile": return tr("Профиль","Profile")
        case "+": return tr("Создать","Create")
        case "shop": return "Shop"
        case "explore": return tr("Интересное","Explore")
        case "following": return tr("Подписки","Following")
        case "for you": return tr("Для вас","For You")
        case "nearby": return tr("Рядом","Nearby")
        case "live": return "LIVE"
        case "subscriptions": return tr("Подписка","Subscriptions")
        case "search": return tr("Поиск","Search")
        case "sports": return tr("Спорт","Sports")
        case "stem": return "STEM"
        default: return raw
        }
    }
    static func symbol(_ raw:String) -> String {
        switch key(raw) {
        case "home": return "house"
        case "friends": return "person.2"
        case "inbox": return "bubble.left"
        case "profile": return "person"
        case "+": return "plus.rectangle.fill"
        case "shop": return "bag"
        case "explore": return "safari"
        case "following","subscriptions": return "person.crop.circle.badge.checkmark"
        case "for you": return "play.rectangle"
        case "nearby": return "mappin.circle"
        case "live": return "dot.radiowaves.left.and.right"
        case "search": return "magnifyingglass"
        case "sports": return "sportscourt"
        case "stem": return "atom"
        default: return "circle.grid.2x2"
        }
    }
    static func unique(_ names:[String]) -> [String] {
        var seen = Set<String>()
        return names.filter {
            let id = key($0)
            return !id.isEmpty && seen.insert(id).inserted
        }
    }

    static func positions(_ names:[String],order:[String]) -> [Int] {
        guard !order.isEmpty else { return Array(names.indices) }
        var ranks = [String:Int]()
        for (index,name) in order.enumerated() {
            let id = key(name)
            if ranks[id] == nil { ranks[id] = index }
        }
        let positions = names.map { ranks[key($0)] ?? Int.max }
        return names.indices.sorted {
            positions[$0] == positions[$1] ? $0 < $1:positions[$0] < positions[$1]
        }
    }

    // Imported preferences and a change of region can hide every route.
    // The creation button opens a composer, not a way back to the feed.
    static func hidden(_ requested:[String],among names:[String]) -> Set<String> {
        var result = Set(requested.map(key))
        let routes = names.map(key).filter { $0 != "+" }
        if let first = routes.first, routes.allSatisfy(result.contains) {
            let fallback = routes.contains("profile") ? "profile":(routes.contains("for you") ? "for you":first)
            result.remove(fallback)
        }
        return result
    }

    // A user may have Shop on one account and Friends on another. Rearrange
    // only the edited entries, keeping slots belonging to the other account.
    static func mergedOrder(_ edited:[String],preserving previous:[String]) -> [String] {
        let choices = unique(edited)
        let active = Set(choices.map(key))
        var remaining = choices[...]
        var available = max(0,500-choices.count)
        var result = [String]()
        for item in unique(previous) {
            if active.contains(key(item)) {
                if let next = remaining.popFirst() { result.append(next) }
            } else if available > 0 {
                result.append(item)
                available -= 1
            }
        }
        result.append(contentsOf:remaining)
        return result
    }
    static let home = ["home","friends","+","inbox","profile"]
    static let header = ["for you","following","friends","shop","stem","explore","nearby","sports"]
}

struct DockGeometry {
    let origin: CGFloat
    let step: CGFloat
    let width: CGFloat
    init(available:CGFloat,count:Int,config:Settings,reserveGlass:Bool) {
        let n = CGFloat(max(1,count))
        let usable = max(0,available-(reserveGlass ? 24:0))
        let maximum = min(usable/n, config[.centered] ? 76:usable/n)
        step = min(maximum,max(44,maximum * CGFloat(config.barSpacing ?? 1)))
        width = step*n
        origin = (available-width)/2
    }
}

@MainActor
private final class TabIndicator: UIView, JTDecoration {
    weak var bar: UIView?
    private weak var active: UIView?
    private var primed = false
    init(_ bar:UIView,tint:UIColor) {
        self.bar = bar
        super.init(frame:CGRect(x:0,y:0,width:20,height:3))
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        layer.cornerRadius = 1.5
        backgroundColor = tint
        isHidden = true
    }
    required init?(coder:NSCoder) { nil }
    func update() {
        guard let bar, let parent = superview,
              let buttons = obj(bar,"buttons") as? [UIView],
              let button = TabLayout.selected(bar,buttons:buttons),
              !button.isHidden, button.superview === parent else { isHidden = true; return }
        let point = CGPoint(x:button.center.x,y:max(2,button.frame.minY+2))
        guard point != center || isHidden else { return }
        isHidden = false
        if primed, active !== button, !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration:0.23,delay:0,options:[.beginFromCurrentState,.allowUserInteraction,.curveEaseOut]) {
                self.center = point
            }
        } else { center = point }
        active = button
        primed = true
    }
}

/// Hiding Profile can remove the user's only route to TikTok settings. A
/// two-finger tap on the tab bar and a VoiceOver action remain available only
/// while Profile is hidden. Ordinary single-finger taps belong to TikTok.
@MainActor
private final class TabRecovery: NSObject {
    private let gesture = UITapGestureRecognizer()
    private weak var tab: UIView?
    private weak var shortcut: UIAccessibilityCustomAction?
    private let hadActions: Bool
    init(bar:UIView,tab:UIView) {
        self.tab = tab
        hadActions = tab.accessibilityCustomActions != nil
        super.init()
        gesture.numberOfTouchesRequired = 2
        gesture.delaysTouchesBegan = false
        gesture.delaysTouchesEnded = false
        gesture.addTarget(self,action:#selector(tapped))
        bar.addGestureRecognizer(gesture)
        let action = UIAccessibilityCustomAction(name:tr("Настройки JerkTok","JerkTok settings"),
                                                target:self,selector:#selector(open))
        tab.accessibilityCustomActions = (tab.accessibilityCustomActions ?? []) + [action]
        shortcut = action
    }
    @objc private func tapped() { _ = open() }
    @objc private func open() -> Bool {
        guard gesture.view?.displayed == true, Host.instance.presented == nil,
              Model.shared.config[.dock] else { return false }
        Host.instance.present()
        return Host.instance.presented != nil
    }
    func remove() {
        gesture.view?.removeGestureRecognizer(gesture)
        guard let tab, let shortcut, let actions = tab.accessibilityCustomActions,
              actions.contains(where:{ $0 === shortcut }) else { return }
        let remaining = actions.filter { $0 !== shortcut }
        tab.accessibilityCustomActions = !hadActions && remaining.isEmpty ? nil:remaining
    }
}

/// Reuse the image slot so the native button, badge, accessibility, hit area and
/// selection animation stay intact. The host can replace its image at any time.
@MainActor
private final class TabSymbol {
    private weak var icon:UIImageView?
    private weak var title:UILabel?
    private let glyph:UIImage
    private var native:UIImage?
    private var applied:UIImage?
    private var color:UIColor?
    init?(_ name:String,style:TabIcons,icon:UIImageView,title:UILabel?) {
        guard let symbol = style.symbol(name), let title, title.textColor != nil,
              icon.subviews.isEmpty, icon.highlightedImage == nil,
              icon.layer.cornerRadius == 0, icon.layer.mask == nil,
              (12...44).contains(icon.bounds.width), (12...44).contains(icon.bounds.height),
              let glyph = UIImage(systemName:symbol,withConfiguration:UIImage.SymbolConfiguration(pointSize:20,weight:.medium))
        else { return nil }
        self.icon = icon
        self.title = title
        self.glyph = glyph
    }
    func refresh() {
        guard let icon, let current = icon.image, let title, let foreground = title.textColor,
              !icon.isAnimating, icon.animationImages?.isEmpty != false, current.images == nil else { return }
        let tone = foreground.resolvedColor(with:title.traitCollection)
        if current === applied && color == tone { return }
        if current !== applied { native = current }
        guard let native, native.size.width.isFinite, native.size.height.isFinite,
              (8...64).contains(native.size.width), (8...64).contains(native.size.height),
              tone.cgColor.alpha > 0.15 else { return }
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(1,min(3,icon.traitCollection.displayScale))
        let size = native.size
        let image = glyph.withTintColor(tone,renderingMode:.alwaysOriginal)
        let scale = min(size.width/image.size.width,size.height/image.size.height)*0.92
        let rect = CGRect(x:(size.width-image.size.width*scale)*0.5,y:(size.height-image.size.height*scale)*0.5,
                          width:image.size.width*scale,height:image.size.height*scale)
        let replacement = UIGraphicsImageRenderer(size:size,format:format).image { _ in image.draw(in:rect) }
        color = tone
        applied = replacement
        icon.image = replacement
    }
    func restore() {
        guard let icon, let applied, let native, icon.image === applied else { return }
        icon.image = native
    }
}

extension TabLayout {
    fileprivate static func spokenTarget(_ item:UIView) -> UIView? {
        guard !item.accessibilityElementsHidden else { return nil }
        if item.isAccessibilityElement { return item }
        guard let content = obj(item,"contentView") as? UIView, content.isDescendant(of:item),
              !content.isHidden, !content.accessibilityElementsHidden, content.isAccessibilityElement else { return nil }
        return content
    }
    static func selected(_ bar:UIView,buttons:[UIView]) -> UIView? {
        let delegates = [obj(bar,"layoutDelegate"),obj(buttons.first,"actionDelegate"),bar.presenter]
        for case let controller? in delegates where matches(controller,"TTKTabBarController") {
            if let type = number(controller,"selectedButtonType")?.intValue,
               let match = buttons.first(where:{ number($0,"type")?.intValue == type }) { return match }
            if let i = number(controller,"selectedIndex")?.intValue, buttons.indices.contains(i) { return buttons[i] }
        }
        let selected = buttons.first { $0.accessibilityTraits.contains(.selected) || ($0 as? UIControl)?.isSelected == true }
        return selected ?? lastTapped.flatMap { buttons.contains($0) ? $0:nil }
    }
    static func titles(_ buttons:[UIView]) -> [String] {
        buttons.enumerated().map { index,button in
            if let value = title(button), !normal(value).isEmpty { return String(value.prefix(100)) }
            if buttons.count % 2 == 1 && index == buttons.count/2 { return "+" }
            if buttons.count == TokTab.home.count { return TokTab.home[index] }
            return "#\(index+1)"
        }
    }
}

extension Effect {
    func layoutTabs(_ bar:UIView) {
        let c = Model.shared.config
        guard let buttons = obj(bar,"buttons") as? [UIView], (2...8).contains(buttons.count),
              let parent = buttons.first?.superview, buttons.allSatisfy({ $0.superview === parent }),
              parent.bounds.width > 0, bar.bounds.width > bar.bounds.height else { identity = nil; return }
        let candidates = buttons.indices.filter { !buttons[$0].isHidden && !buttons[$0].bounds.isEmpty }
        let names = TabLayout.titles(buttons)
        let items = candidates.map { i in DockItem(id:i,name:names[i],image:nil) }
        guard !items.isEmpty else { identity = nil; return }
        TabLayout.names = items.map(\.name)
        let visible = ordered(items,c)
        let glass = c[.glass] && !yes(bar,"isLiquidGlassTabBarChromeEnabled")
        let safe = parent.safeAreaInsets
        let available = parent.bounds.width-safe.left-safe.right
        let geometry = DockGeometry(available:available,count:visible.count,config:c,reserveGlass:glass)
        let start = parent.bounds.minX + safe.left + geometry.origin
        let adjust = glass || c[.centered] || (c.barSpacing ?? 1) != 1 || visible.map(\.id) != candidates
        let mirrored = parent.effectiveUserInterfaceLayoutDirection == .rightToLeft
        var apply = [() -> Void]()
        guard geometry.step >= 30 else { identity = nil; return }
        for i in candidates {
            let item = buttons[i]
            guard let order = visible.firstIndex(where:{ $0.id == i }) else {
                hide(item)
                apply.append { [weak item] in if item?.isHidden == false { item?.isHidden = true } }
                continue
            }
            if adjust {
                let position = mirrored ? visible.count-1-order:order
                let x = start + geometry.step * (CGFloat(position)+0.5)
                var oldX = item.center.x, oldWidth = item.bounds.width
                let width = geometry.step
                apply.append { [weak item] in
                    guard let item else { return }
                    // A second native layout can arrive after the initial
                    // attachment. Restore that new baseline, not a stale one.
                    if abs(item.bounds.width-width) > 0.1 {
                        oldWidth = item.bounds.width
                        item.bounds.size.width = width
                    }
                    if abs(item.center.x-x) > 0.1 {
                        oldX = item.center.x
                        item.center.x = x
                    }
                }
                rollback.append { [weak item] in
                    guard let item else { return }
                    if abs(item.bounds.width-width) < 0.1 { item.bounds.size.width = oldWidth }
                    if abs(item.center.x-x) < 0.1 { item.center.x = oldX }
                }
            }
            if TokTab.key(names[i]) != "+" {
                adjustTabContents(item,scale:CGFloat(c.barScale ?? 1),hideTitle:c[.noTitles],
                                  icons:c.tabIcons ?? .original,apply:&apply)
            }
        }
        if glass, let sample = visible.first.map({ buttons[$0.id] }) {
            let material: UIVisualEffect
            if #available(iOS 26,*) { material = UIGlassEffect(style:.regular) }
            else { material = UIBlurEffect(style:.systemChromeMaterial) }
            let plate = UIVisualEffectView(effect:material)
            plate.isUserInteractionEnabled = false
            plate.isAccessibilityElement = false
            plate.clipsToBounds = true
            apply.append { [weak plate,weak sample] in
                guard let plate, let sample else { return }
                let frame = CGRect(x:start-5,y:sample.frame.minY,width:geometry.width+10,height:sample.bounds.height)
                guard plate.frame != frame else { return }
                plate.frame = frame
                plate.layer.cornerRadius = frame.height/2
            }
            let idx = buttons.compactMap { parent.subviews.firstIndex(of:$0) }.min() ?? 0
            parent.insertSubview(plate,at:idx)
            rollback.append { [weak plate] in plate?.removeFromSuperview() }
            if let line = obj(bar,"separatorLine") as? UIView, line.isDescendant(of:bar) { hide(line) }
        }
        if c[.tabIndicator] {
            let line = TabIndicator(bar,tint:UIColor(c.customColor == nil ? c.tint:c.readableTint))
            install(line,in:parent)
            apply.append { [weak line] in line?.update() }
        }
        if c[.hiddenTabs].contains(where:{ TokTab.key($0) == "profile" }),
           !visible.contains(where:{ TokTab.key($0.name) == "profile" }),
           let first = visible.first(where:{ TokTab.key($0.name) != "+" }) {
            let tab = buttons[first.id]
            let target = TabLayout.spokenTarget(tab) ??
                Visible.nodes(tab,budget:20).first(where:{ $0.isAccessibilityElement && !$0.accessibilityElementsHidden }) ?? tab
            let recovery = TabRecovery(bar:bar,tab:target)
            rollback.append { recovery.remove() }
        }
        identity = TabLayout.signature(bar)
        reflow = { for action in apply { action() } }
        reflow?()
    }

    private func adjustTabContents(_ button:UIView,scale:CGFloat,hideTitle:Bool,icons:TabIcons,apply:inout [() -> Void]) {
        guard scale != 1 || hideTitle || icons != .original, let content = obj(button,"contentView") as? UIView,
              content.isDescendant(of:button) else { return }
        let label = obj(content,"textLabel") as? UILabel
        var removedLabel = false
        if hideTitle, let label, !label.isHidden, label.isDescendant(of:content) {
            let target = TabLayout.spokenTarget(button)
            let spoken = target?.accessibilityLabel ?? label.text
            // Some variants expose only the text label to VoiceOver.
            if target != nil || !UIAccessibility.isVoiceOverRunning || !label.isAccessibilityElement {
                removedLabel = true
                hide(label)
                apply.append { [weak label] in if label?.isHidden == false { label?.isHidden = true } }
                if let target, let spoken, !spoken.isEmpty, target.accessibilityLabel?.isEmpty != false {
                    let old = target.accessibilityLabel
                    target.accessibilityLabel = spoken
                    rollback.append { [weak target] in
                        if target?.accessibilityLabel == spoken { target?.accessibilityLabel = old }
                    }
                }
            }
        }
        let standard = NSStringFromClass(type(of:content)) == "TTKTabBarButtonDefaultContentView"
        var visited = Set<ObjectIdentifier>()
        for key in ["imageView","selectedImageView"] {
            guard let icon = obj(content,key) as? UIImageView, icon.isDescendant(of:content),
                  !icon.bounds.isEmpty, visited.insert(ObjectIdentifier(icon)).inserted else { continue }
            if standard, icons != .original, let name = label?.text,
               let symbol = TabSymbol(name,style:icons,icon:icon,title:label) {
                apply.append { symbol.refresh() }
                rollback.append { symbol.restore() }
            }
            let original = icon.transform
            guard original.isIdentity else { continue }
            let offset = removedLabel ? content.bounds.midY-icon.convert(icon.bounds,to:content).midY:0
            let shift = abs(offset) <= 12 ? offset:0
            let adjusted = CGAffineTransform(translationX:0,y:shift).scaledBy(x:scale,y:scale)
            guard !adjusted.isIdentity else { continue }
            apply.append { [weak icon] in
                guard let icon, icon.transform == original else { return }
                icon.transform = adjusted
            }
            rollback.append { [weak icon] in
                if icon?.transform == adjusted { icon?.transform = original }
            }
        }
    }
}
