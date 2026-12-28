import AVKit
import UIKit

@MainActor
enum Playback {
    static weak var current: NSObject?
    static weak var pipComponent: NSObject?
    // During a swipe two cards can briefly be displayed. Never let a callback
    // for the next card take over the current card's native progress policy.
    private static let progressByPost = NSMapTable<NSObject,NSObject>(
        keyOptions:[.weakMemory,.objectPointerPersonality],valueOptions:.weakMemory)
    static weak var progressManager: NSObject? {
        didSet {
            if let progressManager, let post = obj(progressManager,"model") {
                progressByPost.setObject(progressManager,forKey:post)
            } else if !Model.shared.config[.progress] { progressByPost.removeAllObjects() }
        }
    }
    static func retireProgress(_ manager: NSObject) {
        if let post = obj(manager,"model"), progressByPost.object(forKey:post) === manager {
            progressByPost.removeObject(forKey:post)
        }
        if progressManager === manager { progressManager = nil }
    }
    static func progress(for post: NSObject) -> NSObject? {
        if let manager = progressByPost.object(forKey:post), obj(manager,"model") === post { return manager }
        if let manager = progressManager, obj(manager,"model") === post { return manager }
        return nil
    }
    private static var original: Double?
    private static var applied: Double?
    private static var adjusting = false

    static func belongs(_ candidate: NSObject?,to post: NSObject,in root: UIView) -> Bool {
        guard let candidate, matches(candidate,"TTKMediaVideoPlayerController") || matches(candidate,"AWEVideoPlayerController") else { return false }
        let model = obj(candidate,"model")
        if let model, model !== post { return false }
        for field in ["playerView","view"] {
            guard let view = obj(candidate,field) as? UIView else { continue }
            if view === root || view.isDescendant(of:root) { return true }
            // Some cells keep the playback surface behind the interaction
            // root. Accept a sibling only with both ownership checks and the
            // same on-screen video area, never a preloaded adjacent surface.
            if model === post, let controller = root.presenter, obj(controller,"model") === post,
               obj(controller,"videoController") === candidate, view.window === root.window, view.displayed,
               view.convert(view.bounds,to:root).contains(CGPoint(x:root.bounds.midX,y:root.bounds.midY)) { return true }
        }
        return false
    }
    static func didPlay(_ player: NSObject) {
        guard !adjusting, Model.shared.config.wantsPlayer, let owner = Host.instance.post, let root = owner.viewIfLoaded, root.displayed,
              let post = obj(owner,"model"), !yes(post,"isLive"), !yes(post,"isAds"),
              obj(post,"photoAlbum") == nil, belongs(player,to:post,in:root) else { return }
        apply(player)
    }
    static func apply(_ player: NSObject) {
        let c = Model.shared.config
        if current !== player { restore(); current = player }
        if c.speed == 1 { resetRate(); return }
        guard let value = number(player,"playbackRate")?.doubleValue, value.isFinite,
              value > 0, abs(value-c.speed) > 0.0001 else { return }
        adjusting = true
        defer { adjusting = false }
        if JTPlaybackRate(player,c.speed) {
            if original == nil { original = value }
            applied = c.speed
        }
    }
    private static func resetRate() {
        defer { original = nil; applied = nil }
        guard let current, let original, let applied,
              let rate = number(current,"playbackRate")?.doubleValue, abs(rate-applied) < 0.0001 else { return }
        adjusting = true
        defer { adjusting = false }
        _ = JTPlaybackRate(current,original)
    }
    static func restore() { resetRate(); current = nil }
}

/// One lightweight timeline, connected only to the post's existing player.
/// Scrubbing previews a position locally and commits a single seek on release.
private final class ProgressSlider: UIControl, JTDecoration {
    private let thickness = CGFloat(Model.shared.config.progressWidth ?? 2)
    private let rail = UIView()
    private let fill = UIView()
    private let thumb = UIView()
    private let time = Badge()
    private let seekCapable: Bool
    private weak var native: NSObject?
    private weak var player: AVPlayer?
    private weak var playerItem: AVPlayerItem?
    private weak var post: NSObject?
    private weak var owner: NSObject?
    private var observer: Any?
    private var timer: Timer?
    private var duration: Double = 0
    private var position: Double = 0
    private var target: Double?
    private var startPoint: CGPoint = .zero

