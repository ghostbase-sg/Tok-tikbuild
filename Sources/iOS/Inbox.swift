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

// Reject placeholder IDs and separators before forming a compound cache key.
private func isChatID(_ value: String) -> Bool {
    !value.isEmpty && value != "0" && value != "-1" && !value.utf8.contains { $0 <= 0x20 || $0 == 0x7f }
}

private func threadID(_ conversation: NSObject?) -> String? {
    guard let user = string(conversation,"currentUserID"), let chat = string(conversation,"conversationID"),
          isChatID(user), isChatID(chat) else { return nil }
    return token(user,chat)
}

private func messageKeys(_ message: NSObject,_ thread: String) -> [String] {
    [string(message,"messageID"),string(message,"serverMessageID")].compactMap { $0 }
        .filter(isChatID).map { token(thread,$0) }
}

// Only bounded local copies of ordinary text. No chat database or transport payloads.
actor TextCache {
    typealias Entry = MessageBook.Entry
    static let store = TextCache()
    private var book: MessageBook?
    private var dirty = false
    private var scheduled = false
    // A delayed capture or lookup started before a wipe cannot repopulate it.
    private var revisions = MessageBook.Revisions()
    private var path: URL {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("JerkTok",isDirectory:true).appendingPathComponent("visible.plist")
    }
    private func open() throws {
        if book != nil { return }
        guard FileManager.default.fileExists(atPath:path.path) else { book = MessageBook(); return }
        book = try MessageBook.decode(Data(contentsOf:path))
    }
    private func save() throws {
        guard dirty, let book else { return }
        var dir = path.deletingLastPathComponent()
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.protectionKey:FileProtectionType.complete])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try dir.setResourceValues(values)
        let data = try book.encoded()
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
    func capture(_ ids: [String],thread: String,body: String,date: Date,outgoing: Bool,revision: UInt64) {
        guard revisions.accepts(revision,thread:thread), !Task.isCancelled, (try? open()) != nil, !Task.isCancelled else { return }
        if book?.record(ids,thread:thread,body:body,date:date,outgoing:outgoing) == true || dirty { mark() }
    }
    func receive(_ batch: [ChatDelivery.Incoming],revision: UInt64,immediate: Bool,recalls: [String:String] = [:]) {
        guard !batch.isEmpty || !recalls.isEmpty, !Task.isCancelled, (try? open()) != nil else { return }
        for item in batch where revisions.accepts(revision,thread:item.thread) {
            if Task.isCancelled { break }
            if book?.record(item.keys,thread:item.thread,body:item.text,date:item.date,outgoing:false,delivery:true) == true {
                dirty = true
            }
        }
        for (key,scope) in recalls where revisions.accepts(revision,thread:scope) {
            if Task.isCancelled { break }
            if book?.markRecalled(serverKey:key,thread:scope) == true { dirty = true }
        }
        if dirty {
            if immediate { flush() } else { mark() }
        }
    }
    func recall(_ ids: [String],thread: String,revision: UInt64) -> Entry? {
        guard revisions.accepts(revision,thread:thread), !Task.isCancelled, (try? open()) != nil, !Task.isCancelled,
              let (row,changed) = book?.recall(ids,thread:thread) else { return nil }
        if changed || dirty { mark() }
        return row
    }
    func history(_ thread: String,selected: [String],revision: UInt64) throws -> ([Entry],Entry?) {
        guard revisions.accepts(revision,thread:thread) else { return ([],nil) }
        try open()
        let focused = selected.isEmpty ? nil:recall(selected,thread:thread,revision:revision)
        return (book?.history(thread) ?? [],focused)
    }
    func erase(_ thread: String) async throws {
        try open()
        let original = book
        let hadChanges = dirty
        book?.erase(thread)
        dirty = true
        do { try save() }
        catch {
            book = original
            dirty = hadChanges
            throw error
        }
        revisions.clear(thread)
        await ChatLock.historyCleared(thread,revisions:revisions)
    }
    func erase() async throws {
        try? open()
        let original = book
        let hadChanges = dirty
        // Atomically replace all local copies with just a deletion timestamp.
        // A corrupted archive can still be replaced if decoding failed.
        if book == nil { book = MessageBook() }
        book?.clear(at:Date())
        dirty = true
        do { try save() }
        catch {
            book = original
            dirty = hadChanges
            throw error
        }
        revisions.clear(nil)
        await ChatLock.historyCleared(nil,revisions:revisions)
    }
}

