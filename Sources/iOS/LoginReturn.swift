import UIKit

// Only a single reversible UIKit step. The caller must positively identify
// both endpoints. A nested challenge, custom presentation, active transition
// or a disabled back/dismiss action is not a recovery path.
@MainActor
enum LoginReturn {
    case back(UINavigationController,UIViewController)
    case sheet(UIViewController)

    static func resolve(from top: UIViewController, in scene: LoginScene,
                        allowed: (UIViewController,UIViewController) -> Bool) -> Self? {
        let window = scene.window
        guard scene.allowsFormActions, scene.top === top,
              top.viewIfLoaded?.window === window, top.viewIfLoaded?.displayed == true,
              top.children.isEmpty, top.presentedViewController == nil,
              !top.isModalInPresentation, top.transitionCoordinator == nil,
              !top.isBeingDismissed, !top.isBeingPresented, !top.isMovingFromParent else { return nil }
        let sheet: UIViewController
        if let nav = top.navigationController {
            guard nav.viewIfLoaded?.window === window,
                  nav.topViewController === top, nav.visibleViewController === top,
                  !nav.isModalInPresentation, nav.transitionCoordinator == nil,
                  nav.presentedViewController == nil else { return nil }
            if let previous = nav.viewControllers.dropLast().last {
                guard !top.navigationItem.hidesBackButton,
                      top.navigationItem.leftBarButtonItem?.isEnabled != false,
                      allowed(top,previous) else { return nil }
                return .back(nav,previous)
            }
            sheet = nav
        } else { sheet = top }
        guard sheet.parent == nil, !sheet.isBeingDismissed, !sheet.isBeingPresented,
              let presenter = sheet.presentingViewController,
              presenter.presentedViewController === sheet, presenter.transitionCoordinator == nil,
              !presenter.isBeingDismissed,
              sheet.modalPresentationStyle == .pageSheet || sheet.modalPresentationStyle == .formSheet ||
                sheet.modalPresentationStyle == .automatic else { return nil }
        let choice = (presenter as? UINavigationController)?.topViewController ?? presenter
        guard allowed(top,choice), sheet.presentationController != nil else { return nil }
        return .sheet(sheet)
    }

    func perform() -> Bool {
        switch self {
        case let .back(nav,previous):
            guard nav.viewControllers.dropLast().last === previous else { return false }
            return nav.popToViewController(previous,animated:true)?.count == 1
        case let .sheet(sheet):
            guard sheet.presentingViewController?.presentedViewController === sheet,
                  !sheet.isModalInPresentation, sheet.presentedViewController == nil,
                  let pc = sheet.presentationController,
                  pc.delegate?.presentationControllerShouldDismiss?(pc) != false else { return false }
            sheet.dismiss(animated:true)
            return true
        }
    }
}
