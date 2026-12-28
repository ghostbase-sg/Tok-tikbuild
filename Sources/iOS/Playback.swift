import AVKit
import UIKit

@MainActor
enum Playback {
    static weak var current: NSObject?
    static weak var pipComponent: NSObject?
    private static var original: Double?
    private static var applied: Double?

    static func belongs(_ candidate: NSObject?,to post: NSObject,in root: UIView) -> Bool {
        guard let candidate, matches(candidate,"TTKMediaVideoPlayerController") || matches(candidate,"AWEVideoPlayerController") else { return false }
        if let model = obj(candidate,"model"), model !== post { return false }
        guard let view = (obj(candidate,"playerView") as? UIView) ?? (obj(candidate,"view") as? UIView) else { return false }
        return view === root || view.isDescendant(of:root)
    }
    static func didPlay(_ player: NSObject) {
        guard Model.shared.config.wantsPlayer, let owner = Host.instance.post, let root = owner.viewIfLoaded, root.window != nil,
              let post = obj(owner,"model"), !yes(post,"isLive"), belongs(player,to:post,in:root) else { return }
        apply(player)
    }
    static func apply(_ player: NSObject) {
        let c = Model.shared.config
        if current !== player { restore(); current = player }
        if c.speed == 1 { resetRate(); return }
        guard let value = number(player,"playbackRate")?.doubleValue, value.isFinite,
              value > 0, abs(value-c.speed) > 0.0001 else { return }
        if JTPlaybackRate(player,c.speed) {
            if original == nil { original = value }
            applied = c.speed
        }
    }
    private static func resetRate() {
        defer { original = nil; applied = nil }
        guard let current, let original, let applied,
              let rate = number(current,"playbackRate")?.doubleValue, abs(rate-applied) < 0.0001 else { return }
        _ = JTPlaybackRate(current,original)
    }
    static func restore() { resetRate(); current = nil }
}

private final class ProgressSlider: UISlider, JTDecoration {
    var thickness: CGFloat = 2
    private let time = Badge()
    weak var native: NSObject?
    weak var player: AVPlayer?
    weak var post: NSObject?
    weak var owner: NSObject?
    private var observer: Any?
    private var timer: Timer?
    private var currentDuration: Double = 0

