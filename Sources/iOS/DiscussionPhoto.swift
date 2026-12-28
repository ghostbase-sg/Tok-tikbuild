import UIKit

/// One settled, centered slide of TikTok's full-screen comment photo viewer.
/// The container persists when the user moves to the next comment or photo.
@MainActor
private struct DiscussionPhoto {
    let comment: ObjectIdentifier
    let slide: ObjectIdentifier
    let page: Int
    let count: Int
    let slideNumber: Int
    let permitted: Bool
    let source: MediaSource?

    static func current(_ owner: NSObject?,root: UIView?) -> Self? {
        guard let owner, let root, root.displayed, matches(owner,"TTKCommentPhotoDetailContainerViewController"),
              let controller = owner as? UIViewController, !controller.isBeingPresented, !controller.isBeingDismissed,
              !controller.isMovingFromParent, !controller.isMovingToParent,
              let table = obj(owner,"tableView") as? UIScrollView, table.displayed,
              !table.isTracking, !table.isDragging, !table.isDecelerating,
              let position = number(owner,"currentVisibleCellIndex")?.intValue, position >= 0, position != NSNotFound else { return nil }
        let center = CGPoint(x:table.bounds.midX,y:table.bounds.midY)
        let cell: UIView?
        if let list = table as? UITableView {
            guard !list.hasUncommittedUpdates, let path = list.indexPathForRow(at:center) else { return nil }
            cell = list.cellForRow(at:path)
        } else {
            cell = table.subviews.first {
                matches($0,"TTKCommentSlideBaseViewCell") && $0.convert($0.bounds,to:table).contains(center)
            }
        }
        guard let cell, cell.displayed, matches(cell,"TTKCommentSlideBaseViewCell"),
              let slide = obj(cell,"slideModel"), matches(slide,"TTKCommentPhotoSlideModel"),
              let detail = obj(cell,"viewController"), obj(detail,"slideModel") === slide, !yes(detail,"isScrolling"),
              let comment = obj(slide,"comment"), matches(comment,"AWECommentModel"), !yes(comment,"commentFolded") else { return nil }
        if let announced = obj(obj(owner,"context"),"currenComment"), announced !== comment {
            guard let id = string(comment,"commentID"), id != "0", id == string(announced,"commentID"),
                  yes(announced,"allowDownloadPhoto") == yes(comment,"allowDownloadPhoto") else { return nil }
        }
        let photos = obj(comment,"imageList") as? [NSObject] ?? []
        let page: Int
        if photos.count > 1 || yes(owner,"currentVisibleCellUsesIntraPhotoPaging") {
            guard let visible = number(owner,"currentVisibleCellIntraPhotoPageIndex")?.intValue,
                  photos.indices.contains(visible), number(detail,"currentIntraPhotoPageIndex")?.intValue == visible else { return nil }
            page = visible
        } else { page = 0 }
        let permitted = yes(comment,"allowDownloadPhoto")
        var source: MediaSource?
        if permitted {
            if photos.indices.contains(page) {
                source = Media.source(obj(photos[page],"originUrl")) ?? Media.source(obj(photos[page],"cropUrl"))
            }
            // The single-photo URL on the slide may still refer to the
            // first photo after an intra-comment swipe. Never use it there.
            if source == nil && photos.count <= 1 {
                source = Media.source(obj(slide,"photoUrl")) ?? Media.source(obj(slide,"cropUrl"))
            }
        }
        return Self(comment:ObjectIdentifier(comment),slide:ObjectIdentifier(slide),page:page,
                    count:max(1,photos.count),slideNumber:position,permitted:permitted,source:source)
    }

    func valid(_ owner: NSObject?,root: UIView?) -> Bool {
        guard Model.shared.config[.saveImages], let other = Self.current(owner,root:root) else { return false }
        return other.permitted && other.comment == comment && other.slide == slide && other.page == page &&
            other.slideNumber == slideNumber && other.source == source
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
        let y = max(root.safeAreaInsets.top+48,header ?? 0)+6
        button.frame = CGRect(x:max(0,root.bounds.width-56),y:y,width:44,height:44)
        button.autoresizingMask = [.flexibleLeftMargin,.flexibleBottomMargin]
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
            done([save])
        }
        button.menu = UIMenu(children:[content])
        button.showsMenuAsPrimaryAction = true
        install(button,in:root)
    }
}
