import UIKit

// Supply the four 48.3.0 element accessors. Use the same synchronous Host
// events, UIKit controls and Core Animation layers as a reused feed card.
@MainActor
enum FeedButtonChecks {
    @MainActor private final class Elements: NSObject {
        @objc var i18nTitleButton: UIView?
        @objc var commentButton: UIView?
        @objc var favoriteButton: UIView?
        @objc var shareButton: UIView?
    }

    private final class Button: UIControl {
        @objc let containerView = UIView(frame:CGRect(x:0,y:0,width:48,height:44))
        @objc var buttonImageView = UIImageView(frame:CGRect(x:4,y:2,width:40,height:40))
        @objc let badgeImageView = UIImageView()
        @objc var label = UILabel(frame:CGRect(x:0,y:44,width:48,height:18))

        func prepare(_ index:Int) {
            frame = CGRect(x:10,y:10+index*68,width:48,height:62)
            addSubview(containerView)
            containerView.addSubview(buttonImageView)
            badgeImageView.isHidden = true
            addSubview(badgeImageView)
            label.text = ["12.5K","530","1,5 млн","7"][index]
            label.alpha = 0.75
            addSubview(label)
        }
    }

    static func run(_ window:UIWindow) {
        let prior = Model.shared.config
        let root = UIView(frame:window.bounds)
        defer {
            root.removeFromSuperview()
            Model.shared.config = prior
            FeedButtons.refresh()
        }
        let host = Host.instance
        let elements = Elements()
        let like = Button(), comment = Button(), save = Button(), share = Button()
        elements.i18nTitleButton = like
        elements.commentButton = comment
        elements.favoriteButton = save
        elements.shareButton = share
        let buttons = [like,comment,save,share]
        let roles = ["likes","comments","saves","shares"]
        func configure(_ flags:[Flag]) {
            var config = Settings()
            for flag in flags { config[flag] = true }
            Model.shared.config = config
            FeedButtons.refresh()
        }
        configure([.likeCount,.commentCount,.saveCount,.shareCount])
        for (index,button) in buttons.enumerated() {
            button.prepare(index)
            root.addSubview(button)
            host.receive(elements,roles[index])
            // No dispatch, timer or window attachment before this assertion.
            precondition(button.window == nil && button.label.alpha == 0 && !button.label.isHidden)
            precondition(!button.isHidden && !button.containerView.isHidden && button.isUserInteractionEnabled)
        }
        window.addSubview(root)
        for button in buttons {
            precondition(button.window === window && button.label.alpha == 0)
            let animation = CABasicAnimation(keyPath:"opacity")
            animation.fromValue = 0
            animation.toValue = 1
            animation.duration = 10
            button.label.alpha = 0.625
            button.label.layer.add(animation,forKey:"host.counter")
            // A write *between* layout callbacks cannot flash the count.
            precondition(button.label.layer.mask?.opacity == 0)
            host.receive(button,"buttonLayout")
            precondition(button.label.alpha == 0 && button.label.layer.animation(forKey:"host.counter") != nil)
            button.label.layer.removeAnimation(forKey:"host.counter")
        }

        let old = like.label
        old.removeFromSuperview()
        like.label = UILabel(frame:old.frame)
        like.label.alpha = 0.5
        host.receive(like,"buttonLayout") // setLabel: before addSubview
        precondition(old.alpha == 0.625 && old.layer.mask == nil && like.label.alpha == 0)
        like.addSubview(like.label)
        like.label.text = "24"
        let nativeMask = CALayer()
        comment.label.layer.mask = nativeMask
        comment.label.isHidden = true
        configure([.likes,.saveCount,.shares,.shareCount])
        precondition(!like.isHidden && !like.isUserInteractionEnabled && like.buttonImageView.isHidden)
        precondition(like.label.alpha == 0.5 && like.label.layer.mask == nil)
        precondition(comment.label.alpha == 0.625 && comment.label.layer.mask === nativeMask && comment.label.isHidden)
        precondition(!save.isHidden && save.label.alpha == 0 && !save.buttonImageView.isHidden)
        precondition(share.isHidden)

        // A layout transition moves the count into the old icon wrapper.
        like.containerView.addSubview(like.label)
        let oldIcon = like.buttonImageView
        oldIcon.removeFromSuperview()
        like.buttonImageView = UIImageView(frame:oldIcon.frame)
        like.containerView.addSubview(like.buttonImageView)
        host.receive(like,"buttonLayout")
        precondition(!like.containerView.isHidden && like.buttonImageView.isHidden && !oldIcon.isHidden)

        // A recycled button changes role while the next cell is offscreen.
        like.removeFromSuperview()
        elements.favoriteButton = like
        host.receive(elements,"saves")
        precondition(!like.buttonImageView.isHidden && like.label.alpha == 0 && like.isUserInteractionEnabled)
        root.addSubview(like)
        configure([])
        for button in buttons {
            precondition(!button.isHidden && !button.containerView.isHidden && !button.buttonImageView.isHidden)
            precondition(button.badgeImageView.isHidden && button.isUserInteractionEnabled)
            precondition(button.label.alpha == (button === like ? 0.5:0.625))
        }
        like.label.alpha = 0.375
        host.receive(like,"buttonLayout")
        precondition(like.label.alpha == 0.375 && like.label.layer.mask == nil)
    }
}
