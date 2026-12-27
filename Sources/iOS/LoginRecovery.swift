import UIKit
import Network

// An elapsed UI wait is not a request error. Never cancel an unknown task,
// touch a provider session, or re-submit a form on behalf of the user.
@MainActor
final class LoginRecovery: NSObject {
    static let shared = LoginRecovery()
    private var timer: Timer?
    private var path: NWPathMonitor?
    private var until: TimeInterval = 0
    private var manual = false
    private weak var context: UIWindow?
    private weak var observed: UIView?
    private var page: LoginScene.Anchor?
    private var wait = SignInWait()
    private var banner: LoginNotice?
    private var last: TimeInterval?
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    var watching: Bool { timer != nil && now < until }
    func hideNotice() {
        banner?.removeFromSuperview()
        banner = nil
    }
    func reset() {
        hideNotice()
        observed = nil
        page = nil
        last = nil
        wait.reset()
    }
    func lostFocus(in window: UIWindow) {
        guard window === context || observed?.window === window || banner?.window === window else { return }
        suspend()
    }
    func suspend() {
        // A user-requested watch is scoped to its original window. Automatic
        // monitoring is re-evaluated only when a login screen is visible again.
        if manual { reset() } else { stop() }
    }
    func stopAutomaticWatch() {
        if timer != nil && !manual { stop() }
    }
    func stop() {
        reset()
        timer?.invalidate()
        timer = nil
        path?.cancel()
        path = nil
        context = nil
        manual = false
        LoginAccess.shared.observationChanged()
    }
    func watch(_ window: UIWindow, explicit: Bool) {
        guard !LoginJournal.shared.snapshot.recording, window.isKeyWindow,
              window.windowScene?.activationState == .foregroundActive else { return }
        if !explicit && timer != nil && context === window { return }
        stop()
        manual = explicit
        context = window
        until = now + 180
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { _ in }
        monitor.start(queue:DispatchQueue.global(qos:.utility))
        path = monitor
        let clock = Timer(timeInterval:2,target:self,selector:#selector(tick),userInfo:nil,repeats:true)
        clock.tolerance = 0.2
        timer = clock
        RunLoop.main.add(clock,forMode:.common)
        LoginAccess.shared.observationChanged()
        tick()
    }
    @objc private func tick() {
        guard now < until, let window = context, window.windowScene != nil,
              !LoginJournal.shared.snapshot.recording else { stop(); return }
        guard !LoginAccess.shared.covered, UIApplication.shared.applicationState == .active,
              window.isKeyWindow, window.windowScene?.activationState == .foregroundActive,
              let scene = LoginScene.read(window) else { reset(); return }
        guard manual || scene.known else { stop(); return }
        _ = observe(scene,offline:path?.currentPath.status == .unsatisfied)
    }

    // Recording already schedules a main-queue heartbeat. Share its observation
    // instead of running a second periodic hierarchy scan.
    func observe(_ scene: LoginScene, offline: Bool) -> Bool {
        let stamp = now
        guard scene.canObserveWait, let wheel = scene.wheel else { reset(); return false }
        let same = wheel === observed && page?.matches(scene) == true &&
            last.map { stamp >= $0 && stamp - $0 <= 5 } == true
        if !same {
            reset()
            page = LoginScene.Anchor(scene)
        }
        observed = wheel
        last = stamp
        if let result = wait.observe(now:stamp,sameIndicator:same,loading:true,offline:offline),
           !GoogleProfile.shared.hasNotice, let anchor = page {
            let access = LoginAccess.shared
            let window = scene.window
            let notice = LoginNotice(offline:result == .offline,known:scene.known,canReturn:false,
                action:{ [weak self,weak window,weak wheel] in
                    guard let self, let window, let wheel, self.page === anchor,
                          window.isKeyWindow, window.windowScene?.activationState == .foregroundActive,
                          let current = LoginScene.read(window), current.wheel === wheel,
                          !current.limited, anchor.matchesPresentation(current) else { self?.reset(); return }
                    self.reset()
                    access.present(over:window)
                }, dismiss:{ [weak self] in
                    self?.banner?.removeFromSuperview()
                    self?.banner = nil
                    LoginJournal.shared.event(.waitDismissed)
                })
            banner = notice
            notice.show(in:window)
            trackIndicator(wheel,notice:notice)
            LoginJournal.shared.event(result == .offline ? .waitOffline:.waitProlonged)
        }
        return same
    }

    // The host can replace a spinner with a short message on the same form.
    // While the card is visible check only the existing view, without doing
    // a hierarchy scan or waiting for the next two-second journal sample.
    private func trackIndicator(_ wheel: UIView,notice: LoginNotice) {
        DispatchQueue.main.asyncAfter(deadline:.now()+0.2) { [weak self,weak wheel,weak notice] in
            guard let self, let notice, self.banner === notice else { return }
            guard let wheel, let window = notice.window, window.isKeyWindow,
                  wheel === self.observed, wheel.window === window, wheel.displayed,
                  (wheel as? UIActivityIndicatorView)?.isAnimating != false else {
                self.hideNotice()
                return
            }
            self.trackIndicator(wheel,notice:notice)
        }
    }

    #if targetEnvironment(simulator)
    var visible: Bool { banner?.window != nil }
    #endif
}

@MainActor
final class LoginNotice: UIView, JTDecoration {
    required init?(coder: NSCoder) { nil }

