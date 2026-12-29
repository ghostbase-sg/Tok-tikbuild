import UIKit

/// One settled, centered slide of TikTok's full-screen comment photo viewer.
/// The container persists when the user moves to the next comment or photo.
@MainActor
private struct DiscussionPhoto {
    weak var comment: NSObject?
    weak var slide: NSObject?
    let page: Int
    let count: Int
    let slideNumber: Int
    let permitted: Bool
    let source: MediaSource?

    // Keep an ordered snapshot only for a menu that actually offers the
    // entire series. A progress update checks cheap object identities rather
    // than rebuilding every file URL on every tick.
    struct Series {
        struct Entry {
            weak var photo: NSObject?
            weak var address: NSObject?
            let field: String
            let file: MediaSource
        }
        let entries: [Entry]

        @MainActor
        func current(_ comment: NSObject?,verifyFiles: Bool) -> Bool {
            guard let comment, DiscussionAttachment.canSave(comment),
                  let photos = obj(comment,"imageList") as? NSArray, photos.count == entries.count else { return false }
            for (index,entry) in entries.enumerated() {
                guard let photo = entry.photo, photos[index] as? NSObject === photo, let address = entry.address,
                      obj(photo,entry.field) === address else { return false }
                if verifyFiles, DiscussionAttachment.hiddenPhoto(photo) || DiscussionAttachment.photoSource(photo) != entry.file {
                    return false
                }
            }
            return true
        }
    }

    func series() -> Series? {
        guard permitted, (2...100).contains(count), let comment, DiscussionAttachment.canSave(comment),
              let photos = obj(comment,"imageList") as? [NSObject], photos.count == count else { return nil }
        var entries = [Series.Entry]()
        for photo in photos {
            guard matches(photo,"AWECommentImageData"), !DiscussionAttachment.hiddenPhoto(photo) else { return nil }
            var candidate: Series.Entry?
            for field in ["originUrl","cropUrl"] {
                guard let address = obj(photo,field), let file = Media.source(address) else { continue }
                candidate = Series.Entry(photo:photo,address:address,field:field,file:file)
                break
            }
            guard let candidate else { return nil }
            entries.append(candidate)
        }
        return Series(entries:entries)
    }

    static func current(_ owner: NSObject?,root: UIView?) -> Self? {
        guard let owner, let root, root.displayed, matches(owner,"TTKCommentPhotoDetailContainerViewController"),
              let controller = owner as? UIViewController, !controller.isBeingPresented, !controller.isBeingDismissed,
              !controller.isMovingFromParent, !controller.isMovingToParent,
              let table = obj(owner,"tableView") as? UIScrollView, table.displayed,
              !table.isTracking, !table.isDragging, !table.isDecelerating,
              let position = number(owner,"currentVisibleCellIndex")?.intValue, position >= 0, position != NSNotFound else { return nil }
        let center = CGPoint(x:table.bounds.midX,y:table.bounds.midY)
        let scope: UIView
        if let list = table as? UITableView {
            guard !list.hasUncommittedUpdates, let path = list.indexPathForRow(at:center),
                  let row = list.cellForRow(at:path) else { return nil }
            scope = row
        } else { scope = table }
        func atCenter(_ view: UIView) -> Bool {
            matches(view,"TTKCommentSlideBaseViewCell") && view.displayed && view.convert(view.bounds,to:table).contains(center)
        }
        // A slide can be embedded in the host row. Never accept a preloaded
        // neighbour or pick one arbitrarily during a transition.
        var candidates = atCenter(scope) ? [scope]:scope.subviews.filter(atCenter)
        if candidates.isEmpty { candidates = Visible.nodes(scope,budget:80).filter(atCenter) }
        guard candidates.count == 1, let cell = candidates.first,
              let slide = obj(cell,"slideModel"), matches(slide,"TTKCommentPhotoSlideModel"),
              let detail = obj(cell,"viewController"), obj(detail,"slideModel") === slide, !yes(detail,"isScrolling"),
              let comment = obj(slide,"comment"), matches(comment,"AWECommentModel"), !yes(comment,"commentFolded") else { return nil }
        if let announced = obj(obj(owner,"context"),"currenComment"), announced !== comment {
            guard let id = string(comment,"commentID"), id != "0", id == string(announced,"commentID"),
                  DiscussionAttachment.canSave(announced) == DiscussionAttachment.canSave(comment) else { return nil }
        }
        let photos = obj(comment,"imageList") as? [NSObject] ?? []
        let page: Int
        if photos.count > 1 || yes(owner,"currentVisibleCellUsesIntraPhotoPaging") {
            guard let visible = number(owner,"currentVisibleCellIntraPhotoPageIndex")?.intValue,
                  photos.indices.contains(visible), number(detail,"currentIntraPhotoPageIndex")?.intValue == visible else { return nil }
            page = visible
        } else { page = 0 }
        let permitted = DiscussionAttachment.canSave(comment)
        var source: MediaSource?
        if permitted {
            if photos.indices.contains(page) {
                source = DiscussionAttachment.photoSource(photos[page])
            }
            // The single-photo URL on the slide may still refer to the
            // first photo after an intra-comment swipe. Never use it there.
            if source == nil && photos.count <= 1 {
                source = Media.source(obj(slide,"photoUrl")) ?? Media.source(obj(slide,"cropUrl"))
            }
        }
        return Self(comment:comment,slide:slide,page:page,
                    count:max(1,photos.count),slideNumber:position,permitted:permitted,source:source)
    }

