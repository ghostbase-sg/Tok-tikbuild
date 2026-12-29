import UIKit
import SwiftUI

@MainActor
enum Discussion {
    // Limit automatic expansion to one tap on each visible thread, leaving
    // further pages and any user-initiated collapse alone.
    private static let opened = NSHashTable<NSObject>(options:[.weakMemory,.objectPointerPersonality])
    private static var nextAttempt: TimeInterval = 0

    static func expand(_ footer: UIView) { expand(footer,retries:6) }
    private static func expand(_ footer: UIView,retries: Int) {
        guard Model.shared.config[.expand], matches(footer,"AWESubCommentFooterView"),
              let info = obj(footer,"subCommentInfo"), !opened.contains(info), footer.displayed,
              yes(footer,"shouldExpandWhenTapped"), !yes(footer,"isLoading"),
              !yes(info,"isLoading"), !yes(info,"hasExpanded"), !yes(info,"hasLoadedMore"),
              let button = obj(footer,"expandView") as? UIView, button.displayed else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let when = max(now+(retries == 6 ? 0.18:0.32),nextAttempt)
        guard when-now < 3 else { return }
        nextAttempt = when+0.38
        opened.add(info)
        DispatchQueue.main.asyncAfter(deadline:.now()+when-now) { [weak footer,weak info] in
            guard let info else { return }
            guard Model.shared.config[.expand], UIApplication.shared.applicationState == .active,
                  let footer, footer.displayed, obj(footer,"subCommentInfo") === info,
                  !yes(info,"isLoading"), !yes(info,"hasExpanded"), !yes(info,"hasLoadedMore"),
                  let list = footer.ancestor(UITableView.self), let button = obj(footer,"expandView") as? UIView,
                  button.displayed else {
                opened.remove(info)
                return
            }
            if list.isTracking || list.isDecelerating || list.hasUncommittedUpdates || yes(info,"isPreLoading") {
                opened.remove(info)
                // A footer usually appears during deceleration. Waiting for the
                // list to settle avoids both a lost expansion and a row update
                // in the middle of the user's scroll gesture.
                if retries > 0 { expand(footer,retries:retries-1) }
                return
            }
            if !JTExpandReplies(footer) { opened.remove(info) }
        }
    }

    static func timeText(_ date: Date) -> String { clock.string(from:date) }
    @discardableResult
    static func copy(_ item: NSObject,in cell: UIView,translation: Bool = false) -> Bool {
        guard Model.shared.config[.copyText], let text = string(item,translation ? "translatedContent":"content"),
              !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return false }
        UIPasteboard.general.string = text
        let copied = translation ? tr("Перевод скопирован","Translation copied"):tr("Текст скопирован","Text copied")
        Notice.show(copied,in:cell)
        return true
    }
    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier:"en_US_POSIX")
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = "HH:mm:ss"
        return f
    }()
}

/// A menu target fitted to the footer line or author row. Do not steal the
/// native long press, scrolling, likes, translation or reply gestures.
@MainActor
private final class CommentAccessory: UIView, JTDecoration {
    weak var cell: UIView?
    let button = Control(type:.custom)
    let stamp: String?
    let hasCommands: Bool
    private var anchors: [UIView] = []
    private var blockers: [UIView] = []
    private var protectedTargets = Set<ObjectIdentifier>()
    private weak var nativeTime: UIView?
    private static let protectedKeys: Set<String> = ["likeButton","dislikeButton","shareButton","likesLabel","likedByCreatorButton"]
    private static let glyph = UIImage(systemName:"ellipsis",withConfiguration:
        UIImage.SymbolConfiguration(pointSize:13,weight:.semibold))

