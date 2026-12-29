import UIKit
import SwiftUI

@MainActor
enum DisplayComment {
    static func handle(_ item: NSObject) -> String? {
        guard let raw = string(obj(item,"author"),"uniqueIDForShow") else { return nil }
        let name = "@" + account(raw)
        return Recognition.isHandle(name) ? name:nil
    }

    static func time(_ item: NSObject) -> Date? {
        guard var stamp = number(item,"createTime")?.doubleValue, stamp.isFinite, stamp > 0 else { return nil }
        while stamp >= 1e11 { stamp /= 1000 }
        return Date(timeIntervalSince1970:stamp)
    }

    static func matchesQuery(_ item: NSObject,_ query: String) -> Bool {
        guard matches(item,"AWECommentModel"), !yes(item,"commentFolded"), !yes(item,"isVideoTitle") else { return false }
        let text = string(item,"content") ?? ""
        let author = handle(item)
        guard !Model.shared.rules.rejectComment(text,author:author) else { return false }
        let nickname = string(obj(item,"author"),"nickname")
        return [text,author,nickname,string(item,"translatedContent")].contains { candidate in
            guard let candidate else { return false }
            return normal(candidate).contains(query)
        }
    }

    static func table(_ owner: NSObject?,_ root: UIView?) -> UITableView? {
        guard let root else { return nil }
        if let list = obj(owner,"listTableView") as? UITableView { return list.isDescendant(of:root) ? list:nil }
        return Visible.nodes(root,budget:420).compactMap { $0 as? UITableView }.first {
            $0.visibleCells.contains { matches($0,"AWECommentPanelBaseCell") }
        }
    }
}

/// A live find bar on the actual TikTok table. No network fetches, no cache
/// beyond the open panel, and no replaying index paths after row reuse.
@MainActor
final class DiscussionSearch: NSObject, UITextFieldDelegate {
    private final class QueryField: UISearchTextField {
        var close: (() -> Void)?
        override func accessibilityPerformEscape() -> Bool {
            guard let close else { return super.accessibilityPerformEscape() }
            close()
            return true
        }
        override var keyCommands: [UIKeyCommand]? {
            (super.keyCommands ?? []) + [UIKeyCommand(input:UIKeyCommand.inputEscape,modifierFlags:[],action:#selector(escape))]
        }
        @objc private func escape() { close?() }
    }

    // A row can return to the reuse pool before its highlight fades. Hide the
    // decoration immediately on detach, even in search-only configurations
    // where no general comment-cell callbacks are installed.
    private final class Highlight: UIView, JTDecoration {
        weak var comment: NSObject?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { isHidden = true }
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            if comment == nil || obj(superview,"commentModel") !== comment { isHidden = true }
        }
    }

    private struct Result {
        let path: IndexPath
        weak var comment: NSObject?
        let id: String?
        init(_ path: IndexPath,_ item: NSObject) {
            self.path = path
            comment = item
            id = string(item,"commentID")
        }
        func isCurrent(_ item: NSObject?) -> Bool {
            guard let item else { return false }
            if let id, id != "0" { return id == string(item,"commentID") }
            return comment === item
        }
    }

    private weak var owner: NSObject?
    private weak var container: UIView?
    private weak var list: UITableView?
    private weak var post: NSObject?
    private var postID: String?
    private weak var marked: UIView?
    private var scan: Task<Void,Never>?
    private var found: [Result] = []
    private var index = -1
    private var term = ""
    private let field = QueryField()
    private let tools = PanelView()
    private let count = Badge()
    private let previous = Control(type:.system)
    private let next = Control(type:.system)
    private let button = Control(type:.system)
    private let close = Control(type:.system)

