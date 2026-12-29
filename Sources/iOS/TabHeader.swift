import UIKit

// Keep TikTok's original indices, controls and paging delegate. A hidden tab
// still occupies space in the native scroll view, so hiding the label alone
// leaves empty slots and the selection line at its old content coordinate.
@MainActor
final class FeedTabLayout {
    private static let layouts = NSMapTable<UIView,FeedTabLayout>.weakToStrongObjects()
    private weak var control:UIView?
    private weak var scroll:UIScrollView?
    private var slots:[Slot] = []
    private var hits:[Slot?] = []
    private var line:Slot?
    private var arrow:Slot?
    private var viewportSlot:Slot?
    private var offsetObserver:NSKeyValueObservation?
    private var disabledScroll = false
    private var active = false
    private var moving = false
    private var pending = false
    private var contentWidth:CGFloat?
    private var appliedWidth:CGFloat?
    private var originalOffset:CGFloat?
    private var lastSelection:Int?

    static func refresh() {
        for case let control as UIView in layouts.keyEnumerator().allObjects { update(control) }
        // The user can turn the option on after the feed has appeared.
        // Consult only that controller's ancestors, including a tab strip
        // which did not need a binding under the previous configuration.
        var parent = Host.instance.post
        while let controller = parent {
            if let control = obj(controller,"tabControl") as? UIView, control.window != nil,
               matches(control,"TikTokFeedTabControl") {
                if layouts.object(forKey:control) == nil { update(control) }
                break
            }
            parent = controller.parent
        }
    }

    static func reset() {
        for case let layout as FeedTabLayout in layouts.objectEnumerator()?.allObjects ?? [] { layout.restore() }
        layouts.removeAllObjects()
    }

    static func update(_ control:UIView) {
        let state = layouts.object(forKey:control) ?? FeedTabLayout()
        guard !state.moving else { return }
        state.moving = true
        defer { state.moving = false }
        state.control = control
        guard let items = obj(control,"itemList") as? [UIView], (1...24).contains(items.count),
              items.allSatisfy({ $0.isDescendant(of:control) }) else {
            state.restore()
            return
        }
        let names = items.map { item -> String in
            let text = string(item,"title") ?? (obj(item,"titleLabel") as? UILabel)?.text
                ?? item.accessibilityLabel ?? string(item,"tabKey") ?? ""
            return String(text.prefix(100))
        }
        let titles = TokTab.unique(names)
        if !titles.isEmpty, TabLayout.topNames != titles { TabLayout.topNames = titles }
        let config = Model.shared.config
        let requested = config[.topTabs] + Array(config.hiddenHeaderButtons)
        let hidden = TokTab.hidden(requested,among:names)
        let remove = names.map { hidden.contains(TokTab.key($0)) }
        guard remove.contains(true), remove.contains(false) else {
            state.restore()
            layouts.removeObject(forKey:control)
            return
        }
        if layouts.object(forKey:control) == nil { layouts.setObject(state,forKey:control) }
        let scroller = (obj(control,"scrollView") as? UIScrollView).flatMap { $0.isDescendant(of:control) ? $0:nil }
        let indicator = obj(control,"indicatorView") as? UIView
        let next = obj(control,"rightNavigationArrowView") as? UIView
        if state.slots.count != items.count || state.scroll !== scroller || state.line?.view !== indicator ||
            state.arrow?.view !== next || items.indices.contains(where:{ state.slots[$0].view !== items[$0] }) {
            state.restore()
            state.scroll = scroller
            state.slots = items.map(Slot.init)
            state.hits = items.map { item in
                guard let hit = obj(item,"hitView") as? UIView, hit !== item, hit.isDescendant(of:control),
                      !hit.isDescendant(of:item), !item.isDescendant(of:hit), !items.contains(hit) else { return nil }
                return Slot(hit)
            }
            if let indicator, indicator.isDescendant(of:control) { state.line = Slot(indicator) }
            if let next, next.isDescendant(of:control) { state.arrow = Slot(next) }
            state.offsetObserver = scroller?.observe(\.contentOffset,options:[]) { [weak state] _,_ in
                guard Thread.isMainThread else { return }
                MainActor.assumeIsolated { state?.schedule() }
            }
        }
        state.active = true
        state.arrange(control,items,remove:remove)
    }

