import UIKit

// UIKit checks for the geometry boundary. Only the host's object graph and
// lifecycle events are supplied here; layer animation and layout run on iOS.
@MainActor
enum CommentLayoutChecks {
    private final class Card: UIViewController {
        @objc var model = NSObject()
        @objc var videoController: NSObject?
    }

    @MainActor
    private final class Player: NSObject {
        @objc var model = NSObject()
        @objc let playerContainerView = UIView()
        @objc let playerView = UIView()
        @objc var isCommentPanelShowing = false
    }

    static func run(_ window:UIWindow) async {
        let previous = Model.shared.config
        let original = Host.instance.post
        let card = Card()
        let panel = Card()
        let player = Player()
        player.model = card.model
        panel.model = card.model
        let box = player.playerContainerView
        let movie = player.playerView
        let root = card.view!
        root.frame = window.bounds
        root.backgroundColor = .black
        box.frame = root.bounds.insetBy(dx:0,dy:52)
        movie.frame = box.bounds
        movie.backgroundColor = .red
        box.addSubview(movie)
        let sharedContainer = UIView(frame:root.bounds)
        sharedContainer.addSubview(box)
        sharedContainer.addSubview(UILabel())
        root.addSubview(sharedContainer)
        let sheet = panel.view!
        sheet.frame = CGRect(x:0,y:root.bounds.midY,width:root.bounds.width,height:root.bounds.height/2)
        sheet.backgroundColor = .white.withAlphaComponent(0.55)
        let keyboardField = UITextField(frame:CGRect(x:12,y:14,width:180,height:44))
        sheet.addSubview(keyboardField)
        root.addSubview(sheet)
        window.addSubview(root)
        defer {
            CommentLayout.reset()
            root.removeFromSuperview()
            Host.instance.post = original
            Model.shared.config = previous
        }
        Host.instance.post = card
        Model.shared.config[.noShift] = true
        window.layoutIfNeeded()
        box.transform = CGAffineTransform(scaleX:0.97,y:0.97)
        let originalTransform = box.transform
        let originalBounds = box.bounds
        let originalCenter = box.center
        let movieCenter = movie.center
        let originalInsets = root.safeAreaInsets
        let native = CABasicAnimation(keyPath:"opacity")
        native.fromValue = 1
        native.toValue = 1
        native.duration = 20
        box.layer.add(native,forKey:"native.opacity")
        let hasHold: (UIView) -> Bool = { view in
            (view.layer.animationKeys() ?? []).contains { $0.hasPrefix("JerkTok.comment.") }
        }
        CommentLayout.receive(player,"commentPlayer")
        let unrelated = Card()
        CommentLayout.receive(unrelated,"commentOpening")
        box.center.y -= 32
        CommentLayout.receive(unrelated,"commentLayout")
        precondition(!hasHold(box))
        box.center = originalCenter

        CommentLayout.receive(panel,"commentOpening")
        player.isCommentPanelShowing = true
        CommentLayout.receive(player,"commentPanelState")
        UIView.animate(withDuration:0.08) {
            box.center.y -= 135
            box.bounds.size.height -= 34
            box.transform = CGAffineTransform(scaleX:0.58,y:0.58)
        }
        CommentLayout.receive(player,"commentTransform")
        CommentLayout.receive(panel,"discussion")
        precondition(hasHold(box) && !hasHold(root) && !hasHold(sheet))
        precondition(box.center.y == originalCenter.y-135 && box.bounds.height == originalBounds.height-34)
        try? await Task.sleep(nanoseconds:180_000_000)
        guard let rendered = box.layer.presentation() else { fatalError("Missing live player presentation") }
        let shown = CATransform3DGetAffineTransform(rendered.transform)
        precondition(abs(shown.a-originalTransform.a) < 0.001 && abs(shown.d-originalTransform.d) < 0.001)
        precondition(abs(rendered.bounds.height-originalBounds.height) < 0.5)
        precondition(abs(rendered.position.y-originalCenter.y) < 0.5)

        // A late position-only shift inside a second layer has no scale or
        // panel callback. Let the actual layer observation drive the repair.
        movie.center.y -= 42
        keyboardField.center.y += 14
        sheet.center.y -= 95
        let keyboardPosition = keyboardField.center
        let panelPosition = sheet.center
        try? await Task.sleep(nanoseconds:110_000_000)
        precondition(hasHold(movie) && movie.center.y == movieCenter.y-42)
        precondition(abs((movie.layer.presentation()?.position.y ?? -1)-movieCenter.y) < 0.5)
        precondition(sheet.center == panelPosition && keyboardField.center == keyboardPosition)
        precondition(sheet.backgroundColor == UIColor.white.withAlphaComponent(0.55))
        precondition(root.safeAreaInsets == originalInsets && !hasHold(keyboardField))
        // The feed can also move an ancestor shared with unrelated controls.
        // Only the outer media surface may offset this second displacement.
        sharedContainer.transform = CGAffineTransform(translationX:0,y:-35)
        CommentLayout.receive(panel,"commentLayout")
        try? await Task.sleep(nanoseconds:90_000_000)
        precondition(abs((box.layer.presentation()?.position.y ?? -1)-originalCenter.y-35) < 0.5)
        precondition(abs((movie.layer.presentation()?.position.y ?? -1)-movieCenter.y) < 0.5)
        precondition(!hasHold(sharedContainer) && sharedContainer.transform.ty == -35)
        sharedContainer.transform = .identity
        CommentLayout.receive(panel,"commentLayout")
        let adjusted = box.layer.animation(forKey:"JerkTok.comment.position") as? CABasicAnimation
        precondition((adjusted?.toValue as? NSValue)?.cgPointValue == originalCenter)
        CommentLayout.retire(panel)
        precondition(!hasHold(box) && !hasHold(movie) && box.layer.animation(forKey:"native.opacity") != nil)
        precondition(box.center.y == originalCenter.y-135 && movie.center.y == movieCenter.y-42)

        // A swipe closes the panel, then opening it again must take the
        // newly settled position instead of replaying the old geometry.
        player.isCommentPanelShowing = false
        box.center = CGPoint(x:originalCenter.x,y:originalCenter.y+6)
        box.bounds = originalBounds
        box.transform = originalTransform
        movie.center = movieCenter
        CommentLayout.prepare(card)
        CommentLayout.receive(panel,"commentOpening")
        box.center.y -= 80
        CommentLayout.receive(panel,"commentLayout")
        let pin = box.layer.animation(forKey:"JerkTok.comment.position") as? CABasicAnimation
        let expected = (pin?.toValue as? NSValue)?.cgPointValue
        precondition(expected?.y == originalCenter.y+6)
        Model.shared.config[.noShift] = false
        CommentLayout.reset()
        precondition(!hasHold(box) && box.center.y == originalCenter.y+6-80)
        CommentLayout.receive(panel,"commentLayout")
        precondition(!hasHold(box))

        // A reused post must stop receiving pending callbacks immediately.
        Model.shared.config[.noShift] = true
        card.videoController = player
        CommentLayout.prepare(card)
        CommentLayout.receive(panel,"commentOpening")
        box.center.y -= 21
        CommentLayout.receive(panel,"commentLayout")
        precondition(hasHold(box))
        card.model = NSObject()
        CommentLayout.prepare(card)
        CommentLayout.receive(panel,"discussion")
        try? await Task.sleep(nanoseconds:80_000_000)
        precondition(!hasHold(box) && !hasHold(movie))
    }
}
