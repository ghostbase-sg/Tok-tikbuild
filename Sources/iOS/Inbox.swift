import UIKit
import LocalAuthentication
import CryptoKit
import SwiftUI

private func token(_ components: String...) -> String {
    SHA256.hash(data:Data(components.joined(separator:"\u{1f}").utf8)).map { String(format:"%02x",$0) }.joined()
}

private func threadID(_ conversation: NSObject?) -> String? {
    guard let user = string(conversation,"currentUserID"), let chat = string(conversation,"conversationID"),
          user != "0", chat != "0" else { return nil }
    return token(user,chat)
}

// A bounded cache of previously rendered plain text. Never read an IM database or a message payload.
actor TextCache {
    typealias Entry = MessageBook.Entry
    static let store = TextCache()
    private var book: MessageBook?
    private var dirty = false
    private var path: URL {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("JerkTok",isDirectory:true).appendingPathComponent("visible.plist")
    }
    private func open() throws {
        if book != nil { return }
        guard FileManager.default.fileExists(atPath:path.path) else { book = MessageBook(); return }
        book = MessageBook(try PropertyListDecoder().decode([String:Entry].self,from:Data(contentsOf:path)))
    }
    private func save() throws {
        guard dirty, let book else { return }
        var dir = path.deletingLastPathComponent()
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.protectionKey:FileProtectionType.complete])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try dir.setResourceValues(values)
        let data = try PropertyListEncoder().encode(book.rows)
        try data.write(to:path,options:[.atomic,.completeFileProtection])
        dirty = false
    }
    private func mark() {
        guard !dirty else { return }
        dirty = true
        Task {
            try? await Task.sleep(nanoseconds:1_300_000_000)
            flush()
        }
    }
    func flush() { try? save() }
    func releaseMemory() {
        flush()
        if !dirty { book = nil }
    }
    func capture(_ ids: [String],thread: String,body: String,date: Date,outgoing: Bool) {
        guard (try? open()) != nil else { return }
        if book?.record(ids,thread:thread,body:body,date:date,outgoing:outgoing) == true { mark() }
    }
    func recall(_ ids: [String],thread: String) -> Entry? {
        guard (try? open()) != nil, let (row,changed) = book?.recall(ids,thread:thread) else { return nil }
        if changed { mark() }
        return row
    }
    func history(_ thread: String) throws -> [Entry] {
        try open()
        return book?.history(thread) ?? []
    }
    func erase(_ thread: String) throws {
        try open()
        book?.erase(thread)
        dirty = true
        try save()
    }
    func erase() throws {
        if FileManager.default.fileExists(atPath:path.path) { try FileManager.default.removeItem(at:path) }
        book = MessageBook()
        dirty = false
    }
}