    init(cell: UIView,stamp: String?,hasCommands: Bool) {
        self.cell = cell
        self.stamp = stamp
        self.hasCommands = hasCommands
        super.init(frame:cell.bounds)
        autoresizingMask = [.flexibleWidth,.flexibleHeight]
        backgroundColor = .clear
        isAccessibilityElement = false
        nativeTime = obj(cell,"timeLabel") as? UIView
        var seen = Set<ObjectIdentifier>()
        for key in ["currentReplyLineLastView","replyLabel","timeLabel","currentTopAreaLastLabel","nameLabel",
                    "translateButton","translateNewLineButton","audioTranslateButton","likedByCreatorButton",
                    "likeButton","dislikeButton","shareButton","likesLabel","ttk_loadedPhotoPreview",
                    "ttk_loadedStickerPreview","ttk_loadedMultiPhotoPanelView","avatarView2",
                    "authorTagLabel","collabTagLabel","relationTagLabel","followTextView","replyUserLabel","commentLabel"] {
            guard let view = obj(cell,key) as? UIView, view !== cell, view.isDescendant(of:cell) else { continue }
            let id = ObjectIdentifier(view)
            if Self.protectedKeys.contains(key) { protectedTargets.insert(id) }
            guard seen.insert(id).inserted else { continue }
            if ["currentReplyLineLastView","replyLabel","timeLabel","currentTopAreaLastLabel","nameLabel"].contains(key) {
                anchors.append(view)
            }
            blockers.append(view)
        }
        button.titleLabel?.font = .monospacedDigitSystemFont(ofSize:11,weight:.medium)
        button.tintColor = .secondaryLabel
        button.setTitleColor(.secondaryLabel,for:.normal)
        button.setTitleColor(.label,for:.highlighted)
        button.semanticContentAttribute = .forceRightToLeft
        button.showsMenuAsPrimaryAction = true
        button.accessibilityLabel = hasCommands ? tr("Действия с комментарием","Comment actions"):
            tr("Дата и время комментария","Comment date and time")
        addSubview(button)
    }
    required init?(coder: NSCoder) { nil }
    // TikTok expands the hit areas of the heart, downvote and count beyond
    // their glyphs. Leave room both during layout and after a row animates.
    private func occupied(_ view: UIView) -> CGRect? {
        guard let cell, !view.isHidden, view.alpha > 0.01, !view.bounds.isEmpty, view.isDescendant(of:cell) else { return nil }
        let frame = view.convert(view.bounds,to:self)
        if protectedTargets.contains(ObjectIdentifier(view)) {
            return frame.insetBy(dx:-max(3,(44-frame.width)/2),dy:-max(3,(44-frame.height)/2))
        }
        return frame
    }
    override func point(inside point: CGPoint,with event: UIEvent?) -> Bool {
        guard !button.isHidden, button.frame.contains(point) else { return false }
        for view in blockers where view !== nativeTime {
            if occupied(view)?.contains(point) == true { return false }
        }
        return true
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let cell, !bounds.isEmpty else { return }
        let areas = blockers.compactMap(occupied)
        let guides = anchors.compactMap { view -> CGRect? in
            guard !view.isHidden, view.alpha > 0.01, !view.bounds.isEmpty, view.isDescendant(of:cell) else { return nil }
            return view.convert(view.bounds,to:self)
        }
        func available(width: CGFloat) -> CGRect? {
            for guide in guides {
                let x = guide.maxX+3
                let y = guide.midY
                for origin in [x,bounds.width-width-8,bounds.width-width-70] where origin >= 8 && origin+width <= bounds.width-2 {
                    let visual = CGRect(x:origin,y:y-8,width:width,height:16)
                    guard visual.minY >= -1, visual.maxY <= bounds.height+1,
                          !areas.contains(where:{ $0.intersects(visual) }) else { continue }
                    // Grow the hit target only into vacant space.
                    var hit = visual
                    for margin in [CGFloat(14),10,6,3] {
                        let candidate = visual.insetBy(dx:0,dy:-margin).intersection(bounds)
                        if !areas.contains(where:{ $0.intersects(candidate) }) { hit = candidate; break }
                    }
                    return hit.integral
                }
            }
            return nil
        }
        var title: String?
        var image: UIImage?
        if let stamp, let frame = available(width:hasCommands ? 86:62) {
            title = stamp+(hasCommands ? "  ":"")
            image = hasCommands ? Self.glyph:nil
            button.frame = frame
        } else if let frame = available(width:44) ?? available(width:36) ?? available(width:26) {
            image = Self.glyph
            button.frame = frame
        } else if let time = nativeTime, time.isDescendant(of:cell), !time.isHidden,
                  !time.isUserInteractionEnabled, !time.bounds.isEmpty {
            // In dense layouts the existing timestamp remains readable. Only
            // this small non-button label receives the additional menu target.
            let rect = time.convert(time.bounds,to:self)
            let hit = rect.insetBy(dx:-2,dy:-3).intersection(bounds)
            let safe = !hit.isEmpty && !blockers.contains(where:{ $0 !== time && occupied($0)?.intersects(hit) == true })
            button.frame = safe ? hit:.zero
        } else {
            button.frame = .zero
        }
        if button.title(for:.normal) != title { button.setTitle(title,for:.normal) }
        if button.image(for:.normal) !== image { button.setImage(image,for:.normal) }
        button.isHidden = button.frame.isEmpty
    }
}

