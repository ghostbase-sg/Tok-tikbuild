import UIKit

/// Read-only delivery events from TikTok's own DM inbox. Never open a thread,
/// mark it read, load older messages, or keep app models as a history source.
@MainActor
final class ChatDelivery: NSObject {
    struct Incoming: Sendable {
        let thread: String
        let keys: [String]
        let text: String
        let date: Date
    }

    private static let startKey = "sg.ghostbase.JerkTok.deliverySince"
    private static var active: ChatDelivery?
    private let since: Date
    private let sections = NSHashTable<NSObject>(options:[.weakMemory,.objectPointerPersonality])
    private let waiting = NSMapTable<NSObject,NSNumber>(keyOptions:[.weakMemory,.objectPointerPersonality],
                                                       valueOptions:.strongMemory)
    private var retry: DispatchWorkItem?
    private var pending: [String:Incoming] = [:]
    private var recalls: [String:String] = [:]
    private var writer: Task<Void,Never>?
    private var epoch: UInt64 = 0
    private var scanning = false

    private init(since: Date) {
        self.since = since
        super.init()
        for event in [UIApplication.willResignActiveNotification,UIApplication.didEnterBackgroundNotification] {
            NotificationCenter.default.addObserver(self,selector:#selector(flush),name:event,object:nil)
        }
        NotificationCenter.default.addObserver(self,selector:#selector(dataAvailable),
                                                name:UIApplication.protectedDataDidBecomeAvailableNotification,object:nil)
    }

    static func enabledChanged(_ enabled: Bool) {
        guard enabled else {
            guard let service = active else { return }
            active = nil
            service.cancel()
            NotificationCenter.default.removeObserver(service)
            UserDefaults.standard.removeObject(forKey:startKey)
            return
        }
        guard active == nil else { return }
        // A preloaded list is not consent to import old, previously unread DMs.
        let start = min(Date(),UserDefaults.standard.object(forKey:startKey) as? Date ?? Date())
        UserDefaults.standard.set(start,forKey:startKey)
        let service = ChatDelivery(since:start)
        active = service
        service.discover()
    }

    static func cleared(_ thread: String?) {
        if let thread { active?.discard([thread]) } else { active?.cancel() }
    }
    static func protectionChanged(_ scopes: Set<String>) { active?.discard(scopes) }
    private func discard(_ scopes: Set<String>) {
        pending = pending.filter { !scopes.contains($0.value.thread) }
        recalls = recalls.filter { !scopes.contains($0.value) }
        for case let item as NSObject in waiting.keyEnumerator().allObjects {
            if let thread = ChatLock.deliveryScope(item), scopes.contains(thread) { waiting.removeObject(forKey:item) }
        }
    }
    private func cancel() {
        epoch &+= 1
        scanning = false
        retry?.cancel()
        retry = nil
        waiting.removeAllObjects()
        pending.removeAll()
        recalls.removeAll()
        writer?.cancel()
        writer = nil
    }

    @objc private func flush() {
        guard self === Self.active else { return }
        Task { await TextCache.store.flush() }
    }
    @objc private func dataAvailable() {
        guard self === Self.active else { return }
        flush()
        scan()
    }

    /// Settings can be enabled after the inbox was created. Bind existing
    /// sections once without loading a view, switching tabs or requesting data.
    private func discover() {
        var controllers = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).filter(\.isKeyWindow).compactMap(\.rootViewController)
        var visited = Set<ObjectIdentifier>()
        while let vc = controllers.popLast(), visited.count < 96 {
            guard visited.insert(ObjectIdentifier(vc)).inserted, vc.isViewLoaded else { continue }
            controllers.append(contentsOf:vc.children)
            if let presented = vc.presentedViewController { controllers.append(presented) }
            guard matches(vc,"TTKInboxWidgetViewController") else { continue }
            bind(obj(vc,"sectionViewModels"))
            bind(obj(obj(vc,"viewModel"),"sectionViewModelsArray"))
        }
        scan()
    }

    private func bind(_ items: NSObject?) {
        guard let list = items as? NSArray else { return }
        for case let section as NSObject in list where matches(section,"AWEIMInboxDMSectionViewModel") {
            sections.add(section)
        }
    }

