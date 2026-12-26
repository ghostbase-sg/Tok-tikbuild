import AVKit
import SwiftUI

struct SpeedControl: View {
    @ObservedObject var model = Model.shared
    var body: some View {
        VStack {
            HStack {
                Text(tr("Скорость","Speed"))
                Spacer()
                Button { model.config.speed = 1 } label: { Text(String(format:"%.2f×",model.config.speed == 1 ? 1.0:model.config.speed)) }
            }
            Slider(value:$model.config.speed,in:0.25...3,step:0.25) { Text(tr("Скорость","Speed")) }
        }
    }
}

struct PlayerSettings: View {
    @ObservedObject var model = Model.shared
    var body: some View {
        Form {
            Section {
                SpeedControl()
                Switches([.remember,.progress,.stopStories])
            } footer: {
                Text(tr("Скорость и шкала времени работают в JerkTok и с доступными AVPlayer в ленте. Пауза между историями доступна только в системной очереди AVQueuePlayer.",
                        "Speed and the seek bar apply to JerkTok and accessible feed AVPlayers. Pausing between stories requires a native AVQueuePlayer queue."))
            }
            Section {
                Switches([.background])
                NavigationLink { MediaView().navigationTitle(Panel.media.title) } label: {
                    Label(Panel.media.title,systemImage:"play.rectangle")
                }
            } footer: {
                Text(tr("Фоновый звук и системная кнопка «Картинка в картинке» доступны в плеере JerkTok, если их поддерживают приложение и устройство.",
                        "Background audio and the system Picture in Picture button are available in the JerkTok player when supported by the host and device."))
            }
        }
    }
}

@MainActor
final class RateControl {
    private weak var player: AVPlayer?
    private var initial: Float = 1
    private var setRate: Float = 1
    private var observation: NSKeyValueObservation?
    func apply(_ value: Double, to target: AVPlayer) {
        let rate = Float(value)
        if target === player, rate == setRate { return }
        restore()
        guard rate != 1 else { return }
        player = target
        setRate = rate
        if #available(iOS 16,*) {
            initial = target.defaultRate
            target.defaultRate = rate
        } else {
            observation = target.observe(\.rate,options:.new) { [weak self] observed,change in
                guard change.newValue == 1 else { return }
                DispatchQueue.main.async {
                    guard let self, self.player === observed, observed.rate == 1, self.setRate != 1 else { return }
                    observed.rate = self.setRate
                }
            }
        }
        if target.rate > 0 { target.rate = rate }
    }
    func restore() {
        observation?.invalidate()
        observation = nil
        guard let player else { return }
        if #available(iOS 16,*), player.defaultRate == setRate { player.defaultRate = initial }
        if player.rate == setRate { player.rate = initial }
        self.player = nil
    }
}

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

struct PlayerProgress: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> TimeBar { TimeBar(player) }
    func updateUIView(_ bar: TimeBar,context: Context) {}
    static func dismantleUIView(_ bar: TimeBar,coordinator: ()) { bar.stop() }
}

struct NativePlayer: UIViewControllerRepresentable {
    let player: AVPlayer
    let speed: Double
    let background: Bool
    @MainActor
    final class Coordinator {
        let rate = RateControl()
        var saved: (AVAudioSession.Category,AVAudioSession.Mode,AVAudioSession.CategoryOptions)?
        func audio(_ on: Bool) {
            let session = AVAudioSession.sharedInstance()
            if on && saved == nil {
                let old = (session.category,session.mode,session.categoryOptions)
                do {
                    try session.setCategory(.playback,mode:.moviePlayback)
                    saved = old
                    try session.setActive(true)
                } catch { audio(false) }
            } else if !on, let old = saved {
                if session.category == .playback && session.mode == .moviePlayback {
                    try? session.setCategory(old.0,mode:old.1,options:old.2)
                }
                saved = nil
            }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = false
        return controller
    }
    func updateUIViewController(_ controller: AVPlayerViewController,context: Context) {
        context.coordinator.rate.apply(speed,to:player)
        player.audiovisualBackgroundPlaybackPolicy = background ? .continuesIfPossible:.automatic
        context.coordinator.audio(background)
    }
    static func dismantleUIViewController(_ vc: AVPlayerViewController,coordinator: Coordinator) {
        coordinator.rate.restore()
        vc.player?.pause()
        coordinator.audio(false)
        vc.player = nil
    }
}

struct LibraryPlayer: View {
    let player: AVPlayer
    @ObservedObject var model = Model.shared
    var body: some View {
        NativePlayer(player:player,speed:model.config.speed,background:model.config[.background])
            .frame(height:270).clipShape(RoundedRectangle(cornerRadius:12))
        if model.config[.progress] { PlayerProgress(player:player).frame(height:36) }
        SpeedControl()
    }
}