    func attach(_ root: UIView,to state: Effect) {
        owner = state.owner
        container = root
        list = DisplayComment.table(owner,root)
        let header = obj(owner,"listHeaderView") as? UIView
        let parent = header.flatMap {
            $0.isDescendant(of:root) && $0.displayed && $0.bounds.width > 160 && $0.bounds.height >= 38 ? $0:nil
        } ?? root
        let y = parent === root ? root.safeAreaInsets.top:0
        let centerY = y + min(32,max(20,(parent === root ? 44:parent.bounds.height)/2))
        button.tintColor = .label
        button.setImage(UIImage(systemName:"magnifyingglass",withConfiguration:
            UIImage.SymbolConfiguration(pointSize:17,weight:.semibold)),for:.normal)
        button.accessibilityLabel = tr("Поиск по загруженным комментариям","Search loaded comments")
        button.addAction(UIAction { [weak self] _ in self?.show() },for:.touchUpInside)
        let slot = Self.openSlot(in:parent,centerY:centerY)
        if let slot {
            button.frame = slot
            button.autoresizingMask = slot.midX < parent.bounds.midX ? .flexibleRightMargin:.flexibleLeftMargin
            state.install(button,in:parent)
        } else {
            // Certain layouts put a full-width tab strip in the header.
            let origin = parent.convert(parent.bounds,to:root).maxY
            let top = parent === root ? root.safeAreaInsets.top+46:origin+3
            button.frame = CGRect(x:max(0,root.bounds.width-48),y:top,width:40,height:40)
            button.layer.cornerRadius = 20
            button.backgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(0.96)
            button.autoresizingMask = .flexibleLeftMargin
            state.install(button,in:root)
        }
        let zone = parent.convert(parent.bounds,to:root)
        let barY = max(root.safeAreaInsets.top,parent === root ? root.safeAreaInsets.top:zone.minY)
        let width = min(root.bounds.width,parent.bounds.width)
        let barX = max(0,min(root.bounds.width-width,zone.minX))
        tools.frame = CGRect(x:barX,y:barY,width:width,height:50)
        tools.backgroundColor = .systemBackground
        tools.autoresizingMask = [.flexibleWidth,.flexibleBottomMargin]
        tools.accessibilityViewIsModal = false
        let accent = UIColor(Model.shared.config.readableTint)
        field.font = TypeScale.text(15)
        field.tintColor = accent
        field.accessibilityLabel = tr("Текст или автор","Comment or creator")
        field.placeholder = width < 350 ? tr("Поиск","Search"):tr("Текст или автор","Text or creator")
        field.clearButtonMode = .always
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.returnKeyType = .search
        field.delegate = self
        field.close = { [weak self] in self?.dismiss() }
        field.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        field.addTarget(self,action:#selector(changed),for:.editingChanged)
        count.font = .monospacedDigitSystemFont(ofSize:12,weight:.medium)
        count.textAlignment = .center
        count.textColor = .secondaryLabel
        count.setContentCompressionResistancePriority(.defaultHigh,for:.horizontal)
        count.adjustsFontSizeToFitWidth = true
        count.minimumScaleFactor = 0.72
        count.widthAnchor.constraint(lessThanOrEqualToConstant:width < 350 ? 49:62).isActive = true
        let icons = [
            (previous,"chevron.up",tr("Предыдущее совпадение","Previous match"),-1),
            (next,"chevron.down",tr("Следующее совпадение","Next match"),1),
            (close,"xmark",tr("Закрыть поиск","Close search"),0)
        ]
        for (control,symbol,name,step) in icons {
            control.tintColor = step == 0 ? .label:accent
            control.accessibilityLabel = name
            control.setImage(UIImage(systemName:symbol,withConfiguration:UIImage.SymbolConfiguration(pointSize:15,weight:.semibold)),for:.normal)
            control.widthAnchor.constraint(equalToConstant:width < 350 ? 40:44).isActive = true
            control.heightAnchor.constraint(equalToConstant:44).isActive = true
            control.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                if step == 0 { self.dismiss(); return }
                // Tapping an arrow leaves editing and makes the last rows
                // reachable even in tables that don't inset for the keyboard.
                self.field.resignFirstResponder()
                self.move(step)
            },for:.touchUpInside)
        }
        let row = UIStackView(arrangedSubviews:[field,count,previous,next,close])
        row.axis = .horizontal
        row.alignment = .center
        row.setCustomSpacing(6,after:field)
        row.translatesAutoresizingMaskIntoConstraints = false
        tools.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo:tools.leadingAnchor,constant:12),
            row.trailingAnchor.constraint(equalTo:tools.trailingAnchor,constant:-4),
            row.centerYAnchor.constraint(equalTo:tools.centerYAnchor)
        ])
        tools.isHidden = true
        state.install(tools,in:root)
        state.rollback.append { [weak self] in self?.dismiss() }
        updateCount()
    }

    private static func openSlot(in header: UIView,centerY: CGFloat) -> CGRect? {
        let width = header.bounds.width
        let obstacles = Visible.nodes(header,budget:90).filter { view in
            view !== header && !(view is JTDecoration) &&
                (view is UIControl || view is UILabel || view is UIImageView || view.isAccessibilityElement ||
                 (view.bounds.width <= 70 && !(view.gestureRecognizers ?? []).isEmpty))
        }.map { $0.convert($0.bounds,to:header) }
        for x in [CGFloat(5),47,width-90,width-132] {
            let frame = CGRect(x:x,y:centerY-20,width:40,height:40)
            if frame.minX > 0 && frame.maxX < width && !obstacles.contains(where:{ $0.intersects(frame) }) { return frame }
        }
        return nil
    }
    private func show() {
        guard container?.displayed == true else { return }
        list = DisplayComment.table(owner,container)
        guard list?.displayed == true else { Notice.show(tr("Комментарии ещё загружаются","Comments are still loading"),in:container); return }
        post = obj(owner,"model") ?? obj(obj(owner,"listManager"),"awemeModel")
        postID = string(post,"itemID")
        button.isHidden = true
        tools.isHidden = false
        tools.superview?.bringSubviewToFront(tools)
        if !UIAccessibility.isReduceMotionEnabled {
            tools.alpha = 0
            UIView.animate(withDuration:0.18) { self.tools.alpha = 1 }
        }
        NotificationCenter.default.addObserver(self,selector:#selector(keyboardChanged),
                                               name:UIResponder.keyboardDidChangeFrameNotification,object:nil)
        field.becomeFirstResponder()
    }
    private func dismiss() {
        NotificationCenter.default.removeObserver(self,name:UIResponder.keyboardDidChangeFrameNotification,object:nil)
        scan?.cancel()
        scan = nil
        marked?.removeFromSuperview()
        field.resignFirstResponder()
        field.text = nil
        post = nil
        postID = nil
        tools.isHidden = true
        button.isHidden = false
        term = ""
        index = -1
        found = []
        updateCount()
    }

    @objc private func keyboardChanged() {
        guard let list = liveList(), let cell = marked?.superview as? UITableViewCell,
              found.indices.contains(index), found[index].isCurrent(obj(cell,"commentModel")),
              list.indexPath(for:cell) == found[index].path else { return }
        reveal(cell,in:list)
    }

    // Work in the table's content coordinates. The native panel can already
    // compensate for part or all of the keyboard, depending on its height.
    private func reveal(_ cell: UITableViewCell,in list: UITableView) {
        guard let container, !list.isTracking, !list.isDecelerating, !list.hasUncommittedUpdates else { return }
        let inset = list.adjustedContentInset
        let viewport = list.bounds.inset(by:inset)
        let bar = tools.convert(tools.bounds,to:list)
        let keyboard = container.convert(container.keyboardLayoutGuide.layoutFrame,to:list)
        let top = max(viewport.minY,bar.maxY)+4
        let bottom = (keyboard.intersects(viewport) ? min(viewport.maxY,keyboard.minY):viewport.maxY)-4
        guard bottom-top > 30 else { return }
        let row = cell.convert(cell.bounds,to:list)
        guard row.minY < top || row.maxY > bottom else { return }
        let shift = row.height >= bottom-top ? row.minY-top:row.midY-(top+bottom)/2
        let lower = -inset.top
        let upper = max(lower,list.contentSize.height-list.bounds.height+inset.bottom)
        let y = min(upper,max(lower,list.contentOffset.y+shift))
        if abs(list.contentOffset.y-y) > 0.5 {
            list.setContentOffset(CGPoint(x:list.contentOffset.x,y:y),animated:false)
            list.layoutIfNeeded()
        }
    }

    // A reused panel can retain the same list and manager while switching
    // videos. A result belonging to the old post must never scroll the new one.
    private func liveList() -> UITableView? {
        guard Model.shared.config[.searchComments], let owner, let container, let list, list.displayed, tools.displayed,
              list.isDescendant(of:container), list.window === tools.window else { return nil }
        if let current = obj(owner,"listTableView") as? UITableView, current !== list { return nil }
        let managerPost = obj(obj(owner,"listManager"),"awemeModel")
        let current = obj(owner,"model") ?? managerPost
        if let postID, postID != "0", !postID.isEmpty {
            guard string(current,"itemID") == postID else { return nil }
            if let id = string(managerPost,"itemID"), id != "0", !id.isEmpty, id != postID { return nil }
        } else if current !== post { return nil }
        return list
    }
    @objc private func changed() {
        guard field.markedTextRange == nil else { return }
        term = normal(String((field.text ?? "").prefix(180)))
        if !term.isEmpty { search(term,delayed:true); return }
        scan?.cancel()
        marked?.removeFromSuperview()
        found = []
        index = -1
        updateCount()
    }
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        let q = normal(String((textField.text ?? "").prefix(180)))
        if q.isEmpty { dismiss() }
        // The live search already selected the first hit. Pressing Search
        // dismisses the keyboard and keeps that result in view.
        else if term == q, !found.isEmpty { move(index < 0 ? 1:0) }
        else { term = q; search(q,delayed:false) }
        return false
    }

    private func search(_ query: String,delayed: Bool,retries: Int = 2) {
        scan?.cancel()
        marked?.removeFromSuperview()
        found = []
        index = -1
        count.text = "…"
        count.accessibilityLabel = tr("Поиск по комментариям","Searching comments")
        count.isHidden = false
        previous.isEnabled = false
        next.isEnabled = false
        scan = Task { [weak self] in
            if delayed { try? await Task.sleep(nanoseconds:240_000_000) }
            guard !Task.isCancelled, let self, self.term == query else { return }
            guard let list = self.liveList() else { self.dismiss(); return }
            for _ in 0..<4 where list.hasUncommittedUpdates {
                do { try await Task.sleep(nanoseconds:150_000_000) } catch { return }
            }
            guard !Task.isCancelled, self.term == query else { return }
            guard self.liveList() === list else { self.dismiss(); return }
            guard !list.hasUncommittedUpdates else { self.refresh(query,retries:retries); return }
            let manager = obj(self.owner,"listManager")
            var results = [Result]()
            var visits = 0
            if let manager, matches(manager,"AWECommentListManager") {
                let sections = list.numberOfSections
                for section in 0..<sections {
                    guard sections == list.numberOfSections, !list.hasUncommittedUpdates else {
                        self.refresh(query,retries:retries)
                        return
                    }
                    let rows = list.numberOfRows(inSection:section)
                    for row in 0..<rows {
                        if visits % 28 == 0 {
                            await Task.yield()
                            guard !Task.isCancelled, self.term == query else { return }
                            guard self.liveList() === list else { self.dismiss(); return }
                            guard obj(self.owner,"listManager") === manager, !list.hasUncommittedUpdates,
                                  sections == list.numberOfSections, rows == list.numberOfRows(inSection:section) else {
                                self.refresh(query,retries:retries)
                                return
                            }
                        }
                        visits += 1
                        let path = IndexPath(row:row,section:section)
                        guard self.valid(path,in:list), let item = JTCommentAtIndex(manager,path),
                              DisplayComment.matchesQuery(item,query) else { continue }
                        results.append(Result(path,item))
                    }
                }
            }
            if results.isEmpty {
                for cell in list.visibleCells {
                    guard let path = list.indexPath(for:cell), let item = obj(cell,"commentModel"),
                          DisplayComment.matchesQuery(item,query) else { continue }
                    results.append(Result(path,item))
                }
            }
            guard !Task.isCancelled, self.term == query, self.tools.displayed else { return }
            self.found = results
            self.index = -1
            if !results.isEmpty { self.move(1,retries:retries) }
            else {
                self.updateCount()
                UIAccessibility.post(notification:.announcement,argument:tr("Не найдено","No matches"))
            }
        }
    }
    // Expanded replies can shift every following row. Never present a
    // partial scan as a result count or silently highlight another comment.
    private func refresh(_ query: String,retries: Int) {
        guard !Task.isCancelled, term == query, !query.isEmpty, tools.displayed else { return }
        if retries > 0 { search(query,delayed:true,retries:retries-1); return }
        marked?.removeFromSuperview()
        found = []
        index = -1
        updateCount()
        count.text = "–"
        let hint = tr("Комментарии обновляются. Повторите поиск.","Comments are updating. Search again.")
        count.accessibilityLabel = hint
        Notice.show(hint,in:container)
    }
    private func valid(_ path: IndexPath,in list: UITableView) -> Bool {
        path.count == 2 && !list.hasUncommittedUpdates && path.section >= 0 && path.section < list.numberOfSections &&
            path.row >= 0 && path.row < list.numberOfRows(inSection:path.section)
    }
    private func updateCount() {
        count.isHidden = term.isEmpty
        count.text = found.isEmpty ? tr("Нет","None"):"\(max(1,index+1))/\(found.count)"
        count.accessibilityLabel = found.isEmpty ? tr("Нет совпадений","No matches"):
            tr("Совпадение \(max(1,index+1)) из \(found.count)","Match \(max(1,index+1)) of \(found.count)")
        previous.isEnabled = !found.isEmpty
        next.isEnabled = !found.isEmpty
    }
    private func move(_ step: Int,retries: Int = 2) {
        guard let list = liveList() else { dismiss(); return }
        guard !found.isEmpty else { return }
        let query = term
        guard !list.hasUncommittedUpdates else { refresh(query,retries:retries); return }
        let selected = (index+step+found.count) % found.count
        let result = found[selected]
        var path = result.path
        let manager = obj(owner,"listManager")
        func at(_ path: IndexPath) -> NSObject? {
            guard valid(path,in:list) else { return nil }
            return obj(list.cellForRow(at:path),"commentModel") ?? manager.flatMap { JTCommentAtIndex($0,path) }
        }
        var current = at(path)
        // Expanding replies shifts subsequent rows. Try the manager's reverse
        // lookup before restarting a potentially large search.
        if !result.isCurrent(current), let manager, let comment = result.comment,
           let moved = JTCommentIndex(manager,comment), moved != path {
            path = moved
            current = at(path)
        }
        guard result.isCurrent(current), let current, DisplayComment.matchesQuery(current,query),
              valid(path,in:list) else {
            refresh(query,retries:retries)
            return
        }
        marked?.removeFromSuperview()
        if list.indexPathsForVisibleRows?.contains(path) != true {
            list.scrollToRow(at:path,at:.middle,animated:false)
            list.layoutIfNeeded()
        }
        guard liveList() === list, valid(path,in:list), let cell = list.cellForRow(at:path),
              result.isCurrent(obj(cell,"commentModel")) else { refresh(query,retries:retries); return }
        reveal(cell,in:list)
        guard query == term, found.indices.contains(selected), list.indexPath(for:cell) == path,
              let item = obj(cell,"commentModel"), result.isCurrent(item), DisplayComment.matchesQuery(item,query)
        else { refresh(query,retries:retries); return }
        found[selected] = Result(path,item)
        index = selected
        updateCount()
        let highlight = Highlight(frame:cell.bounds)
        highlight.comment = item
        highlight.isUserInteractionEnabled = false
        highlight.backgroundColor = UIColor(Model.shared.config.readableTint).withAlphaComponent(0.18)
        highlight.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        cell.addSubview(highlight)
        marked = highlight
        UIView.animate(withDuration:UIAccessibility.isReduceMotionEnabled ? 0.1:0.8,delay:0.75,options:[.allowUserInteraction],animations:{ highlight.alpha = 0 }) { _ in
            highlight.removeFromSuperview()
        }
        UIAccessibility.post(notification:.announcement,argument:count.accessibilityLabel)
    }
}