@MainActor
final class ChatLock: NSObject {
    private static let key = "sg.ghostbase.JerkTok.locked"
    private static var sessions = NSMapTable<UIViewController,ChatLock>.weakToStrongObjects()
    private static var locks = Set(UserDefaults.standard.stringArray(forKey:key) ?? []) {
        didSet { UserDefaults.standard.set(Array(locks),forKey:key) }
    }
    static var any: Bool { !locks.isEmpty }
    static var faceID: Bool {
        guard Bundle.main.object(forInfoDictionaryKey:"NSFaceIDUsageDescription") != nil else { return false }
        let context = LAContext()
        return context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,error:nil) && context.biometryType == .faceID
    }
    static func attach(_ vc: UIViewController) {
        guard let id = threadID(obj(vc,"conversation")) else {
            if any { unknown(vc) }
            return
        }
        let current = sessions.object(forKey:vc)
        if current?.thread == id { current?.refresh(); return }
        current?.remove()
        let session = ChatLock(vc,id)
        sessions.setObject(session,forKey:vc)
        session.refresh()
    }
    static func hide(_ vc: UIViewController) {
        guard let session = sessions.object(forKey:vc) else { return }
        session.context?.invalidate()
        session.context = nil
        session.obscure()
    }
    static func changed() {
        if !Model.shared.config.changesChat && !any {
            for case let session as ChatLock in sessions.objectEnumerator()?.allObjects ?? [] { session.remove() }
            sessions.removeAllObjects()
            Task { await TextCache.store.releaseMemory() }
        }
    }
    static func visible(_ id: String) -> Bool {
        guard locks.contains(id) else { return true }
        return sessions.objectEnumerator()?.allObjects.compactMap { $0 as? ChatLock }.contains {
            $0.thread == id && $0.unlocked && $0.owner?.viewIfLoaded?.window != nil
        } == true
    }
    private static func unknown(_ vc: UIViewController) {
        let old = sessions.object(forKey:vc)
        if old?.thread == "" { old?.refresh(); return }
        old?.remove()
        let session = ChatLock(vc,"")
        sessions.setObject(session,forKey:vc)
        session.refresh()
    }
    private weak var owner: UIViewController?
    private let thread: String
    private var unlocked = false
    private var context: LAContext?
    private let bar = Control(type:.system)
    private let shield = PanelView()
    private var locked: Bool { thread.isEmpty || Self.locks.contains(thread) }
    init(_ vc: UIViewController,_ thread: String) {
        owner = vc
        self.thread = thread
        super.init()
        let observer = NotificationCenter.default
        observer.addObserver(self,selector:#selector(obscure),name:UIApplication.willResignActiveNotification,object:nil)
        observer.addObserver(self,selector:#selector(refresh),name:.jtChanged,object:nil)
        let host = vc.view!
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.layer.cornerRadius = 22
        bar.backgroundColor = .secondarySystemGroupedBackground
        bar.tintColor = .label
        bar.showsMenuAsPrimaryAction = true
        bar.accessibilityLabel = tr("Действия с чатом","Chat actions")
        host.addSubview(bar)
        NSLayoutConstraint.activate([bar.trailingAnchor.constraint(equalTo:host.safeAreaLayoutGuide.trailingAnchor,constant:-10),
            bar.topAnchor.constraint(equalTo:host.safeAreaLayoutGuide.topAnchor,constant:52),
            bar.widthAnchor.constraint(equalToConstant:44),bar.heightAnchor.constraint(equalTo:bar.widthAnchor)])
        shield.backgroundColor = .systemBackground
        shield.frame = host.bounds
        shield.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        shield.accessibilityViewIsModal = true
        let title = Badge()
        title.text = thread.isEmpty ? tr("Проверяем диалог","Checking conversation"):tr("Диалог заблокирован","Conversation locked")
        title.font = TypeScale.text(20,weight:650)
        title.textAlignment = .center
        title.numberOfLines = 0
        let open = Control(type:.system)
        open.setTitle(tr("  Открыть с Face ID","  Open with Face ID"),for:.normal)
        open.setImage(UIImage(systemName:"faceid"),for:.normal)
        open.titleLabel?.font = .preferredFont(forTextStyle:.headline)
        open.tintColor = .label
        open.isHidden = thread.isEmpty
        open.addAction(UIAction { [weak self] _ in self?.authenticate() },for:.touchUpInside)
        let back = Control(type:.system)
        back.setTitle(tr("Назад","Back"),for:.normal)
        back.addAction(UIAction { [weak vc] _ in
            if let nav = vc?.navigationController, nav.viewControllers.count > 1 { nav.popViewController(animated:true) }
            else { vc?.dismiss(animated:true) }
        },for:.touchUpInside)
        let stack = UIStackView(arrangedSubviews:[title,open,back])
        stack.axis = .vertical
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        shield.addSubview(stack)
        NSLayoutConstraint.activate([stack.centerXAnchor.constraint(equalTo:shield.centerXAnchor),stack.centerYAnchor.constraint(equalTo:shield.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo:shield.widthAnchor,constant:-42),
            open.heightAnchor.constraint(greaterThanOrEqualToConstant:44),back.heightAnchor.constraint(greaterThanOrEqualToConstant:44)])
        if thread.isEmpty {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.65) { [weak vc,weak self] in
                guard let self, let vc, self.shield.window != nil else { return }
                Self.attach(vc)
                if self.shield.window != nil {
                    title.text = tr("Не удалось определить диалог. Откройте его заново.","Couldn’t identify this chat. Reopen it to try again.")
                }
            }
        }
    }
    private func authenticate() {
        guard context == nil else { return }
        guard Self.faceID else {
            Notice.show(tr("Face ID недоступен. Проверьте его в настройках iPhone.","Face ID unavailable. Check your iPhone settings."),in:shield)
            return
        }
        let request = LAContext()
        context = request
        let identity = ObjectIdentifier(request)
        request.localizedFallbackTitle = ""
        request.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
            localizedReason:tr("Доступ к этому диалогу","Access this conversation")) { [weak self] ok,_ in
            DispatchQueue.main.async {
                guard let self, self.context.map(ObjectIdentifier.init) == identity else { return }
                self.context = nil
                guard ok, let owner = self.owner, owner.viewIfLoaded?.window != nil, threadID(obj(owner,"conversation")) == self.thread,
                      UIApplication.shared.applicationState != .background else { return }
                self.unlocked = true
                self.refresh()
                if let root = owner.viewIfLoaded, Model.shared.config[.keepText] {
                    for view in Visible.nodes(root,budget:700) where matches(view,"AWEIMMessageBaseCellView") {
                        Host.instance.receive(view,"message")
                    }
                }
            }
        }
    }
    @objc func obscure() {
        closeHistory()
        Task { await TextCache.store.flush() }
        unlocked = false
        refresh()
    }
    func remove() {
        closeHistory()
        NotificationCenter.default.removeObserver(self)
        context?.invalidate()
        context = nil
        shield.removeFromSuperview()
        bar.removeFromSuperview()
    }
    @objc func refresh() {
        guard let host = owner?.viewIfLoaded else { return }
        if locked && !unlocked {
            if host.window != nil { host.endEditing(true) }
            if shield.superview == nil { host.addSubview(shield) }
            host.bringSubviewToFront(shield)
            return
        }
        shield.removeFromSuperview()
        let c = Model.shared.config
        if !c[.keepText] { closeHistory() }
        var actions: [UIMenuElement] = []
        if !thread.isEmpty && (locked || (c[.lockChats] && Self.faceID)) {
            actions.append(UIAction(title:locked ? tr("Снять блокировку","Remove lock"):tr("Закрыть с Face ID","Lock with Face ID"),
                                    image:UIImage(systemName:"faceid")) { [weak self] _ in
                guard let self else { return }
                if self.locked && self.unlocked { Self.locks.remove(self.thread) }
                else if Self.faceID { Self.locks.insert(self.thread) }
                self.obscure()
            })
        }
        if c[.keepText], !thread.isEmpty {
            actions.append(UIAction(title:tr("Показанные сообщения","Viewed messages"),image:UIImage(systemName:"clock")) { [weak self] _ in self?.showHistory() })
        }
        bar.isHidden = actions.isEmpty
        bar.setImage(UIImage(systemName:locked ? "lock.open":"ellipsis.circle"),for:.normal)
        bar.menu = UIMenu(children:actions)
        host.bringSubviewToFront(bar)
    }
    private var history: UIViewController?
    private var request = 0
    private func showHistory(selected: [String] = []) {
        request &+= 1
        let version = request
        Task { [weak self] in
            guard let self else { return }
            do {
                let focus = selected.isEmpty ? nil:await TextCache.store.recall(selected,thread:thread)
                let entries = try await TextCache.store.history(thread)
                guard version == request, let owner, let host = owner.viewIfLoaded, host.window != nil,
                      threadID(obj(owner,"conversation")) == thread, !locked || unlocked,
                      Model.shared.config[.keepText], UIApplication.shared.applicationState == .active else { return }
                closeHistory()
                host.endEditing(true)
                let screen = ChatHistory(entries:entries,focus:focus,onClose:{ [weak self] in self?.closeHistory() },onClear:{ [weak self] in
                    guard let self, !self.locked || self.unlocked else { return }
                    try await TextCache.store.erase(self.thread)
                })
                let child = UIHostingController(rootView:screen)
                child.view.backgroundColor = .systemBackground
                child.view.frame = host.bounds
                child.view.autoresizingMask = [.flexibleWidth,.flexibleHeight]
                child.view.accessibilityViewIsModal = true
                owner.addChild(child)
                host.addSubview(child.view)
                child.didMove(toParent:owner)
                history = child
                UIAccessibility.post(notification:.screenChanged,argument:child.view)
            } catch { Notice.show(tr("Не удалось открыть историю","Unable to open history")) }
        }
    }
    private func closeHistory() {
        request &+= 1
        history?.willMove(toParent:nil)
        history?.viewIfLoaded?.removeFromSuperview()
        history?.removeFromParent()
        history = nil
    }
    static func open(_ thread: String,selected: [String]) {
        guard let session = sessions.objectEnumerator()?.allObjects.compactMap({$0 as? ChatLock}).first(where:{
            $0.thread == thread && $0.owner?.viewIfLoaded?.displayed == true
        }) else { return }
        session.showHistory(selected:selected)
    }
}

