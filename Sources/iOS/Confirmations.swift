import UIKit
import SwiftUI

extension Flag {
    var confirmText: (symbol:String,question:String,verb:String) {
        switch self {
        case .likeVideo: return ("heart.fill",tr("Поставить лайк видео?","Like this video?"),tr("Нравится","Like"))
        case .likeComment: return ("heart.text.square.fill",tr("Поставить лайк комментарию?","Like this comment?"),tr("Нравится","Like"))
        case .favorite: return ("bookmark.fill",tr("Добавить в избранное?","Add to Favorites?"),tr("Добавить","Add"))
        case .follow: return ("person.badge.plus",tr("Подписаться на автора?","Follow this creator?"),tr("Подписаться","Follow"))
        case .unfollow: return ("person.badge.minus",tr("Отписаться от автора?","Unfollow this creator?"),tr("Отписаться","Unfollow"))
        case .repost: return ("arrow.2.squarepath",tr("Сделать репост?","Repost this video?"),tr("Сделать репост","Repost"))
        case .comment: return ("text.bubble.fill",tr("Опубликовать комментарий?","Post this comment?"),tr("Опубликовать","Post"))
        case .send: return ("paperplane.fill",tr("Отправить видео?","Send this video?"),tr("Отправить","Send"))
        default: return ("checkmark",title+"?",tr("Подтвердить","Confirm"))
        }
    }
}

struct ConfirmationCard: View {
    let flag: Flag
    let creator: String?
    let answer: (Bool) -> Void
    @Environment(\.colorScheme) var scheme
    @Environment(\.sizeCategory) var size
    var body: some View {
        let copy = flag.confirmText
        let color = flag == .unfollow ? Color(red:0.80,green:0.09,blue:0.20):Model.shared.config.tint
        let textColor = flag == .unfollow ? Color.white:Model.shared.config.contrastOnTint
        VStack(spacing:0) {
            Image(systemName:copy.symbol).font(.system(size:25,weight:.semibold)).foregroundColor(color)
                .frame(width:54,height:54).background(color.opacity(0.115),in:Circle()).accessibilityHidden(true)
            Text(copy.question).tokFont(19,weight:700)
                .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
                .padding(.top,14).padding(.horizontal,4).accessibilityAddTraits(.isHeader)
            if let creator {
                Text(creator).font(.subheadline).foregroundColor(.secondary).lineLimit(1).truncationMode(.middle).padding(.top,5)
            }
            Button { answer(true) } label: {
                Text(copy.verb).tokFont(16,weight:650).foregroundColor(textColor)
                    .padding(.vertical,12).frame(maxWidth:.infinity,minHeight:48)
                    .background(color,in:RoundedRectangle(cornerRadius:11,style:.continuous))
            }.buttonStyle(.plain).padding(.top,21)
                .accessibilityIdentifier("JerkTok.confirm.\(flag.rawValue).accept")
            Button(role:.cancel) { answer(false) } label: {
                Text(tr("Отмена","Cancel")).tokFont(16,weight:550).foregroundColor(.primary)
                    .frame(maxWidth:.infinity,minHeight:50).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityIdentifier("JerkTok.confirm.\(flag.rawValue).cancel")
        }.padding(.horizontal,18).padding(.top,24).padding(.bottom,5)
            .background(scheme == .dark ? Color(white:0.14):Color.white,in:RoundedRectangle(cornerRadius:21,style:.continuous))
            .frame(maxWidth:size.isAccessibilityCategory ? 400:314)
    }
}

struct ConfirmationPanel: View {
    let flag: Flag
    let creator: String?
    let decide: (Bool) -> Void
    @Environment(\.accessibilityReduceMotion) var reduced
    @State private var entered = false
    var body: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea().onTapGesture { decide(false) }.accessibilityHidden(true)
            GeometryReader { geo in
                ScrollView(showsIndicators:false) {
                    ConfirmationCard(flag:flag,creator:creator,answer:decide)
                        .padding(20).frame(maxWidth:.infinity,minHeight:geo.size.height)
                        .scaleEffect(reduced || entered ? 1:0.94)
                        .background(Color.clear.contentShape(Rectangle()).onTapGesture { decide(false) })
                }
            }
        }
        .onAppear { withAnimation(reduced ? nil:.spring(response:0.25,dampingFraction:0.82)) { entered = true } }
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.didEnterBackgroundNotification)) { _ in decide(false) }
        .accessibilityAction(.escape) { decide(false) }
    }
}

