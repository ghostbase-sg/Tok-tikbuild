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
    var withdrawRequest = false
    let answer: (Bool) -> Void
    @Environment(\.colorScheme) var scheme
    @Environment(\.sizeCategory) var size
    var body: some View {
        let copy = flag.confirmText
        let color = flag == .unfollow ? Color(red:0.80,green:0.09,blue:0.20):Model.shared.config.tint
        let icon = flag == .unfollow ? (scheme == .dark ? TokPalette.coral:color):Model.shared.config.readableTint
        let textColor = flag == .unfollow ? Color.white:Model.shared.config.contrastOnTint
        VStack(spacing:0) {
            Image(systemName:copy.symbol).font(.system(size:24,weight:.semibold)).foregroundColor(icon)
                .frame(width:52,height:52).background(icon.opacity(0.10),in:Circle()).accessibilityHidden(true)
            Text(withdrawRequest ? tr("Отозвать запрос на подписку?","Withdraw follow request?"):copy.question).tokFont(19,weight:700)
                .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
                .padding(.top,14).padding(.horizontal,4).accessibilityAddTraits(.isHeader)
            if let creator {
                // In the share sheet this handle belongs to the post author.
                // A bare handle here would look like the selected recipient.
                Text(flag == .send ? tr("Автор видео — \(creator)","Video by \(creator)"):creator)
                    .tokFont(15,weight:485).foregroundColor(TokPalette.detail)
                    .lineLimit(1).truncationMode(.middle).padding(.top,5)
            }
            Button { answer(true) } label: {
                Text(withdrawRequest ? tr("Отозвать","Withdraw"):copy.verb).tokFont(16,weight:650).foregroundColor(textColor)
                    .padding(.vertical,12).frame(maxWidth:.infinity,minHeight:48)
                    .background(color,in:RoundedRectangle(cornerRadius:11,style:.continuous))
            }.buttonStyle(RowPress()).padding(.top,21)
                .accessibilityIdentifier("JerkTok.confirm.\(flag.rawValue).accept")
            Button(role:.cancel) { answer(false) } label: {
                Text(tr("Отмена","Cancel")).tokFont(16,weight:550).foregroundColor(.primary)
                    .frame(maxWidth:.infinity,minHeight:50).contentShape(Rectangle())
            }.buttonStyle(RowPress())
                .accessibilityIdentifier("JerkTok.confirm.\(flag.rawValue).cancel")
        }.padding(.horizontal,18).padding(.top,24).padding(.bottom,5)
            .background(TokPalette.surface(scheme),in:RoundedRectangle(cornerRadius:20,style:.continuous))
            .frame(maxWidth:size.isAccessibilityCategory ? 400:314)
    }
}

