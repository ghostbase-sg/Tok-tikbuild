import UIKit
import SwiftUI

// A simultaneous, non-cancelling gesture on the app's normal window. No hooks on
// SDK delegates, URL delivery, text fields, security APIs or login controllers.
private final class AccessPress: UILongPressGestureRecognizer {
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}
// AppAuth uses the presenting controller's window as its presentation anchor.
// Our panel must never compete for the scene's key window, even while closing.
private final class AccessWindow: UIWindow {
    override var canBecomeKey: Bool { false }
}

@MainActor
final class LoginAccess: NSObject, UIGestureRecognizerDelegate {
    static let shared = LoginAccess()
    private var installed = false
    private var panel: AccessWindow?
    private var panelAnchor: LoginScene.Anchor?
    private weak var original: UIWindow?
    private weak var savingControl: UIControl?
    private let journal = LoginJournal.shared
    var covered: Bool { panel != nil }
    private var autoCheck: DispatchWorkItem?
    private var automatic = false
    private var monitoring = false
    private var trackingFocus = false

    // Keep an idle installation out of text entry and provider notifications.
    // A manually opened panel only needs to know when to yield focus.
    func observationChanged() {
        guard installed else { return }
        let observe = automatic || journal.snapshot.recording || LoginRecovery.shared.watching
        if monitoring != observe {
            monitoring = observe
            GoogleProfile.shared.setMonitoring(observe)
        }
        let needsFocus = observe || panel != nil
        if trackingFocus != needsFocus {
            trackingFocus = needsFocus
            observeEvents([UITextField.textDidBeginEditingNotification,UITextView.textDidBeginEditingNotification],
                          enabled:needsFocus)
        }
        if !automatic || panel != nil || journal.snapshot.recording {
            autoCheck?.cancel()
            autoCheck = nil
        }
    }