    init(player: AVPlayer?,native: NSObject?,owner: NSObject,post: NSObject,allowDrag: Bool) {
        super.init(frame:.zero)
        self.player = player
        self.native = native
        self.owner = owner
        self.post = post
        isContinuous = false
        isUserInteractionEnabled = allowDrag
        accessibilityLabel = tr("Позиция видео","Video position")
        accessibilityTraits = allowDrag ? .adjustable:.staticText
        maximumTrackTintColor = UIColor.white.withAlphaComponent(0.35)
        minimumTrackTintColor = UIColor(Model.shared.config.accent.color)
        thickness = CGFloat(Model.shared.config.progressWidth ?? 2)
        let size: CGFloat = allowDrag ? 9:1
        let circle = UIGraphicsImageRenderer(size:CGSize(width:size,height:size)).image { ctx in
            if allowDrag {
                UIColor.white.setFill()
                ctx.cgContext.fillEllipse(in:CGRect(x:0,y:0,width:size,height:size))
            }
        }
        setThumbImage(circle,for:.normal)
        time.textColor = .white
        time.font = UIFont.monospacedDigitSystemFont(ofSize:13,weight:.semibold)
        time.backgroundColor = UIColor.black.withAlphaComponent(0.72)
        time.textAlignment = .center
        time.isHidden = true
        time.clipsToBounds = true
        time.layer.cornerRadius = 9
        addSubview(time)
        addTarget(self,action:#selector(seek),for:.valueChanged)
        addTarget(self,action:#selector(endScrub),for:[.touchUpInside,.touchUpOutside,.touchCancel])
        if let player {
            observer = player.addPeriodicTimeObserver(forInterval:CMTime(value:1,timescale:4),queue:.main) { [weak self] value in
                guard let self, let duration = self.player?.currentItem?.duration.seconds else { return }
                self.display(value.seconds,duration:duration)
            }
        } else {
            let clock = Timer(timeInterval:0.33,repeats:true) { [weak self] timer in
                guard let self else { timer.invalidate(); return }
                self.tick()
            }
            clock.tolerance = 0.08
            timer = clock
            RunLoop.main.add(clock,forMode:.default)
            tick()
        }
    }
    required init?(coder:NSCoder) { nil }
    override func trackRect(forBounds bounds: CGRect) -> CGRect {
        let height = isTracking ? max(5,thickness):thickness
        return CGRect(x:0,y:bounds.midY-height/2,width:bounds.width,height:height)
    }
    override func beginTracking(_ touch: UITouch,with event: UIEvent?) -> Bool {
        guard currentDuration > 0 else { return false }
        let started = super.beginTracking(touch,with:event)
        if started { showPosition() }
        return started
    }
    override func continueTracking(_ touch: UITouch,with event: UIEvent?) -> Bool {
        let keep = super.continueTracking(touch,with:event)
        showPosition()
        return keep
    }
    private func showPosition() {
        let label = stamp(Double(value)*currentDuration) + " / " + stamp(currentDuration)
        time.text = "  " + label + "  "
        time.sizeToFit()
        time.frame.size.height = 31
        time.center = CGPoint(x:min(max(time.bounds.midX,CGFloat(value)*bounds.width),bounds.width-time.bounds.midX),y:-13)
        time.isHidden = false
    }
    @objc private func endScrub() { time.isHidden = true }
    private func stamp(_ value: Double) -> String {
        let seconds = Int(min(604800,max(0,value)))
        return seconds >= 3600 ? String(format:"%d:%02d:%02d",seconds/3600,seconds/60%60,seconds%60):
            String(format:"%d:%02d",seconds/60,seconds%60)
    }
    private func tick() {
        guard window != nil, UIApplication.shared.applicationState == .active, !isTracking, !isHidden || currentDuration <= 0 else { return }
        guard let native, let position = number(native,"currentPlaybackTime")?.doubleValue,
              let duration = number(native,"duration")?.doubleValue else { return }
        display(position,duration:duration)
    }
    private func display(_ position: Double,duration: Double) {
        guard !isTracking, window != nil, UIApplication.shared.applicationState == .active,
              let post, obj(owner,"model") === post, duration.isFinite, duration > 0, position.isFinite else { return }
        currentDuration = duration
        value = Float(min(max(position/duration,0),1))
        if UIAccessibility.isVoiceOverRunning { accessibilityValue = stamp(position) + " / " + stamp(duration) }
    }
    @objc private func seek() {
        endScrub()
        guard let post, obj(owner,"model") === post, currentDuration > 0, yes(post,"progressBarDraggable") else { return }
        let target = Double(value) * currentDuration
        if let native, JTSeek(native,target) { return }
        player?.seek(to:CMTime(seconds:target,preferredTimescale:600))
    }
    func stop() {
        if let observer { player?.removeTimeObserver(observer) }
        observer = nil
        timer?.invalidate()
        timer = nil
    }
    deinit {
        if let observer { player?.removeTimeObserver(observer) }
        timer?.invalidate()
    }
}

@MainActor
private final class BackgroundWatch: NSObject {
    weak var player: NSObject?
    weak var root: UIView?
    @objc func background() {
        guard let player, root?.window != nil, yes(player,"isPlaying") else { return }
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
        let needsLayer = native == nil || (c[.pip] && !focus)
        let av = needsLayer ? Visible.player(Visible.nodes(root,budget:390)):nil
        if native == nil && av == nil {
            if attempt < 2 {
                later(attempt == 0 ? 0.3:0.65) { [weak root,weak post] state,_ in
                    if let root, let post { state.attachPlayer(root,post:post,attempt:attempt+1) }
                }
            }
            return
        }
        if let native {
            Playback.apply(native)
            rollback.append { [weak native] in if Playback.current === native { Playback.restore() } }
            if c[.background], yes(native,"isBackgroundPlayEnabled") {
                let watch = BackgroundWatch()
                watch.player = native
                watch.root = root
                NotificationCenter.default.addObserver(watch,selector:#selector(BackgroundWatch.background),
                    name:UIApplication.didEnterBackgroundNotification,object:nil)
                rollback.append { NotificationCenter.default.removeObserver(watch) }
            }
        } else if let (_,player) = av {
            let old = player.rate
            if old > 0 && c.speed != 1 {
                player.rate = Float(c.speed)
                rollback.append { [weak player] in if player?.rate == Float(c.speed) { player?.rate = old } }
            }
            if c[.background], (Bundle.main.object(forInfoDictionaryKey:"UIBackgroundModes") as? [String])?.contains("audio") == true {
                let previous = player.audiovisualBackgroundPlaybackPolicy
                player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
                rollback.append { [weak player] in player?.audiovisualBackgroundPlaybackPolicy = previous }
            }
        }
        guard !focus else { return }
        if c[.progress] {
            let avPlayer = native == nil ? av?.1:nil
            let canDrag = yes(post,"progressBarDraggable") && (matches(native,"TTKMediaVideoPlayerController") || avPlayer != nil)
            let bar = ProgressSlider(player:avPlayer,native:native,owner:owner,post:post,allowDrag:canDrag)
            bar.frame = CGRect(x:14,y:root.bounds.height-root.safeAreaInsets.bottom-38,
                               width:max(1,root.bounds.width-28),height:32)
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