struct ConfirmationPanel: View {
    let flag: Flag
    let creator: String?
    var withdrawRequest = false
    let decide: (Bool) -> Void
    @Environment(\.accessibilityReduceMotion) var reduced
    @State private var entered = false
    var body: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea().onTapGesture { decide(false) }.accessibilityHidden(true)
            GeometryReader { geo in
                ScrollView(showsIndicators:false) {
                    ConfirmationCard(flag:flag,creator:creator,withdrawRequest:withdrawRequest,answer:decide)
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
private final class PendingDecision: NSObject {
    weak var controller: UIViewController?
    var onCommit: (() -> Void)?
    var onFinish: (() -> Void)?
    private var done = false
    private weak var window: UIWindow?
    init(_ flag: Flag,window: UIWindow) {
        self.window = window
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self,selector:#selector(interrupt),name:UIApplication.willResignActiveNotification,object:nil)
        if let scene = window.windowScene {
            center.addObserver(self,selector:#selector(interrupt),name:UIScene.willDeactivateNotification,object:scene)
        }
        if flag == .comment || flag == .send {
            // Invalidate a changed draft without reading or retaining its text.
            for name in [UITextView.textDidChangeNotification,UITextField.textDidChangeNotification] {
                center.addObserver(self,selector:#selector(edited(_:)),name:name,object:nil)
            }
        }
    }
    @objc private func edited(_ note: Notification) {
        if let field = note.object as? UIView, field.window === window, field.isFirstResponder { interrupt() }
    }
    @objc private func interrupt() {
        // Keep listening during the dismissal animation. An accepted tap
        // must not be replayed after leaving the foreground and returning.
        onCommit = nil
        finish(false)
    }
    func finish(_ accepted: Bool) {
        guard !done else { return }
        done = true
        if !accepted { onCommit = nil }
        guard let controller, let presenter = controller.presentingViewController,
              presenter.presentedViewController === controller, !controller.isBeingDismissed else {
            onCommit = nil
            complete()
            return
        }
        presenter.dismiss(animated:UIApplication.shared.applicationState == .active) { [self] in complete() }
    }
    private func complete() {
        NotificationCenter.default.removeObserver(self)
        let commit = onCommit
        onCommit = nil
        onFinish?()
        onFinish = nil
        if UIApplication.shared.applicationState == .active { commit?() }
    }
}

@MainActor
enum Confirmations {
    private static weak var current: PendingDecision?
    private static var committed: Action?

    // Keep references only for this one presentation. The user can lose
    // an item to autoplay or cell reuse even under an over-full-screen sheet.
    private struct Action {
        let flag: Flag
        let sender: NSObject
        var item: NSObject?
        var id: String?
        var state: Int?
        var owner: UIViewController?
        var anchor: UIView?
        var sourceCell: UIView?
        var context: NSObject?
        var recipient: NSObject?
        var relatedID: String?
        var revisions: [Int?] = []
        var selection: [Selection] = []
        var withdrawing = false
        var reverse = false

        func unchanged(from old: Action) -> Bool {
            flag == old.flag && sender === old.sender && item === old.item && id == old.id && state == old.state &&
                owner === old.owner && anchor === old.anchor && sourceCell === old.sourceCell &&
                context === old.context && recipient === old.recipient && relatedID == old.relatedID &&
                revisions == old.revisions && selection == old.selection &&
                withdrawing == old.withdrawing && reverse == old.reverse
        }

        // A button can synchronously call a second bound method. Forward
        // only that same operation, never an unrelated action of the same kind.
        func forwards(_ child: Action) -> Bool {
            guard child.flag == flag else { return false }
            if flag == .send {
                return sender === child.sender && sourceCell === child.sourceCell && recipient === child.recipient &&
                    context === child.context && selection == child.selection && item === child.item && id == child.id
            }
            if let id, id != "0", id != "-1", let other = child.id {
                return id == other && (flag != .likeComment || relatedID == child.relatedID)
            }
            return item != nil ? item === child.item:child.item == nil && sender === child.sender && anchor === child.anchor
        }
    }

    private struct Selection: Equatable {
        let list: ObjectIdentifier
        let path: IndexPath
        let cell: ObjectIdentifier?
        let binding: ObjectIdentifier?
        init(_ list: UIView,_ path: IndexPath,_ cell: UIView?) {
            self.list = ObjectIdentifier(list)
            self.path = path
            self.cell = cell.map(ObjectIdentifier.init)
            let vm = obj(cell,"viewModel")
            binding = (obj(cell,"shareModel") ?? obj(vm,"shareModel") ?? vm).map(ObjectIdentifier.init)
        }
    }

    private static func selections(_ root: UIView) -> [Selection] {
        var result: [Selection] = []
        for view in Visible.nodes(root,budget:240) {
            if let list = view as? UICollectionView {
                for index in (list.indexPathsForSelectedItems ?? []).sorted() {
                    result.append(Selection(list,index,list.cellForItem(at:index)))
                }
            } else if let list = view as? UITableView {
                for index in (list.indexPathsForSelectedRows ?? []).sorted() {
                    result.append(Selection(list,index,list.cellForRow(at:index)))
                }
            }
        }
        return result
    }

    private static func post(_ sender: NSObject?) -> NSObject? {
        if let model = obj(sender,"aweme"), matches(model,"AWEAwemeModel") { return model }
        if let model = obj(sender,"model"), matches(model,"AWEAwemeModel") { return model }
        if matches(sender,"TTKRepostListCollectionViewCell"), let model = obj(sender,"awemeModel"),
           matches(model,"AWEAwemeModel") { return model }
        return nil
    }

    private static func photoComment(_ view: UIView,_ action: inout Action) -> NSObject? {
        guard let context = obj(view,"context"), matches(context,"TTKCommentPhotoDetailContext") else { return nil }
        action.context = context
        // The current photo can have more than one visible caption. In
        // that case only the exact tapped view identifies the comment.
        let current = obj(context,"currenComment")
        var screen = view.presenter
        while let parent = screen, !matches(parent,"TTKCommentPhotoSlideDetailViewController") {
            screen = parent.parent
        }
        guard let screen else { return current }
        guard obj(screen,"context") === context else { return nil }
        action.owner = screen
        let views = obj(screen,"commentViewList") as? [UIView] ?? []
        let comments = obj(screen,"displayComments") as? [NSObject] ?? []
        if views.count > 1 || comments.count > 1 {
            guard views.count == comments.count, let index = views.firstIndex(where:{ $0 === view }) else { return nil }
            return comments[index]
        }
        guard views.isEmpty || views.first === view else { return nil }
        let slide = obj(obj(screen,"slideModel"),"comment")
        let candidates = [comments.first,slide,current].compactMap { $0 }
        let ids = Set(candidates.compactMap { string($0,"commentID") })
        guard ids.count <= 1 else { return nil }
        return candidates.first
    }

    private static func commentPanel(_ source: UIViewController,window: UIWindow) -> UIViewController? {
        // The Swift send component has no public Objective-C model property.
        // Prefer the actual panel over a video still playing behind the editor.
        var ancestor: UIViewController? = source
        for _ in 0..<8 {
            guard let screen = ancestor else { break }
            if matches(screen,"TTKCommentPanelViewController"), screen.viewIfLoaded?.window === window,
               screen.viewIfLoaded?.displayed == true, post(screen) != nil { return screen }
            ancestor = screen.parent ?? screen.presentingViewController
        }
        var queue = [source]
        var remaining = 42
        var found: UIViewController?
        while let screen = queue.popLast(), remaining > 0 {
            remaining -= 1
            guard let view = screen.viewIfLoaded, view.window === window, view.displayed else { continue }
            if matches(screen,"TTKCommentPanelViewController"), post(screen) != nil {
                if found != nil { return nil }
                found = screen
            }
            queue.append(contentsOf:screen.children.prefix(16))
        }
        return found
    }

    private static func resolve(_ sender: NSObject,_ flag: Flag,argument: UIView?,source: UIViewController,window: UIWindow) -> Action? {
        var action = Action(flag:flag,sender:sender)
        let view = sender as? UIView ?? (sender as? UIViewController)?.viewIfLoaded
        if let view, !view.displayed || view.window !== window { return nil }
        if let argument, !argument.displayed || argument.window !== window { return nil }
        action.anchor = argument ?? view
        action.sourceCell = action.anchor.flatMap(Visible.cell)
        let host = Host.instance.post
        switch flag {
        case .likeVideo,.favorite,.repost,.comment:
            action.item = post(sender)
            if action.item == nil, flag == .comment || flag == .repost {
                if let cell = action.sourceCell { action.item = post(cell) }
                if action.item == nil, let panel = commentPanel(source,window:window),
                   flag == .comment || panel.viewIfLoaded.map({ action.anchor?.isDescendant(of:$0) == true }) == true {
                    action.owner = panel
                    action.item = post(panel)
                }
            }
            if action.owner == nil, let host, let root = host.viewIfLoaded, root.displayed, root.window === window,
               let visible = post(host) {
                let inFeed = action.anchor?.isDescendant(of:root) == true
                let direct = flag == .likeVideo || flag == .favorite || (flag == .comment && action.item == nil)
                if action.item == nil && (direct || inFeed) {
                    guard root.convert(root.bounds,to:window).contains(CGPoint(x:window.bounds.midX,y:window.bounds.midY)) else { return nil }
                    action.item = visible
                }
                if action.item === visible || ((direct || inFeed) && string(action.item,"itemID") == string(visible,"itemID")) {
                    action.owner = host
                }
            }
            action.id = string(action.item,"itemID")
            switch flag {
            case .likeVideo:
                action.state = number(action.item,"userDigged")?.intValue
                action.revisions = [number(sender,"likeActionStatus")?.intValue,number(sender,"isDisplaying")?.intValue]
            case .favorite:
                action.state = number(action.item,"userFavorited")?.intValue
                action.revisions = [number(sender,"favoriteStatus")?.intValue]
            case .repost:
                action.state = number(obj(action.item,"upvoteInfo"),"userUpvoted")?.intValue
                action.relatedID = string(sender,"awemeID")
                action.revisions = [number(sender,"pendingCancelRepost")?.intValue]
                if let id = action.id, let displayedID = action.relatedID, id != displayedID { return nil }
                if let button = (obj(sender,"repostButton") as? UIView) ?? argument {
                    let label = Visible.key(button)
                    action.reverse = ["remove repost","undo repost","удалить репост","отменить репост"].contains(label)
                    if action.reverse && action.state == 0 { return nil }
                    if action.state == 1 && Recognition.command(label,inComments:false) == .repost { return nil }
                }
            case .comment:
                if let button = obj(sender,"sendButton") as? UIView { action.anchor = button }
            default: break
            }
            if flag == .likeVideo || flag == .favorite { guard action.item != nil else { return nil } }
            if flag == .repost, action.item == nil, action.anchor == nil { return nil }
            if flag == .comment, action.item == nil, action.anchor == nil {
                guard matches(source,"TTKCommentInputViewController") else { return nil }
                action.owner = source
            }
        case .likeComment:
            let comment: NSObject?
            if matches(sender,"TTKCommentPhotoDetailCommentView"), let view {
                comment = photoComment(view,&action)
            } else { comment = obj(sender,"commentModel") ?? obj(sender,"comment") }
            guard let item = comment, matches(item,"AWECommentModel") else { return nil }
            action.item = item
            action.id = string(item,"commentID")
            action.relatedID = string(item,"awemeID")
            action.state = number(item,"userDigged")?.intValue
            action.revisions = [number(item,"diggActionSeq")?.intValue]
        case .follow,.unfollow:
            guard let user = obj(sender,"user") ?? obj(sender,"currentUser"), matches(user,"AWEUserModel") else { return nil }
            action.item = user
            action.id = string(user,"userID")
            // Follow status has multiple values. Direction comes from the
            // explicit follow/unfollow selector, never an assumed enum value.
            action.state = number(user,"followStatus")?.intValue
            action.revisions = [number(sender,"followStatusDisplayed")?.intValue]
            action.withdrawing = flag == .unfollow && yes(sender,"isCancelFollowRequest")
            action.context = obj(sender,"delegate")
            if let delegate = action.context as? UIView, delegate.displayed, delegate.window === window {
                action.anchor = delegate
                action.sourceCell = Visible.cell(delegate)
            }
            if let host, let root = host.viewIfLoaded, root.window === window, root.displayed,
               action.anchor?.isDescendant(of:root) != false,
               let item = post(host), let id = action.id, string(obj(item,"author"),"userID") == id {
                action.owner = host
                action.relatedID = string(item,"itemID")
            }
        case .send:
            if matches(sender,"TikTokIMImplSwift.SharePostPickerViewController") {
                guard let view else { return nil }
                action.selection = selections(view)
            } else {
                // Both send-from-cell selectors depend on the *argument*,
                // not only their controller. Never read a recipient name or ID.
                guard let cell = action.sourceCell ?? argument else { return nil }
                action.sourceCell = cell
                let vm = obj(cell,"viewModel")
                guard let recipient = obj(cell,"shareModel") ?? obj(vm,"shareModel") ?? vm else { return nil }
                action.recipient = recipient
                action.context = obj(sender,"shareContext")
                action.item = post(action.context)
                action.id = string(action.item,"itemID")
                action.revisions = [number(recipient,"isSent")?.intValue,number(recipient,"isAlreadySentTo")?.intValue,
                                    number(vm,"isSelected")?.intValue,number(vm,"isSingleSelected")?.intValue,
                                    number(action.context,"isShareFromCommentLongPress")?.intValue]
            }
        default: return nil
        }
        if [.likeVideo,.likeComment,.favorite,.repost].contains(flag), action.state == 1 { action.reverse = true }
        return action
    }

    private static func changed(_ source: UIViewController) {
        Notice.show(tr("Объект изменился. Действие отменено.","The item changed. Action cancelled."),in:source.viewIfLoaded)
    }
    static func route(_ sender: NSObject,_ action: String,_ next: JTContinuation) {
        let c = Model.shared.config
        if action == "double" && c[.noDouble] { return }
        if c.filtersFeed, Effect.coveredAction(sender) { return }
        guard let flag = Flag(rawValue:action == "double" ? "likeVideo":action), c[flag] else { next.resume(); return }
        guard current == nil, UIApplication.shared.applicationState == .active,
              let source = Host.instance.top, !(source is UIAlertController),
              !source.isBeingDismissed, source.presentedViewController == nil,
              let window = source.viewIfLoaded?.window, window.isKeyWindow else { return }
        if flag == .send, matches(sender,"TTKInternalSharePanelExtensionAdapterImpl"),
           let context = obj(sender,"shareContext"), matches(context,"AWEShareContext"),
           yes(context,"isShareFromCommentLongPress") { next.resume(); return }
        let argument = obj(next,"sourceView") as? UIView
        guard let request = resolve(sender,flag,argument:argument,source:source,window:window) else {
            Notice.show(tr("Невозможно проверить действие. Попробуйте ещё раз.","Couldn’t verify this action. Please try again."),in:source.viewIfLoaded)
            return
        }
        if c.filtersFeed, let owner = request.owner, Effect.coveredAction(owner) { return }
        if committed?.forwards(request) == true || request.reverse { next.resume(); return }
        let user = flag == .follow || flag == .unfollow ? request.item:obj(request.item,"author")
        let name = string(user,"uniqueIDForShow").map { "@"+account($0) }.flatMap { Recognition.isHandle($0) ? $0:nil }
        let decision = PendingDecision(flag,window:window)
        decision.onFinish = { [weak decision] in if current === decision { current = nil } }
        decision.onCommit = { [weak source,weak window] in
            guard let source, let window, window.isKeyWindow, Host.instance.top === source,
                  source.viewIfLoaded?.window === window, source.viewIfLoaded?.displayed == true,
                  !source.isBeingDismissed, !source.isMovingFromParent,
                  source.presentedViewController == nil, Model.shared.config[flag],
                  action != "double" || !Model.shared.config[.noDouble],
                  !Model.shared.config.filtersFeed || !Effect.coveredAction(sender) else { return }
            guard let now = resolve(sender,flag,argument:argument,source:source,window:window), now.unchanged(from:request) else {
                changed(source)
                return
            }
            if Model.shared.config.filtersFeed, let owner = now.owner, Effect.coveredAction(owner) { return }
            let previous = committed
            committed = request
            defer { committed = previous }
            next.resume()
        }
        let panel = ConfirmationPanel(flag:flag,creator:name,withdrawRequest:request.withdrawing) { decision.finish($0) }
        let controller = UIHostingController(rootView:panel.onDisappear { decision.finish(false) })
        controller.modalPresentationStyle = .overFullScreen
        controller.modalTransitionStyle = .crossDissolve
        controller.view.backgroundColor = .clear
        controller.view.accessibilityViewIsModal = true
        decision.controller = controller
        current = decision
        source.present(controller,animated:true)
        if controller.presentingViewController == nil { decision.finish(false) }
    }
}