@MainActor
private final class RecallButton: UIButton, JTDecoration {
    private static let visible = NSHashTable<RecallButton>.weakObjects()
    private weak var badge: Badge?
    private let thread: String
    private let originalText: String?
    private let originalSize: CGSize
    private let wasAccessible: Bool
    init(_ badge: Badge,thread: String) {
        self.badge = badge
        self.thread = thread
        originalText = badge.text
        originalSize = badge.bounds.size
        wasAccessible = badge.isAccessibilityElement
        super.init(frame:.zero)
        badge.isAccessibilityElement = false
        Self.visible.add(self)
    }
    required init?(coder: NSCoder) { nil }
    static func clear(_ thread: String?) {
        for button in visible.allObjects where thread == nil || button.thread == thread {
            if let badge = button.badge, badge.superview === button.superview {
                let old = button.originalSize
                badge.text = button.originalText
                badge.isAccessibilityElement = button.wasAccessible
                badge.frame = CGRect(x:badge.frame.maxX-old.width,y:badge.frame.maxY-old.height,
                                     width:old.width,height:old.height)
            }
            button.removeFromSuperview()
        }
    }
}

@MainActor
final class ChatLock: NSObject {
    private static let key = "sg.ghostbase.JerkTok.locked"
    private static let sessions = NSMapTable<UIViewController,ChatLock>(
        keyOptions:[.weakMemory,.objectPointerPersonality],valueOptions:.strongMemory)
    // The inbox may present the chat's wrapped conversation without its
    // currentUserID. Only the exact object bound by an identified chat can
    // supply that missing scope. Neither IDs nor references go to disk.
    private final class InboxBinding {
        let scope: String
        let fingerprint: String
        weak var source: NSObject?
        init(_ scope: String,id: String,source: NSObject) {
            self.scope = scope
            fingerprint = token(id)
            self.source = source
        }
    }
    private static var bindings: NSMapTable<NSObject,InboxBinding>?
    private static var wasCaching = false
    private static var versions = MessageBook.Revisions()
    static var historyRevision: UInt64 { versions.current }
    static func accepts(_ revision: UInt64,thread: String) -> Bool {
        versions.accepts(revision,thread:thread)
    }
    static func historyCleared(_ scope: String?,revisions: MessageBook.Revisions) {
        if versions.current < revisions.current { versions = revisions }
        ChatDelivery.cleared(scope)
        RecallButton.clear(scope)
        for case let session as ChatLock in sessions.objectEnumerator()?.allObjects ?? []
            where scope == nil || session.thread == scope { session.closeHistory() }
    }
    private static var locks = Set(UserDefaults.standard.stringArray(forKey:key) ?? []) {
        didSet {
            guard oldValue != locks else { return }
            ChatDelivery.protectionChanged(locks.symmetricDifference(oldValue))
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
    private static var needsSession: Bool {
        let config = Model.shared.config
        // A timestamp belongs to the cell alone. It doesn't need a menu,
        // a lock screen, or observers on every conversation controller.
        return any || config[.lockChats] || config[.keepText] || config[.voiceNotes]
    }
    private static func bindInbox(_ wrapper: NSObject?,scope: String) {
        guard any, let wrapper, matches(wrapper,"AWEIMMessageConversation"),
              let conversation = obj(wrapper,"con"), let id = string(wrapper,"conversationID"),
              isChatID(id), string(conversation,"conversationID") == id,
              threadID(wrapper) == scope else { return }
        if let user = string(conversation,"currentUserID"), token(user,id) != scope {
            bindings?.removeObject(forKey:conversation)
            return
        }
        if bindings == nil {
            bindings = NSMapTable<NSObject,InboxBinding>(keyOptions:[.weakMemory,.objectPointerPersonality],
                                                        valueOptions:.strongMemory)
        }
        bindings?.setObject(InboxBinding(scope,id:id,source:wrapper),forKey:conversation)
    }
    private static func inboxScope(_ chat: NSObject,preview: Bool) -> String? {
        guard matches(chat,"AWEIMChatModel"), let conversation = obj(chat,"conversation"),
              let id = string(conversation,"conversationID"), isChatID(id) else { return nil }
        if let user = string(conversation,"currentUserID") {
            guard isChatID(user) else { return nil }
            let scope = token(user,id)
            if any, let binding = bindings?.object(forKey:conversation), binding.scope != scope {
                bindings?.removeObject(forKey:conversation)
            }
            return scope
        }
        // Some list models have no account ID. Coalesce only actions on that
        // same object, never rows of another account with the same group ID.
        // This fallback cannot be used to make a protection decision.
        if !any { return token("",id,String(describing:ObjectIdentifier(conversation))) }
        guard let binding = bindings?.object(forKey:conversation) else { return nil }
        if let source = binding.source {
            if obj(source,"con") !== conversation || threadID(source) != binding.scope {
                bindings?.removeObject(forKey:conversation)
                return nil
            }
        } else if !preview {
            // A detached wrapper can keep a known row covered, but cannot
            // authorize a read receipt without a current account identity.
            return nil
        }
        guard binding.fingerprint == token(id) else {
            bindings?.removeObject(forKey:conversation)
            return nil
        }
        return binding.scope
    }
    static func attach(_ vc: UIViewController) {
        guard vc.isViewLoaded, needsSession else { return }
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
        if let current, current.thread == id, let host = vc.viewIfLoaded, current.bar.superview === host {
            // A conversation update can fire for each arriving message.
            // Keep the existing menu and an open history sheet intact.
            if current.locked && !current.unlocked { current.cover(host) }
            else if let history = current.history?.viewIfLoaded, history.superview === host {
                if host.subviews.last !== history { host.bringSubviewToFront(history) }
            } else if !current.bar.isHidden && host.subviews.last !== current.bar { host.bringSubviewToFront(current.bar) }
            return
        }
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
        ChatDelivery.enabledChanged(caching)
        if wasCaching && !caching { Task { await TextCache.store.releaseMemory() } }
        wasCaching = caching
        if !needsSession {
            for case let session as ChatLock in sessions.objectEnumerator()?.allObjects ?? [] { session.remove() }
            sessions.removeAllObjects()
        }
    }
    static func markableScope(_ chat: NSObject) -> String? {
        guard let id = inboxScope(chat,preview:false), !locks.contains(id) else { return nil }
        return id
    }
    static func canReceive(_ scope: String) -> Bool {
        Model.shared.config[.keepText] && !scope.isEmpty && !locks.contains(scope)
    }
    static func deliveryScope(_ message: NSObject) -> String? { threadID(message) }
    static func incomingKeys(_ message: NSObject,account: String,conversation: NSObject) -> (thread:String,keys:[String])? {
        guard let thread = threadID(message), canReceive(thread),
              string(message,"currentUserID") == account,
              string(message,"conversationID") == string(conversation,"conversationID"),
              let server = number(message,"serverMessageID"), server.int64Value > 0 else { return nil }
        if let user = string(conversation,"currentUserID"), user != account { return nil }
        let keys = messageKeys(message,thread)
        return keys.isEmpty ? nil:(thread,keys)
    }
    static func protectedPreview(_ chat: NSObject) -> Bool? {
        guard any else { return false }
        guard let id = inboxScope(chat,preview:true) else { return nil }
        return locks.contains(id)
    }
    private static func session(_ id: String,in cell: UIView) -> ChatLock? {
        guard cell.window != nil, threadID(obj(cell,"conversation")) == id else { return nil }
        func accepts(_ session: ChatLock) -> Bool {
            guard session.thread == id, session.isCurrent, !session.locked || session.unlocked,
                  let host = session.owner?.viewIfLoaded, cell.isDescendant(of:host) else { return false }
            return session.shield.superview == nil && session.history == nil
        }
        var current = cell.presenter
        while let vc = current {
            // On a cold open the controller can appear before its conversation
            // is identified. A rendered cell may resolve it, but never borrow
            // another controller's scope while it is being reused.
            if matches(vc,"AWEIMMessageBaseViewController") {
                if sessions.object(forKey:vc)?.thread != id,
                   threadID(obj(vc,"conversation")) == id { attach(vc) }
                guard let session = sessions.object(forKey:vc) else { return nil }
                return accepts(session) ? session:nil
            }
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
        if old?.thread == "", old?.bar.superview === vc.viewIfLoaded { old?.refresh(); return }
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
    private weak var coveredWindow: UIWindow?
    private let title = Badge()
    private let open = Control(type:.system)
    private let back = Control(type:.system)
    private var unresolved = false
    private var leaving = false
    private var locked: Bool { thread.isEmpty || Self.locks.contains(thread) }
    init(_ vc: UIViewController,_ thread: String) {
        owner = vc
        self.thread = thread
        super.init()
        let observer = NotificationCenter.default
        observer.addObserver(self,selector:#selector(obscure),name:UIApplication.willResignActiveNotification,object:nil)
        observer.addObserver(self,selector:#selector(cancelAuthentication),name:UIApplication.didEnterBackgroundNotification,object:nil)
        observer.addObserver(self,selector:#selector(becameActive),name:UIApplication.didBecomeActiveNotification,object:nil)
        observer.addObserver(self,selector:#selector(refresh),name:.jtChanged,object:nil)
        let host = vc.view!
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.layer.cornerRadius = 22
        bar.backgroundColor = .secondarySystemGroupedBackground
        bar.tintColor = .label
        bar.showsMenuAsPrimaryAction = true
        bar.accessibilityIdentifier = "JerkTok.chatActions"
        host.addSubview(bar)
        NSLayoutConstraint.activate([bar.trailingAnchor.constraint(equalTo:host.safeAreaLayoutGuide.trailingAnchor,constant:-10),
            bar.topAnchor.constraint(equalTo:host.safeAreaLayoutGuide.topAnchor,constant:52),
            bar.widthAnchor.constraint(equalToConstant:44),bar.heightAnchor.constraint(equalTo:bar.widthAnchor)])
        shield.backgroundColor = .systemBackground
        shield.frame = host.bounds
        shield.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        shield.layer.zPosition = 100
        shield.accessibilityViewIsModal = true
        shield.accessibilityIdentifier = "JerkTok.chatShield"
        title.font = TypeScale.text(20,weight:650)
        title.textAlignment = .center
        title.numberOfLines = 0
        open.accessibilityIdentifier = "JerkTok.unlockChat"
        open.layer.cornerRadius = 12
        open.layer.cornerCurve = .continuous
        open.setImage(UIImage(systemName:"faceid"),for:.normal)
        open.titleLabel?.font = TypeScale.text(16,weight:600)
        open.isHidden = thread.isEmpty
        open.addAction(UIAction { [weak self] _ in self?.authenticate() },for:.touchUpInside)
        back.accessibilityIdentifier = "JerkTok.closeLockedChat"
        back.addAction(UIAction { [weak self] _ in self?.leave() },for:.touchUpInside)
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
            for delay in [0.20,0.65,1.35] {
                DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak vc,weak self] in
                    guard let self, let vc, self.shield.window != nil, Self.sessions.object(forKey:vc) === self else { return }
                    self.unresolved = delay > 1
                    Self.attach(vc)
                }
            }
        }
    }
    private func leave() {
        guard !leaving, let owner, Self.sessions.object(forKey:owner) === self,
              owner.viewIfLoaded?.displayed == true, shield.displayed, !owner.isBeingDismissed,
              owner.presentedViewController == nil, UIApplication.shared.applicationState == .active else { return }
        cancelAuthentication()
        leaving = true
        DispatchQueue.main.asyncAfter(deadline:.now()+0.45) { [weak self] in self?.leaving = false }
        if JTLeaveChat(owner) { return }
        // The controller can be a child of a full-screen or panel container.
        // Never pop an unrelated top controller from a shared navigation stack.
        var current: UIViewController? = owner
        while let screen = current {
            if let nav = screen.navigationController, nav.topViewController === screen, nav.viewControllers.count > 1 {
                nav.popViewController(animated:true)
                return
            }
            if let source = screen.presentingViewController, source.presentedViewController === screen {
                screen.dismiss(animated:true)
                return
            }
            current = screen.parent
        }
        leaving = false
    }
    @objc private func becameActive() {
        guard let owner, owner.viewIfLoaded?.window != nil, Self.sessions.object(forKey:owner) === self else { return }
        if thread.isEmpty || threadID(obj(owner,"conversation")) != thread { Self.attach(owner); return }
        if verified != nil { completeAuthentication() }
        if locked && !unlocked { refresh() }
    }
    @objc private func cancelAuthentication() {
        context?.invalidate()
        context = nil
        verified = nil
    }
    private var isCurrent: Bool {
        guard !leaving, let owner, !owner.isBeingDismissed, !owner.isMovingFromParent,
              owner.viewIfLoaded?.displayed == true, Self.sessions.object(forKey:owner) === self,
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
        // LocalAuthentication replies on a private queue. Keep both weak
        // references isolated to the main actor and match the actual request
        // even if the previous context was cancelled and its address reused.
        let finish: @MainActor @Sendable (Bool) -> Void = { [weak self,weak request] ok in
            guard let self, let request, self.context === request else { return }
            self.context = nil
            guard ok, UIApplication.shared.applicationState != .background else { return }
            self.verified = locking
            self.completeAuthentication()
        }
        request.localizedFallbackTitle = ""
        request.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
            localizedReason:locking ? tr("Защитить этот диалог","Protect this conversation"):
                tr("Доступ к этому диалогу","Access this conversation")) { ok,_ in
            DispatchQueue.main.async { finish(ok) }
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
    private func cover(_ host: UIView) {
        let needsFocus = shield.superview !== host || host.subviews.last !== shield || coveredWindow !== host.window
        shield.frame = host.bounds
        if shield.superview !== host { host.addSubview(shield) }
        if host.subviews.last !== shield { host.bringSubviewToFront(shield) }
        coveredWindow = host.window
        if needsFocus && host.window != nil { host.endEditing(true) }
    }
    @objc func refresh() {
        guard let owner, let host = owner.viewIfLoaded, Self.sessions.object(forKey:owner) === self else { return }
        let currentID = threadID(obj(owner,"conversation"))
        if currentID != (thread.isEmpty ? nil:thread) || (thread.isEmpty && !Self.any) {
            Self.attach(owner)
            return
        }
        if locked && !unlocked {
            bar.isHidden = true
            if thread.isEmpty {
                title.text = unresolved ? tr("Не удалось определить диалог. Откройте его заново.","Couldn’t identify this chat. Reopen it to try again."):
                    tr("Проверяем диалог","Checking conversation")
            } else { title.text = tr("Диалог заблокирован","Conversation locked") }
            back.setTitle(tr("Назад","Back"),for:.normal)
            open.setTitle(tr("  Открыть с Face ID","  Open with Face ID"),for:.normal)
            open.tintColor = UIColor(Model.shared.config.contrastOnTint)
            open.backgroundColor = UIColor(Model.shared.config.tint)
            cover(host)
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
            actions.append(UIAction(title:tr("История чата","Chat history"),image:UIImage(systemName:"clock")) { [weak self] _ in self?.showHistory() })
        }
        bar.accessibilityLabel = tr("Действия с чатом","Chat actions")
        bar.isHidden = actions.isEmpty || history != nil
        bar.setImage(UIImage(systemName:locked ? "lock.open":"ellipsis.circle"),for:.normal)
        bar.menu = UIMenu(children:actions)
        if !bar.isHidden { host.bringSubviewToFront(bar) }
    }
    private var history: UIViewController?
    private var request = 0
    private func showHistory(selected: [String] = []) {
        guard isCurrent, !locked || unlocked, Model.shared.config[.keepText] else { return }
        request &+= 1
        let version = request
        let revision = Self.historyRevision
        Task { [weak self] in
            // UIKit may briefly give the menu its own window. Wait once for
            // dismissal, then require the same live chat in the key window.
            if self?.owner?.viewIfLoaded?.window?.isKeyWindow == false { try? await Task.sleep(nanoseconds:240_000_000) }
            guard let self, self.request == version, self.isCurrent, !self.locked || self.unlocked,
                  self.owner?.viewIfLoaded?.window?.isKeyWindow == true, Model.shared.config[.keepText] else { return }
            do {
                let (entries,focus) = try await TextCache.store.history(thread,selected:selected,revision:revision)
                guard Self.accepts(revision,thread:thread), version == request, isCurrent,
                      let owner, let host = owner.viewIfLoaded, host.window?.isKeyWindow == true,
                      !locked || unlocked, Model.shared.config[.keepText] else { return }
                if !selected.isEmpty, focus == nil {
                    Notice.show(tr("Копия этого сообщения уже удалена","This message copy has been cleared"),in:host)
                    return
                }
                closeHistory()
                host.endEditing(true)
                let displayed = request
                let screen = ChatHistory(entries:entries,focus:focus,onClose:{ [weak self] in
                    if self?.request == displayed { self?.closeHistory() }
                },onClear:{ [weak self] in
                    guard let self, self.isCurrent, self.request == displayed, self.history != nil,
                          !self.locked || self.unlocked, Model.shared.config[.keepText] else { return }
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
                bar.isHidden = true
                UIAccessibility.post(notification:.screenChanged,argument:child.view)
            } catch {
                guard Self.accepts(revision,thread:thread), version == request, isCurrent,
                      let host = owner?.viewIfLoaded, host.window?.isKeyWindow == true,
                      !locked || unlocked, Model.shared.config[.keepText] else { return }
                Notice.show(tr("Не удалось открыть историю","Unable to open history"),in:host)
            }
        }
    }
    private func closeHistory() {
        request &+= 1
        guard let history else { return }
        self.history = nil
        history.viewIfLoaded?.endEditing(true)
        if let dialog = history.presentedViewController, dialog.presentingViewController === history {
            dialog.dismiss(animated:false)
        }
        history.willMove(toParent:nil)
        history.viewIfLoaded?.removeFromSuperview()
        history.removeFromParent()
        bar.isHidden = (locked && !unlocked) || (bar.menu?.children.isEmpty != false)
    }
    static func open(_ thread: String,in cell: UIView,selected: [String]) {
        session(thread,in:cell)?.showHistory(selected:selected)
    }
}

extension Effect {
    // Both the controller and a cell's mutable model can be reused during a
    // deferred capture or a disk lookup. Recheck scope and message IDs; a
    // newly assigned server ID is fine if the original local ID is still here.
    func boundKeys(_ cell: UIView,message: NSObject,thread: String,expected: [String],requiring flag: Flag = .keepText) -> [String]? {
        guard Model.shared.config[flag], cell.displayed, obj(cell,"message") === message,
              threadID(message) == thread, ChatLock.visible(thread,in:cell),
              number(message,"isDisappearingMessage")?.boolValue == false,
              number(message,"hasMessageExpiredOnServer")?.boolValue == false else { return nil }
        let current = messageKeys(message,thread)
        return !expected.isEmpty && expected.allSatisfy(current.contains) ? current:nil
    }

    private func isRecall(_ message: NSObject,in cell: UIView) -> Bool {
        yes(message,"recalled") || matches(obj(cell,"cellViewModel"),"TikTokIMImplSwift.AWEIMRecallMessageCellViewModel")
    }

    // Validate the rendered bubble at the point of capture. A list can report
    // a cell before its text is drawn, while scrolling, or behind a sheet.
    private func renderedText(_ cell: UIView) -> String? {
        guard let text = obj(cell,"contentLabel") as? UIView, text.isDescendant(of:cell),
              text.displayed, let window = text.window, window.isKeyWindow,
              let row = (obj(cell,"currentCell") as? UIView) ?? Visible.cell(cell),
              cell.isDescendant(of:row) else { return nil }
        let frame = text.convert(text.bounds,to:window)
        guard window.bounds.insetBy(dx:-1,dy:-1).contains(frame) else { return nil }
        var ancestor = text.superview
        while let view = ancestor, view !== window {
            if view.clipsToBounds && !view.convert(view.bounds,to:window).insetBy(dx:-1,dy:-1).contains(frame) { return nil }
            ancestor = view.superview
        }
        guard let target = window.hitTest(CGPoint(x:frame.midX,y:frame.midY),with:nil),
              target.isDescendant(of:row), !(target is JTDecoration),
              target === text || target.isDescendant(of:text) || text.isDescendant(of:target) else { return nil }
        let layout = obj(text,"textLayout")
        guard obj(layout,"truncatedLine") == nil,
              let body = string(text,"text") ?? (obj(text,"attributedText") as? NSAttributedString)?.string else { return nil }
        if let rendered = obj(layout,"text") as? NSAttributedString, rendered.string != body { return nil }
        return body
    }

    private func captureText(_ message: NSObject,thread: String,ids: [String],date: Date,outgoing: Bool,
                             historyRevision: UInt64,retry: Bool = false) {
        later(retry ? 0.62:0.16) { [weak message] effect,item in
            guard let message, let cell = item as? UIView, ChatLock.accepts(historyRevision,thread:thread) else { return }
            let version = effect.revision
            let capture = Task { [weak cell,weak message,weak effect] in
                guard !Task.isCancelled, let cell, let message, let effect, effect.revision == version,
                      ChatLock.accepts(historyRevision,thread:thread), number(message,"recalled")?.boolValue == false,
                      ChatDelivery.ordinaryText(message),
                      !effect.isRecall(message,in:cell), yes(message,"sendFromMe") == outgoing,
                      number(message,"createTime").flatMap({ MessageTime.date($0.doubleValue) }) == date,
                      let keys = effect.boundKeys(cell,message:message,thread:thread,expected:ids) else { return }
                guard let body = effect.renderedText(cell) else {
                    if !retry {
                        effect.captureText(message,thread:thread,ids:keys,date:date,outgoing:outgoing,
                                           historyRevision:historyRevision,retry:true)
                    }
                    return
                }
                await TextCache.store.capture(keys,thread:thread,body:body,date:date,outgoing:outgoing,revision:historyRevision)
            }
            effect.rollback.append { capture.cancel() }
        }
    }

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
        let recalled = isRecall(message,in:cell)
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
            let accessibleDate = c[.exactTime] ? date.map { PostDate.format($0.timeIntervalSince1970) }:nil
            badge.accessibilityLabel = [marker ? tr("Удалено","Deleted"):nil,accessibleDate].compactMap { $0 }.joined(separator:", ")
            placeTimestamp(badge,cell:cell,outgoing:outgoing,recall:marker)
            install(badge,in:cell)
            label = badge
        }
        guard safe, c[.keepText] || c[.voiceNotes],
              let thread = threadID(obj(cell,"conversation")), threadID(message) == thread,
              ChatLock.visible(thread,in:cell) else { return }
        if !recalled, matches(cell,"AWEIMVoiceMessageCellView") {
            guard c[.voiceNotes] else { return }
            let ids = messageKeys(message,thread)
            guard !ids.isEmpty else { return }
            voiceAction(cell,thread:thread,message:message,ids:ids,outgoing:outgoing,stamp:label)
            return
        }
        guard c[.keepText] else { return }
        let historyRevision = ChatLock.historyRevision
        let ids = messageKeys(message,thread)
        guard !ids.isEmpty else { return }
        if recalled {
            let version = revision
            let lookup = Task { [weak self,weak cell,weak label,weak message] in
                guard let self, self.revision == version, let cell, let message,
                      self.isRecall(message,in:cell),
                      let current = self.boundKeys(cell,message:message,thread:thread,expected:ids),
                      await TextCache.store.recall(current,thread:thread,revision:historyRevision) != nil,
                      ChatLock.accepts(historyRevision,thread:thread), self.revision == version,
                      let label, label.superview === cell, self.isRecall(message,in:cell),
                      self.boundKeys(cell,message:message,thread:thread,expected:current) != nil else { return }
                let button = RecallButton(label,thread:thread)
                label.text = "  " + parts.joined(separator:" · ") + "  ›  "
                label.sizeToFit()
                label.bounds.size.height = max(19,label.bounds.height+3)
                self.placeTimestamp(label,cell:cell,outgoing:outgoing,recall:true)
                button.frame = label.frame.insetBy(dx:-3,dy:-10).intersection(cell.bounds)
                button.autoresizingMask = label.autoresizingMask
                button.accessibilityIdentifier = "JerkTok.openDeletedMessage"
                button.accessibilityLabel = tr("Открыть текст удалённого сообщения","View deleted message text")
                if c[.exactTime] { button.accessibilityValue = date.map { PostDate.format($0.timeIntervalSince1970) } }
                button.addAction(UIAction { [weak cell,weak self,weak message,weak button] _ in
                    guard let cell, let message, let self, self.revision == version,
                          let button, button.superview === cell, button.displayed, self.isRecall(message,in:cell),
                          let keys = self.boundKeys(cell,message:message,thread:thread,expected:current) else { return }
                    ChatLock.open(thread,in:cell,selected:keys)
                },for:.touchUpInside)
                self.install(button,in:cell)
            }
            rollback.append { lookup.cancel() }
        } else if let date, matches(cell,"AWEIMTextMessageCellView") {
            captureText(message,thread:thread,ids:ids,date:date,outgoing:outgoing,historyRevision:historyRevision)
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

// One confirmation and one cancellable pass per visible inbox. Do not resume
// a delayed bulk action after the app has left the foreground.
@MainActor
private final class InboxReadBatch: NSObject {
    weak var button: UIButton?
    weak var prompt: UIAlertController?
    var operation: Task<Void,Never>?
    private(set) var version: UInt64 = 0
    init(_ button: UIButton) {
        self.button = button
        super.init()
        NotificationCenter.default.addObserver(self,selector:#selector(cancel),
            name:UIApplication.willResignActiveNotification,object:nil)
    }
    @objc func cancel() {
        operation?.cancel()
        if prompt?.presentingViewController != nil { prompt?.dismiss(animated:false) }
        finish()
    }
    func finish() {
        version &+= 1
        operation = nil
        prompt = nil
        button?.isEnabled = true
        button?.accessibilityValue = nil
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
        button.layer.cornerRadius = 22
        button.translatesAutoresizingMaskIntoConstraints = false
        install(button,in:view)
        let batch = InboxReadBatch(button)
        retained = batch
        rollback.append { [weak batch] in batch?.cancel() }
        NSLayoutConstraint.activate([button.widthAnchor.constraint(equalToConstant:44),button.heightAnchor.constraint(equalTo:button.widthAnchor),
            button.trailingAnchor.constraint(equalTo:view.safeAreaLayoutGuide.trailingAnchor,constant:-17),
            button.bottomAnchor.constraint(equalTo:view.safeAreaLayoutGuide.bottomAnchor,constant:-22)])
        button.addAction(UIAction { [weak section,weak vm,weak view,weak self,weak button,weak batch] _ in
            guard let vm, let section, let self, let batch, let button, button.isEnabled, let view, button.superview === view,
                  view.displayed, let window = view.window, window.isKeyWindow,
                  (obj(section,"viewController") as? UIViewController)?.viewIfLoaded === view,
                  Model.shared.config[.markRead], UIApplication.shared.applicationState == .active,
                  let presenter = Host.instance.top, !(presenter is UIAlertController),
                  presenter.viewIfLoaded?.window === window, presenter.presentedViewController == nil, !presenter.isBeingDismissed,
                  obj(section,"viewModel") === vm else { return }
            let revision = self.revision
            let version = batch.version
            let now = CACurrentMediaTime()
            InboxRead.sent = InboxRead.sent.filter { now-$0.value < 15 }
            var seen = Set<String>()
            var awaitingRefresh = false
            let rows = (obj(vm,"chatModels") as? [NSObject] ?? []).compactMap { row -> (NSObject,NSObject,InboxRead)? in
                guard let key = InboxRead(row), let conversation = obj(row,"conversation"),
                      seen.insert(key.chat).inserted else { return nil }
                if InboxRead.sent[key] != nil { awaitingRefresh = true; return nil }
                return (row,conversation,key)
            }
            let empty = awaitingRefresh ? tr("Уже передано TikTok. Подождите обновления списка.","Already sent to TikTok. Wait for the list to refresh."):
                tr("Нет доступных непрочитанных диалогов","No available unread chats")
            let title = rows.isEmpty ? empty:tr("Пометить диалоги прочитанными?","Mark conversations as read?")
            var detail = rows.isEmpty ? "":tr("Загружено диалогов — \(rows.count). TikTok может отправить уведомления о прочтении.",
                "\(rows.count) loaded chats. TikTok may send read receipts.")
            if ChatLock.any { detail += tr(" Защищённые чаты пропускаются."," Locked chats are skipped.") }
            let alert = UIAlertController(title:title,message:detail.isEmpty ? nil:detail,preferredStyle:.alert)
            button.isEnabled = false
            batch.prompt = alert
            alert.addAction(UIAlertAction(title:rows.isEmpty ? "OK":tr("Отмена","Cancel"),style:.cancel) { _ in
                if batch.version == version { batch.finish() }
            })
            if !rows.isEmpty {
                alert.addAction(UIAlertAction(title:tr("Прочитать все","Mark all as read"),style:.default) { [weak alert] _ in
                    guard batch.version == version, self.revision == revision, batch.operation == nil else { return }
                    batch.prompt = nil
                    var completed = 0
                    batch.operation = Task {
                        defer { if batch.version == version { batch.finish() } }
                        // Let the confirmation leave the hierarchy first.
                        // Every subsequent row requires the original presenter.
                        if let alert {
                            for _ in 0..<8 {
                                guard !Task.isCancelled, Host.instance.top === alert else { break }
                                try? await Task.sleep(nanoseconds:80_000_000)
                            }
                        }
                        for (row,conversation,key) in rows {
                            guard !Task.isCancelled, batch.version == version, revision == self.revision, Model.shared.config[.markRead],
                                  Host.instance.top === presenter,
                                  button.superview === view, view.displayed, view.window === window, window.isKeyWindow,
                                  (obj(section,"viewController") as? UIViewController)?.viewIfLoaded === view,
                                  obj(section,"viewModel") === vm, UIApplication.shared.applicationState == .active else { break }
                            guard InboxRead.sent[key] == nil, obj(row,"conversation") === conversation, InboxRead(row) == key,
                                  let loaded = obj(vm,"chatModels") as? NSArray,
                                  loaded.indexOfObjectIdentical(to:row) != NSNotFound else { continue }
                            if !JTReadInboxRow(vm,row) { break }
                            InboxRead.sent[key] = CACurrentMediaTime()
                            completed += 1
                            button.accessibilityValue = "\(completed) / \(rows.count)"
                            if completed < rows.count { try? await Task.sleep(nanoseconds:220_000_000) }
                        }
                        if !Task.isCancelled, view.displayed, revision == self.revision, batch.version == version,
                           Host.instance.top === presenter,
                           obj(section,"viewModel") === vm, view.window === window, window.isKeyWindow {
                            Notice.show(tr("Передано TikTok — \(completed) из \(rows.count)","Sent to TikTok · \(completed) of \(rows.count)"),in:view)
                        }
                    }
                })
            }
            presenter.present(alert,animated:true)
            if alert.presentingViewController == nil { batch.finish() }
        },for:.touchUpInside)
    }
}