extension Effect {
    private func placeTimestamp(_ badge: UIView,cell: UIView,outgoing: Bool,recall: Bool) {
        let width = min(max(cell.bounds.width-8,1),badge.bounds.width)
        let height = badge.bounds.height
        var x = outgoing ? CGFloat(5):max(4,cell.bounds.width-width-5)
        var y = max(0,cell.bounds.height-height-1)
        if let bubble = (obj(cell,"displayBubbleView") ?? obj(cell,"mainBubbleView")) as? UIView, bubble.isDescendant(of:cell) {
            let frame = bubble.convert(bubble.bounds,to:cell)
            let space = outgoing ? frame.minX:cell.bounds.width-frame.maxX
            if space >= width+12 {
                x = outgoing ? frame.minX-width-7:frame.maxX+7
                y = min(y,max(0,frame.midY-height/2))
            }
        }
        if recall { x = max(0,cell.bounds.width-width-4) }
        badge.frame = CGRect(x:x,y:y,width:width,height:height).integral
        badge.autoresizingMask = [outgoing && !recall ? .flexibleRightMargin:.flexibleLeftMargin,.flexibleTopMargin]
    }

    func message(_ cell: UIView) {
        let c = Model.shared.config
        guard let message = obj(cell,"message"), matches(message,"AWEIMMessage"),
              let thread = threadID(obj(cell,"conversation")), threadID(message) == thread,
              let seconds = number(message,"createTime")?.doubleValue, let date = MessageTime.date(seconds) else { return }
        let outgoing = yes(message,"sendFromMe")
        let vm = obj(cell,"cellViewModel")
        let recalled = yes(message,"recalled") || matches(vm,"TikTokIMImplSwift.AWEIMRecallMessageCellViewModel") ||
            String(describing:type(of:vm ?? cell)).contains("RecallMessageCellViewModel")
        let safe = number(message,"isDisappearingMessage")?.boolValue == false && !yes(message,"hasMessageExpiredOnServer")
        var parts: [String] = []
        let marker = c[.keepText] && safe && recalled
        if marker { parts.append(tr("Удалено","Deleted")) }
        if c[.exactTime] { parts.append(MessageTime.clock(date)) }
        var label: Badge?
        if !parts.isEmpty {
            let badge = Badge()
            badge.font = .monospacedDigitSystemFont(ofSize:10,weight:.medium)
            badge.backgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(0.94)
            badge.textColor = marker ? .systemRed:.secondaryLabel
            badge.layer.cornerRadius = 6
            badge.clipsToBounds = true
            badge.text = "  " + parts.joined(separator:" · ") + "  "
            badge.sizeToFit()
            badge.bounds.size.height = max(17,badge.bounds.height+3)
            badge.accessibilityLabel = (marker ? tr("Удалено, ","Deleted, "):"") + PostDate.format(date.timeIntervalSince1970)
            placeTimestamp(badge,cell:cell,outgoing:outgoing,recall:marker)
            install(badge,in:cell)
            label = badge
        }
        guard safe, c[.keepText], ChatLock.visible(thread) else { return }
        let ids = [string(message,"messageID"),string(message,"serverMessageID")].compactMap { $0 }
            .filter { !$0.isEmpty && $0 != "0" && $0 != "-1" }.map { token(thread,$0) }
        guard !ids.isEmpty else { return }
        if recalled {
            let version = revision
            Task { [weak self,weak cell,weak label] in
                guard await TextCache.store.recall(ids,thread:thread) != nil,
                      let self, self.revision == version, let cell, obj(cell,"message") === message,
                      let label, label.superview === cell, ChatLock.visible(thread) else { return }
                label.text = "  " + parts.joined(separator:" · ") + "  ›  "
                label.sizeToFit()
                label.bounds.size.height = max(19,label.bounds.height+3)
                self.placeTimestamp(label,cell:cell,outgoing:outgoing,recall:true)
                let button = Control(type:.custom)
                button.frame = label.frame.insetBy(dx:-1,dy:-5).intersection(cell.bounds)
                button.accessibilityLabel = tr("Открыть текст удалённого сообщения","View deleted message text")
                button.addAction(UIAction { [weak cell,weak self] _ in
                    guard let cell, cell.displayed, self?.revision == version, ChatLock.visible(thread),
                          obj(cell,"message") === message, Model.shared.config[.keepText] else { return }
                    ChatLock.open(thread,selected:ids)
                },for:.touchUpInside)
                self.install(button,in:cell)
            }
        } else if matches(cell,"AWEIMTextMessageCellView") {
            later(0.16) { _,item in
                guard let cell = item as? UIView, cell.displayed, UIApplication.shared.applicationState == .active,
                      obj(cell,"message") === message, !yes(message,"recalled"), !yes(message,"isDisappearingMessage"),
                      !yes(message,"hasMessageExpiredOnServer"), ChatLock.visible(thread), Model.shared.config[.keepText],
                      let text = obj(cell,"contentLabel") as? UIView, text.displayed, let window = text.window,
                      let target = window.hitTest(text.convert(CGPoint(x:text.bounds.midX,y:text.bounds.midY),to:window),with:nil),
                      let row = Visible.cell(cell), target.isDescendant(of:row),
                      let body = string(text,"text") ?? (obj(text,"attributedText") as? NSAttributedString)?.string else { return }
                Task { await TextCache.store.capture(ids,thread:thread,body:body,date:date,outgoing:outgoing) }
            }
        }
    }
}