    init(offline: Bool,known: Bool,canReturn: Bool,profile: GoogleProfile.Step? = nil,
         action: @escaping () -> Void,dismiss: @escaping () -> Void) {
        super.init(frame:.zero)
        backgroundColor = .secondarySystemGroupedBackground
        layer.cornerRadius = 18
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width:0,height:4)
        let title = UILabel()
        title.font = .preferredFont(forTextStyle:.headline)
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 0
        if let profile { title.text = profile.title }
        else if offline { title.text = tr("Нет подключения к сети","No network connection") }
        else if known { title.text = tr("Вход занимает больше 20 секунд","Sign-in is taking over 20 seconds") }
        else { title.text = tr("Загрузка длится больше 20 секунд","Loading for over 20 seconds") }
        let detail = UILabel()
        detail.font = .preferredFont(forTextStyle:.subheadline)
        detail.adjustsFontForContentSizeCategory = true
        detail.textColor = .secondaryLabel
        detail.numberOfLines = 0
        if let profile {
            detail.text = profile.detail + (canReturn ? tr(" При возврате можно потерять введённые данные.",
                                                           " Going back may discard unsaved input."):"")
        } else if offline {
            detail.text = tr("Проверьте Wi-Fi или сотовую связь. Дождитесь ответа перед новой попыткой.",
                             "Check Wi-Fi or cellular data. Wait for a response before trying again.")
        } else {
            detail.text = tr("Ответ ещё может прийти. Дождитесь результата перед новой попыткой.",
                             "A response may still arrive. Wait for the result before trying again.")
        }
        let back = UIButton(type:.system)
        back.setTitle(canReturn ? tr("К способам входа","Sign-in methods"):tr("Открыть меню","Open menu"),for:.normal)
        back.titleLabel?.font = .preferredFont(forTextStyle:.headline)
        back.tintColor = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(red:1,green:0.36,blue:0.51,alpha:1)
                : UIColor(red:0.81,green:0.05,blue:0.24,alpha:1)
        }
        back.addAction(UIAction { _ in action() },for:.touchUpInside)
        let leave = UIButton(type:.system)
        leave.setTitle(profile?.waiting == false ? tr("Понятно","Dismiss"):tr("Подождать","Keep waiting"),for:.normal)
        leave.tintColor = .secondaryLabel
        leave.titleLabel?.font = .preferredFont(forTextStyle:.body)
        leave.addAction(UIAction { _ in dismiss() },for:.touchUpInside)
        let buttons = UIStackView(arrangedSubviews:[leave,back])
        buttons.axis = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .vertical:.horizontal
        buttons.distribution = .fillProportionally
        buttons.spacing = 12
        for button in [leave,back] {
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.75
            button.heightAnchor.constraint(greaterThanOrEqualToConstant:44).isActive = true
        }
        let stack = UIStackView(arrangedSubviews:[title,detail,buttons])
        stack.axis = .vertical
        stack.spacing = 6
        addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo:topAnchor,constant:16),
            stack.bottomAnchor.constraint(equalTo:bottomAnchor,constant:-6),
            stack.leadingAnchor.constraint(equalTo:leadingAnchor,constant:16),
            stack.trailingAnchor.constraint(equalTo:trailingAnchor,constant:-16)
        ])
    }
    func show(in window: UIWindow) {
        translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(self)
        let safe = window.safeAreaLayoutGuide
        let width = widthAnchor.constraint(equalTo:safe.widthAnchor,constant:-32)
        width.priority = .defaultHigh
        NSLayoutConstraint.activate([
            centerXAnchor.constraint(equalTo:safe.centerXAnchor),width,
            widthAnchor.constraint(lessThanOrEqualToConstant:460),
            widthAnchor.constraint(lessThanOrEqualTo:safe.widthAnchor,constant:-24),
            topAnchor.constraint(equalTo:safe.topAnchor,constant:12)
        ])
        if !UIAccessibility.isReduceMotionEnabled {
            alpha = 0
            UIView.animate(withDuration:0.2) { self.alpha = 1 }
        }
        UIAccessibility.post(notification:.layoutChanged,argument:self)
    }
}