    static func receive(_ item: NSObject) {
        guard let service = active, Model.shared.config[.keepText] else { return }
        if matches(item,"AWEIMInboxDMSectionViewModel") {
            service.sections.add(item)
            service.scan()
        } else if matches(item,"TTKDirectMessageWidget") {
            service.bind(obj(item,"sectionViewModels"))
            service.scan()
        } else if matches(item,"AWEIMChatModel") {
            service.inspect(row:item)
        } else if let batch = item as? [NSObject] {
            service.inserted(batch,mayRetry:true)
        } else if matches(item,"AWEIMMessage") && (matches(item,"AWEIMTextMessage") || yes(item,"recalled")) {
            service.inserted([item],mayRetry:true)
        }
    }

    // Both the active inbox and the typed message must independently identify
    // the same account. Retained lists from other profiles are never combined.
    private func context() -> (user: String,lists: [NSArray])? {
        guard UIApplication.shared.isProtectedDataAvailable else { return nil }
        let known = sections.allObjects
        let visible = known.filter { yes($0,"isDisplayingVC") }
        let sources = visible.isEmpty ? known:visible
        guard let user = string(sources.first,"currentUserID"),
              sources.allSatisfy({ string($0,"currentUserID") == user }) else { return nil }
        let lists = sources.compactMap { obj($0,"chatModels") as? NSArray }
        return lists.isEmpty ? nil:(user,lists)
    }

    private func scan() {
        // setChatModels and didUpdateChatVMs commonly describe the same redraw.
        guard !scanning else { return }
        scanning = true
        let current = epoch
        DispatchQueue.main.async { [weak self] in
            guard let self, self.epoch == current else { return }
            self.scanning = false
            guard self === Self.active, let (user,lists) = self.context() else { return }
            for list in lists {
                for case let row as NSObject in list.prefix(128) where matches(row,"AWEIMChatModel") {
                    self.latest(row,user:user)
                }
            }
        }
    }

    private func inspect(row: NSObject) {
        guard let (user,lists) = context(),
              lists.contains(where:{ $0.indexOfObjectIdentical(to:row) != NSNotFound }) else { return }
        latest(row,user:user)
    }

    private func latest(_ row: NSObject,user: String) {
        guard let message = obj(row,"latestMessage"), matches(message,"AWEIMMessage") else { return }
        if yes(message,"recalled") {
            capture(message,row:row,user:user)
            return
        }
        guard let count = number(row,"unreadCount"), count.intValue > 0,
              number(row,"latestMessageIsSeen")?.boolValue == false,
              number(row,"latestMessageSendFromMe")?.boolValue == false,
              matches(message,"AWEIMTextMessage") else { return }
        capture(message,row:row,user:user)
    }

    // A burst can replace latestMessage before the next list redraw. Handle
    // each typed insertion directly, still requiring a verified inbox row.
    private func inserted(_ items: [NSObject],mayRetry: Bool) {
        guard !items.isEmpty, UIApplication.shared.isProtectedDataAvailable else { return }
        guard let (user,lists) = context() else {
            if mayRetry { for item in items.prefix(64) { retryOnce(item) } }
            return
        }
        let current = epoch
        // Resolve each distinct conversation once per batch. Only the original
        // in-memory rows count, even if a different account reuses an ID.
        var rows: [String:NSObject] = [:]
        var needed = Set(items.compactMap { string($0,"conversationID") })
        guard !needed.isEmpty else { return }
        lookup: for list in lists {
            for case let row as NSObject in list where matches(row,"AWEIMChatModel") {
                guard let id = string(obj(row,"conversation"),"conversationID"), needed.remove(id) != nil else { continue }
                rows[id] = row
                if needed.isEmpty { break lookup }
            }
        }
        if items.count == 1, let message = items.first, let id = string(message,"conversationID") {
            guard string(message,"currentUserID") == user else { return }
            if let row = rows[id] { capture(message,row:row,user:user) }
            else if mayRetry { retryOnce(message) }
            return
        }
        Task { [weak self] in
            guard let self else { return }
            for start in stride(from:0,to:items.count,by:16) {
                if start > 0 { await Task.yield() }
                if self.pending.count > 96 { await self.writer?.value }
                guard self === Self.active, self.epoch == current, Model.shared.config[.keepText],
                      let (owner,live) = self.context(), owner == user else { return }
                for message in items[start..<min(start+16,items.count)] {
                    guard string(message,"currentUserID") == user, let id = string(message,"conversationID") else { continue }
                    guard let row = rows[id], live.contains(where:{ $0.indexOfObjectIdentical(to:row) != NSNotFound }) else {
                        if mayRetry { self.retryOnce(message) }
                        continue
                    }
                    self.capture(message,row:row,user:user)
                }
            }
        }
    }