@MainActor
private final class PendingDecision {
    weak var controller: UIViewController?
    var onCommit: (() -> Void)?
    private var done = false
    func finish(_ accepted: Bool) {
        guard !done else { return }
        done = true
        let commit = accepted ? onCommit:nil
        onCommit = nil
        controller?.dismiss(animated:UIApplication.shared.applicationState == .active) {
            if UIApplication.shared.applicationState == .active { commit?() }
        }
    }
}

@MainActor
enum Confirmations {
    private static var committed: Flag?
    private static weak var current: PendingDecision?
    private static func subject(_ sender: NSObject,_ flag: Flag) -> NSObject? {
        switch flag {
        case .likeVideo,.favorite,.repost,.comment:
            // Some components carry their own post, including an independently
            // displayed repost bubble or comment editor. Resolve that one first.
            if let own = obj(sender,"aweme") ?? obj(sender,"model"), matches(own,"AWEAwemeModel") { return own }
            guard flag != .comment, let host = Host.instance.post, let root = host.viewIfLoaded, root.displayed,
                  let post = obj(host,"model"), matches(post,"AWEAwemeModel") else { return nil }
            if flag == .repost {
                guard let view = sender as? UIView, view.isDescendant(of:root) else { return nil }
            }
            return post
        case .likeComment: return obj(sender,"commentModel") ?? obj(sender,"comment")
        case .follow,.unfollow: return obj(sender,"user") ?? obj(sender,"currentUser")
        default: return nil
        }
    }
    private static func identity(_ subject: NSObject?,_ flag: Flag) -> String? {
        switch flag {
        case .likeVideo,.favorite,.repost,.comment: return string(subject,"itemID")
        case .likeComment: return string(subject,"commentID")
        case .follow,.unfollow: return string(subject,"userID")
        default: return nil
        }
    }
    private static func actionState(_ subject: NSObject?,_ flag: Flag) -> Int? {
        switch flag {
        case .likeVideo,.likeComment: return number(subject,"userDigged")?.intValue
        case .favorite: return number(subject,"userFavorited")?.intValue
        case .repost: return number(obj(subject,"upvoteInfo"),"userUpvoted")?.intValue
        case .follow,.unfollow: return number(subject,"followStatus")?.intValue
        default: return nil
        }
    }
    static func route(_ sender: NSObject,_ action: String,_ next: JTContinuation) {
        let c = Model.shared.config
        if action == "double" && c[.noDouble] { return }
        if c.filtersFeed, Effect.coveredAction(sender) { return }
        guard let flag = Flag(rawValue:action == "double" ? "likeVideo":action),
              flag != committed, c[flag] else { next.resume(); return }
        let item = subject(sender,flag)
        let targetID = identity(item,flag)
        let state = actionState(item,flag)
        if [.likeVideo,.likeComment,.favorite,.repost].contains(flag), state == 1 { next.resume(); return }
        guard current == nil, UIApplication.shared.applicationState == .active,
              let source = Host.instance.top, !(source is UIAlertController),
              !source.isBeingDismissed, source.presentedViewController == nil,
              let window = source.viewIfLoaded?.window, window.isKeyWindow else { return }
        let user = flag == .follow || flag == .unfollow ? item:obj(item,"author")
        let name = string(user,"uniqueIDForShow").map { "@"+account($0) }.flatMap { Recognition.isHandle($0) ? $0:nil }
        let decision = PendingDecision()
        decision.onCommit = { [weak source,weak window] in
            guard let source, let window, window.isKeyWindow, Host.instance.top === source,
                  source.viewIfLoaded?.window === window, source.viewIfLoaded?.displayed == true,
                  !source.isBeingDismissed, !source.isMovingFromParent,
                  source.presentedViewController == nil, Model.shared.config[flag],
                  !Model.shared.config.filtersFeed || !Effect.coveredAction(sender) else { return }
            let currentItem = subject(sender,flag)
            guard currentItem === item, identity(currentItem,flag) == targetID, actionState(currentItem,flag) == state else {
                Notice.show(tr("Объект изменился. Действие отменено.","The item changed. Action cancelled."),in:source.viewIfLoaded)
                return
            }
            if let view = sender as? UIView, !view.displayed || view.window !== window { return }
            if let vc = sender as? UIViewController, vc.viewIfLoaded?.window !== window { return }
            committed = flag
            defer { committed = nil }
            next.resume()
        }
        let panel = ConfirmationPanel(flag:flag,creator:name) { decision.finish($0) }
        let controller = UIHostingController(rootView:panel)
        controller.modalPresentationStyle = .overFullScreen
        controller.modalTransitionStyle = .crossDissolve
        controller.view.backgroundColor = .clear
        controller.view.accessibilityViewIsModal = true
        decision.controller = controller
        current = decision
        source.present(controller,animated:true)
    }
}
