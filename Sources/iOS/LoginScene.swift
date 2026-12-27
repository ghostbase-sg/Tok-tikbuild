import UIKit

// Only class membership and visibility. Do not retain, stringify or export
// controllers, input, web content, view identifiers or accessibility labels.
@MainActor
struct LoginScene {
    typealias Signal = LoginJournal.Signal
    let window: UIWindow
    let top: UIViewController
    let controller: UIViewController?
    let screen: Signal
    let wheel: UIView?
    let form: UIView?
    let limited: Bool
    let editing: Bool
    var allowsPanel: Bool {
        !editing && screen != .screenAlert && screen != .screenWeb && screen != .screenMessage
    }
    // After editing ends, allow an explicit request to export the log even
    // when the app keeps its code field on screen. Never navigate from it.
    var canObserveWait: Bool { allowsPanel && !limited && screen != .screenVerification }
    // A long wait does not mean the host has finished. Leave dismissal and
    // form actions to the host while it is showing progress.
    var allowsFormActions: Bool {
        canObserveWait && wheel == nil && !GoogleProfile.shared.isWaiting(in:self)
    }
    // A navigation stack can stay alive across different login steps. The
    // screen can also replace its form without changing its controller.
    // Keep only weak references while a panel or response is pending.
    @MainActor
    final class Anchor {
        private weak var leaf: UIViewController?
        private weak var form: UIView?
        private let hadForm: Bool
        private weak var indicator: UIView?
        private let hadIndicator: Bool
        private let screen: Signal
        init(_ scene: LoginScene) {
            leaf = scene.top
            form = scene.form
            hadForm = scene.form != nil
            indicator = scene.wheel
            hadIndicator = scene.wheel != nil
            screen = scene.screen
        }
        func matches(_ scene: LoginScene) -> Bool {
            scene.allowsPanel && leaf === scene.top && screen == scene.screen &&
                (!hadForm || form != nil) && form === scene.form
        }
        // The same controller and form can host loading, an error and a new
        // attempt. A deallocated indicator must not match a newly idle form.
        func matchesPresentation(_ scene: LoginScene) -> Bool {
            matches(scene) && (!hadIndicator || indicator != nil) && indicator === scene.wheel
        }
    }
    var known: Bool {
        switch screen {
        case .screenEmail,.screenLogin,.screenAccountChoice,.screenUnifiedLogin,.screenLoginView: return true
        default: return false
        }
    }
    static let methods: Set<String> = [
        "TTKEmailOrUsernameLoginViewController","TMPhoneEmailLoginViewController",
        "TMRegisteredEmailLoginViewController","AWENewSavedLastSSOLoginViewController",
        "TTKHistoryLoginViewController","TTKAccountClickLoginViewController"
    ]
    static let choices: Set<String> = [
        "TTKSelectAccountLoginViewController","TIKTOKSelectAccountLoginViewController",
        "AWEI18NLoginViewController","TTKPadI18NLoginViewController",
        "TikTokUserImpl.AccountSelectionViewController"
    ]
    static func name(_ view: NSObject) -> String { NSStringFromClass(type(of:view)) }

    private static func phase(_ vc: UIViewController) -> Signal? {
        let type = name(vc)
        switch type {
        case "TTKEmailOrUsernameLoginViewController","TMRegisteredEmailLoginViewController": return .screenEmail
        case "AWENewSavedLastSSOLoginViewController","TTKHistoryLoginViewController": return .screenAccountChoice
        default:
            if choices.contains(type) { return .screenAccountChoice }
            if methods.contains(type) || matches(vc,"AWELoginBaseViewController")
                || matches(vc,"AWEUserLoginBaseViewController") { return .screenLogin }
            return nil
        }
    }
    // A native sheet may cover the app without changing its key window.
    // Do not descend into the provider's controller or its child views.
    private static func boundary(_ vc: UIViewController) -> Signal? {
        if vc is UIAlertController { return .screenAlert }
        if matches(vc,"SFSafariViewController") { return .screenWeb }
        return nil
    }

    // Full-screen presentation can detach the presenting view entirely.
    static func foreground(in window: UIWindow) -> UIViewController? {
        guard var node = window.rootViewController else { return nil }
        for _ in 0..<24 {
            if boundary(node) != nil { return node }
            guard let next = node.presentedViewController else { return node }
            node = next
        }
        return nil
    }

