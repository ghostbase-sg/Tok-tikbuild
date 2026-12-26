import UIKit
import SwiftUI

@_cdecl("JerkTokStart")
public func startJerkTok() {
    DispatchQueue.main.async { Host.instance.start() }
}

@_cdecl("JerkTokPresent")
public func showJerkTok() {
    DispatchQueue.main.async { Host.instance.present(in:nil) }
}

@MainActor
final class PreferencesController: UIHostingController<Root> {
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController == nil { Host.instance.closed(self) }
    }
}

@MainActor
final class Host: NSObject, UIGestureRecognizerDelegate {
    static let instance = Host()
    static var supported: Bool {
        let info = Bundle.main.infoDictionary
        return info?["CFBundleShortVersionString"] as? String == "48.3.0"
            && info?["CFBundleVersion"] as? String == "483034"
    }
    private var running = false
    private let surfaces = NSMapTable<UIWindow,Surface>.weakToStrongObjects()
    weak var presented: UIViewController?
    func start() {
        guard !running, Bundle.main.bundleURL.pathExtension == "app" else { return }
        running = true
        for event in [UIApplication.didBecomeActiveNotification, UIWindow.didBecomeKeyNotification, UIScene.didActivateNotification] {
            NotificationCenter.default.addObserver(self,selector:#selector(refresh),name:event,object:nil)
        }
        refresh()
    }
    private var activeWindows: [UIWindow] {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .flatMap { $0.windows }.filter { $0.isKeyWindow && $0.windowLevel == .normal && !$0.isHidden }
    }
    @objc func refresh() {
        for window in activeWindows {
            if let existing = surfaces.object(forKey:window) {
                existing.configure()
                continue
            }
            let surface = Surface(window)
            surfaces.setObject(surface,forKey:window)
            surface.configure()
            let gesture = UILongPressGestureRecognizer(target:self,action:#selector(open(_:)))
            gesture.minimumPressDuration = 0.65
            gesture.numberOfTouchesRequired = 2
            gesture.cancelsTouchesInView = false
            gesture.delegate = self
            window.addGestureRecognizer(gesture)
        }
    }
    func closed(_ controller: UIViewController) {
        guard presented === controller else { return }
        presented = nil
        Visible.source = nil
        DispatchQueue.main.async { self.refresh() }
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
    @objc private func open(_ gesture: UILongPressGestureRecognizer) {
        if gesture.state == .began { present(in:gesture.view as? UIWindow) }
    }
    func present(in source: UIWindow?) {
        guard presented == nil, let window = source ?? activeWindows.first,
              var vc = window.rootViewController else { return }
        while let child = vc.presentedViewController { vc = child }
        guard !vc.isBeingDismissed, !(vc is UIAlertController) else { return }
        Visible.source = vc.view
        let controller = PreferencesController(rootView:Root())
        controller.modalPresentationStyle = .pageSheet
        controller.sheetPresentationController?.prefersGrabberVisible = true
        presented = controller
        vc.present(controller,animated:true)
    }
}