extension Effect {
    // Explicit bulk action. Never fetch extra conversations or mark a newly arrived row.
    func readAll(_ section:NSObject,_ view:UIView) {
        guard let vm = obj(section,"viewModel"), matches(vm,"AWEIMInboxDMSectionViewModel") else { return }
        let button = Control(type:.system)
        button.tintColor = .label
        button.backgroundColor = .secondarySystemGroupedBackground
        button.setImage(UIImage(systemName:"checkmark.circle"),for:.normal)
        button.accessibilityLabel = tr("Прочитать все","Mark all as read")
        button.layer.cornerRadius = 21
        button.translatesAutoresizingMaskIntoConstraints = false
        install(button,in:view)
        NSLayoutConstraint.activate([button.widthAnchor.constraint(equalToConstant:42),button.heightAnchor.constraint(equalTo:button.widthAnchor),
            button.trailingAnchor.constraint(equalTo:view.safeAreaLayoutGuide.trailingAnchor,constant:-17),
            button.bottomAnchor.constraint(equalTo:view.safeAreaLayoutGuide.bottomAnchor,constant:-22)])
        button.addAction(UIAction { [weak section,weak vm,weak view,weak self,weak button] _ in
            guard let vm, let section, let self, let button, let view, view.displayed,
                  let presenter = Host.instance.top, obj(section,"viewModel") === vm else { return }
            let rows = (obj(vm,"chatModels") as? [NSObject] ?? []).compactMap { row -> (NSObject,Int64,Int)? in
                guard matches(row,"AWEIMChatModel"), let unread = number(row,"unreadCount")?.intValue, unread > 0,
                      let stamp = number(row,"latestMessageCreateTime")?.int64Value else { return nil }
                return (row,stamp,unread)
            }
            let title = rows.isEmpty ? tr("Нет загруженных непрочитанных диалогов","No loaded unread chats")
                : tr("Пометить диалоги прочитанными?","Mark conversations as read?")
            let alert = UIAlertController(title:title,message:rows.isEmpty ? nil :
                tr("Загружено диалогов — \(rows.count). TikTok может отправить уведомления о прочтении.","\(rows.count) loaded chats. TikTok may send read receipts."),preferredStyle:.alert)
            alert.addAction(UIAlertAction(title:rows.isEmpty ? "OK":tr("Отмена","Cancel"),style:.cancel))
            if !rows.isEmpty {
                alert.addAction(UIAlertAction(title:tr("Прочитать все","Mark all as read"),style:.default) { _ in
                    let revision = self.revision
                    button.isEnabled = false
                    var completed = 0
                    Task {
                        defer { button.isEnabled = true }
                        for (row,stamp,count) in rows {
                            guard revision == self.revision, Model.shared.config[.markRead], view.displayed,
                                  obj(section,"viewModel") === vm, UIApplication.shared.applicationState == .active else { break }
                            guard (obj(vm,"chatModels") as? [NSObject])?.contains(where:{$0 === row}) == true,
                                  number(row,"latestMessageCreateTime")?.int64Value == stamp,
                                  number(row,"unreadCount")?.intValue == count else { continue }
                            if !JTReadInboxRow(vm,row) { break }
                            completed += 1
                            try? await Task.sleep(nanoseconds:220_000_000)
                        }
                        if view.displayed, revision == self.revision {
                            Notice.show(tr("Передано TikTok — \(completed) из \(rows.count)","Sent to TikTok · \(completed) of \(rows.count)"),in:view)
                        }
                    }
                })
            }
            presenter.present(alert,animated:true)
        },for:.touchUpInside)
    }
}