extension Effect {
    // A panel can appear before its list. Only panels in that brief state
    // need a signal from the first visible comment.
    private static let waitingSheets = NSMapTable<UIView,Effect>.weakToWeakObjects()

    func discussion(_ vc:NSObject,_ view:UIView) {
        let c = Model.shared.config
        let table = DisplayComment.table(vc,view)
        if c[.searchComments] {
            let search = DiscussionSearch()
            retained = search
            search.attach(view,to:self)
        }
        if c.opacity < 1 {
            if let table {
                paintDiscussion(vc,view,table,opacity:CGFloat(c.opacity))
            } else {
                awaitCommentList(vc,view,opacity:CGFloat(c.opacity))
            }
        }
        if c[.noShift] { keepVideoPosition(whileShowing:vc) }
        if let table {
            if c.changesCommentCells {
                for cell in table.visibleCells where matches(cell,"AWECommentPanelBaseCell") {
                    Host.instance.receive(cell,"commentCell")
                }
            }
            if c[.expand] {
                for section in Set((table.indexPathsForVisibleRows ?? []).map(\.section)) {
                    if let footer = table.footerView(forSection:section) { Discussion.expand(footer) }
                }
            }
        }
    }
    private func paintDiscussion(_ vc:NSObject,_ view:UIView,_ table:UITableView,opacity:CGFloat) {
        discussionBackground(view,table:table,opacity:opacity,controller:vc)
        for section in Set((table.indexPathsForVisibleRows ?? []).map(\.section)) {
            for element in [table.headerView(forSection:section),table.footerView(forSection:section)] {
                if let element { Host.instance.receive(element,"commentSection") }
            }
        }
    }
    private func awaitCommentList(_ vc:NSObject,_ view:UIView,opacity:CGFloat) {
        // Keep the search bar and the video transform intact. Restore just
        // the temporary tint before recomputing the full stack of backgrounds.
        let temporary = Effect()
        temporary.discussionBackground(view,table:nil,opacity:opacity,controller:vc)
        Self.waitingSheets.setObject(temporary,forKey:view)
        rollback.append { [weak view] in
            if let view, Self.waitingSheets.object(forKey:view) === temporary {
                Self.waitingSheets.removeObject(forKey:view)
            }
            temporary.undo()
        }
        temporary.reflow = { [weak self,weak view,weak vc,weak temporary] in
            guard let self, let view, let vc, let temporary, view.displayed,
                  Self.waitingSheets.object(forKey:view) === temporary,
                  CGFloat(Model.shared.config.opacity) == opacity,
                  let table = DisplayComment.table(vc,view) else { return }
            Self.waitingSheets.removeObject(forKey:view)
            temporary.undo()
            self.paintDiscussion(vc,view,table,opacity:opacity)
        }
        // Empty lists have no cell callbacks. Retry once after presentation.
        later(0.35) { [weak temporary] _,_ in temporary?.reflow?() }
    }
    private func keepVideoPosition(whileShowing vc: NSObject) {
        // The native shouldShrinkInComment decision runs before presentation.
        // Also handle a visible panel when the user has just enabled the option.
        guard let controller = Host.instance.post, let area = controller.viewIfLoaded, area.displayed,
              let post = obj(controller,"model"), !yes(post,"isLive") else { return }
        var views = [area]
        if let player = obj(controller,"videoController"), Playback.belongs(player,to:post,in:area),
           let surface = obj(player,"view") as? UIView {
            var candidate: UIView? = surface
            while let current = candidate, current !== area, current.isDescendant(of:area) {
                if current.bounds.width >= area.bounds.width*0.8 { views.append(current) }
                candidate = current.superview
            }
        }
        for v in views {
            let transform = v.transform
            guard abs(transform.b) < 0.001, abs(transform.c) < 0.001, transform.a > 0.3, transform.a < 0.995,
                  abs(transform.a-transform.d) < 0.015, transform.ty <= 0 else { continue }
            v.transform = .identity
            rollback.append { [weak v,weak vc,weak controller,weak post] in
                guard !Model.shared.config[.noShift], (vc as? UIViewController)?.viewIfLoaded?.displayed == true,
                      let post, obj(controller,"model") === post, v?.transform == .identity else { return }
                v?.transform = transform
            }
            break
        }
    }
    func comment(_ cell:UIView,revealed: Bool = false) {
        let c = Model.shared.config
        let filtering = !c[.commentWords].isEmpty || !c[.mutedCommenters].isEmpty
        guard c.changesCommentCells else { return }
        if c.opacity < 1 {
            if Self.waitingSheets.count > 0 {
                var ancestor = cell.superview
                while let view = ancestor {
                    if let sheet = Self.waitingSheets.object(forKey:view) { sheet.reflow?(); break }
                    ancestor = view.superview
                }
            }
            commentRow(cell)
        }
        guard let item = obj(cell,"commentModel"), matches(item,"AWECommentModel"), !yes(item,"isVideoTitle") else { return }
        let text = filtering || c[.copyText] ? (string(item,"content") ?? ""):""
        let author = c[.commentAuthors] || !c[.mutedCommenters].isEmpty ? DisplayComment.handle(item):nil
        if !revealed && filtering && Model.shared.rules.rejectComment(text,author:author) {
            let muted = author.flatMap { Model.shared.rules.muted.contains(account($0)) ? $0:nil }
            coverComment(in:cell,item:item,muted:muted)
            return
        }
        guard !yes(item,"commentFolded") else { return }
        let hasMedia = (c[.blockMedia] || c[.saveImages]) &&
            (yes(item,"hasImage") || yes(item,"hasSticker") || (number(item,"imageCount")?.intValue ?? 0) > 0 ||
             obj(item,"stickerData") != nil || ((obj(item,"imageList") as? NSArray)?.count ?? 0) > 0 ||
             DiscussionAttachment.hasPhotoPreview(in:cell,comment:item))
        if hasMedia, c[.saveImages] {
            rollback.append { [weak cell] in
                if let cell { Transfer.postWillChange(cell) }
            }
        }
        if hasMedia, c[.blockMedia], !c[.blockedImages].isEmpty {
            filterCommentArt(cell,item)
            later(0.65) { [weak item] effect,row in
                guard let cell = row as? UIView, let item, cell.displayed, obj(cell,"commentModel") === item else { return }
                effect.filterCommentArt(cell,item)
            }
        }
        let canCopy = c[.copyText] && !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        let canMute = c[.commentAuthors] && author != nil && (TabLayout.me == nil || string(obj(item,"author"),"userID") != TabLayout.me)
        let commands = canCopy || canMute || (hasMedia && (c[.blockMedia] || (c[.saveImages] && DiscussionAttachment.canSave(item))))
        let date = c[.commentTime] ? DisplayComment.time(item):nil
        guard commands || date != nil else { return }
        let stamp = date.map(Discussion.timeText)
        let full = date.map { PostDate.format($0.timeIntervalSince1970) }
        let accessory = CommentAccessory(cell:cell,stamp:stamp,hasCommands:commands)
        accessory.button.accessibilityValue = full
        let version = revision
        let resolve: () -> (NSObject,UIView)? = { [weak cell,weak self,weak item] in
            guard self?.revision == version, let cell, cell.displayed, let item,
                  obj(cell,"commentModel") === item, !yes(item,"commentFolded") else { return nil }
            return (item,cell)
        }
        let reopen = tr("Откройте меню комментария ещё раз","Reopen the comment menu")
        // Some layouts expose the entire comment as one VoiceOver element.
        // Keep the host rotor actions and remove only this shortcut on reuse.
        if canCopy, cell.isAccessibilityElement {
            let shortcut = UIAccessibilityCustomAction(name:tr("Скопировать текст комментария","Copy comment text")) { _ in
                guard let (item,cell) = resolve() else { return false }
                return Discussion.copy(item,in:cell)
            }
            let previous = cell.accessibilityCustomActions
            let hadActions = previous != nil
            cell.accessibilityCustomActions = (previous ?? []) + [shortcut]
            rollback.append { [weak cell,weak shortcut] in
                guard let cell, let shortcut, let actions = cell.accessibilityCustomActions,
                      actions.contains(where:{ $0 === shortcut }) else { return }
                let remaining = actions.filter { $0 !== shortcut }
                cell.accessibilityCustomActions = !hadActions && remaining.isEmpty ? nil:remaining
            }
        }
        let make: Media.Action = { name,icon,body in
            UIAction(title:name,image:UIImage(systemName:icon)) { _ in
                guard let (item,cell) = resolve() else { Notice.show(reopen); return }
                body(item,cell)
            }
        }
        let content = UIDeferredMenuElement.uncached { done in
            guard let (item,cell) = resolve() else { done([Media.disabled(reopen,icon:"arrow.clockwise")]); return }
            var options: [UIMenuElement] = []
            if canCopy {
                // Re-read the translation when opening the menu. It may have
                // arrived after the row was first displayed.
                let translation = string(item,"translatedContent")
                let hasTranslation = translation.map { !normal($0).isEmpty && normal($0) != normal(string(item,"content") ?? "") } == true
                let title = hasTranslation ? tr("Скопировать оригинал","Copy original"):tr("Скопировать текст","Copy text")
                options.append(make(title,"doc.on.doc") { current,cell in
                    if !Discussion.copy(current,in:cell) { Notice.show(reopen,in:cell) }
                })
                if hasTranslation, let translation {
                    options.append(make(tr("Скопировать перевод","Copy translation"),"character.bubble") { current,cell in
                        guard string(current,"translatedContent") == translation, Discussion.copy(current,in:cell,translation:true) else {
                            Notice.show(reopen,in:cell)
                            return
                        }
                    })
                }
            }
            if let full {
                options.append(make(full,"clock") { _,cell in
                    UIPasteboard.general.string = full
                    Notice.show(tr("Дата и время скопированы","Date and time copied"),in:cell)
                })
            }
            if hasMedia {
                let permitted = DiscussionAttachment.canSave(item)
                let count = options.count
                for picture in DiscussionAttachment.attachments(in:cell,comment:item,forMenu:true) {
                    picture.addOptions(&options,allowSave:permitted,action:make)
                }
                if options.count == count {
                    if !permitted && !Model.shared.config[.blockMedia] { options.append(Media.disabled(Media.noPermission)) }
                    else { options.append(Media.disabled(tr("Изображение ещё не загружено","Image not loaded yet"),icon:"photo")) }
                }
            }
            if canMute, let author {
                let muted = Model.shared.rules.muted.contains(account(author))
                let title = muted ? tr("Показывать \(author)","Unmute \(author)"):tr("Скрыть \(author)","Mute \(author)")
                options.append(make(title,muted ? "eye":"eye.slash") { item,cell in
                    guard DisplayComment.handle(item) == author else { return }
                    if muted {
                        Model.shared.config[.mutedCommenters].removeAll { account($0) == account(author) }
                        Notice.show(tr("Комментарии автора снова видны","Creator unmuted"),in:cell)
                    } else {
                        guard Model.shared.config[.mutedCommenters].count < 500 else {
                            Notice.show(tr("В списке уже 500 авторов","This list already has 500 creators"),in:cell)
                            return
                        }
                        Model.shared.config[.mutedCommenters].append(author)
                        Notice.show(tr("Комментарии автора скрыты","Creator’s comments hidden"),in:cell)
                    }
                })
            }
            done(options)
        }
        accessory.button.menu = UIMenu(children:[content])
        install(accessory,in:cell)
        accessory.setNeedsLayout()
    }