    private func schedule() {
        guard active, !moving, !pending else { return }
        pending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pending = false
            if self.active, let control = self.control { Self.update(control) }
        }
    }

    private func arrange(_ control:UIView,_ items:[UIView],remove:[Bool]) {
        guard let window = control.window, !control.bounds.isEmpty else { return }
        let visible = items.indices.filter { !remove[$0] && !slots[$0].hiddenByHost && !items[$0].bounds.isEmpty }
        guard !visible.isEmpty else { restore(); return }
        for i in items.indices {
            slots[i].hide(remove[i])
            hits[i]?.hide(remove[i])
        }
        if visible.count > 1 {
            viewportSlot?.restore()
            viewportSlot = nil
        }
        let viewport = scroll ?? control
        var rect = viewport.convert(viewport.bounds,to:window).intersection(control.convert(control.bounds,to:window))
        let safe = window.bounds.inset(by:window.safeAreaInsets)
        rect = rect.intersection(CGRect(x:safe.minX,y:0,width:safe.width,height:window.bounds.height))
        guard rect.width > 0 else { return }

        // Use the actual widths, including localized text and content insets.
        // A right-to-left locale can mirror the native indices independently
        // of the order in which the controls were inserted.
        let mirrored = control.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let order = mirrored ? Array(visible.reversed()):visible
        let widths = items.map { max(44,$0.bounds.width) }
        let total = order.reduce(CGFloat.zero) { $0 + widths[$1] }
        let selected = number(control,"selectedIndex")?.intValue ??
            items.firstIndex(where:{ ($0 as? UIControl)?.isSelected == true || $0.accessibilityTraits.contains(.selected) })
        let fits = total <= rect.width + 0.5 || order.count == 1
        var start:CGFloat
        if fits {
            if let scroll, scroll.isScrollEnabled {
                scroll.isScrollEnabled = false
                disabledScroll = true
            }
            restoreWidth()
            arrow?.hide(true)
            let half = total / 2
            let center = total <= rect.width ? min(max(safe.midX,rect.minX+half),rect.maxX-half):rect.midX
            let shift = safe.midX-center
            start = center-half
            // Some compact headers position a narrow scroll viewport near
            // Search. Move that viewport as one unit if the centered title
            // would otherwise fall outside it. Never cover either corner.
            if abs(shift) > 0.1, order.count == 1 {
                for candidate in [viewport,control] {
                    guard let host = candidate.superview else { continue }
                    let frame = candidate.convert(candidate.bounds,to:window).offsetBy(dx:shift,dy:0)
                    let parentRect = host.convert(host.bounds,to:window)
                    guard frame.minX >= max(safe.minX+44,parentRect.minX),
                          frame.maxX <= min(safe.maxX-44,parentRect.maxX) else { continue }
                    if viewportSlot?.view !== candidate {
                        viewportSlot?.restore()
                        viewportSlot = Slot(candidate)
                    }
                    viewportSlot?.move(to:frame.midX,window:window)
                    start += shift
                    break
                }
            }
        } else {
            viewportSlot?.restore()
            viewportSlot = nil
            restoreScrolling()
            arrow?.hide(false)
            if let scroll {
                adjustOverflow(scroll,total:total,order:order,widths:widths,selected:selected)
                start = scroll.convert(.zero,to:window).x
            } else {
                start = rect.midX-total/2
            }
        }
        lastSelection = selected
        var x = start
        for i in order {
            let center = x + widths[i]/2
            let anchor = Self.titleCenter(items[i],window:window)
            let itemX = items[i].convert(items[i].bounds,to:window).midX
            // A badge or asymmetric first/last item inset can shift the
            // label inside its slot. Move the complete touch target with it.
            let correction = order.count == 1 ? itemX-anchor:0
            slots[i].move(to:center+correction,window:window)
            hits[i]?.move(to:center,window:window)
            x += widths[i]
        }
        let chosen = selected ?? (order.count == 1 ? order[0]:nil)
        if let chosen, order.contains(chosen) {
            line?.hide(false)
            line?.move(to:Self.titleCenter(items[chosen],window:window),window:window)
        } else if chosen != nil {
            line?.hide(true)
        }
    }

    private static func titleCenter(_ item:UIView,window:UIWindow) -> CGFloat {
        if let text = obj(item,"titleLabel") as? UILabel, text.isDescendant(of:item),
           !text.bounds.isEmpty, !text.isHidden, text.alpha > 0.1 {
            return text.convert(text.bounds,to:window).midX
        }
        return item.convert(item.bounds,to:window).midX
    }

    private func adjustOverflow(_ scroll:UIScrollView,total:CGFloat,order:[Int],widths:[CGFloat],selected:Int?) {
        guard !scroll.isDragging, !scroll.isDecelerating, !scroll.isTracking else { return }
        if appliedWidth == nil || abs(scroll.contentSize.width-(appliedWidth ?? 0)) > 0.5 {
            contentWidth = scroll.contentSize.width
            originalOffset = scroll.contentOffset.x
        }
        if abs(scroll.contentSize.width-total) > 0.5 { scroll.contentSize.width = total }
        appliedWidth = total
        let limit = max(0,total-scroll.bounds.width)
        var target = min(limit,max(0,scroll.contentOffset.x))
        if let selected, selected != lastSelection, let index = order.firstIndex(of:selected) {
            let left = order.prefix(index).reduce(CGFloat.zero) { $0 + widths[$1] }
            target = min(limit,max(0,left+widths[selected]/2-scroll.bounds.width/2))
        }
        if abs(scroll.contentOffset.x-target) > 0.5 { scroll.contentOffset.x = target }
    }

    private func restoreScrolling() {
        if disabledScroll { scroll?.isScrollEnabled = true; disabledScroll = false }
    }
    private func restoreWidth() {
        if let scroll, let appliedWidth, let contentWidth, abs(scroll.contentSize.width-appliedWidth) < 0.5 {
            scroll.contentSize.width = contentWidth
            if let originalOffset { scroll.contentOffset.x = originalOffset }
        }
        contentWidth = nil
        originalOffset = nil
        appliedWidth = nil
    }
    private func restore() {
        active = false
        offsetObserver?.invalidate()
        offsetObserver = nil
        for slot in slots { slot.restore() }
        for hit in hits { hit?.restore() }
        viewportSlot?.restore()
        viewportSlot = nil
        line?.restore()
        arrow?.restore()
        restoreWidth()
        restoreScrolling()
        lastSelection = nil
        slots.removeAll()
        hits.removeAll()
        line = nil
        arrow = nil
        scroll = nil
    }

    @MainActor
    private final class Slot {
        weak var view:UIView?
        private weak var parent:UIView?
        private var originalX:CGFloat = 0
        private var applied:CGFloat?
        private var suppressed = false
        init(_ view:UIView) { self.view = view }
        var hiddenByHost:Bool { view?.isHidden == true && !suppressed }
        func hide(_ hide:Bool) {
            guard let view else { return }
            if hide, !view.isHidden {
                view.isHidden = true
                suppressed = true
            } else if !hide, suppressed {
                view.isHidden = false
                suppressed = false
            }
        }
        func move(to x:CGFloat,window:UIWindow) {
            guard let view, let host = view.superview, view.window === window else { return }
            let next = host.convert(CGPoint(x:x,y:0),from:window).x
            guard next.isFinite, abs(view.center.x-next) > 0.1 else { return }
            if host !== parent || applied.map({ abs(view.center.x-$0) > 0.1 }) != false {
                originalX = view.center.x
                parent = host
            }
            view.center.x = next
            applied = next
        }
        func restore() {
            hide(false)
            if let view, let applied, parent === view.superview, abs(view.center.x-applied) < 0.1 {
                view.center.x = originalX
            }
            applied = nil
        }
    }
}
