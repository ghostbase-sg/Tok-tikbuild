import UIKit

// Keep the last unobstructed player geometry for the centered post. The panel
// and the playing surface have independent lifecycles in the feed and detail.
@MainActor
final class CommentLayout {
    private static let players = NSMapTable<NSObject,NSObject>(
        keyOptions:[.weakMemory,.objectPointerPersonality],valueOptions:.weakMemory)
    private static var current: CommentLayout?
    private weak var owner: UIViewController?
    private weak var model: NSObject?
    private weak var area: UIView?
    private weak var window: UIWindow?
    private weak var player: NSObject?
    private weak var panel: UIViewController?
    private let windowSize: CGSize
    private let areaSize: CGSize
    private var planes: [Plane] = []
    private var open = false
    private var queued = false
    private var revision = 0

    private init(_ owner: UIViewController,_ model:NSObject,_ area:UIView,_ window:UIWindow) {
        self.owner = owner
        self.model = model
        self.area = area
        self.window = window
        windowSize = window.bounds.size
        areaSize = area.bounds.size
    }

    static func reset() {
        current?.finish()
        current = nil
        players.removeAllObjects()
    }

    static func retire(_ item:NSObject) {
        guard let state = current, item === state.owner || item === state.panel else { return }
        state.finish()
        if item === state.owner { current = nil }
    }

    static func prepare(_ item:NSObject) {
        guard Model.shared.config[.noShift], let owner = item as? UIViewController, Host.instance.post === owner else { return }
        if let state = current, !state.belongsToCurrentPost {
            state.finish()
            current = nil
        }
        guard let root = owner.viewIfLoaded, let win = root.window, Host.instance.centered(root),
              win.bounds.width < win.bounds.height, !yes(obj(owner,"interactionContext"),"isLandScape"),
              let post = obj(owner,"model"), !yes(post,"isLive"), obj(post,"photoAlbum") == nil else { return }
        let state = current ?? CommentLayout(owner,post,root,win)
        current = state
        if let source = players.object(forKey:post) { state.player = source }
        else if let source = obj(obj(owner,"interactionContext"),"player"),
                matches(source,"TTKFeedInteractionPlayerContainerElement"), sourceModel(source) === post {
            state.player = source
        }
        // Never replace an unobstructed snapshot with a late, already
        // compacted layout from a player-ready or keyboard callback.
        if state.open { state.collect(replace:false); state.apply(); return }
        if !yes(owner,"isCommentListShowing"), !yes(state.player,"isCommentPanelShowing") {
            state.collect(replace:true)
        }
    }

    static func receive(_ item:NSObject,_ role:String) {
        guard Model.shared.config[.noShift] else { reset(); return }
        if role == "commentPlayerEnd" {
            if let post = sourceModel(item), players.object(forKey:post) === item { players.removeObject(forKey:post) }
            if item === current?.player { current?.finish(); current = nil }
            return
        }
        if role == "commentPlayer" || role == "commentPanelState" || role == "commentTransform" {
            guard let post = sourceModel(item) else { return }
            players.setObject(item,forKey:post)
            guard let owner = Host.instance.post, obj(owner,"model") === post else { return }
            if role == "commentPlayer" || current?.belongsToCurrentPost != true { prepare(owner) }
            guard let state = current, state.model === post else { return }
            state.player = item
            let showing = yes(item,"isCommentPanelShowing")
            if showing {
                state.begin(nil)
            } else if role == "commentPanelState", state.panel?.viewIfLoaded?.displayed != true {
                state.finish()
            } else if state.open {
                state.apply()
            }
            return
        }
        guard let sheet = item as? UIViewController, let owner = Host.instance.post else { return }
        if role == "commentLayout" {
            guard let state = current, state.open, state.panel === sheet else { return }
            state.apply()
            return
        }
        if current?.belongsToCurrentPost != true { prepare(owner) }
        guard let state = current, state.matchesPanel(sheet) else { return }
        state.begin(sheet)
    }

    private static func sourceModel(_ item:NSObject) -> NSObject? {
        obj(obj(item,"purePlayerController"),"model") ?? obj(item,"model")
    }

    private var belongsToCurrentPost: Bool {
        guard let owner, let model, let area, let window, owner === Host.instance.post,
              owner.viewIfLoaded === area, obj(owner,"model") === model, area.window === window,
              window.bounds.size == windowSize, open || area.bounds.size == areaSize,
              !yes(obj(owner,"interactionContext"),"isLandScape") else { return false }
        return true
    }

