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
        let color = flag == .unfollow ? Color.red:Model.shared.config.accent.color
        VStack(spacing:0) {
            Image(systemName:copy.symbol).font(.system(size:25,weight:.semibold)).foregroundColor(color)
                .frame(width:54,height:54).background(color.opacity(0.115),in:Circle()).accessibilityHidden(true)
            Text(copy.question).font(Font(TypeScale.text(19,weight:700)))
                .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
                .padding(.top,14).padding(.horizontal,4).accessibilityAddTraits(.isHeader)
            if let creator {
                Text(creator).font(.subheadline).foregroundColor(.secondary).lineLimit(1).truncationMode(.middle).padding(.top,5)
            }
            Button { answer(true) } label: {
                Text(copy.verb).font(Font(TypeScale.text(16,weight:650))).foregroundColor(.white)
                    .padding(.vertical,12).frame(maxWidth:.infinity,minHeight:48)
                    .background(color,in:RoundedRectangle(cornerRadius:11,style:.continuous))
            }.buttonStyle(.plain).padding(.top,21)
            Button(role:.cancel) { answer(false) } label: {
                Text(tr("Отмена","Cancel")).font(Font(TypeScale.text(16,weight:550))).foregroundColor(.primary)
                    .frame(maxWidth:.infinity,minHeight:50).contentShape(Rectangle())
            }.buttonStyle(.plain)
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
        controller?.dismiss(animated:true) {
            if UIApplication.shared.applicationState == .active { commit?() }
        }
    }
}

@MainActor
enum Confirmations {
    private static var committed: Flag?
    private static weak var current: PendingDecision?
    static func route(_ sender: NSObject,_ action: String,_ next: JTContinuation) {
        let c = Model.shared.config
        if action == "double" && c[.noDouble] { return }
        guard let flag = Flag(rawValue:action == "double" ? "likeVideo":action),
              flag != committed, c[flag] else { next.resume(); return }
        let hasPost = [.likeVideo,.favorite,.repost].contains(flag)
        func subject() -> NSObject? {
            switch flag {
            case .likeVideo,.favorite,.repost: return obj(Host.instance.post,"model")
            case .likeComment: return obj(sender,"commentModel") ?? obj(sender,"comment")
            case .follow,.unfollow: return obj(sender,"user") ?? obj(sender,"currentUser")
            default: return nil
            }
        }
        let item = subject()
        let postID = hasPost ? string(item,"itemID"):nil
        if ((flag == .likeVideo || flag == .likeComment) && yes(item,"userDigged"))
            || (flag == .favorite && yes(item,"userFavorited"))
            || (flag == .repost && yes(obj(item,"upvoteInfo"),"userUpvoted")) { next.resume(); return }
        guard current?.controller?.presentingViewController == nil,
              let source = Host.instance.top, !(source is UIAlertController),
              !source.isBeingDismissed, let window = source.viewIfLoaded?.window else { return }
        let user = flag == .follow || flag == .unfollow ? item:obj(item,"author")
        let name = string(user,"uniqueIDForShow").map { "@"+account($0) }.flatMap { Recognition.isHandle($0) ? $0:nil }
        let decision = PendingDecision()
        decision.onCommit = { [weak source,weak window] in
            guard let source, let window, source.viewIfLoaded?.window === window, !source.isBeingDismissed,
                  Model.shared.config[flag], subject() === item else { return }
            if let view = sender as? UIView, !view.displayed { return }
            if let vc = sender as? UIViewController, vc.viewIfLoaded?.window !== window { return }
            if let postID, string(obj(Host.instance.post,"model"),"itemID") != postID { return }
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
