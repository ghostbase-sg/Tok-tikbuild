import UIKit
import SwiftUI

// A simultaneous, non-cancelling gesture on the app's normal window. No hooks on
// SDK delegates, URL delivery, text fields, security APIs or login controllers.
private final class AccessPress: UILongPressGestureRecognizer {
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}
private final class AccessWindow: UIWindow {}

@MainActor
final class LoginAccess: NSObject, UIGestureRecognizerDelegate {
    static let shared = LoginAccess()
    private var installed = false
    private var panel: AccessWindow?
    private weak var original: UIWindow?
    private weak var savingControl: UIControl?
    private let journal = LoginJournal.shared

    func install() {
        guard !installed else { return }
        installed = true
        let center = NotificationCenter.default
        for event in [UIWindow.didBecomeKeyNotification,UIApplication.didBecomeActiveNotification,
                      UIApplication.willResignActiveNotification,UIApplication.didEnterBackgroundNotification,
                      UIApplication.didReceiveMemoryWarningNotification] {
            center.addObserver(self,selector:#selector(changed(_:)),name:event,object:nil)
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows where window.isKeyWindow { attach(to:window) }
        }
        journal.restore()
    }
    @objc private func changed(_ note: Notification) {
        switch note.name {
        case UIWindow.didBecomeKeyNotification:
            if let window = note.object as? UIWindow { attach(to:window) }
        case UIApplication.didBecomeActiveNotification:
            Host.instance.start()
            if journal.snapshot.recording { journal.event(.active) }
        case UIApplication.willResignActiveNotification:
            if journal.snapshot.recording { journal.event(.inactive) }
        case UIApplication.didEnterBackgroundNotification:
            if journal.snapshot.recording { journal.event(.background) }
        case UIApplication.didReceiveMemoryWarningNotification:
            if journal.snapshot.recording { journal.event(.memoryWarning) }
        default: break
        }
    }
    private func attach(to window: UIWindow) {
        guard !(window is AccessWindow), window.windowLevel == .normal, window.windowScene != nil,
              window.gestureRecognizers?.contains(where: { $0 is AccessPress }) != true else { return }
        let press = AccessPress(target:self,action:#selector(show(_:)))
        press.minimumPressDuration = 1.5
        press.numberOfTouchesRequired = 2
        press.allowableMovement = 32
        press.cancelsTouchesInView = false
        press.delaysTouchesBegan = false
        press.delaysTouchesEnded = false
        press.delegate = self
        window.addGestureRecognizer(press)
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
    @objc private func show(_ press: UILongPressGestureRecognizer) {
        guard press.state == .began, let window = press.view as? UIWindow else { return }
        present(over:window)
    }
    func present(over window: UIWindow) {
        guard panel == nil, window.isKeyWindow, let scene = window.windowScene,
              scene.activationState == .foregroundActive, !(window is AccessWindow) else { return }
        original = window
        let overlay = AccessWindow(windowScene:scene)
        overlay.windowLevel = UIWindow.Level(rawValue:UIWindow.Level.normal.rawValue + 1)
        savingControl = front(window).flatMap { RememberLogin.find(in:$0,window:window) }
        let content = Installation(quick:true,canReturn:target(in:window) != nil,
                                   canSkipSaving:savingControl != nil)
        overlay.rootViewController = UIHostingController(rootView:NavigationView { content }.navigationViewStyle(.stack))
        panel = overlay
        overlay.makeKeyAndVisible()
    }
    func close() {
        guard let panel else { return }
        let restore = panel.isKeyWindow
        panel.isHidden = true
        if restore, let original, !original.isHidden { original.makeKey() }
        self.panel = nil
        original = nil
        savingControl = nil
    }
    func skipSaving() -> Bool {
        guard let window = original, let expected = savingControl, let top = front(window),
              RememberLogin.find(in:top,window:window) === expected else { return false }
        close()
        guard window.isKeyWindow, front(window) === top,
              RememberLogin.find(in:top,window:window) === expected else { return false }
        RememberLogin.deselect(expected)
        journal.event(.saveOptionTapped)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { [weak expected,weak window] in
            guard let expected, let window, expected.window === window, expected.displayed,
                  !RememberLogin.selected(expected) else { return }
            self.journal.event(.saveOptionOff)
        }
        return true
    }
    private func front(_ window: UIWindow) -> UIViewController? {
        var current = window.rootViewController
        for _ in 0..<24 {
            guard let vc = current,
                  let next = vc.presentedViewController ?? (vc as? UINavigationController)?.visibleViewController
                  ?? (vc as? UITabBarController)?.selectedViewController, next !== vc else { break }
            current = next
        }
        return current
    }
    // Only public UIKit navigation, and only between known sign-in screens on
    // the same stack. Never dismiss a provider, consent, verification or lock UI.
    private func target(in window: UIWindow) -> (UINavigationController,UIViewController)? {
        guard let top = front(window), let nav = top.navigationController,
              nav.topViewController === top, nav.visibleViewController === top,
              top.presentedViewController == nil, !top.isModalInPresentation,
              !nav.isModalInPresentation, nav.transitionCoordinator == nil,
              !top.isBeingDismissed, !top.isBeingPresented, !top.isMovingFromParent,
              let previous = nav.viewControllers.dropLast().last,
              Self.canReturn(from:NSStringFromClass(type(of:top)),to:NSStringFromClass(type(of:previous)))
        else { return nil }
        return (nav,previous)
    }
    static func canReturn(from: String,to: String) -> Bool {
        let eligible = ["TTKEmailOrUsernameLoginViewController","TMPhoneEmailLoginViewController",
                        "TMRegisteredEmailLoginViewController","AWENewSavedLastSSOLoginViewController",
                        "TTKHistoryLoginViewController","TTKAccountClickLoginViewController"]
        let choices = ["TTKSelectAccountLoginViewController","AWEI18NLoginViewController",
                       "TTKPadI18NLoginViewController"]
        return eligible.contains(from) && choices.contains(to)
    }
    func returnToChoice() -> Bool {
        guard let window = original, let (nav,previous) = target(in:window) else {
            journal.event(.returnUnavailable)
            return false
        }
        // Recheck after the user's confirmation. No synthetic submission or
        // new attempt. The host owns the selection and the next request.
        guard let popped = nav.popToViewController(previous,animated:true), popped.count == 1 else {
            journal.event(.returnUnavailable)
            return false
        }
        journal.event(.returnedToChoice)
        close()
        return true
    }

    // Only while the user is recording. Inspect a bounded set of visible view
    // types at most once per two seconds. No strings, images or field values.
    func sample() -> (LoginJournal.Signal,Bool)? {
        guard panel == nil, UIApplication.shared.applicationState == .active else { return nil }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.first(where:{ $0.activationState == .foregroundActive })?.windows
            .first(where:{ $0.isKeyWindow && $0.windowLevel == .normal }), let root = front(window)
        else { return nil }
        let phase: LoginJournal.Signal
        if root is UIAlertController { phase = .screenAlert }
        else if matches(root,"TTKEmailOrUsernameLoginViewController") ||
                 matches(root,"TMRegisteredEmailLoginViewController") { phase = .screenEmail }
        else if matches(root,"TTKSelectAccountLoginViewController") || matches(root,"AWENewSavedLastSSOLoginViewController")
                 || matches(root,"TTKHistoryLoginViewController") { phase = .screenAccountChoice }
        else if matches(root,"AWELoginBaseViewController") || matches(root,"AWEUserLoginBaseViewController")
                 || matches(root,"AWEI18NLoginViewController") || matches(root,"TTKAccountClickLoginViewController")
                 || matches(root,"TMPhoneEmailLoginViewController") {
            phase = .screenLogin
        } else { phase = .screenUnknown }
        var pending: [UIView] = [window]
        var budget = 120
        while budget > 0, let view = pending.popLast() {
            budget -= 1
            if view.isHidden || view.alpha < 0.02 || view is UITextField || view is UITextView { continue }
            if let wheel = view as? UIActivityIndicatorView, wheel.isAnimating && wheel.displayed { return (phase,true) }
            switch NSStringFromClass(type(of:view)) {
            case "AWEGlobalProgressLoadingView","AWEProgressLoadingView","AWEUILoadingView",
                 "TTKFeedWelcomeBackLoadingView","AWETextLoadingView","AWEUITextLoadingView":
                if view.displayed { return (phase,true) }
            default: break
            }
            if !(view is UILabel || view is UIImageView) { pending.append(contentsOf:view.subviews.suffix(24)) }
        }
        return (phase,false)
    }
    #if targetEnvironment(simulator)
    func attached(to window: UIWindow) -> Bool {
        window.gestureRecognizers?.filter { $0 is AccessPress }.count == 1
    }
    var hasPanel: Bool { panel != nil }
    #endif
}