    private func coverComment(in cell: UIView,item: NSObject,muted: String?) {
        let cover = Control(type:.system)
        cover.frame = cell.bounds
        cover.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        cover.backgroundColor = .systemBackground
        cover.tintColor = .secondaryLabel
        var config = UIButton.Configuration.plain()
        config.image = UIImage(systemName:"eye.slash")
        config.imagePadding = 7
        let largeType = cell.traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let compact = largeType || cell.bounds.width < 286
        let restoreWidth: CGFloat = compact ? 48:86
        config.title = muted != nil ? tr("Автор скрыт","Muted creator"):tr("Скрытый комментарий","Hidden comment")
        let showOnce = tr("Показать один раз","Show once")
        if !compact && cell.bounds.height >= 52 { config.subtitle = showOnce }
        config.contentInsets = NSDirectionalEdgeInsets(top:2,leading:12,bottom:2,trailing:muted == nil ? 12:restoreWidth+6)
        config.titleAlignment = .leading
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize:16)
        cover.configuration = config
        cover.accessibilityLabel = config.title
        cover.accessibilityHint = showOnce
        if cell.isAccessibilityElement {
            cell.isAccessibilityElement = false
            rollback.append { [weak cell] in cell?.isAccessibilityElement = true }
        }
        if let content = (cell as? UITableViewCell)?.contentView {
            let previous = content.accessibilityElementsHidden
            content.accessibilityElementsHidden = true
            rollback.append { [weak content] in content?.accessibilityElementsHidden = previous }
        }
        let version = revision
        cover.addAction(UIAction { [weak self,weak item,weak cell] _ in
            guard let self, self.revision == version, let item, let cell, cell.displayed,
                  obj(cell,"commentModel") === item else { return }
            self.undo()
            self.comment(cell,revealed:true)
        },for:.touchUpInside)
        install(cover,in:cell)
        // Showing one comment doesn't change the list. Restoring a creator
        // is separate, and stays available even if quick muting was disabled.
        guard let muted else { return }
        let restore = Control(type:.system)
        restore.tintColor = UIColor(Model.shared.config.readableTint)
        if compact {
            restore.setImage(UIImage(systemName:"arrow.uturn.backward.circle"),for:.normal)
        } else {
            restore.setTitle(tr("Вернуть","Unmute"),for:.normal)
            restore.titleLabel?.font = TypeScale.text(14,weight:600)
            restore.titleLabel?.adjustsFontSizeToFitWidth = true
        }
        restore.accessibilityLabel = tr("Показывать комментарии \(muted)","Unmute \(muted)")
        restore.addAction(UIAction { [weak self,weak cell,weak item] _ in
            guard self?.revision == version, let cell, cell.displayed, let item, obj(cell,"commentModel") === item,
                  DisplayComment.handle(item) == muted, Model.shared.rules.muted.contains(account(muted)) else { return }
            Model.shared.config[.mutedCommenters].removeAll { account($0) == account(muted) }
            Notice.show(tr("Комментарии автора снова видны","Creator unmuted"),in:cell)
        },for:.touchUpInside)
        restore.translatesAutoresizingMaskIntoConstraints = false
        install(restore,in:cell)
        NSLayoutConstraint.activate([
            restore.trailingAnchor.constraint(equalTo:cover.trailingAnchor,constant:-4),
            restore.centerYAnchor.constraint(equalTo:cover.centerYAnchor),
            restore.heightAnchor.constraint(equalToConstant:44),
            restore.widthAnchor.constraint(equalToConstant:restoreWidth)
        ])
    }
}
