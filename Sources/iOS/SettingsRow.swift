import UIKit
import SwiftUI

/// A single native control above the first section. TikTok keeps its data
/// source, index paths, row actions, refresh behaviour and scroll position.
@MainActor
final class SettingsRow: UIControl, JTDecoration {
    private static let id = "sg.ghostbase.JerkTok.row"
    private weak var screen: UIViewController?
    private let name = UILabel()
    private let badge = UIImageView()
    private let nextIcon = UIImageView()
    private var originalTop: CGFloat?
    private var reserved: CGFloat = 0
    private var positioning = false

    static func install(in vc: UIViewController) {
        guard vc.isViewLoaded, let list = obj(vc,"collectionView") as? UICollectionView else { return }
        install(in:list,owner:vc)
    }

    static func install(in list: UICollectionView,owner: UIViewController) {
        let row: SettingsRow
        if let found = list.subviews.first(where:{ $0 is SettingsRow }) as? SettingsRow {
            row = found
        } else {
            row = SettingsRow(frame:.zero)
            list.addSubview(row)
        }
        row.screen = owner
        row.position(in:list)
    }

    override init(frame: CGRect) {
        super.init(frame:frame)
        accessibilityIdentifier = Self.id
        isAccessibilityElement = true
        accessibilityLabel = "JerkTok"
        accessibilityTraits = .button
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        backgroundColor = .secondarySystemGroupedBackground
        autoresizingMask = .flexibleWidth
        name.text = "JerkTok"
        name.textColor = .label
        name.adjustsFontForContentSizeCategory = true
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.75
        nextIcon.image = UIImage(systemName:"chevron.forward",withConfiguration:
            UIImage.SymbolConfiguration(pointSize:14,weight:.semibold))
        nextIcon.tintColor = .tertiaryLabel
        for child in [badge,name,nextIcon] as [UIView] {
            child.isUserInteractionEnabled = false
            addSubview(child)
        }
        style()
        addTarget(self,action:#selector(openSettings),for:.touchUpInside)
        addInteraction(UIPointerInteraction(delegate:nil))
    }
    required init?(coder:NSCoder) { nil }

    private func style() {
        name.font = TypeScale.text(16,weight:540)
        accessibilityHint = tr("Открыть настройки JerkTok","Open JerkTok settings")
        let size = CGSize(width:24,height:24)
        let path = Signature.Monogram().path(in:CGRect(x:1,y:1,width:22,height:22)).cgPath
        let traits = traitCollection
        badge.image = UIGraphicsImageRenderer(size:size).image { renderer in
            let context = renderer.cgContext
            for (shade,x,y) in [(UIColor(TokPalette.ice),-0.9,-0.75),(UIColor(TokPalette.coral),1.0,0.9),
                                (UIColor.label,0.0,0.0)] {
                context.saveGState()
                context.translateBy(x:x,y:y)
                context.addPath(path)
                context.setFillColor(shade.resolvedColor(with:traits).cgColor)
                context.fillPath()
                context.restoreGState()
            }
        }
        setNeedsLayout()
    }

    private func position(in list: UICollectionView) {
        guard !positioning else { return }
        positioning = true
        defer { positioning = false }
        let before = list.contentInset.top
        if originalTop == nil || abs(before - ((originalTop ?? 0) + reserved)) > 0.5 {
            // A native refresh can reset the original content inset.
            originalTop = before
        }
        let atTop = !list.isTracking && !list.isDecelerating &&
            (list.contentOffset.y <= -list.adjustedContentInset.top + 2 ||
             (reserved == 0 && abs(list.contentOffset.y) < 1))
        let height = max(52,ceil(name.font.lineHeight)+24)
        reserved = height + 12
        let desired = (originalTop ?? 0)+reserved
        let rect = CGRect(x:16,y:-height-6,width:max(0,list.bounds.width-32),height:height)
        if frame != rect { frame = rect }
        if abs(before-desired) > 0.5 {
            var inset = list.contentInset
            inset.top = desired
            list.contentInset = inset
            if atTop { list.setContentOffset(CGPoint(x:list.contentOffset.x,y:-list.adjustedContentInset.top),animated:false) }
        }
        accessibilityHint = tr("Открыть настройки JerkTok","Open JerkTok settings")
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        badge.frame = CGRect(x:rtl ? bounds.width - 39:15,y:bounds.midY-12,width:24,height:24)
        nextIcon.frame = CGRect(x:rtl ? 16:bounds.width-26,y:bounds.midY-8,width:10,height:16)
        name.frame = CGRect(x:rtl ? 40:51,y:0,width:max(0,bounds.width-91),height:bounds.height)
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, let list = superview as? UICollectionView { position(in:list) }
    }
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory ||
            traitCollection.hasDifferentColorAppearance(comparedTo:previousTraitCollection) {
            style()
            if let list = superview as? UICollectionView { position(in:list) }
        }
    }
    override var isHighlighted: Bool {
        didSet {
            let shade = isHighlighted ? UIColor.tertiarySystemFill:UIColor.secondarySystemGroupedBackground
            UIView.animate(withDuration:UIAccessibility.isReduceMotionEnabled || isHighlighted ? 0:0.16,
                           delay:0,options:[.allowUserInteraction,.beginFromCurrentState]) { self.backgroundColor = shade }
        }
    }
    override func accessibilityActivate() -> Bool {
        guard screen != nil else { return false }
        openSettings()
        return true
    }
    @objc private func openSettings() {
        guard let screen, screen.viewIfLoaded?.window === window, displayed else { return }
        Host.instance.present(from:screen)
    }
}
