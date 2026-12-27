import UIKit

// Only an explicit user action on the optional, visible save-login control.
// No credentials, account models, password fields, submission or Keychain settings.
@MainActor
enum RememberLogin {
    private static let titles: Set<String> = [
        "save login info", "save login information", "save your login info", "save your login information",
        "save login info for next time", "save login info to icloud keychain",
        "save login info in icloud keychain", "save login information in icloud keychain",
        "save login information to icloud keychain", "save login info to icloud", "save login info in icloud",
        "save your login info to icloud keychain", "save your login info in icloud keychain",
        "сохранить данные для входа", "сохранить информацию для входа", "запомнить данные для входа",
        "сохранить данные для входа в icloud", "сохранить данные для входа в связке ключей icloud",
        "сохранить данные для входа в связку ключей icloud", "сохранить данные входа в связке ключей icloud",
        "сохранить данные для входа на будущее", "сохранить данные входа"
    ]
    private static let identifiers: Set<String> = [
        "savelogincheckbox","emailsavelogincheckbox","phonesavelogincheckbox",
        "savelogininfocheckbox","savelogininfoswitch","rememberloginswitch"
    ]
    private static func labelMatches(_ value: String?) -> Bool {
        guard let value, value.utf8.count <= 200 else { return false }
        let text = value.lowercased()
            .replacingOccurrences(of:"«",with:"").replacingOccurrences(of:"»",with:"")
            .replacingOccurrences(of:"“",with:"").replacingOccurrences(of:"”",with:"")
            .replacingOccurrences(of:"\"",with:"").split(whereSeparator:\.isWhitespace).joined(separator:" ")
        return titles.contains(text)
    }
    private static func identified(_ control: UIControl) -> Bool {
        if let identifier = control.accessibilityIdentifier, identifier.count < 64,
           identifiers.contains(identifier.lowercased().filter(\.isLetter)) { return true }
        if labelMatches(control.accessibilityLabel) || labelMatches((control as? UIButton)?.currentTitle) { return true }
        // Some layouts use a separate title in a compact checkbox row. Reject
        // mixed rows (e.g. a second control, consent link or input).
        guard let row = control.superview, row.bounds.height <= 84, row.subviews.count == 2,
              let caption = row.subviews.first(where:{ $0 !== control }) as? UILabel,
              caption.displayed, !caption.isUserInteractionEnabled else { return false }
        return labelMatches(caption.text)
    }
    static func selected(_ control: UIControl) -> Bool {
        if let toggle = control as? UISwitch { return toggle.isOn }
        return control.isSelected || control.accessibilityTraits.contains(.selected)
    }
    static func eligible(_ control: UIControl) -> Bool {
        guard control.isEnabled, control.isUserInteractionEnabled, !(control is UITextInput),
              selected(control) else { return false }
        if control is UISwitch {
            guard control.allControlEvents.contains(.valueChanged) else { return false }
        } else {
            guard (control is UIButton || NSStringFromClass(type(of:control)).lowercased().contains("checkbox")),
                  control.allControlEvents.contains(.touchUpInside) else { return false }
        }
        return identified(control)
    }
    static func find(in window: UIWindow) -> UIControl? {
        guard let scene = LoginScene.read(window), scene.known, scene.allowsPanel,
              !scene.limited, scene.wheel == nil else { return nil }
        if let root = scene.form, root.window === window {
            return findControl(in:root,window:window)
        }
        guard let controller = scene.controller else { return nil }
        guard controller.presentedViewController == nil, !controller.isBeingDismissed,
              let root = controller.viewIfLoaded, root.window === window,
              ["AWELoginBaseViewController","AWEI18NLoginViewController","AWEUserLoginBaseViewController",
               "TTKEmailOrUsernameLoginViewController","TMPhoneEmailLoginViewController",
               "TMRegisteredEmailLoginViewController","TTKAccountClickLoginViewController"]
                .contains(where:{ matches(controller,$0) }) else { return nil }
        return findControl(in:root,window:window)
    }
    private static func findControl(in root: UIView, window: UIWindow) -> UIControl? {
        var pending: [UIView] = [root]
        var budget = 360
        var result: UIControl?
        while let view = pending.popLast() {
            budget -= 1
            if budget < 0 { return nil }
            if view.isHidden || view.alpha < 0.02 || !view.isUserInteractionEnabled ||
                view is UITextInput || view is UILabel || view is UIImageView { continue }
            if let control = view as? UIControl, eligible(control), control.displayed {
                let center = control.convert(CGPoint(x:control.bounds.midX,y:control.bounds.midY),to:window)
                guard let hit = window.hitTest(center,with:nil), hit === control || hit.isDescendant(of:control)
                else { continue }
                if result != nil { return nil }
                result = control
            } else {
                guard view.subviews.count <= budget else { return nil }
                pending.append(contentsOf:view.subviews)
            }
        }
        return result
    }
    static func deselect(_ control: UIControl) {
        guard eligible(control) else { return }
        if let toggle = control as? UISwitch {
            toggle.setOn(false,animated:true)
            toggle.sendActions(for:.valueChanged)
        } else {
            control.sendActions(for:.touchUpInside)
        }
    }
}