    init(player: AVPlayer?,native: NSObject?,owner: NSObject,post: NSObject,allowDrag: Bool) {
        seekCapable = allowDrag
        super.init(frame:.zero)
        self.player = player
        self.playerItem = player?.currentItem
        self.native = native
        self.owner = owner
        self.post = post
        isHidden = true
        isUserInteractionEnabled = allowDrag
        isAccessibilityElement = true
        accessibilityLabel = tr("Позиция видео","Video position")
        accessibilityTraits = allowDrag ? .adjustable:.staticText
        rail.backgroundColor = UIColor.white.withAlphaComponent(0.35)
        fill.backgroundColor = UIColor(Model.shared.config.tint)
        thumb.backgroundColor = .white
        thumb.isHidden = !allowDrag
        time.textColor = .white
        time.font = UIFont.monospacedDigitSystemFont(ofSize:13,weight:.semibold)
        time.backgroundColor = UIColor.black.withAlphaComponent(0.80)
        time.textAlignment = .center
        time.isHidden = true
        time.clipsToBounds = true
        time.layer.cornerRadius = 9
        for part in [rail,fill,thumb,time] {
            part.isUserInteractionEnabled = false
            addSubview(part)
        }
    }
    required init?(coder:NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        stop()
        guard window != nil else { return }
        let nc = NotificationCenter.default
        nc.addObserver(self,selector:#selector(observeTime),name:UIApplication.didBecomeActiveNotification,object:nil)
        nc.addObserver(self,selector:#selector(suspend),name:UIApplication.willResignActiveNotification,object:nil)
        observeTime()
    }

    @objc private func observeTime() {
        guard timer == nil, observer == nil, window != nil, UIApplication.shared.applicationState == .active else { return }
        if let player, let playerItem, player.currentItem === playerItem {
            observer = player.addPeriodicTimeObserver(forInterval:CMTime(value:1,timescale:4),queue:.main) { [weak self] value in
                guard let self, let item = self.playerItem, self.player?.currentItem === item else { return }
                self.display(value.seconds,duration:item.duration.seconds)
            }
            display(player.currentTime().seconds,duration:playerItem.duration.seconds)
        } else if native != nil || matches(owner,"AWEAwemeBaseViewController") {
            let clock = Timer(timeInterval:0.25,repeats:true) { [weak self] timer in
                guard let self, self.window != nil, self.owner != nil else { timer.invalidate(); return }
                self.tick()
            }
            clock.tolerance = 0.06
            timer = clock
            // Passive update work does not run while a scroll view is tracking.
            RunLoop.main.add(clock,forMode:.default)
            tick()
        }
    }
    @objc private func suspend() {
        if let observer { player?.removeTimeObserver(observer) }
        observer = nil
        timer?.invalidate()
        timer = nil
        target = nil
        time.isHidden = true
    }
    func stop() { suspend(); NotificationCenter.default.removeObserver(self) }
    deinit {
        if let observer { player?.removeTimeObserver(observer) }
        timer?.invalidate()
    }

    private func tick() {
        guard target == nil, let post, obj(owner,"model") === post else { return }
        if let model = obj(native,"model"), model !== post { isHidden = true; return }
        // AWEAwemeBaseViewController in 483034 also exposes playback time
        // when the protocol-typed videoController is a wrapper. durationS
        // provides seconds without guessing the units of the raw duration.
        guard let seconds = number(native,"currentPlaybackTime")?.doubleValue ??
                number(owner,"currentPlaybackTime")?.doubleValue else { isHidden = true; return }
        var length = number(native,"duration")?.doubleValue ?? 0
        if !length.isFinite || length <= 0 {
            length = number(obj(post,"video"),"durationS")?.doubleValue ?? 0
        }
        if abs(seconds-position) < 0.001 && duration == length && !yes(native,"isPlaying") {
            timer?.fireDate = Date(timeIntervalSinceNow:0.75)
        }
        display(seconds,duration:length)
    }
    private func canSeek(_ post: NSObject) -> Bool {
        guard seekCapable, yes(post,"progressBarDraggable"), native != nil || player != nil else { return false }
        guard let manager = Playback.progress(for:post) else { return true }
        return !yes(manager,"isNotAllowSeek") && number(manager,"allowsDraggableProgressbar")?.boolValue != false
    }
    private func display(_ seconds: Double,duration: Double) {
        guard target == nil, window != nil, UIApplication.shared.applicationState == .active else { return }
        guard let post, obj(owner,"model") === post,
              duration.isFinite, duration > 0, seconds.isFinite else { isHidden = true; return }
        if let manager = Playback.progress(for:post) {
            // TikTok can bring back its own timeline mid-playback. Leave its
            // gestures and visuals alone while it is actually on screen.
            let slider = (obj(manager,"progressSlider") as? UIView) ?? (obj(manager,"sliderView") as? UIView)
            if yes(manager,"isDragging") ||
                (slider?.window === window && (slider?.bounds.width ?? 0) > bounds.width*0.45 && slider?.displayed == true) {
                isHidden = true
                return
            }
        }
        let enabled = canSeek(post)
        if enabled != isUserInteractionEnabled {
            isUserInteractionEnabled = enabled
            thumb.isHidden = !enabled
            accessibilityTraits = enabled ? .adjustable:.staticText
        }
        if !isHidden && self.duration == duration && position == seconds { return }
        self.duration = duration
        position = min(max(seconds,0),duration)
        isHidden = false
        if UIAccessibility.isVoiceOverRunning { accessibilityValue = text(position) }
        setNeedsLayout()
    }
    private func text(_ seconds: Double) -> String {
        func stamp(_ value: Double) -> String {
            let n = Int(min(604800,max(0,value)))
            return n >= 3600 ? String(format:"%d:%02d:%02d",n/3600,n/60%60,n%60):String(format:"%d:%02d",n/60,n%60)
        }
        return stamp(seconds) + " / " + stamp(duration)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard duration > 0 else { return }
        let height = target == nil ? thickness:max(5,thickness)
        let x = bounds.width*CGFloat((target ?? position)/duration)
        rail.frame = CGRect(x:0,y:bounds.midY-height/2,width:bounds.width,height:height)
        fill.frame = CGRect(x:0,y:rail.frame.minY,width:x,height:height)
        rail.layer.cornerRadius = height/2
        fill.layer.cornerRadius = height/2
        let radius: CGFloat = target == nil ? 4.5:7
        thumb.frame = CGRect(x:x-radius,y:bounds.midY-radius,width:radius*2,height:radius*2)
        thumb.layer.cornerRadius = radius
        if let target {
            let caption = "  " + text(target) + "  "
            if time.text != caption {
                time.text = caption
                time.sizeToFit()
                time.frame.size.height = 31
            }
            time.center = CGPoint(x:min(max(time.bounds.midX,x),bounds.width-time.bounds.midX),y:-13)
        }
        time.isHidden = target == nil
    }
    override func point(inside p: CGPoint,with event: UIEvent?) -> Bool {
        guard isUserInteractionEnabled, duration > 0 else { return false }
        let nearThumb = abs(thumb.center.x-p.x) <= 22
        return abs(p.y-bounds.midY) <= (nearThumb ? 22:12) && p.x >= -6 && p.x <= bounds.width+6
    }
    override func beginTracking(_ touch: UITouch,with event: UIEvent?) -> Bool {
        guard duration > 0, let post, canSeek(post), obj(owner,"model") === post else { return false }
        startPoint = touch.location(in:self)
        preview(startPoint)
        return true
    }
    override func continueTracking(_ touch: UITouch,with event: UIEvent?) -> Bool {
        let p = touch.location(in:self)
        if abs(p.y-startPoint.y) > 42 && abs(p.x-startPoint.x) < 14 {
            cancelTracking(with:event)
            return false
        }
        preview(p)
        return true
    }
    private func preview(_ point: CGPoint) {
        target = duration*min(1,max(0,Double(point.x/max(1,bounds.width))))
        setNeedsLayout()
    }
    override func cancelTracking(with event: UIEvent?) {
        super.cancelTracking(with:event)
        target = nil
        setNeedsLayout()
    }
    override func endTracking(_ touch: UITouch?,with event: UIEvent?) {
        super.endTracking(touch,with:event)
        if let target { seek(to:target) }
        target = nil
        setNeedsLayout()
    }
    override func accessibilityIncrement() { seek(to:position+min(5,duration/10)) }
    override func accessibilityDecrement() { seek(to:position-min(5,duration/10)) }
    private func seek(to seconds: Double) {
        guard isUserInteractionEnabled, let post, obj(owner,"model") === post, duration > 0,
              canSeek(post), seconds.isFinite else { return }
        let target = min(duration,max(0,seconds))
        if let native {
            guard JTSeek(native,target) else { return }
        } else if let player, let playerItem, player.currentItem === playerItem {
            player.seek(to:CMTime(seconds:target,preferredTimescale:600))
        } else { return }
        position = target
        accessibilityValue = text(target)
        setNeedsLayout()
    }
}

@MainActor
private final class BackgroundWatch: NSObject {
    weak var player: NSObject?
    weak var root: UIView?
    weak var post: NSObject?
    private var wasPlaying = false

    @objc func leaving() {
        wasPlaying = false
        guard let player, let root, root.displayed, let post, obj(player,"model") === post,
              obj(Host.instance.post,"model") === post, yes(player,"isBackgroundPlayEnabled") else { return }
        wasPlaying = yes(player,"isPlaying")
    }
    @objc func background() {
        defer { wasPlaying = false }
        guard wasPlaying, let player, root?.window != nil, Model.shared.config[.background],
              let post, obj(player,"model") === post, obj(Host.instance.post,"model") === post,
              yes(player,"isBackgroundPlayEnabled") else { return }
        JTBackground(player)
    }
}

extension Effect {
    func attachPlayer(_ root: UIView,post: NSObject,attempt: Int = 0) {
        guard let owner, obj(owner,"model") === post, root.displayed, !yes(post,"isLive"), !yes(post,"isAds"),
              obj(post,"photoAlbum") == nil else { return }
        let c = Model.shared.config
        let native = [obj(owner,"videoController"),Playback.current].compactMap { $0 }
            .first { Playback.belongs($0,to:post,in:root) }
        let focus = c[.focusMode] && PostTools.focus
        let av = native == nil ? Visible.player(Visible.nodes(root,budget:390)):nil
        if native == nil && av == nil && attempt < 2 {
            later(attempt == 0 ? 0.3:0.65) { [weak root,weak post] state,_ in
                if let root, let post { state.attachPlayer(root,post:post,attempt:attempt+1) }
            }
            return
        }
        if let native {
            Playback.apply(native)
            rollback.append { [weak native] in if Playback.current === native { Playback.restore() } }
            if c[.background], matches(native,"TTKMediaVideoPlayerController") {
                let watch = BackgroundWatch()
                watch.player = native
                watch.root = root
                watch.post = post
                NotificationCenter.default.addObserver(watch,selector:#selector(BackgroundWatch.leaving),
                    name:UIApplication.willResignActiveNotification,object:nil)
                NotificationCenter.default.addObserver(watch,selector:#selector(BackgroundWatch.background),
                    name:UIApplication.didEnterBackgroundNotification,object:nil)
                rollback.append { NotificationCenter.default.removeObserver(watch) }
            }
        } else if let (_,player) = av, let item = player.currentItem {
            if c.speed != 1 { configureRate(Float(c.speed),player:player,item:item) }
            if c[.background], (Bundle.main.object(forInfoDictionaryKey:"UIBackgroundModes") as? [String])?.contains("audio") == true {
                let previous = player.audiovisualBackgroundPlaybackPolicy
                if previous == .automatic {
                    player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
                    rollback.append { [weak player] in
                        if player?.audiovisualBackgroundPlaybackPolicy == .continuesIfPossible {
                            player?.audiovisualBackgroundPlaybackPolicy = previous
                        }
                    }
                }
            }
        }
        guard !focus else { return }
        if c[.progress], native != nil || av != nil ||
            (matches(owner,"AWEAwemeBaseViewController") && (number(obj(post,"video"),"durationS")?.doubleValue ?? 0) > 0) {
            let avPlayer = native == nil ? av?.1:nil
            let canDrag = yes(post,"progressBarDraggable") && (matches(native,"TTKMediaVideoPlayerController") || avPlayer != nil)
            let bar = ProgressSlider(player:avPlayer,native:native,owner:owner,post:post,allowDrag:canDrag)
            var bottom = root.bounds.height-root.safeAreaInsets.bottom
            if let tabs = Host.instance.tabs, tabs.window === root.window, tabs.displayed {
                let frame = tabs.convert(tabs.bounds,to:root)
                if frame.width > root.bounds.width/2 && frame.minY > bottom-130 { bottom = min(bottom,frame.minY) }
            }
            bar.frame = CGRect(x:14,y:max(0,bottom-40),width:max(1,root.bounds.width-28),height:40)
            bar.autoresizingMask = [.flexibleWidth,.flexibleTopMargin]
            install(bar,in:root)
            rollback.append { [weak bar] in bar?.stop() }
        }
        if c[.pip], AVPictureInPictureController.isPictureInPictureSupported() {
            if let component = Playback.pipComponent, JTPictureInPicture(component,post,false) {
                systemPiP(component,in:root,post:post)
            } else if native == nil, let (surface,player) = av {
                avPiP(surface,player:player,in:root)
            } else {
                later(0.85) { [weak root,weak post] effect,owner in
                    guard let root, let post, obj(owner,"model") === post, root.displayed,
                          let component = Playback.pipComponent, JTPictureInPicture(component,post,false) else { return }
                    effect.systemPiP(component,in:root,post:post)
                }
            }
        }
    }
    private func configureRate(_ rate: Float,player: AVPlayer,item: AVPlayerItem) {
        let old = player.rate
        var fallback: Float = old > 0 ? old:1
        // defaultRate survives play/pause on iOS 16+. On iOS 15, observe
        // playback transitions rather than polling or starting a paused item.
        if #available(iOS 16.0,*) {
            let previous = player.defaultRate
            if old <= 0 { fallback = previous }
            player.defaultRate = rate
            rollback.append { [weak player] in
                if player?.defaultRate == rate { player?.defaultRate = previous }
            }
        } else {
            let version = revision
            let resume = player.observe(\.timeControlStatus,options:[.new]) { [weak self,weak item] player,_ in
                DispatchQueue.main.async { [weak self,weak player,weak item] in
                    guard let self, self.revision == version, self.owner != nil, let player, let item, player.currentItem === item,
                          player.timeControlStatus == .playing, player.rate > 0, player.rate != rate,
                          Float(Model.shared.config.speed) == rate else { return }
                    player.rate = rate
                }
            }
            rollback.append { resume.invalidate() }
        }
        if old > 0 { player.rate = rate }
        rollback.append { [weak player,weak item] in
            if let item, player?.currentItem === item, player?.rate == rate { player?.rate = fallback }
        }
    }
    private func pipButton(in root: UIView) -> Control {
        let button = Control(type:.custom)
        let c = Model.shared.config
        let left = c[.toolsOnLeft]
        let top = root.safeAreaInsets.top+55
        let limit = max(top,root.bounds.height - root.safeAreaInsets.bottom - 155)
        let offset = c.hasPostMenu ? CGFloat(c.toolPosition ?? 0)*(limit-top)+48:0
        button.frame = CGRect(x:left ? 10:max(0,root.bounds.width-54),y:top+offset,width:44,height:44)
        button.autoresizingMask = left ? .flexibleRightMargin:.flexibleLeftMargin
        button.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        button.layer.cornerRadius = 22
        button.tintColor = .white
        button.accessibilityLabel = tr("Картинка в картинке","Picture in Picture")
        button.setImage(UIImage(systemName:"pip.enter"),for:.normal)
        install(button,in:root)
        return button
    }
    private func systemPiP(_ component: NSObject,in root: UIView,post: NSObject) {
        let button = pipButton(in:root)
        button.addAction(UIAction { [weak component,weak post,weak button] _ in
            guard let post, let component, let button, button.displayed else { return }
            if !JTPictureInPicture(component,post,true) {
                Notice.show(tr("PiP недоступен для этого ролика","PiP isn’t available for this video"),in:button)
            }
        },for:.touchUpInside)
    }
    private func avPiP(_ surface: UIView,player: AVPlayer,in root: UIView) {
        guard let layer = ([surface.layer]+(surface.layer.sublayers ?? [])).compactMap({$0 as? AVPlayerLayer}).first(where:{$0.player === player}),
              let pip = AVPictureInPictureController(playerLayer:layer) else { return }
        let button = pipButton(in:root)
        let observer = pip.observe(\.isPictureInPicturePossible,options:[.initial,.new]) { [weak button] object,_ in
            DispatchQueue.main.async { button?.isHidden = !object.isPictureInPicturePossible }
        }
        button.addAction(UIAction { _ in
            if pip.isPictureInPictureActive { pip.stopPictureInPicture() }
            else if pip.isPictureInPicturePossible { pip.startPictureInPicture() }
        },for:.touchUpInside)
        rollback.append { observer.invalidate(); if pip.isPictureInPictureActive { pip.stopPictureInPicture() } }
    }
}