    private func matchesPanel(_ sheet:UIViewController) -> Bool {
        // A cancelled drag can set isBeingDismissed during the interactive
        // transition. The disappearance/retire event owns final cleanup.
        guard let model, sheet === panel || !sheet.isBeingDismissed else { return false }
        if let host = sheet.viewIfLoaded?.window, host.windowScene !== window?.windowScene { return false }
        if let post = obj(sheet,"model") {
            if post === model { return true }
            if let identifier = string(model,"itemID"), identifier != "0",
               string(post,"itemID") == identifier { return true }
            return false
        }
        return yes(owner,"isCommentListShowing") || yes(player,"isCommentPanelShowing")
    }

    private func collect(replace:Bool) {
        guard let owner, let area, let model, let window else { return }
        let outer = obj(owner,"videoController")
        let nested = obj(player,"purePlayerController") ?? obj(outer,"purePlayerController")
        var candidates:[UIView] = []
        func add(_ candidate:NSObject?) {
            guard let view = candidate as? UIView, view !== area, view !== window,
                  view.window === window, !view.bounds.isEmpty, !view.isHidden,
                  !(view is UIScrollView), !(view is UIControl),
                  !area.isDescendant(of:view), !candidates.contains(where:{ $0 === view }) else { return }
            // Some cards put the player alongside the interaction root.
            if !view.isDescendant(of:area) {
                let viewport = view.convert(view.bounds,to:area)
                guard viewport.intersects(area.bounds), viewport.width >= area.bounds.width * 0.45 else { return }
            }
            candidates.append(view)
        }
        var sources:[NSObject] = []
        for source in [player,outer,nested].compactMap({$0}) where !sources.contains(where:{ $0 === source }) {
            sources.append(source)
            if let assigned = obj(source,"model"), assigned !== model,
               obj(obj(source,"purePlayerController"),"model") !== model { continue }
            for name in ["playerContainerView","currentPurePlayerControllerContainerView","view","playerView"] {
                add(obj(source,name))
            }
        }
        // Include intermediary wrappers only on the media branch. Do not
        // freeze the root, a cell, the comments sheet or a common ancestor.
        for view in candidates {
            var parent = view.superview
            while let wrapper = parent, wrapper !== area, wrapper.isDescendant(of:area),
                  !(wrapper is UIScrollView), !(wrapper is UITableViewCell), !(wrapper is UICollectionViewCell) {
                if wrapper.subviews.count == 1 { add(wrapper) }
                else if !candidates.contains(where:{ $0 === wrapper }) { break }
                parent = wrapper.superview
            }
        }
        if replace { planes.removeAll() }
        for view in candidates where !planes.contains(where:{ $0.view === view }) {
            let plane = Plane(view)
            planes.append(plane)
        }
        for plane in planes {
            guard let view = plane.view else { continue }
            // Only the outer plane compensates for movement of a shared
            // container. Descendants use the frozen parent's local coordinates.
            plane.outer = !planes.contains { other in
                guard other !== plane, let container = other.view else { return false }
                return view.isDescendant(of:container)
            }
            if open { plane.watch(self) }
        }
    }

