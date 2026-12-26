import UIKit

@MainActor
final class Discussion: NSObject, UISearchBarDelegate {
    private static let opened = NSHashTable<NSObject>.weakObjects()
    static func expand(_ footer: UIView) {
        guard matches(footer,"AWESubCommentFooterView"), yes(footer,"shouldExpandWhenTapped"),
              !yes(footer,"isLoading"), let item = obj(footer,"subCommentInfo"), !opened.contains(item),
              let button = obj(footer,"expandView") as? UIView, button.displayed else { return }
        opened.add(item)
        _ = footer.accessibilityActivate()
    }
    weak var owner: NSObject?
    weak var container: UIView?
    private var last = ""
    private var index = -1
    let field = UISearchBar()
    let tools = PanelView()
    func attach(_ root: UIView, to state: Effect) {
        owner = state.owner
        container = root
        let header = obj(owner,"listHeaderView") as? UIView
        let parent = header ?? root
        let button = Control(type:.system)
        button.tintColor = .label
        button.setImage(UIImage(systemName:"magnifyingglass"),for:.normal)
        button.accessibilityLabel = tr("Поиск по загруженным комментариям","Search loaded comments")
        button.frame = CGRect(x:8,y:header == nil ? root.safeAreaInsets.top+4:2,width:40,height:40)
        button.addAction(UIAction { [weak self] _ in self?.show() },for:.touchUpInside)
        state.install(button,in:parent)
        tools.backgroundColor = .systemBackground
        tools.autoresizingMask = .flexibleWidth
        tools.frame = CGRect(x:0,y:header == nil ? root.safeAreaInsets.top:0,width:parent.bounds.width,height:48)
        field.searchBarStyle = .minimal
        field.showsCancelButton = true
        field.frame = tools.bounds
        field.placeholder = tr("По загруженным комментариям","Search loaded comments")
        field.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        field.delegate = self
        tools.addSubview(field)
        tools.isHidden = true
        state.install(tools,in:parent)
    }
    func show() {
        tools.isHidden = false
        tools.superview?.bringSubviewToFront(tools)
        field.becomeFirstResponder()
    }
    func searchBarCancelButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
        tools.isHidden = true
    }
    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        let q = normal(searchBar.text ?? "")
        guard let list = obj(owner,"listTableView") as? UITableView, !q.isEmpty else { return }
        var paths: [IndexPath] = []
        if let manager = obj(owner,"listManager"), let data = obj(manager,"dataList") as? [NSObject] {
            for entry in data.prefix(1200) where matches(entry,"AWECommentModel") {
                let rows = [entry] + (obj(entry,"replyComments") as? [NSObject] ?? [])
                for row in rows where normal(string(row,"content") ?? "").contains(q) {
                    if let path = JTCommentIndex(manager,row), path.count == 2, path.section >= 0,
                       path.section < list.numberOfSections, path.row >= 0, path.row < list.numberOfRows(inSection:path.section) {
                        paths.append(path)
                    }
                }
            }
        }
        if paths.isEmpty {
            for cell in list.visibleCells {
                guard let text = string(obj(cell,"commentModel"),"content"), normal(text).contains(q),
                      let path = list.indexPath(for:cell) else { continue }
                paths.append(path)
            }
        }
        if q != last { last = q; index = -1 }
        let count = UILabel()
        count.font = .preferredFont(forTextStyle:.caption1)
        count.textColor = .secondaryLabel
        if !paths.isEmpty {
            index = (index+1) % paths.count
            let path = paths[index]
            list.scrollToRow(at:path,at:.middle,animated:false)
            list.layoutIfNeeded()
            if let cell = list.cellForRow(at:path) {
                let highlight = PanelView(frame:cell.bounds)
                highlight.isUserInteractionEnabled = false
                highlight.backgroundColor = UIColor(Model.shared.config.accent.color).withAlphaComponent(0.20)
                cell.addSubview(highlight)
                UIView.animate(withDuration:1.2,animations:{ highlight.alpha = 0 }) { _ in highlight.removeFromSuperview() }
            }
            count.text = "\(index+1)/\(paths.count)  "
        } else { count.text = "0  " }
        count.sizeToFit()
        searchBar.searchTextField.rightView = count
        searchBar.searchTextField.rightViewMode = .always
    }
}

private final class CommentMenu: NSObject, UIContextMenuInteractionDelegate {
    weak var cell: UIView?
    var actions: (() -> [UIMenuElement])?
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction,configurationForMenuAtLocation location:CGPoint) -> UIContextMenuConfiguration? {
        guard let options = actions?(), !options.isEmpty else { return nil }
        return UIContextMenuConfiguration(identifier:nil,previewProvider:nil) { _ in UIMenu(children:options) }
    }
}