    private func observeEvents(_ events: [Notification.Name], enabled: Bool) {
        let center = NotificationCenter.default
        for event in events {
            if enabled { center.addObserver(self,selector:#selector(changed(_:)),name:event,object:nil) }
            else { center.removeObserver(self,name:event,object:nil) }
        }
    }
    private func applyPreference() {
        let enabled = Model.shared.config[.monitorLogin]
        guard automatic != enabled else { return }
        automatic = enabled
        observeEvents([UITextField.textDidEndEditingNotification,UITextView.textDidEndEditingNotification,
                       UIResponder.keyboardDidHideNotification],enabled:enabled)
        if !enabled { LoginRecovery.shared.stopAutomaticWatch() }
        observationChanged()
        if enabled { detectLogin() }
    }
    private func detectLogin(remaining: Int = 3) {
        guard automatic, panel == nil, !journal.snapshot.recording else { return }
        autoCheck?.cancel()
        let check = DispatchWorkItem { [weak self] in
            guard let self, self.automatic, !self.journal.snapshot.recording,
                  let window = self.currentWindow() else { return }
            // A key window can become active before UIKit finishes returning
            // from web authentication. Never assume that activation means the
            // old sheet is gone. Bound retries to an unfinished presentation.
            guard let front = LoginScene.foreground(in:window) else { return }
            if front.transitionCoordinator != nil || front.isBeingDismissed || front.isBeingPresented ||
               front.viewIfLoaded?.window !== window {
                if remaining > 0 { self.detectLogin(remaining:remaining-1) }
                return
            }
            guard let scene = LoginScene.read(window), scene.known, scene.canObserveWait else { return }
            LoginRecovery.shared.watch(window,explicit:false)
        }
        autoCheck = check
        DispatchQueue.main.asyncAfter(deadline:.now()+0.45,execute:check)
    }

    func install() {
        guard !installed else { return }
        installed = true
        observeEvents([UIWindow.didBecomeKeyNotification,UIWindow.didResignKeyNotification,
                       UIWindow.didBecomeHiddenNotification,UIScene.willDeactivateNotification,
                       UIScene.didDisconnectNotification,UIApplication.didBecomeActiveNotification,
                       UIApplication.willResignActiveNotification,UIApplication.didEnterBackgroundNotification,
                       UIApplication.didReceiveMemoryWarningNotification,.jtChanged],enabled:true)
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows where window.isKeyWindow { attach(to:window) }
        }
        journal.restore()
        applyPreference()
        observationChanged()
    }
    @objc private func changed(_ note: Notification) {
        switch note.name {
        case .jtChanged: applyPreference()
        case UIWindow.didBecomeKeyNotification:
            if let window = note.object as? UIWindow, window.windowLevel == .normal {
                attach(to:window)
                detectLogin()
            }
        case UIWindow.didResignKeyNotification,UIWindow.didBecomeHiddenNotification:
            guard trackingFocus, let window = note.object as? UIWindow, !(window is AccessWindow),
                  window === original || window.gestureRecognizers?.contains(where:{ $0 is AccessPress }) == true
            else { return }
            leave(window,disconnecting:window.isHidden)
        case UIScene.willDeactivateNotification,UIScene.didDisconnectNotification:
            guard trackingFocus, let scene = note.object as? UIWindowScene else { return }
            for window in scene.windows where window.windowLevel == .normal {
                leave(window,disconnecting:note.name == UIScene.didDisconnectNotification)
            }
        case UITextField.textDidBeginEditingNotification,UITextView.textDidBeginEditingNotification:
            // Autofill or a hardware keyboard need not trigger a keyboard
            // transition. Leave first-responder ownership entirely to UIKit.
            guard let window = (note.object as? UIView)?.window, window.isKeyWindow,
                  window.windowLevel == .normal, !(window is AccessWindow) else { return }
            autoCheck?.cancel()
            GoogleProfile.shared.leave(window)
            LoginRecovery.shared.lostFocus(in:window)
            if window === original { close() }
        case UITextField.textDidEndEditingNotification,UITextView.textDidEndEditingNotification:
            guard let window = (note.object as? UIView)?.window, window.isKeyWindow,
                  window.windowLevel == .normal, !(window is AccessWindow) else { return }
            detectLogin()
        case UIResponder.keyboardDidHideNotification:
            detectLogin()
        case UIApplication.didBecomeActiveNotification:
            if panel != nil && original?.isKeyWindow != true { close() }
            Host.instance.start()
            detectLogin()
            if journal.snapshot.recording { journal.event(.active) }
        case UIApplication.willResignActiveNotification:
            guard trackingFocus else { return }
            autoCheck?.cancel()
            GoogleProfile.shared.leave()
            LoginRecovery.shared.suspend()
            if panel?.rootViewController?.presentedViewController == nil { close() }
            if journal.snapshot.recording { journal.event(.inactive) }
        case UIApplication.didEnterBackgroundNotification:
            if journal.snapshot.recording { journal.event(.background) }
        case UIApplication.didReceiveMemoryWarningNotification:
            if journal.snapshot.recording { journal.event(.memoryWarning) }
        default: break
        }
    }
    private func leave(_ window: UIWindow,disconnecting: Bool) {
        autoCheck?.cancel()
        GoogleProfile.shared.leave(window)
        LoginRecovery.shared.lostFocus(in:window)
        if window === original, disconnecting || panel?.rootViewController?.presentedViewController == nil {
            close()
        }
    }
    private func attach(to window: UIWindow) {
        guard !(window is AccessWindow), window.windowLevel == .normal,
              window.windowScene != nil, window.isKeyWindow else { return }
        guard window.gestureRecognizers?.contains(where: { $0 is AccessPress }) != true else { return }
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
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard panel == nil, let window = gestureRecognizer.view as? UIWindow else { return false }
        return anchor(in:window) != nil
    }
    private func anchor(in window: UIWindow) -> LoginScene? {
        guard window.isKeyWindow, !window.isHidden, window.windowLevel == .normal,
              window.windowScene?.activationState == .foregroundActive else { return nil }
        return panelSource(in:window)
    }
    private func panelSource(in window: UIWindow) -> LoginScene? {
        guard let scene = LoginScene.read(window), scene.allowsPanel else { return nil }
        return scene
    }
    @objc private func show(_ press: UILongPressGestureRecognizer) {
        guard press.state == .began, let window = press.view as? UIWindow else { return }
        present(over:window)
    }
    func present(over window: UIWindow) {
        guard panel == nil, let scene = window.windowScene, let initial = anchor(in:window) else { return }
        let source = LoginScene.Anchor(initial)
        autoCheck?.cancel()
        GoogleProfile.shared.hide()
        LoginRecovery.shared.reset()
        original = window
        let overlay = AccessWindow(windowScene:scene)
        overlay.windowLevel = UIWindow.Level(rawValue:UIWindow.Level.normal.rawValue + 1)
        panel = overlay
        panelAnchor = source
        observationChanged()
        // A provider or a system sheet may be taking the key window in
        // this very UIKit event. Don't start a second appearance transition
        // until that handoff has settled. A cancelled panel stays hidden.
        DispatchQueue.main.async { [weak self,weak window,weak overlay] in
            guard let self, let overlay, self.panel === overlay else { return }
            guard let window, window === self.original, window.windowScene === overlay.windowScene,
                  let current = self.anchor(in:window), source.matchesPresentation(current)
            else { self.close(); return }
            self.savingControl = RememberLogin.find(in:current)
            let content = Installation(quick:true,canReturn:self.target(in:current) != nil,
                                       canSkipSaving:self.savingControl != nil)
            overlay.rootViewController = UIHostingController(rootView:NavigationView { content }.navigationViewStyle(.stack))
            overlay.isHidden = false
            self.trackPresentation(overlay,source:source)
        }
    }
    // A provider can reveal an embedded web view without changing the
    // presenter, window or scene. Reuse the bounded visibility check while
    // the menu is up. Our own file exporter can temporarily hold focus.
    private func trackPresentation(_ overlay: UIWindow,source: LoginScene.Anchor) {
        DispatchQueue.main.asyncAfter(deadline:.now()+0.35) { [weak self,weak overlay] in
            guard let self, let overlay, self.panel === overlay else { return }
            guard let window = self.original, !window.isHidden,
                  window.windowScene === overlay.windowScene else { self.close(); return }
            // Do not tear down the system Files picker in the middle of
            // an explicit export. Recheck the underlying form on return.
            if !(overlay.rootViewController?.presentedViewController is UIDocumentPickerViewController) {
                guard let current = self.panelSource(in:window), source.matchesPresentation(current)
                else { self.close(); return }
            }
            self.trackPresentation(overlay,source:source)
        }
    }
    func close() {
        guard let panel else { return }
        self.panel = nil
        panelAnchor = nil
        original = nil
        savingControl = nil
        observationChanged()
        detectLogin()
        guard !panel.isHidden else { return }
        // Withdraw hit testing immediately. Hide the window outside
        // UIKit's synchronous didResignKey notification.
        panel.isUserInteractionEnabled = false
        panel.accessibilityElementsHidden = true
        panel.alpha = 0
        DispatchQueue.main.async { panel.isHidden = true }
    }
    func skipSaving() -> Bool {
        guard let window = original, let expected = savingControl, let source = panelAnchor,
              let scene = anchor(in:window), source.matchesPresentation(scene),
              RememberLogin.find(in:scene) === expected else { return false }
        close()
        guard let current = anchor(in:window), source.matchesPresentation(current),
              RememberLogin.find(in:current) === expected else { return false }
        RememberLogin.deselect(expected)
        journal.event(.saveOptionTapped)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { [weak expected,weak window] in
            guard let expected, let window, expected.window === window, expected.displayed,
                  !RememberLogin.selected(expected) else { return }
            self.journal.event(.saveOptionOff)
        }
        return true
    }
    func watchHere() {
        guard let window = original else { return }
        close()
        LoginRecovery.shared.watch(window,explicit:true)
    }
    func canReturn(in window: UIWindow) -> Bool {
        guard let scene = LoginScene.read(window) else { return false }
        return canReturn(in:scene)
    }
    func canReturn(in scene: LoginScene) -> Bool { target(in:scene) != nil }
    // Only public UIKit navigation, and only between known sign-in screens on
    // one stack or a standard sheet. Never dismiss a provider or a challenge.
    private func target(in scene: LoginScene) -> LoginReturn? {
        guard let top = scene.controller else { return nil }
        if let panelAnchor, !panelAnchor.matchesPresentation(scene) { return nil }
        return LoginReturn.resolve(from:top,in:scene) {
            Self.canReturn(from:LoginScene.name($0),to:LoginScene.name($1))
        }
    }
    static func canReturn(from: String,to: String) -> Bool {
        LoginScene.methods.contains(from) && LoginScene.choices.contains(to)
    }
    func returnToChoice() -> Bool {
        guard let window = original else { return false }
        return returnToChoice(in:window)
    }
    func returnToChoice(in window: UIWindow) -> Bool {
        guard window.isKeyWindow, window.windowScene?.activationState == .foregroundActive,
              let scene = LoginScene.read(window), let step = target(in:scene) else {
            journal.event(.returnUnavailable)
            return false
        }
        // Recheck after the user's confirmation. No synthetic submission or
        // new attempt. The host owns the selection and the next request.
        guard step.perform() else {
            journal.event(.returnUnavailable)
            return false
        }
        journal.event(.returnedToChoice)
        close()
        return true
    }

    func currentWindow() -> UIWindow? {
        guard panel == nil, UIApplication.shared.applicationState == .active else { return nil }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.filter { $0.activationState == .foregroundActive }
            .flatMap { $0.windows }.filter { $0.isKeyWindow && $0.windowLevel == .normal }
        return windows.count == 1 ? windows.first:nil
    }

    // Only return categorical results to the recorder. Identity comparisons
    // are made on the main actor and never leave the active observation.
    func sample(offline: Bool) -> LoginJournal.Sample? {
        guard let window = currentWindow(), let scene = LoginScene.read(window) else {
            LoginRecovery.shared.reset()
            return nil
        }
        let same = LoginRecovery.shared.observe(scene,offline:offline)
        return LoginJournal.Sample(screen:scene.screen,loading:scene.canObserveWait ? (scene.wheel != nil) : nil,
                                   sameIndicator:same,limited:scene.limited)
    }
    #if targetEnvironment(simulator)
    func attached(to window: UIWindow) -> Bool {
        window.gestureRecognizers?.filter { $0 is AccessPress }.count == 1
    }
    var hasPanel: Bool { panel != nil }
    func panelIsVisible(over window: UIWindow) -> Bool {
        guard let panel, let vc = panel.rootViewController, let view = vc.viewIfLoaded else { return false }
        let point = CGPoint(x:panel.bounds.midX,y:panel.bounds.midY)
        return window.isKeyWindow && original === window && !panel.isKeyWindow && !panel.canBecomeKey &&
            !panel.isHidden && view.window === panel && panel.hitTest(point,with:nil) != nil
    }
    #endif
}