    private func retryOnce(_ message: NSObject) {
        // A first DM can precede the creation of its inbox row. One shared,
        // short retry keeps only weak references. Do not copy unverified text.
        guard waiting.count < 64, matches(message,"AWEIMMessage"),
              let id = number(message,"serverMessageID"), id.int64Value > 0 else { return }
        if !yes(message,"recalled") {
            guard matches(message,"AWEIMTextMessage"), let stamp = number(message,"createTime"),
                  let date = MessageTime.date(stamp.doubleValue), date > since else { return }
        }
        waiting.setObject(id,forKey:message)
        guard retry == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self === Self.active, Model.shared.config[.keepText] else { return }
            self.retry = nil
            let batch = self.waiting.keyEnumerator().allObjects.compactMap { item -> NSObject? in
                guard let message = item as? NSObject, let id = self.waiting.object(forKey:message),
                      number(message,"serverMessageID") == id else { return nil }
                return message
            }
            self.waiting.removeAllObjects()
            self.inserted(batch,mayRetry:false)
        }
        retry = work
        DispatchQueue.main.asyncAfter(deadline:.now()+0.35,execute:work)
    }

    private static let excludedRows = [
        "isSpamChat","isMessageRequestSpamChat","isSpamEntrance","isFiltered","isStranger",
        "ci_isReceivedAsStranger","isBotChat","isPreviewCalculator","isSnapshot",
        "isCurrentGroupIsBanned","isCurrentGroupDissolved"
    ]
    private static let excludedMessages = [
        "recalled","isDisappearingMessage","hasMessageExpiredOnServer",
        "isContentHidden","isMasked","isBannedMessage","isViolatedMessage","isMsgShouldBeFiltered",
        "isSystemMessage","isFakeMessage","isInlineMessage","isMediaMessage","isStoryReactionMessage",
        "isLightInteractionMessage","isAdScriptMessage","isAIReply","isKeywordFilter","isNegativityFilter"
    ]

    static func ordinaryText(_ message: NSObject) -> Bool {
        NSStringFromClass(type(of:message)) == "AWEIMTextMessage" && yes(message,"isRealUserMessage") &&
            excludedMessages.allSatisfy { number(message,$0)?.boolValue == false }
    }

    private func capture(_ message: NSObject,row: NSObject,user: String) {
        if yes(message,"recalled") {
            // Metadata only. A recall can arrive for a previously seen message
            // from before this run, even after the inbox clears its unread flag.
            guard matches(message,"AWEIMMessage"),
                  number(message,"isDisappearingMessage")?.boolValue == false,
                  let conversation = obj(row,"conversation"),
                  let (thread,keys) = ChatLock.incomingKeys(message,account:user,conversation:conversation),
                  let serverKey = keys.last, recalls[serverKey] == nil else { return }
            recalls[serverKey] = thread
            scheduleWrite()
            return
        }
        guard let stamp = number(message,"createTime"), let date = MessageTime.date(stamp.doubleValue),
              date > since, date.timeIntervalSinceNow <= 60,
              number(message,"sendFromMe")?.boolValue == false,
              let conversation = obj(row,"conversation"),
              let (thread,keys) = ChatLock.incomingKeys(message,account:user,conversation:conversation),
              let key = keys.last, pending[key] == nil, pending.count < 128,
              let group = number(message,"isGroupChat"), !group.boolValue || yes(row,"isCurrentUserAParticipant"),
              Self.excludedRows.allSatisfy({ number(row,$0)?.boolValue == false }),
              Self.ordinaryText(message),
              let body = obj(message,"text") as? String, !body.isEmpty, body.utf8.count <= 4096 else { return }
        pending[key] = Incoming(thread:thread,keys:keys,text:body,date:date)
        scheduleWrite()
    }
    private func scheduleWrite() {
        guard writer == nil else { return }
        writer = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled, self === Self.active, !self.pending.isEmpty || !self.recalls.isEmpty {
                let revision = ChatLock.historyRevision
                let batch = self.pending.values.filter { ChatLock.canReceive($0.thread) }
                let updates = self.recalls.filter { ChatLock.canReceive($0.value) }
                self.pending.removeAll(keepingCapacity:true)
                self.recalls.removeAll(keepingCapacity:true)
                let immediate = UIApplication.shared.applicationState != .active
                await TextCache.store.receive(batch,revision:revision,immediate:immediate,recalls:updates)
            }
            if !Task.isCancelled { self.writer = nil }
        }
    }
}
