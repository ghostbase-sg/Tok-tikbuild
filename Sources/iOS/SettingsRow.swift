import UIKit

/// A native control above the first section. TikTok retains its data source,
/// index paths, row actions and refresh control.
@MainActor
final class SettingsRow: UIControl, JTDecoration {
    private static let rows = NSMapTable<UIViewController,SettingsRow>(
        keyOptions:[.weakMemory,.objectPointerPersonality],valueOptions:.weakMemory)
    private static let surface = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white:0.118,alpha:1):.white
    }
    private static let pressed = UIColor { traits in
        UIColor(white:traits.userInterfaceStyle == .dark ? 0.18:0.93,alpha:1)
    }
    private weak var screen: UIViewController?
    private let name = UILabel()
    private let glyph = UIImageView()
    private let nextIcon = UIImageView()
    private var positioning = false
    private var justAttached = false

    // UIKit exposes a combined top inset. Track our contribution separately
    // so a host adjustment such as += 12 doesn't reserve another whole row.
    private struct Reservation {
        let initial: CGFloat
        let native: CGFloat
        let extra: CGFloat
        let adjusted: CGFloat
        var total: CGFloat { native + extra }

        func nativeInset(_ observed: CGFloat,atTop: Bool) -> CGFloat {
            if abs(observed-total) < 0.1 { return native }
            // Native refreshes can assign the original inset or clear it.
            if abs(observed-initial) < 0.1 || abs(observed-native) < 0.1 || abs(observed) < 0.1 { return observed }
            // A fresh raw inset may differ from the original after a layout
            // change. Treat it as a reset only if the list has also returned
            // to that origin and most of our reservation is gone.
            if atTop, native >= 0, observed >= 0, observed < extra, total-observed >= extra*0.75 { return observed }
            return observed-extra
        }
    }
    private var reservation: Reservation?
    private var transferableInset: Reservation? {
        guard let old = reservation, let list = superview as? UICollectionView else { return nil }
        // The native list can receive its final inset adjustment between
        // appearances, just before its replacement copies that value.
        let adjusted = list.adjustedContentInset.top
        let atTop = abs(list.contentOffset.y+adjusted) < 1 && !list.isTracking && !list.isDragging && !list.isDecelerating
        let native = old.nativeInset(list.contentInset.top,atTop:atTop)
        return Reservation(initial:old.initial,native:native,extra:old.extra,adjusted:adjusted)
    }

    static func install(in vc: UIViewController) {
        guard vc.isViewLoaded, let list = obj(vc,"collectionView") as? UICollectionView else { return }
        install(in:list,owner:vc)
    }

    static func install(in list: UICollectionView,owner: UIViewController) {
        let existing = list.subviews.first(where:{ $0 is SettingsRow }) as? SettingsRow
        let previous = rows.object(forKey:owner)
        let oldInset = existing == nil ? previous?.transferableInset:nil
        let oldOffset = (previous?.superview as? UICollectionView)?.contentOffset.y
        if let previous, previous !== existing { previous.removeFromSuperview() }
        let row = existing ?? previous ?? SettingsRow(frame:.zero)
        if let prior = row.screen, prior !== owner, rows.object(forKey:prior) === row {
            rows.removeObject(forKey:prior)
        }
        row.screen = owner
        rows.setObject(row,forKey:owner)
        if row.superview !== list {
            row.justAttached = true
            // A replacement collection view may copy the complete old inset.
            // Transfer its accounting only in that case, never across owners.
            if let oldInset, abs(list.contentInset.top-oldInset.total) < 0.1 {
                row.reservation = oldInset
                if let oldOffset, abs(oldOffset-list.contentOffset.y) < 0.1 { row.justAttached = false }
            }
            list.addSubview(row)
        }
        row.position(in:list)
    }

    override init(frame: CGRect) {
        super.init(frame:frame)
        accessibilityIdentifier = "sg.ghostbase.JerkTok.row"
        isAccessibilityElement = true
        accessibilityLabel = "JerkTok"
        accessibilityTraits = .button
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        backgroundColor = Self.surface
        autoresizingMask = .flexibleWidth
        name.text = "JerkTok"
        name.textColor = .label
        name.adjustsFontForContentSizeCategory = true
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.75
        glyph.tintColor = .label
        glyph.contentMode = .center
        nextIcon.contentMode = .center
        nextIcon.image = UIImage(systemName:"chevron.forward",withConfiguration:
            UIImage.SymbolConfiguration(pointSize:13,weight:.medium))
        for child in [glyph,name,nextIcon] as [UIView] {
            child.isUserInteractionEnabled = false
            child.isAccessibilityElement = false
            addSubview(child)
        }
        style()
        addTarget(self,action:#selector(openSettings),for:.touchUpInside)
        addInteraction(UIPointerInteraction(delegate:nil))
    }
    required init?(coder:NSCoder) { nil }

    private func style() {
        let contrast = traitCollection.accessibilityContrast == .high
        name.font = TypeScale.text(16,weight:485)
        glyph.image = UIImage(systemName:"slider.horizontal.3",withConfiguration:
            UIImage.SymbolConfiguration(pointSize:19,weight:contrast ? .regular:.light))?.withRenderingMode(.alwaysTemplate)
        nextIcon.tintColor = contrast ? .secondaryLabel:.tertiaryLabel
        setNeedsLayout()
    }

    private func position(in list: UICollectionView,removing: Bool = false) {
        guard !positioning else { return }
        positioning = true
        defer { positioning = false }
        let offset = list.contentOffset
        let inset = list.contentInset
        let adjusted = list.adjustedContentInset
        let resting = !list.isTracking && !list.isDragging && !list.isDecelerating
        let atTop = abs(offset.y + adjusted.top) < 1
        let wasAtTop = reservation.map { abs(offset.y + $0.adjusted) < 1 } ?? false
        let pin = atTop || wasAtTop || (justAttached && abs(offset.y) < 1)
        let native = reservation?.nativeInset(inset.top,atTop:atTop && resting) ?? inset.top
        let height = max(52,ceil(name.font.lineHeight)+24)
        let extra = removing ? 0:height+12
        let desired = native+extra
        justAttached = false
        if !removing {
            let width = max(0,list.bounds.width-32-max(0,adjusted.left)-max(0,adjusted.right))
            let rect = CGRect(x:16,y:-height-6,width:width,height:height)
            if frame != rect { frame = rect }
            accessibilityLanguage = Model.shared.ru ? "ru":"en"
            accessibilityHint = tr("Открывает настройки JerkTok","Opens JerkTok settings")
        }
        let changed = abs(inset.top-desired) >= 0.1
        if changed {
            var next = inset
            next.top = desired
            list.contentInset = next
        }
        let top = list.adjustedContentInset.top
        reservation = removing ? nil:Reservation(initial:reservation?.initial ?? native,native:native,extra:extra,adjusted:top)
        guard resting, pin || changed else { return }
        let target = CGPoint(x:offset.x,y:pin ? -top:offset.y)
        if list.contentOffset != target { list.setContentOffset(target,animated:false) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        glyph.frame = CGRect(x:rtl ? bounds.width-40:16,y:bounds.midY-12,width:24,height:24)
        nextIcon.frame = CGRect(x:rtl ? 16:bounds.width-32,y:bounds.midY-9,width:16,height:18)
        name.frame = CGRect(x:rtl ? 40:51,y:0,width:max(0,bounds.width-91),height:bounds.height)
    }
    override func willMove(toSuperview newSuperview: UIView?) {
        if let list = superview as? UICollectionView, list !== newSuperview, reservation != nil {
            position(in:list,removing:true)
        }
        super.willMove(toSuperview:newSuperview)
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, let list = superview as? UICollectionView { position(in:list) }
    }
    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if previous?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory ||
            previous?.accessibilityContrast != traitCollection.accessibilityContrast {
            style()
            if let list = superview as? UICollectionView { position(in:list) }
        }
    }
    override var isHighlighted: Bool {
        didSet {
            let shade = isHighlighted ? Self.pressed:Self.surface
            UIView.animate(withDuration:UIAccessibility.isReduceMotionEnabled || isHighlighted ? 0:0.16,
                           delay:0,options:[.allowUserInteraction,.beginFromCurrentState]) { self.backgroundColor = shade }
        }
    }
    override func accessibilityActivate() -> Bool { presentSettings() }
    @objc private func openSettings() { _ = presentSettings() }
    private func presentSettings() -> Bool {
        guard let screen, Self.rows.object(forKey:screen) === self, isEnabled, displayed,
              let window, window.isKeyWindow, let root = screen.viewIfLoaded, root.window === window,
              isDescendant(of:root), !screen.isBeingDismissed, !screen.isMovingFromParent,
              screen.presentedViewController == nil, Host.instance.presented == nil else { return false }
        Host.instance.present(from:screen)
        return Host.instance.presented?.presentingViewController != nil
    }
}
