import UIKit

/// A feed cell can be mounted offscreen and visible for several frames
/// before it becomes the current post. Keep its controls independent of the
/// post's effect queue. A reused button keeps its role until the next binding.
@MainActor
enum FeedButtons {
    static let fields = ["likes":"i18nTitleButton","comments":"commentButton","shares":"shareButton","saves":"favoriteButton"]
    private static let bindings = NSMapTable<UIView,Binding>(keyOptions:[.weakMemory,.objectPointerPersonality],
                                                            valueOptions:.strongMemory)
    private static var resolving = false

    static func attach(_ owner: NSObject,role: String) {
        guard !resolving, let key = fields[role], let flag = Flag(rawValue:role) else { return }
        resolving = true
        defer { resolving = false }
        let primary = obj(owner,key) as? UIView
        let portrait = obj(owner,"standardPortraitButtonView") as? UIView
        if let primary { bind(primary,to:flag) }
        if let portrait, portrait !== primary, matches(portrait,"AWEFeedVideoButton"),
           primary?.isDescendant(of:portrait) != true { bind(portrait,to:flag) }
    }

    static func bind(_ button: UIView,to flag: Flag) {
        guard let count = Recognition.counter(for:flag) else { return }
        if let existing = bindings.object(forKey:button) {
            if existing.flag == flag { existing.apply(button); return }
            existing.restore()
        }
        let binding = Binding(flag,count)
        bindings.setObject(binding,forKey:button)
        binding.apply(button)
    }

    static func identify(_ button:UIView,as role:Flag) {
        // A localized accessibility title is weaker than an element binding.
        // A layout pass can still have changed a previously known button.
        if let binding = bindings.object(forKey:button) { binding.apply(button); return }
        bind(button,to:role)
    }

    static func updated(_ button: UIView) {
        guard !resolving, let binding = bindings.object(forKey:button) else { return }
        binding.apply(button)
    }

    static func refresh() {
        for case let button as UIView in bindings.keyEnumerator().allObjects { updated(button) }
    }

    @MainActor private final class Binding {
        let flag:Flag
        let count:Flag
        private weak var label:UIView?
        private var labelAlpha:CGFloat?
        private weak var cover:CALayer?
        private var hidden:[WeakView] = []
        private weak var disabled:UIView?
        private var iconOff = false
        private var countOff = false
        private var working = false

        init(_ flag:Flag,_ count:Flag) { self.flag = flag; self.count = count }

        private func hide(_ view:UIView) {
            guard !view.isHidden else { return }
            if !hidden.contains(where:{ $0.view === view }) { hidden.append(WeakView(view)) }
            view.isHidden = true
        }

        // A host animation may set alpha *after* layout, before the next
        // update callback. A transparent mask protects that frame without
        // deleting the host animation or changing the label's layout.
        private func suppress(_ current:UIView?) {
            if label !== current { restoreLabel() }
            guard let current else { return }
            label = current
            guard current.alpha > 0 || current.layer.mask == nil else { return }
            UIView.performWithoutAnimation {
                if current.layer.mask == nil {
                    let mask = CALayer()
                    mask.opacity = 0
                    current.layer.mask = mask
                    cover = mask
                }
                if current.alpha > 0 {
                    labelAlpha = current.alpha
                    current.alpha = 0
                }
            }
        }

        private func restoreLabel() {
            if let label {
                UIView.performWithoutAnimation {
                    if let labelAlpha, label.alpha == 0 { label.alpha = labelAlpha }
                    if let cover, label.layer.mask === cover { label.layer.mask = nil }
                }
            }
            cover = nil
            label = nil
            labelAlpha = nil
        }

        func restore() {
            UIView.performWithoutAnimation {
                restoreLabel()
                for old in hidden { old.view?.isHidden = false }
                hidden.removeAll()
                disabled?.isUserInteractionEnabled = true
                disabled = nil
                iconOff = false
                countOff = false
            }
        }

        func apply(_ button:UIView) {
            guard !working else { return }
            working = true
            defer { working = false }
            let config = Model.shared.config
            let icon = config[flag], text = config[count]
            if iconOff != icon || countOff != text {
                restore()
                iconOff = icon
                countOff = text
            }
            guard icon || text else { return }
            if icon && text { hide(button); return }
            let named = (obj(button,"label") as? UIView).flatMap {
                $0 !== button && ($0.superview == nil || $0.isDescendant(of:button)) ? $0:nil
            }
            let current = named ?? button.subviews.first {
                ($0 as? UILabel)?.text.map(Recognition.numeric) == true
            }
            if text {
                suppress(current)
            } else if icon {
                let targets = ["containerView","buttonImageView","aweImageView","dmIcon","badgeImageView"]
                    .compactMap { obj(button,$0) as? UIView }.filter {
                        $0 !== button && $0 !== current && $0.isDescendant(of:button) &&
                            current?.isDescendant(of:$0) != true
                    }
                // A portrait/landscape change can move the count inside
                // a previously icon-only wrapper, or replace its image.
                hidden.removeAll { old in
                    guard let view = old.view else { return true }
                    guard !targets.contains(where:{ $0 === view }) else { return false }
                    view.isHidden = false
                    return true
                }
                for target in targets { hide(target) }
                if targets.isEmpty {
                    disabled?.isUserInteractionEnabled = true
                    disabled = nil
                } else if button.isUserInteractionEnabled {
                    disabled = button
                    button.isUserInteractionEnabled = false
                }
            }
        }
    }

    private final class WeakView {
        weak var view:UIView?
        init(_ view:UIView) { self.view = view }
    }
}