    func valid(_ owner: NSObject?,root: UIView?) -> Bool {
        guard Model.shared.config[.saveImages], let comment, let slide, let other = Self.current(owner,root:root) else { return false }
        return other.permitted && other.comment === comment && other.slide === slide && other.page == page &&
            other.slideNumber == slideNumber && other.count == count && other.source == source
    }
}

extension Effect {
    func commentPhoto(_ owner: NSObject,in root: UIView) {
        guard Model.shared.config[.saveImages], matches(owner,"TTKCommentPhotoDetailContainerViewController") else { return }
        let button = Control(type:.custom)
        button.accessibilityLabel = tr("Сохранить фото из комментария","Save comment photo")
        button.setImage(UIImage(systemName:"arrow.down.to.line",withConfiguration:
            UIImage.SymbolConfiguration(pointSize:18,weight:.semibold)),for:.normal)
        button.tintColor = .white
        button.backgroundColor = UIColor.black.withAlphaComponent(0.46)
        button.layer.cornerRadius = 22
        let nav = obj(owner,"navBar") as? UIView
        let header = nav.flatMap { $0.displayed ? $0.convert($0.bounds,to:root).maxY:nil }
        let y = max(48,(header ?? 0)-root.safeAreaInsets.top)+6
        button.translatesAutoresizingMaskIntoConstraints = false
        button.accessibilityIdentifier = "sg.ghostbase.jerktok.commentPhoto"
        let version = revision
        let content = UIDeferredMenuElement.uncached { [weak owner,weak root,weak self] done in
            guard self?.revision == version, let owner, let root else { done([]); return }
            guard let selection = DiscussionPhoto.current(owner,root:root) else {
                done([Media.disabled(tr("Дождитесь открытия фото","Wait for the photo to open"),icon:"photo")])
                return
            }
            guard selection.permitted, let file = selection.source else { done([Media.disabled(Media.noPermission)]); return }
            let current: Media.Validity = { [weak owner,weak root] in selection.valid(owner,root:root) }
            let title = selection.count == 1 ? tr("Сохранить фото","Save photo"):
                tr("Сохранить фото \(selection.page+1) из \(selection.count)","Save photo \(selection.page+1) of \(selection.count)")
            let save = UIAction(title:title,image:UIImage(systemName:"photo")) { [weak root] _ in
                guard let root, current() else {
                    Notice.show(tr("Фото изменилось. Откройте меню заново.","The photo changed. Reopen the menu."))
                    return
                }
                Transfer.start([file],from:root,stillCurrent:current)
            }
            guard let series = selection.series() else { done([save]); return }
            let all = UIAction(title:tr("Сохранить все фото (\(selection.count))","Save all photos (\(selection.count))"),
                               image:UIImage(systemName:"photo.stack")) { [weak root] _ in
                let valid: Media.Validity = { current() && series.current(selection.comment,verifyFiles:false) }
                guard let root, current(), series.current(selection.comment,verifyFiles:true) else {
                    Notice.show(tr("Фотографии изменились. Откройте меню заново.","Photos changed. Reopen the menu."))
                    return
                }
                Transfer.start(series.entries.map(\.file),from:root,stillCurrent:valid)
            }
            done([save,all])
        }
        button.menu = UIMenu(children:[content])
        button.showsMenuAsPrimaryAction = true
        install(button,in:root)
        let safe = root.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            button.rightAnchor.constraint(equalTo:safe.rightAnchor,constant:-12),
            button.topAnchor.constraint(equalTo:safe.topAnchor,constant:y),
            button.widthAnchor.constraint(equalToConstant:44),
            button.heightAnchor.constraint(equalToConstant:44)
        ])
        rollback.append { [weak root] in if let root { Transfer.postWillChange(root) } }
    }
}
