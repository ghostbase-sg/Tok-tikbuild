import AVKit
import UIKit
final class TimeBar: UISlider {
    private weak var player: AVPlayer?
    private var token: Any?
    init(_ player: AVPlayer) {
        super.init(frame:.zero)
        self.player = player
        addTarget(self,action:#selector(seek),for:.valueChanged)
        isContinuous = false
        accessibilityLabel = tr("Позиция видео","Video position")
        token = player.addPeriodicTimeObserver(forInterval:CMTime(value:1,timescale:3),queue:.main) { [weak self] time in
            guard let self, !self.isTracking, let duration = self.player?.currentItem?.duration.seconds,
                  duration.isFinite, duration > 0, time.seconds.isFinite else { return }
            self.value = Float(time.seconds/duration)
        }
    }
    required init?(coder:NSCoder) { nil }
    @objc private func seek() {
        guard let duration = player?.currentItem?.duration.seconds, duration.isFinite, duration > 0 else { return }
        player?.seek(to:CMTime(seconds:duration*Double(value),preferredTimescale:600))
    }
    func stop() { if let token { player?.removeTimeObserver(token) }; token = nil }
    deinit { if let token { player?.removeTimeObserver(token) } }
}

@MainActor
enum Playback {
    static weak var current: NSObject?
    static var original: Double?
    static func didPlay(_ player: NSObject) {
        let c = Model.shared.config
        guard c.speed != 1 || c[.progress] || c[.background] else { return }
        guard let post = Host.instance.post, let host = post.viewIfLoaded, host.window != nil,
              let area = obj(player,"view") as? UIView, area.isDescendant(of:host),
              !yes(obj(post,"model"),"isLive") else { return }
        if current !== player { restore(); current = player }
        if c.speed != 1, let value = number(player,"playbackRate")?.doubleValue, value > 0, value != c.speed {
            if original == nil { original = value }
            _ = JTPlaybackRate(player,c.speed)
        }
    }
    static func restore() {
        if let current, let original { _ = JTPlaybackRate(current,original) }
        original = nil
        current = nil
    }
}

@MainActor
private final class PlayerWatch: NSObject {
    weak var player: NSObject?
    weak var root: UIView?
    weak var bar: UIProgressView?
    @objc func tick(_ timer:Timer) {
        guard let player, let bar, root != nil else { timer.invalidate(); return }
        guard root?.displayed == true, UIApplication.shared.applicationState == .active,
              let current = number(player,"currentPlaybackTime")?.doubleValue,
              let duration = number(player,"duration")?.doubleValue, duration > 0,
              current.isFinite, duration.isFinite else { return }
        bar.progress = Float(current/duration)
    }
    @objc func background() {
        guard let player, root?.window != nil, yes(player,"isPlaying") else { return }
        JTBackground(player)
    }
}

extension Effect {
    func attachPlayer(_ root: UIView,post: NSObject) {
        let config = Model.shared.config
        guard !yes(post,"isLive") else { return }
        let nodes = Visible.nodes(root,budget:400)
        let native = Playback.current.flatMap { p -> NSObject? in
            guard let area = obj(p,"view") as? UIView, area.isDescendant(of:root) else { return nil }
            return p
        }
        let position = CGRect(x:15,y:root.bounds.height-root.safeAreaInsets.bottom-38,width:max(1,root.bounds.width-30),height:34)
        if let native {
            let watch = PlayerWatch()
            watch.player = native
            watch.root = root
            if config[.progress] {
                let progress = UIProgressView(progressViewStyle:.bar)
                progress.frame = CGRect(x:12,y:position.midY,width:position.width+6,height:3)
                progress.autoresizingMask = [.flexibleWidth,.flexibleTopMargin]
                progress.progressTintColor = UIColor(config.accent.color)
                progress.trackTintColor = .lightGray
                install(progress,in:root)
                watch.bar = progress
                let clock = Timer.scheduledTimer(timeInterval:0.33,target:watch,selector:#selector(PlayerWatch.tick(_:)),userInfo:nil,repeats:true)
                clock.tolerance = 0.06
                rollback.append { clock.invalidate() }
            }
            if config[.background], yes(native,"isBackgroundPlayEnabled") {
                NotificationCenter.default.addObserver(watch,selector:#selector(PlayerWatch.background),
                    name:UIApplication.didEnterBackgroundNotification,object:nil)
                rollback.append { NotificationCenter.default.removeObserver(watch) }
            }
            rollback.append { [weak native] in if Playback.current === native { Playback.restore() } }
        }
        guard let (surface,player) = Visible.player(nodes) else { return }
        if native == nil {
            if config[.progress] {
                let bar = TimeBar(player)
                bar.frame = position
                bar.autoresizingMask = [.flexibleWidth,.flexibleTopMargin]
                bar.tintColor = UIColor(config.accent.color)
                install(bar,in:root)
                rollback.append { [weak bar] in bar?.stop() }
            }
            if config.speed != 1, player.rate > 0 {
                let original = player.rate
                player.rate = Float(config.speed)
                rollback.append { [weak player] in if player?.rate == Float(config.speed) { player?.rate = original } }
            }
        }
        if config[.background], Bundle.main.object(forInfoDictionaryKey:"UIBackgroundModes") as? [String] != nil {
            let previous = player.audiovisualBackgroundPlaybackPolicy
            player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
            rollback.append { [weak player] in player?.audiovisualBackgroundPlaybackPolicy = previous }
        }
        if config[.pip], AVPictureInPictureController.isPictureInPictureSupported(),
           let layer = ([surface.layer]+(surface.layer.sublayers ?? [])).compactMap({$0 as? AVPlayerLayer}).first(where:{$0.player === player}),
           let pip = AVPictureInPictureController(playerLayer:layer) {
            let button = Control(type:.custom)
            button.frame = CGRect(x:root.bounds.width-48,y:root.safeAreaInsets.top+96,width:36,height:36)
            button.autoresizingMask = .flexibleLeftMargin
            button.backgroundColor = UIColor.black.withAlphaComponent(0.42)
            button.layer.cornerRadius = 18
            button.tintColor = .white
            button.accessibilityLabel = tr("Картинка в картинке","Picture in Picture")
            button.setImage(UIImage(systemName:"pip.enter"),for:.normal)
            let observer = pip.observe(\.isPictureInPicturePossible,options:[.initial,.new]) { [weak button] object,_ in
                DispatchQueue.main.async { button?.isHidden = !object.isPictureInPicturePossible }
            }
            button.addAction(UIAction { _ in
                if pip.isPictureInPictureActive { pip.stopPictureInPicture() }
                else if pip.isPictureInPicturePossible { pip.startPictureInPicture() }
            },for:.touchUpInside)
            install(button,in:root)
            rollback.append { observer.invalidate(); if pip.isPictureInPictureActive { pip.stopPictureInPicture() } }
        }
    }
}
