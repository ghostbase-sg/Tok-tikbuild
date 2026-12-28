import UIKit

@MainActor
private final class ChatPreviewCover: UIView, JTDecoration {
    private let picture: Bool
    private let symbol = UIImageView()
    private let title = UILabel()
    init(_ target: UIView,picture: Bool) {
        self.picture = picture
        super.init(frame:target.bounds)
        autoresizingMask = [.flexibleWidth,.flexibleHeight]
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        clipsToBounds = true
        layer.zPosition = 100
        // Replace only the named preview or avatar, preserving the row title,
        // badges, swipe actions, selection area and the host's layout.
        var ancestor: UIView? = target
        while let view = ancestor {
            if let color = view.backgroundColor, color.resolvedColor(with:target.traitCollection).cgColor.alpha >= 0.999 {
                backgroundColor = color
                break
            }
            if view is UICollectionView { break }
            ancestor = view.superview
        }
        if backgroundColor == nil { backgroundColor = .systemBackground }
        if picture {
            symbol.contentMode = .center
            symbol.tintColor = .secondaryLabel
            symbol.backgroundColor = .tertiarySystemFill
            symbol.image = UIImage(systemName:"lock.fill",withConfiguration:
                UIImage.SymbolConfiguration(pointSize:18,weight:.medium))
            symbol.clipsToBounds = true
            addSubview(symbol)
            accessibilityIdentifier = "JerkTok.chatAvatarCover"
        } else {
            title.text = tr("Защищено Face ID","Locked with Face ID")
            title.textColor = .secondaryLabel
            title.font = TypeScale.text(14)
            title.adjustsFontSizeToFitWidth = true
            title.minimumScaleFactor = 0.8
            title.lineBreakMode = .byTruncatingTail
            addSubview(title)
            accessibilityIdentifier = "JerkTok.chatPreviewCover"
        }
    }
    required init?(coder: NSCoder) { nil }
    override func layoutSubviews() {
        super.layoutSubviews()
        if picture {
            let diameter = max(0,min(bounds.width,bounds.height)-2)
            symbol.frame = CGRect(x:bounds.midX-diameter/2,y:bounds.midY-diameter/2,width:diameter,height:diameter)
            symbol.layer.cornerRadius = diameter/2
        } else { title.frame = bounds }
    }
}

extension Effect {
    // All checks use the bound UI model. A reused cell, unrelated inbox item
    // or unresolved account must never be treated as another person's chat.
    func chatPreview(_ container: UIView) {
        guard ChatLock.any, matches(container,"AWEIMChatListCellContainerView") else { return }
        if !applyChatPreview(container) {
            later(0) { effect,item in
                // Only one of the avatar/subtitle views may have existed on
                // the first pass. Do not retain its mask if the row has since
                // been rebound to another conversation.
                effect.undo()
                guard ChatLock.any, let view = item as? UIView, view.window != nil else { return }
                _ = effect.applyChatPreview(view)
            }
        }
    }

    private func applyChatPreview(_ container: UIView) -> Bool {
        guard let cell = obj(container,"cell") as? UICollectionViewCell ?? container.ancestor(UICollectionViewCell.self),
              matches(cell,"AWEIMInboxChatCollectionViewCell"), container.isDescendant(of:cell),
              obj(cell,"chatView") === container, let chat = obj(container,"chat"), let row = obj(cell,"chat"),
              matches(chat,"AWEIMChatModel"), matches(row,"AWEIMChatModel") else { return false }
        if row !== chat {
            guard let linked = obj(chat,"conversation"), obj(row,"conversation") === linked else { return false }
        }
        guard let protected = ChatLock.protectedPreview(chat) else { return false }
        guard protected else { return true }
        if let current = string(obj(container,"viewModel"),"conversationID"),
           current != string(obj(chat,"conversation"),"conversationID") { return false }
        var pending = [container]
        var remaining = 100
        var avatar = false, preview = false
        while let view = pending.popLast(), remaining > 0 {
            remaining -= 1
            if view is JTDecoration || view is UITextField || view is UITextView { continue }
            let name = NSStringFromClass(type(of:view))
            let picture = name == "TikTokIMImplSwift.ChatListAvatarView"
            if picture || name == "TikTokIMImplSwift.ChatListSubtitleView" {
                if picture { avatar = true } else { preview = true }
                guard !view.subviews.contains(where:{ $0 is ChatPreviewCover }) else { continue }
                let hidden = view.accessibilityElementsHidden
                let accessible = view.isAccessibilityElement
                view.accessibilityElementsHidden = true
                view.isAccessibilityElement = false
                rollback.append { [weak view] in
                    guard let view else { return }
                    if view.accessibilityElementsHidden { view.accessibilityElementsHidden = hidden }
                    if !view.isAccessibilityElement { view.isAccessibilityElement = accessible }
                }
                install(ChatPreviewCover(view,picture:picture),in:view)
                continue
            }
            if view is UILabel || view is UIImageView || name == "TikTokIMImplSwift.ChatListTitleView" ||
                name == "TikTokIMImplSwift.ChatListTrailingView" { continue }
            pending.append(contentsOf:view.subviews.prefix(32))
        }
        return avatar && preview
    }
}
