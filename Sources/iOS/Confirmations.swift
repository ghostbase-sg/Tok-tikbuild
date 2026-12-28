import UIKit

@MainActor
enum Confirmations {
    static var committed: Flag?
    static var active = false
    static func route(_ sender: NSObject,_ action: String,_ next: JTContinuation) {
        let c = Model.shared.config
        if action == "double" && c[.noDouble] { return }
        guard let flag = Flag(rawValue:action == "double" ? "likeVideo":action),
              flag != committed, c[flag] else { next.resume(); return }
        let post = Host.instance.post
        let postID = string(obj(post,"model"),"itemID")
        func subject() -> NSObject? {
            switch flag {
            case .likeVideo,.favorite: return obj(post,"model")
            case .likeComment: return obj(sender,"commentModel") ?? obj(sender,"comment")
            case .follow,.unfollow: return obj(sender,"user")
            default: return nil
            }
        }
        let model = subject()
        if ((flag == .likeVideo || flag == .likeComment) && yes(model,"userDigged"))
            || (flag == .favorite && yes(model,"userFavorited")) { next.resume(); return }
        guard !active, let vc = Host.instance.top, !(vc is UIAlertController),
              !vc.isBeingDismissed, vc.viewIfLoaded?.window != nil else { return }
        active = true
        let alert = UIAlertController(title:flag.title + "?",message:nil,preferredStyle:.alert)
        alert.addAction(UIAlertAction(title:tr("Отмена","Cancel"),style:.cancel) { _ in active = false })
        alert.addAction(UIAlertAction(title:tr("Подтвердить","Confirm"),style:.default) { [weak vc] _ in
            active = false
            guard vc?.viewIfLoaded?.window != nil, Model.shared.config[flag], subject() === model else { return }
            if let v = sender as? UIView, !v.displayed { return }
            if [.likeVideo,.favorite,.repost].contains(flag), let postID,
               string(obj(Host.instance.post,"model"),"itemID") != postID { return }
            committed = flag
            defer { committed = nil }
            next.resume()
        })
        vc.present(alert,animated:true)
    }
}