    private func begin(_ sheet:UIViewController?) {
        guard belongsToCurrentPost else { finish(); return }
        if let sheet { panel = sheet }
        if !open {
            collect(replace:false)
            open = true
            for plane in planes { plane.watch(self) }
            // Bound the retries to the first animation. Later interactive
            // drags and keyboard changes arrive through the layout observers.
            let version = revision
            for delay in [0.04,0.36,0.85] {
                DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak self] in
                    guard let self, self.open, self.revision == version else { return }
                    if delay == 0.85, self.panel?.viewIfLoaded?.displayed != true,
                       !yes(self.owner,"isCommentListShowing"), !yes(self.player,"isCommentPanelShowing") {
                        self.finish()
                        return
                    }
                    self.collect(replace:false)
                    self.apply()
                }
            }
        }
        apply()
    }

    private func enqueue() {
        guard open, !queued else { return }
        queued = true
        let version = revision
        DispatchQueue.main.async { [weak self] in
            guard let self, self.revision == version else { return }
            self.queued = false
            self.apply()
        }
    }

    private func apply() {
        guard open else { return }
        guard belongsToCurrentPost, Model.shared.config[.noShift], let area, Host.instance.centered(area),
              panel.map(matchesPanel) != false, !yes(player,"isTranscriptPanelShowing"),
              !yes(player,"isVisulSearchPanelShowing") else { finish(); return }
        for plane in planes { plane.apply(window:window,sheet:panel?.viewIfLoaded) }
    }

    private func finish() {
        revision &+= 1
        queued = false
        open = false
        panel = nil
        for plane in planes { plane.release() }
    }

    // Keep the player's *presentation* steady while TikTok continues to own
    // model frames, pan progress and animation completions. A finished,
    // constant animation preserves the last frame without a display link.
    @MainActor
    private final class Plane {
        weak var view: UIView?
        weak var parent: UIView?
        let bounds: CGRect
        let position: CGPoint
        let transform: CATransform3D
        private let basis:CGAffineTransform?
        var outer = false
        private var watchedParent = false
        private var watching:[NSKeyValueObservation] = []
        private var held:[String:NSValue] = [:]
        private var dirty = true
        init(_ view:UIView) {
            self.view = view
            parent = view.superview
            bounds = view.layer.bounds
            position = view.layer.position
            transform = view.layer.transform
            basis = Self.coordinates(view.superview)
        }
        private static func coordinates(_ parent:UIView?) -> CGAffineTransform? {
            guard let parent, let window = parent.window else { return nil }
            let origin = parent.convert(CGPoint.zero,to:window)
            let x = parent.convert(CGPoint(x:100,y:0),to:window)
            let y = parent.convert(CGPoint(x:0,y:100),to:window)
            guard abs(x.y-origin.y) < 0.1, abs(y.x-origin.x) < 0.1,
                  x.x > origin.x+1, y.y > origin.y+1 else { return nil }
            return CGAffineTransform(a:(x.x-origin.x)/100,b:0,c:0,d:(y.y-origin.y)/100,tx:origin.x,ty:origin.y)
        }
        func watch(_ layout:CommentLayout) {
            guard let layer = view?.layer, watching.isEmpty || watchedParent != outer else { return }
            for observation in watching { observation.invalidate() }
            watchedParent = outer
            func observe<T>(_ layer:CALayer,_ key:KeyPath<CALayer,T>) -> NSKeyValueObservation {
                layer.observe(key,options:[]) { [weak layout,weak self] _,_ in
                    guard Thread.isMainThread else { return }
                    MainActor.assumeIsolated {
                        self?.dirty = true
                        layout?.enqueue()
                    }
                }
            }
            func watchGeometry(_ layer:CALayer) -> [NSKeyValueObservation] {
                [observe(layer,\.position),observe(layer,\.bounds),observe(layer,\.transform)]
            }
            watching = watchGeometry(layer)
            if outer, let parent { watching += watchGeometry(parent.layer) }
        }

        func apply(window:UIWindow?,sheet:UIView?) {
            guard let view, let parent, view.superview === parent, view.window === window,
                  sheet?.isDescendant(of:view) != true, view !== sheet,
                  !view.bounds.isEmpty, CATransform3DIsAffine(view.layer.transform), CATransform3DIsAffine(transform)
            else { release(); return }
            let layer = view.layer
            let t = CATransform3DGetAffineTransform(layer.transform)
            let start = CATransform3DGetAffineTransform(transform)
            guard abs(t.b-start.b) < 0.001, abs(t.c-start.c) < 0.001,
                  t.a > 0, t.d > 0, t.a <= start.a+0.01, t.d <= start.d+0.01,
                  !(view.gestureRecognizers ?? []).contains(where:{
                    ($0 is UIPinchGestureRecognizer || $0 is UIRotationGestureRecognizer)
                        && ($0.state == .began || $0.state == .changed)
                  }) else { clear(); return }
            var anchor = position
            var target = transform
            if outer, let basis {
                guard let now = Self.coordinates(parent) else { clear(); return }
                if now != basis {
                    let delta = basis.concatenating(now.inverted())
                    guard (0.95...5).contains(delta.a), (0.95...5).contains(delta.d) else { clear(); return }
                    anchor = position.applying(delta)
                    let correction = CGAffineTransform(scaleX:delta.a,y:delta.d)
                    target = CATransform3DMakeAffineTransform(start.concatenating(correction))
                }
            }
            hold(layer,"bounds",NSValue(cgRect:bounds),if:layer.bounds != bounds)
            hold(layer,"position",NSValue(cgPoint:anchor),if:layer.position != anchor)
            hold(layer,"transform",NSValue(caTransform3D:target),if:!CATransform3DEqualToTransform(layer.transform,target))
            dirty = false
        }

        private func hold(_ layer:CALayer,_ property:String,_ value:NSValue,if changed:Bool) {
            let key = "JerkTok.comment." + property
            guard changed || held[key] != nil, dirty || held[key] != value || layer.animation(forKey:key) == nil else { return }
            let fixed = CABasicAnimation(keyPath:property)
            fixed.fromValue = value
            fixed.toValue = value
            fixed.duration = 0.001
            fixed.fillMode = .both
            fixed.isRemovedOnCompletion = false
            layer.add(fixed,forKey:key)
            held[key] = value
        }

        private func clear() {
            for key in held.keys { view?.layer.removeAnimation(forKey:key) }
            held.removeAll()
            dirty = true
        }

        func release() {
            for observation in watching { observation.invalidate() }
            watching.removeAll()
            clear()
        }
    }
}