    // Only the foreground branch of a standard container. Custom containers
    // are followed through their already visible, loaded child views.
    private static func visible(_ root: UIViewController, window: UIWindow) -> [UIViewController] {
        var result: [UIViewController] = [], pending = [root]
        while result.count < 32, let node = pending.popLast() {
            guard let view = node.viewIfLoaded, view.window === window, view.displayed,
                  !node.isBeingDismissed, !node.isMovingFromParent else { continue }
            if boundary(node) != nil { return [node] }
            if let modal = node.presentedViewController {
                result.removeAll()
                pending = [modal]
                continue
            }
            result.append(node)
            if let nav = node as? UINavigationController {
                if let child = nav.visibleViewController, child !== node { pending.append(child) }
            } else if let tab = node as? UITabBarController {
                if let child = tab.selectedViewController, child !== node { pending.append(child) }
            } else {
                pending.append(contentsOf:node.children.suffix(16))
            }
        }
        return result
    }
    #if targetEnvironment(simulator)
    private(set) static var readCount = 0
    #endif
    static func read(_ window: UIWindow) -> LoginScene? {
        #if targetEnvironment(simulator)
        readCount += 1
        #endif
        guard let root = foreground(in:window) else { return nil }
        let branch = visible(root,window:window)
        guard let top = branch.last, let base = branch.first?.viewIfLoaded else { return nil }
        func blocked(_ state: Signal, editing: Bool = false, limited: Bool = false) -> LoginScene {
            LoginScene(window:window,top:top,controller:nil,screen:state,wheel:nil,form:nil,limited:limited,editing:editing)
        }
        if let signal = boundary(top) { return blocked(signal) }
        if branch.contains(where:{ $0.isBeingPresented || $0.transitionCoordinator != nil }) { return nil }
        let candidates = branch.compactMap { vc in phase(vc).map { (vc,$0) } }
        let matched = candidates.last
        var state = matched?.1 ?? .screenUnknown
        let single = candidates.count == 1 ? matched?.0:nil
        var pending: [UIView] = [base]
        // A host can place a HUD directly on the window above its root view.
        if let layer = window.subviews.last(where:{ $0 === base || base.isDescendant(of:$0) }),
           let index = window.subviews.firstIndex(of:layer) {
            pending.append(contentsOf:window.subviews.dropFirst(index+1).suffix(8))
        }
        var wheel: UIView?
        var form: UIView?
        var ambiguous = false
        var editing = false
        var verification = false
        var budget = 360
        var truncated = false
        let browser: AnyClass? = NSClassFromString("WKWebView")
        while budget > 0, let v = pending.popLast() {
            budget -= 1
            if v.isHidden || v.alpha < 0.02 || v is UISearchBar || v is JTDecoration
                || v is UILabel || v is UIImageView || v is UISwitch { continue }
            if let browser, v.isKind(of:browser) {
                if v.displayed { return blocked(.screenWeb) }
                continue
            }
            if v is UITextInput {
                // Only UIKit traits. Never inspect input, selections or the
                // keyboard. A code form can appear before it requests focus.
                if let field = v as? UITextField, field.textContentType == .oneTimeCode,
                   field.displayed { verification = true }
                if v.isFirstResponder { editing = true }
                continue
            }
            if let indicator = v as? UIActivityIndicatorView {
                if wheel == nil && indicator.isAnimating && indicator.displayed { wheel = indicator }
                continue
            }
            let type = name(v)
            // A transient host message can be shown *inside* the current
            // window while the spinner or login form remains in place. Yield
            // without reading any label or inferring the outcome of sign-in.
            switch type {
            case "TUXToast","TUXCenterToast","TUXBottomToast","TUXSwift.TUXCenterToastCore",
                 "AWEToastTipBubbleView":
                if v.displayed { return blocked(.screenMessage) }
                continue
            default: break
            }
            if (type == "TTKUnifiedLoginView" || type == "TTKSaveAutoLoginView") && v.displayed {
                if let form {
                    if !v.isDescendant(of:form) { ambiguous = true }
                } else { form = v }
            }
            switch type {
            case "TTKUnifiedLoginView","TikTokUserImpl.UnifiedLoginInputView":
                if state == .screenUnknown && v.displayed { state = .screenUnifiedLogin }
            case "AWEUserLoginInputView","TMLoginInputView","TMComplianceLoginInputView","TTKSaveAutoLoginView":
                if state == .screenUnknown && v.displayed { state = .screenLoginView }
            case "AWEGlobalProgressLoadingView","AWEProgressLoadingView","AWEUILoadingView",
                 "TTKFeedWelcomeBackLoadingView","AWETextLoadingView","AWEUITextLoadingView":
                if wheel == nil && v.displayed { wheel = v }
                continue
            default: break
            }
            if v.subviews.count > 40 { truncated = true }
            pending.append(contentsOf:v.subviews.suffix(40))
        }
        let limited = truncated || !pending.isEmpty || ambiguous
        if verification { return blocked(.screenVerification,editing:editing,limited:limited) }
        return LoginScene(window:window,top:top,controller:single,screen:state,wheel:editing ? nil:wheel,
                          form:limited ? nil:form,limited:limited,editing:editing)
    }
}
