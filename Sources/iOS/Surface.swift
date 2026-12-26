import UIKit
import SwiftUI

@MainActor
enum TabLayout {
    static var me: String?
    static var names: [String] = []
    static func signature(_ bar: UIView) -> String {
        guard let buttons = obj(bar,"buttons") as? [UIView] else { return "empty" }
        var result = "\(bar.bounds)"
        for button in buttons { result += "\(ObjectIdentifier(button))|" }
        return result
    }
    static func title(_ item: UIView) -> String? {
        let labels = Visible.nodes(item,budget:40).compactMap { $0 as? UILabel }
        let title = labels.compactMap(\.text).first { !$0.isEmpty && !Recognition.numeric($0) }
        return title ?? item.accessibilityLabel?.components(separatedBy:",").first
    }
}

extension Effect {
    func layoutTabs(_ bar:UIView) {
        let c = Model.shared.config
        guard let buttons = obj(bar,"buttons") as? [UIView], (2...8).contains(buttons.count),
              let parent = buttons.first?.superview, buttons.allSatisfy({$0.superview === parent}),
              bar.bounds.width > bar.bounds.height else { identity = nil; return }
        let candidates = buttons.indices.filter { !buttons[$0].isHidden && buttons[$0].bounds.width > 0 }
        let items = candidates.map { i in DockItem(id:i,name:TabLayout.title(buttons[i]) ?? "+",image:nil) }
        guard !items.isEmpty else { identity = nil; return }
        TabLayout.names = items.map(\.name)
        let visible = ordered(items,c)
        let inset = c[.glass] ? 12.0:0.0
        let full = parent.bounds.width
        let step = min((full-inset*2)/CGFloat(visible.count),c[.centered] ? 76:full)
        guard step > 30 else { return }
        let start = (full-CGFloat(visible.count)*step)*0.5
        var place: [() -> Void] = []
        for i in candidates {
            let item = buttons[i]
            guard let order = visible.firstIndex(where:{$0.id == i}) else {
                hide(item)
                place.append { [weak item] in if item?.isHidden == false { item?.isHidden = true } }
                continue
            }
            let old = item.frame
            let frame = CGRect(x:start+step*CGFloat(order),y:old.minY,width:step,height:old.height)
            item.frame = frame
            place.append { [weak item] in if item?.frame != frame { item?.frame = frame } }
            rollback.append { [weak item] in item?.frame = old }
            if c[.noTitles] {
                for case let label as UILabel in Visible.nodes(item,budget:40) where !Recognition.numeric(label.text ?? "") {
                    hide(label)
                    place.append { [weak label] in if label?.isHidden == false { label?.isHidden = true } }
                }
            }
        }
        if c[.glass], let sample = buttons.first {
            let glass: UIVisualEffect
            if #available(iOS 26,*) { glass = UIGlassEffect(style:.regular) }
            else { glass = UIBlurEffect(style:.systemChromeMaterial) }
            let plate = UIVisualEffectView(effect:glass)
            plate.isUserInteractionEnabled = false
            plate.frame = CGRect(x:start-4,y:sample.frame.minY,width:full-start*2+8,height:sample.bounds.height)
            plate.layer.cornerRadius = sample.bounds.height/2
            plate.clipsToBounds = true
            let idx = buttons.compactMap { parent.subviews.firstIndex(of:$0) }.min() ?? 0
            parent.insertSubview(plate,at:idx)
            rollback.append { [weak plate] in plate?.removeFromSuperview() }
        }
        reflow = { for restore in place { restore() } }
        identity = TabLayout.signature(bar)
    }
    func header(_ root: UIView) {
        let c = Model.shared.config
        let hidden = Set(c[.topTabs].map(normal))
        if c[.oled], root.traitCollection.userInterfaceStyle == .dark {
            for target in [root] + root.subviews where target.bounds.width > root.bounds.width * 0.9 {
                guard let color = target.backgroundColor, color.cgColor.alpha > 0.9 else { continue }
                var w: CGFloat = 0, a: CGFloat = 0
                guard color.resolvedColor(with:target.traitCollection).getWhite(&w,alpha:&a), w < 0.22 else { continue }
                target.backgroundColor = .black
                rollback.append { [weak target] in target?.backgroundColor = color }
            }
        }
        for item in Visible.nodes(root,budget:600) where item.bounds.height < 95 && (item.isAccessibilityElement || item is UILabel || item is UIButton) {
            let name = Visible.key(item)
            if c[.hideTako], ["tako","tiktok tako","ask tako","спросить tako"].contains(name) { hide(item); continue }
            guard item.convert(item.bounds,to:root).maxY <= root.safeAreaInsets.top+104 else { continue }
            if (c[.hideSearch] && ["поиск","search"].contains(name)) ||
                (c[.hideLive] && ["live","эфиры","прямые эфиры"].contains(name)) || hidden.contains(name) { hide(item) }
        }
    }
    func avatar(_ root: UIView) {
        let c = Model.shared.config
        guard let avatar = owner, let user = obj(avatar,"user"),
              let image = obj(avatar,"avatarImageView") as? UIImageView, !image.bounds.isEmpty else { return }
        let uid = string(user,"userID")
        let manual = c[.myHandle].first.map(account)
        let own = uid != nil && uid == TabLayout.me ||
            manual != nil && manual == string(user,"uniqueIDForShow").map(account)
        if TabLayout.me == nil && manual == nil && c.mine != c.others { return }
        let kind = own ? c.mine:c.others
        let radius = own ? c.myRadius:c.otherRadius
        guard kind != .system else { return }
        style(image,kind:kind,radius:radius)
        for ring in Visible.nodes(root,budget:55) where matches(ring,"TTKAvatarRingView") {
            guard let props = obj(ring,"props"), let colors = obj(props,"gradientColors") as? [UIColor],
                  let width = number(props,"ringWidth")?.doubleValue, !colors.isEmpty, width > 0 else { continue }
            let stroke = CAShapeLayer()
            stroke.fillColor = UIColor.clear.cgColor
            stroke.strokeColor = UIColor.white.cgColor
            stroke.lineWidth = width
            stroke.path = AvatarShape(kind:kind,radius:radius).path(in:ring.bounds.insetBy(dx:width/2,dy:width/2)).cgPath
            let gradient = CAGradientLayer()
            gradient.frame = ring.convert(ring.bounds,to:root)
            gradient.colors = (colors.count == 1 ? colors+colors:colors).map(\.cgColor)
            gradient.mask = stroke
            hide(ring)
            root.layer.addSublayer(gradient)
            rollback.append { gradient.removeFromSuperlayer() }
        }
    }
    private func style(_ view: UIImageView,kind: AvatarStyle,radius: Double) {
        guard kind != .system, view.layer.mask == nil else { return }
        let shape = AvatarShape(kind:kind,radius:radius)
        let mask = CAShapeLayer()
        mask.path = shape.path(in:view.bounds).cgPath
        let oldRadius = view.layer.cornerRadius
        let border = view.layer.borderWidth
        let borderColor = view.layer.borderColor
        view.layer.cornerRadius = 0
        view.layer.mask = mask
        var line: CAShapeLayer?
        if border > 0, let borderColor {
            let stroke = CAShapeLayer()
            stroke.path = shape.path(in:view.bounds.insetBy(dx:border/2,dy:border/2)).cgPath
            stroke.fillColor = nil
            stroke.strokeColor = borderColor
            stroke.lineWidth = border
            view.layer.borderWidth = 0
            view.layer.addSublayer(stroke)
            line = stroke
        }
        rollback.append { [weak view] in
            line?.removeFromSuperlayer()
            guard let layer = view?.layer else { return }
            if layer.mask === mask { layer.mask = nil }
            if layer.cornerRadius == 0 { layer.cornerRadius = oldRadius }
            if layer.borderWidth == 0 && border > 0 { layer.borderWidth = border }
        }
    }
}