extension Effect {
    func discussion(_ vc:NSObject,_ view:UIView) {
        let c = Model.shared.config
        if c[.searchComments] {
            let search = Discussion()
            retained = search
            search.attach(view,to:self)
        }
        if c.opacity < 1 {
            let table = obj(vc,"listTableView") as? UIView
            for case let v? in [Optional(view),table,table?.superview] {
                guard let color = v.backgroundColor, color.cgColor.alpha > 0 else { continue }
                v.backgroundColor = color.withAlphaComponent(c.opacity)
                rollback.append { [weak v] in v?.backgroundColor = color }
            }
        }
        if c[.noShift], let area = Host.instance.post?.viewIfLoaded {
            for v in [area] + Visible.nodes(area,budget:100).filter({ matches($0,"TTKFeedInteractionPlayerOverlayView") }) {
                let t = v.transform
                guard t.b == 0, t.c == 0, t.a > 0.3, t.a < 1, abs(t.a-t.d) < 0.02 else { continue }
                v.transform = .identity
                rollback.append { [weak v] in if v?.transform == .identity { v?.transform = t } }
            }
        }
        if let list = obj(vc,"listTableView") as? UITableView {
            for cell in list.visibleCells where matches(cell,"AWECommentPanelBaseCell") { Host.instance.receive(cell,"commentCell") }
        }
    }
    private func pictures(_ cell: UIView) -> [(UIView,UIImage)] {
        var result: [(UIView,UIImage)] = []
        for field in ["stickerPreview","photoPreview"] {
            guard let box = obj(cell,field) as? UIView, box.displayed else { continue }
            let candidates = Visible.nodes(box,budget:36).compactMap { $0 as? UIImageView }.filter {
                $0.bounds.width >= 32 && $0.bounds.height >= 32 && $0.image != nil
            }
            if let image = candidates.max(by:{$0.bounds.width < $1.bounds.width})?.image { result.append((box,image)) }
        }
        return result
    }
    private func filterMedia(_ cell: UIView) {
        let blocked = Set(Model.shared.config[.blockedImages])
        for (box,image) in pictures(cell) {
            if let key = Visible.imageID(image), blocked.contains(key) {
                _ = Visible.imageID(image,remember:true)
                hide(box)
            }
        }
    }
    func comment(_ cell:UIView) {
        guard let model = obj(cell,"commentModel"), matches(model,"AWECommentModel") else { return }
        let c = Model.shared.config
        let text = string(model,"content") ?? ""
        if !c[.commentWords].isEmpty && Model.shared.rules.rejectComment(text) {
            let reveal = Control(type:.system)
            reveal.frame = cell.bounds
            reveal.autoresizingMask = [.flexibleWidth,.flexibleHeight]
            reveal.backgroundColor = .systemBackground
            reveal.setTitle(tr("Скрытый комментарий · Показать","Hidden comment · Show"),for:.normal)
            reveal.tintColor = .secondaryLabel
            reveal.addAction(UIAction { [weak reveal] _ in reveal?.removeFromSuperview() },for:.touchUpInside)
            install(reveal,in:cell)
            return
        }
        if c.opacity < 1 {
            let old = cell.backgroundColor
            cell.backgroundColor = .clear
            rollback.append { [weak cell] in cell?.backgroundColor = old }
        }
        if c[.blockMedia], !c[.blockedImages].isEmpty {
            filterMedia(cell)
            later(0.65) { effect,row in
                if let cell = row as? UIView, cell.displayed, obj(cell,"commentModel") === model { effect.filterMedia(cell) }
            }
        }
        guard c[.copyText] || c[.blockMedia] || c[.saveImages] else { return }
        let menu = CommentMenu()
        menu.actions = { [weak cell, weak self, weak model] in
            guard let cell, let self, let model, obj(cell,"commentModel") === model else { return [] }
            var options: [UIMenuElement] = []
            if c[.copyText], !text.isEmpty {
                options.append(UIAction(title:tr("Копировать текст","Copy text"),image:UIImage(systemName:"doc.on.doc")) { _ in
                    UIPasteboard.general.string = text
                })
            }
            for (_,image) in self.pictures(cell) {
                if c[.blockMedia] {
                    options.append(UIAction(title:tr("Скрывать это изображение","Block this image"),image:UIImage(systemName:"eye.slash")) { _ in
                        guard let key = Visible.imageID(image,remember:true) else { return }
                        Model.shared.config[.blockedImages].append(key)
                    })
                }
                if c[.saveImages], yes(model,"allowDownloadPhoto") {
                    options.append(UIAction(title:tr("Сохранить изображение","Save image"),image:UIImage(systemName:"square.and.arrow.down")) { [weak cell] _ in
                        if let cell { Media.share([image],from:cell) }
                    })
                }
            }
            return options
        }
        retained = menu
        let interaction = UIContextMenuInteraction(delegate:menu)
        cell.addInteraction(interaction)
        rollback.append { [weak cell] in cell?.removeInteraction(interaction) }
    }
}
