import UIKit
import LocalAuthentication
import CryptoKit
import SwiftUI

private func token(_ components: String...) -> String {
    let bytes = SHA256.hash(data:Data(components.joined(separator:"\u{1f}").utf8))
    let table = Array("0123456789abcdef".utf8)
    var code = [UInt8]()
    code.reserveCapacity(64)
    for byte in bytes { code.append(table[Int(byte >> 4)]); code.append(table[Int(byte & 15)]) }
    return String(decoding:code,as:UTF8.self)
}

private func threadID(_ conversation: NSObject?) -> String? {
    guard let user = string(conversation,"currentUserID"), let chat = string(conversation,"conversationID"),
          user != "0", user != "-1", chat != "0", chat != "-1" else { return nil }
    return token(user,chat)
}

// A bounded cache of previously rendered plain text. Never read an IM database or a message payload.
actor TextCache {
    typealias Entry = MessageBook.Entry
    static let store = TextCache()
    private var book: MessageBook?
    private var dirty = false
    private var scheduled = false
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
        dirty = true
        guard !scheduled else { return }
        scheduled = true
        Task {
            try? await Task.sleep(nanoseconds:1_300_000_000)
            scheduled = false
            flush()
        }
    }
    func flush() { try? save() }
    func releaseMemory() {
        flush()
        if !dirty { book = nil }
    }
    func capture(_ ids: [String],thread: String,body: String,date: Date,outgoing: Bool) {
        guard !Task.isCancelled, (try? open()) != nil, !Task.isCancelled else { return }
        if book?.record(ids,thread:thread,body:body,date:date,outgoing:outgoing) == true || dirty { mark() }
    }
    func recall(_ ids: [String],thread: String) -> Entry? {
        guard !Task.isCancelled, (try? open()) != nil, !Task.isCancelled,
              let (row,changed) = book?.recall(ids,thread:thread) else { return nil }
        if changed || dirty { mark() }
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
    // The inbox may present the chat's wrapped conversation without its
    // currentUserID. Only the exact object bound by an identified chat can
    // supply that missing scope. Neither IDs nor references go to disk.
    private final class InboxBinding {
        let scope: String
        let fingerprint: String
        init(_ scope: String,id: String) {
            self.scope = scope
            fingerprint = token(id)
        }
    }
    private static var bindings: NSMapTable<NSObject,InboxBinding>?
    private static var wasCaching = false
    private static var locks = Set(UserDefaults.standard.stringArray(forKey:key) ?? []) {
        didSet {
            guard oldValue != locks else { return }
            if locks.isEmpty { bindings = nil }
            UserDefaults.standard.set(Array(locks),forKey:key)
            // The inbox may be retained under the conversation. Rebind the
            // existing visible rows as well as future display callbacks.
            DispatchQueue.main.async {
                NotificationCenter.default.post(name:.jtChanged,object:nil)
            }
        }
    }
    static var any: Bool { !locks.isEmpty }
    private static func bindInbox(_ wrapper: NSObject?,scope: String) {
        guard any, let wrapper, matches(wrapper,"AWEIMMessageConversation"),
              let conversation = obj(wrapper,"con"), let id = string(wrapper,"conversationID"),
              id != "0", id != "-1", string(conversation,"conversationID") == id,
              threadID(wrapper) == scope else { return }
        if let user = string(conversation,"currentUserID"), token(user,id) != scope {
            bindings?.removeObject(forKey:conversation)
            return
        }
        if bindings == nil {
            bindings = NSMapTable<NSObject,InboxBinding>(keyOptions:[.weakMemory,.objectPointerPersonality],
                                                        valueOptions:.strongMemory)
        }
        bindings?.setObject(InboxBinding(scope,id:id),forKey:conversation)
    }
    private static func inboxScope(_ chat: NSObject) -> String? {
        guard matches(chat,"AWEIMChatModel"), let conversation = obj(chat,"conversation"),
              let id = string(conversation,"conversationID"), id != "0", id != "-1" else { return nil }
        if let user = string(conversation,"currentUserID") {
            guard user != "0", user != "-1" else { return nil }
            let scope = token(user,id)
            if any, let binding = bindings?.object(forKey:conversation), binding.scope != scope {
                bindings?.removeObject(forKey:conversation)
            }
            return scope
        }
        // Without any locks this ID is used only to coalesce a user-initiated
        // read action. Never use an unscoped ID to make a protection decision.
        if !any { return token("",id) }
        guard let binding = bindings?.object(forKey:conversation) else { return nil }
        guard binding.fingerprint == token(id) else {
            bindings?.removeObject(forKey:conversation)
            return nil
        }
        return binding.scope
    }
    static func attach(_ vc: UIViewController) {
        guard vc.isViewLoaded else { return }
        let conversation = obj(vc,"conversation")
        guard let id = threadID(conversation) else {
            if any { unknown(vc) }
            else {
                sessions.object(forKey:vc)?.remove()
                sessions.removeObject(forKey:vc)
            }
            return
        }
        if any { bindInbox(conversation,scope:id) }
        let current = sessions.object(forKey:vc)
        if current?.thread == id { current?.refresh(); return }
        current?.remove()
        let session = ChatLock(vc,id)
        sessions.setObject(session,forKey:vc)
        session.refresh()
    }
    static func hide(_ vc: UIViewController) {
        guard let session = sessions.object(forKey:vc) else { return }
        if any, !session.thread.isEmpty { bindInbox(obj(vc,"conversation"),scope:session.thread) }
        session.cancelAuthentication()
        session.obscure()
    }
    static func changed() {
        if !Model.shared.config[.markRead], !InboxRead.sent.isEmpty { InboxRead.sent.removeAll() }
        let caching = Model.shared.config[.keepText]
        if wasCaching && !caching { Task { await TextCache.store.releaseMemory() } }
        wasCaching = caching
        if !Model.shared.config.changesChat && !any {
            for case let session as ChatLock in sessions.objectEnumerator()?.allObjects ?? [] { session.remove() }
            sessions.removeAllObjects()
        }
    }
    static func markableScope(_ chat: NSObject) -> String? {
        guard let id = inboxScope(chat), !locks.contains(id) else { return nil }
        return id
    }
    static func protectedPreview(_ chat: NSObject) -> Bool {
        guard any, let id = inboxScope(chat) else { return false }
        return locks.contains(id)
    }
    private static func session(_ id: String,in cell: UIView) -> ChatLock? {
        guard cell.window != nil else { return nil }
        func accepts(_ session: ChatLock) -> Bool {
            guard session.thread == id, !session.locked || session.unlocked,
                  let host = session.owner?.viewIfLoaded, cell.isDescendant(of:host) else { return false }
            return session.shield.superview == nil && session.history == nil
        }
        var current = cell.presenter
        while let vc = current {
            if let session = sessions.object(forKey:vc) { return accepts(session) ? session:nil }
            current = vc.parent
        }
        return sessions.objectEnumerator()?.allObjects.compactMap { $0 as? ChatLock }.first(where:accepts)
    }
    static func visible(_ id: String,in cell: UIView) -> Bool {
        session(id,in:cell) != nil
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
    private var verified: Bool?
    private let bar = Control(type:.system)
    private let shield = PanelView()
    private var locked: Bool { thread.isEmpty || Self.locks.contains(thread) }
    init(_ vc: UIViewController,_ thread: String) {
        owner = vc
        self.thread = thread
        super.init()
        let observer = NotificationCenter.default
        observer.addObserver(self,selector:#selector(obscure),name:UIApplication.willResignActiveNotification,object:nil)
        observer.addObserver(self,selector:#selector(cancelAuthentication),name:UIApplication.didEnterBackgroundNotification,object:nil)
        observer.addObserver(self,selector:#selector(completeAuthentication),name:UIApplication.didBecomeActiveNotification,object:nil)
        observer.addObserver(self,selector:#selector(refresh),name:.jtChanged,object:nil)
        let host = vc.view!
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.layer.cornerRadius = 22
        bar.backgroundColor = .secondarySystemGroupedBackground
        bar.tintColor = .label
        bar.showsMenuAsPrimaryAction = true
        bar.accessibilityLabel = tr("Действия с чатом","Chat actions")
        bar.accessibilityIdentifier = "JerkTok.chatActions"
        host.addSubview(bar)
        NSLayoutConstraint.activate([bar.trailingAnchor.constraint(equalTo:host.safeAreaLayoutGuide.trailingAnchor,constant:-10),
            bar.topAnchor.constraint(equalTo:host.safeAreaLayoutGuide.topAnchor,constant:52),
            bar.widthAnchor.constraint(equalToConstant:44),bar.heightAnchor.constraint(equalTo:bar.widthAnchor)])
        shield.backgroundColor = .systemBackground
        shield.frame = host.bounds
        shield.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        shield.accessibilityViewIsModal = true
        shield.accessibilityIdentifier = "JerkTok.chatShield"
        let title = Badge()
        title.text = thread.isEmpty ? tr("Проверяем диалог","Checking conversation"):tr("Диалог заблокирован","Conversation locked")
        title.font = TypeScale.text(20,weight:650)
        title.textAlignment = .center
        title.numberOfLines = 0
        let open = Control(type:.system)
        open.accessibilityIdentifier = "JerkTok.unlockChat"
        open.layer.cornerRadius = 12
        open.layer.cornerCurve = .continuous
        open.setTitle(tr("  Открыть с Face ID","  Open with Face ID"),for:.normal)
        open.setImage(UIImage(systemName:"faceid"),for:.normal)
        open.titleLabel?.font = TypeScale.text(16,weight:600)
        open.tintColor = UIColor(Model.shared.config.contrastOnTint)
        open.backgroundColor = UIColor(Model.shared.config.tint)
        open.isHidden = thread.isEmpty
        open.addAction(UIAction { [weak self] _ in self?.authenticate() },for:.touchUpInside)
        let back = Control(type:.system)
        back.setTitle(tr("Назад","Back"),for:.normal)
        back.addAction(UIAction { [weak vc] _ in
            if let nav = vc?.navigationController, nav.viewControllers.count > 1 { nav.popViewController(animated:true) }
            else { vc?.dismiss(animated:true) }
        },for:.touchUpInside)
        let lockIcon = UIImageView(image:UIImage(systemName:"lock.fill",withConfiguration:
            UIImage.SymbolConfiguration(pointSize:35,weight:.medium)))
        lockIcon.contentMode = .center
        lockIcon.tintColor = .secondaryLabel
        let stack = UIStackView(arrangedSubviews:[lockIcon,title,open,back])
        stack.axis = .vertical
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        shield.addSubview(stack)
        let preferredWidth = stack.widthAnchor.constraint(equalToConstant:300)
        preferredWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([stack.centerXAnchor.constraint(equalTo:shield.centerXAnchor),stack.centerYAnchor.constraint(equalTo:shield.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo:shield.widthAnchor,constant:-42),preferredWidth,
            back.heightAnchor.constraint(greaterThanOrEqualToConstant:44)])
        if !thread.isEmpty { open.heightAnchor.constraint(greaterThanOrEqualToConstant:48).isActive = true }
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
    @objc private func cancelAuthentication() {
        context?.invalidate()
        context = nil
        verified = nil
    }
    private var isCurrent: Bool {
        guard let owner, owner.viewIfLoaded?.displayed == true, Self.sessions.object(forKey:owner) === self,
              !thread.isEmpty, threadID(obj(owner,"conversation")) == thread else { return false }
        return UIApplication.shared.applicationState == .active
    }
    private func authenticate(locking: Bool = false) {
        guard context == nil, verified == nil, isCurrent, locking != locked else { return }
        let request = LAContext()
        guard Bundle.main.object(forInfoDictionaryKey:"NSFaceIDUsageDescription") != nil,
              request.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,error:nil), request.biometryType == .faceID else {
            Notice.show(tr("Face ID недоступен. Проверьте его в настройках iPhone.","Face ID unavailable. Check your iPhone settings."),in:owner?.viewIfLoaded)
            return
        }
        context = request
        let identity = ObjectIdentifier(request)
        request.localizedFallbackTitle = ""
        request.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
            localizedReason:locking ? tr("Защитить этот диалог","Protect this conversation"):
                tr("Доступ к этому диалогу","Access this conversation")) { [weak self] ok,_ in
            DispatchQueue.main.async {
                guard let self, self.context.map(ObjectIdentifier.init) == identity else { return }
                self.context = nil
                guard ok, UIApplication.shared.applicationState != .background else { return }
                self.verified = locking
                self.completeAuthentication()
            }
        }
    }
    @objc private func completeAuthentication() {
        guard let locking = verified, UIApplication.shared.applicationState == .active else { return }
        verified = nil
        guard isCurrent, locking != locked, let root = owner?.viewIfLoaded else { return }
        if locking {
            guard Model.shared.config[.lockChats] else { return }
            Self.locks.insert(thread)
            Self.bindInbox(obj(owner,"conversation"),scope:thread)
            for case let other as ChatLock in Self.sessions.objectEnumerator()?.allObjects ?? []
                where other !== self && other.thread == thread { other.obscure() }
            Notice.show(tr("При следующем открытии понадобится Face ID","Face ID will be required next time"),in:root)
        }
        unlocked = true
        refresh()
        if Model.shared.config[.keepText] || Model.shared.config[.voiceNotes] {
            for view in Visible.nodes(root,budget:700) where matches(view,"AWEIMMessageBaseCellView") {
                Host.instance.receive(view,"message")
            }
        }
        UIAccessibility.post(notification:.screenChanged,argument:bar)
    }
    @objc func obscure() {
        closeHistory()
        if Model.shared.config[.keepText] { Task { await TextCache.store.flush() } }
        unlocked = false
        refresh()
    }
    func remove() {
        closeHistory()
        NotificationCenter.default.removeObserver(self)
        cancelAuthentication()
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
        if locked && unlocked {
            actions.append(UIAction(title:tr("Заблокировать сейчас","Lock now"),image:UIImage(systemName:"lock")) { [weak self] _ in
                self?.obscure()
            })
            actions.append(UIAction(title:tr("Снять блокировку","Remove lock"),image:UIImage(systemName:"lock.open"),
                                    attributes:.destructive) { [weak self] _ in
                guard let self, self.isCurrent, self.locked, self.unlocked else { return }
                Self.locks.remove(self.thread)
                self.obscure()
                for case let session as ChatLock in Self.sessions.objectEnumerator()?.allObjects ?? []
                    where session !== self && session.thread == self.thread { session.refresh() }
            })
        } else if c[.lockChats] && !thread.isEmpty {
            actions.append(UIAction(title:tr("Закрыть с Face ID","Lock with Face ID"),image:UIImage(systemName:"faceid")) { [weak self] _ in
                self?.authenticate(locking:true)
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
        guard isCurrent, !locked || unlocked, Model.shared.config[.keepText] else { return }
        request &+= 1
        let version = request
        Task { [weak self] in
            guard let self else { return }
            do {
                let focus = selected.isEmpty ? nil:await TextCache.store.recall(selected,thread:thread)
                if !selected.isEmpty, focus == nil {
                    if version == request, isCurrent {
                        Notice.show(tr("Копия этого сообщения уже удалена","This message copy has been cleared"),in:owner?.viewIfLoaded)
                    }
                    return
                }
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
                child.view.backgroundColor = focus == nil ? .systemBackground:.clear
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
    static func open(_ thread: String,in cell: UIView,selected: [String]) {
        session(thread,in:cell)?.showHistory(selected:selected)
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
        guard let message = obj(cell,"message"), matches(message,"AWEIMMessage") else { return }
        let date = number(message,"createTime").flatMap { MessageTime.date($0.doubleValue) }
        let outgoing = yes(message,"sendFromMe")
        let vm = obj(cell,"cellViewModel")
        let recalled = yes(message,"recalled") || matches(vm,"TikTokIMImplSwift.AWEIMRecallMessageCellViewModel") ||
            String(describing:type(of:vm ?? cell)).contains("RecallMessageCellViewModel")
        let safe = number(message,"isDisappearingMessage")?.boolValue == false &&
            number(message,"hasMessageExpiredOnServer")?.boolValue == false
        var parts: [String] = []
        let marker = c[.keepText] && safe && recalled
        if marker { parts.append(tr("Удалено","Deleted")) }
        if c[.exactTime], let date { parts.append(MessageTime.clock(date)) }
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
            badge.accessibilityIdentifier = marker ? "JerkTok.deletedMessage":"JerkTok.messageTime"
            badge.accessibilityLabel = (marker ? tr("Удалено, ","Deleted, "):"") +
                (date.map { PostDate.format($0.timeIntervalSince1970) } ?? "")
            placeTimestamp(badge,cell:cell,outgoing:outgoing,recall:marker)
            install(badge,in:cell)
            label = badge
        }
        guard safe, c[.keepText] || c[.voiceNotes],
              let thread = threadID(obj(cell,"conversation")), threadID(message) == thread,
              ChatLock.visible(thread,in:cell) else { return }
        if c[.voiceNotes], !recalled, matches(cell,"AWEIMVoiceMessageCellView") {
            voiceAction(cell,thread:thread,message:message,outgoing:outgoing,stamp:label)
        }
        guard c[.keepText] else { return }
        let ids = [string(message,"messageID"),string(message,"serverMessageID")].compactMap { $0 }
            .filter { !$0.isEmpty && $0 != "0" && $0 != "-1" }.map { token(thread,$0) }
        guard !ids.isEmpty else { return }
        if recalled {
            let version = revision
            let lookup = Task { [weak self,weak cell,weak label,weak message] in
                guard let self, self.revision == version, let cell, let message, Model.shared.config[.keepText],
                      obj(cell,"message") === message, ChatLock.visible(thread,in:cell),
                      await TextCache.store.recall(ids,thread:thread) != nil,
                      self.revision == version, obj(cell,"message") === message,
                      let label, label.superview === cell, ChatLock.visible(thread,in:cell) else { return }
                label.text = "  " + parts.joined(separator:" · ") + "  ›  "
                label.sizeToFit()
                label.bounds.size.height = max(19,label.bounds.height+3)
                self.placeTimestamp(label,cell:cell,outgoing:outgoing,recall:true)
                let button = Control(type:.custom)
                button.frame = label.frame.insetBy(dx:-3,dy:-10).intersection(cell.bounds)
                button.autoresizingMask = label.autoresizingMask
                button.accessibilityIdentifier = "JerkTok.openDeletedMessage"
                button.accessibilityLabel = tr("Открыть текст удалённого сообщения","View deleted message text")
                button.addAction(UIAction { [weak cell,weak self] _ in
                    guard let cell, cell.displayed, self?.revision == version, ChatLock.visible(thread,in:cell),
                          obj(cell,"message") === message, Model.shared.config[.keepText] else { return }
                    ChatLock.open(thread,in:cell,selected:ids)
                },for:.touchUpInside)
                self.install(button,in:cell)
            }
            rollback.append { lookup.cancel() }
        } else if let date, matches(cell,"AWEIMTextMessageCellView") {
            later(0.16) { [weak message] effect,item in
                guard let message, let cell = item as? UIView, cell.displayed, UIApplication.shared.applicationState == .active,
                      obj(cell,"message") === message, number(message,"recalled")?.boolValue == false,
                      number(message,"isDisappearingMessage")?.boolValue == false,
                      number(message,"hasMessageExpiredOnServer")?.boolValue == false,
                      ChatLock.visible(thread,in:cell), Model.shared.config[.keepText],
                      let text = obj(cell,"contentLabel") as? UIView, text.isDescendant(of:cell),
                      text.displayed, let window = text.window, window.isKeyWindow,
                      obj(obj(text,"textLayout"),"truncatedLine") == nil,
                      let target = window.hitTest(text.convert(CGPoint(x:text.bounds.midX,y:text.bounds.midY),to:window),with:nil),
                      let row = (obj(cell,"currentCell") as? UIView) ?? Visible.cell(cell),
                      cell.isDescendant(of:row), target.isDescendant(of:row), !(target is JTDecoration),
                      let body = string(text,"text") ?? (obj(text,"attributedText") as? NSAttributedString)?.string else { return }
                let version = effect.revision
                let capture = Task { [weak cell,weak message,weak effect] in
                    guard !Task.isCancelled, let cell, let message, effect?.revision == version,
                          Model.shared.config[.keepText], cell.displayed, obj(cell,"message") === message,
                          UIApplication.shared.applicationState == .active, ChatLock.visible(thread,in:cell) else { return }
                    await TextCache.store.capture(ids,thread:thread,body:body,date:date,outgoing:outgoing)
                }
                effect.rollback.append { capture.cancel() }
            }
        }
    }
}

@MainActor
private struct InboxRead: Hashable {
    let chat: String
    let stamp: Int64
    let unread: Int
    // The host may refresh the same unread row before its local badge changes.
    // No retry timer, persistence or message content is involved.
    static var sent: [InboxRead:CFTimeInterval] = [:]
    init?(_ row: NSObject) {
        guard matches(row,"AWEIMChatModel"), let unread = number(row,"unreadCount")?.intValue, unread > 0,
              let stamp = number(row,"latestMessageCreateTime")?.int64Value, stamp > 0,
              let scope = ChatLock.markableScope(row) else { return nil }
        chat = scope
        self.stamp = stamp
        self.unread = unread
    }
}

extension Effect {
    // Explicit bulk action. Never fetch extra conversations or mark a newly arrived row.
    func readAll(_ section:NSObject,_ view:UIView) {
        guard Model.shared.config[.markRead], let vm = obj(section,"viewModel"),
              matches(vm,"AWEIMInboxDMSectionViewModel") else { return }
        let button = Control(type:.system)
        button.tintColor = .label
        button.backgroundColor = .secondarySystemGroupedBackground
        button.setImage(UIImage(systemName:"checkmark.circle"),for:.normal)
        button.accessibilityLabel = tr("Прочитать все","Mark all as read")
        button.accessibilityIdentifier = "JerkTok.readAll"
        button.layer.cornerRadius = 21
        button.translatesAutoresizingMaskIntoConstraints = false
        install(button,in:view)
        NSLayoutConstraint.activate([button.widthAnchor.constraint(equalToConstant:42),button.heightAnchor.constraint(equalTo:button.widthAnchor),
            button.trailingAnchor.constraint(equalTo:view.safeAreaLayoutGuide.trailingAnchor,constant:-17),
            button.bottomAnchor.constraint(equalTo:view.safeAreaLayoutGuide.bottomAnchor,constant:-22)])
        button.addAction(UIAction { [weak section,weak vm,weak view,weak self,weak button] _ in
            guard let vm, let section, let self, let button, button.isEnabled, let view, button.superview === view,
                  view.displayed, Model.shared.config[.markRead], UIApplication.shared.applicationState == .active,
                  let presenter = Host.instance.top, !(presenter is UIAlertController),
                  presenter.presentedViewController == nil, !presenter.isBeingDismissed,
                  obj(section,"viewModel") === vm else { return }
            let revision = self.revision
            let now = CACurrentMediaTime()
            InboxRead.sent = InboxRead.sent.filter { now-$0.value < 15 }
            var seen = Set<String>()
            var awaitingRefresh = false
            let rows = (obj(vm,"chatModels") as? [NSObject] ?? []).compactMap { row -> (NSObject,InboxRead)? in
                guard let key = InboxRead(row), seen.insert(key.chat).inserted else { return nil }
                if InboxRead.sent[key] != nil { awaitingRefresh = true; return nil }
                return (row,key)
            }
            let empty = awaitingRefresh ? tr("Уже передано TikTok. Подождите обновления списка.","Already sent to TikTok. Wait for the list to refresh."):
                tr("Нет доступных непрочитанных диалогов","No available unread chats")
            let title = rows.isEmpty ? empty:tr("Пометить диалоги прочитанными?","Mark conversations as read?")
            var detail = rows.isEmpty ? "":tr("Загружено диалогов — \(rows.count). TikTok может отправить уведомления о прочтении.",
                "\(rows.count) loaded chats. TikTok may send read receipts.")
            if ChatLock.any { detail += tr(" Защищённые чаты пропускаются."," Locked chats are skipped.") }
            let alert = UIAlertController(title:title,message:detail.isEmpty ? nil:detail,preferredStyle:.alert)
            button.isEnabled = false
            alert.addAction(UIAlertAction(title:rows.isEmpty ? "OK":tr("Отмена","Cancel"),style:.cancel) { [weak button] _ in
                button?.isEnabled = true
            })
            self.rollback.append { [weak alert] in
                if alert?.presentingViewController != nil { alert?.dismiss(animated:false) }
            }
            if !rows.isEmpty {
                alert.addAction(UIAlertAction(title:tr("Прочитать все","Mark all as read"),style:.default) { _ in
                    guard self.revision == revision, button.superview === view, Model.shared.config[.markRead] else { return }
                    var completed = 0
                    let operation = Task {
                        defer { button.isEnabled = true; button.accessibilityValue = nil }
                        for (row,key) in rows {
                            guard !Task.isCancelled, revision == self.revision, Model.shared.config[.markRead],
                                  button.superview === view, view.displayed,
                                  obj(section,"viewModel") === vm, UIApplication.shared.applicationState == .active else { break }
                            guard InboxRead.sent[key] == nil, InboxRead(row) == key,
                                  let loaded = obj(vm,"chatModels") as? NSArray,
                                  loaded.indexOfObjectIdentical(to:row) != NSNotFound else { continue }
                            if !JTReadInboxRow(vm,row) { break }
                            InboxRead.sent[key] = CACurrentMediaTime()
                            completed += 1
                            button.accessibilityValue = "\(completed) / \(rows.count)"
                            if completed < rows.count { try? await Task.sleep(nanoseconds:220_000_000) }
                        }
                        if view.displayed, revision == self.revision {
                            Notice.show(tr("Передано TikTok — \(completed) из \(rows.count)","Sent to TikTok · \(completed) of \(rows.count)"),in:view)
                        }
                    }
                    self.rollback.append { operation.cancel() }
                })
            }
            presenter.present(alert,animated:true)
        },for:.touchUpInside)
    }
}
