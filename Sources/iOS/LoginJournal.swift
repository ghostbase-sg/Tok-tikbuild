import UIKit
import Network
import Combine

// Only these event names and bounded numbers can reach disk or a shared report.
// There is deliberately no log(String), notification payload, URL or error description.
// Mutable recorder state is confined to queue. Only the immutable snapshot
// crosses to the main actor. Network and timer handlers run on that same queue.
final class LoginJournal: ObservableObject, @unchecked Sendable {
    static let shared = LoginJournal()

    enum Signal: String, Codable {
        case start, stop, timeout, recoveredAfterRelaunch
        case bindings, active, inactive, background, memoryWarning
        case urlSchemes, outboundQueries, intendedBundle, signedBundle, prefixMatches
        case googleCallback, googleBundle, facebookCallback, appleDeclared, groupDeclared, defaultGroupIsApp
        case keychainProbe, keychainSlow, keychainReadback, keychainGroupIsApp, keychainPrefixMismatch
        case keychainAddFailed, keychainReadFailed, keychainDeleteFailed, keychainVerifyFailed
        case pathAvailable, pathUnavailable, pathNeedsConnection, pathUnknown
        case mainResponding, mainDelayed, mainRecovered
        case screenUnknown, screenLogin, screenAccountChoice, screenEmail, screenAlert
        case spinnerVisible, spinnerGone, spinnerOver15s, returnedToChoice, returnUnavailable
        case saveOptionTapped, saveOptionOff
    }

    struct Entry: Codable, Equatable {
        let seconds: Int
        let code: Signal
        let value: Int?
    }
    struct Snapshot {
        var entries: [Entry] = []
        var recording = false
        var diskError = false
        var text: String {
            let lines = entries.map { event in
                let field = event.value.map { " \($0)" } ?? ""
                return "+\(event.seconds)s \(event.code.rawValue)" + field
            }
            return ([JTRelease.label + " | TikTok 48.3.0 (483034)",
                     "Relative time. Flags: 1 yes, 0 no, -1 unknown. Probes do not verify sign-in."] + lines)
                .joined(separator:"\n") + "\n"
        }
    }

    @MainActor @Published private(set) var snapshot = Snapshot()
    private let queue = DispatchQueue(label:"sg.ghostbase.JerkTok.diagnostics",qos:.utility)
    private let probeQueue = DispatchQueue(label:"sg.ghostbase.JerkTok.probes",qos:.userInitiated)
    private var state = Snapshot()
    private var timer: DispatchSourceTimer?
    private var network: NWPathMonitor?
    private var generation = 0
    private var pingID = 0
    private var started = 0.0
    private var foreground = false
    private var pending: Int?
    private var probingSince: Int?
    private var delayed = false
    private var lastScreen: Signal?
    private var lastPath: Signal?
    private var spinner: Int?
    private var spinnerReported = false
    private var lastPulse = -15
    private var loaded = false
    private var elapsed: Int { min(180,max(0,Int(ProcessInfo.processInfo.systemUptime-started))) }
    private var file: URL? {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first?
            .appendingPathComponent("sg.ghostbase.JerkTok.Diagnostics",isDirectory:true)
            .appendingPathComponent("recent.json")
    }

    private func append(_ code: Signal, _ value: Int? = nil) {
        if state.entries.count == 150 { state.entries.remove(at:24) }
        state.entries.append(Entry(seconds:elapsed,code:code,value:value))
    }
    private func flag(_ code: Signal,_ answer: Bool?) {
        append(code,answer.map { $0 ? 1:0 } ?? -1)
    }
    private func publish(write: Bool = true) {
        if write {
            do {
                guard let url = file else { throw CocoaError(.fileNoSuchFile) }
                var folder = url.deletingLastPathComponent()
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                var attributes = URLResourceValues()
                attributes.isExcludedFromBackup = true
                try folder.setResourceValues(attributes)
                try JSONEncoder().encode(state.entries).write(to:url,options:[.atomic,.completeFileProtection])
                state.diskError = false
            } catch { state.diskError = true }
        }
        let update = state
        DispatchQueue.main.async { self.snapshot = update }
    }

    func restore() {
        queue.async { [self] in
            guard !state.recording, let url = file else { return }
            if let date = try? url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate,
               Date().timeIntervalSince(date) > 86400 {
                try? FileManager.default.removeItem(at:url)
                state = Snapshot()
                publish(write:false)
                return
            }
            guard !loaded, let items = Self.readBack(url), let last = items.last else { return }
            loaded = true
            state.entries = items
            if ![Signal.stop,.timeout,.recoveredAfterRelaunch].contains(last.code) {
                if state.entries.count == 150 { state.entries.remove(at:24) }
                state.entries.append(Entry(seconds:last.seconds,code:.recoveredAfterRelaunch,value:nil))
                publish()
            } else { publish(write:false) }
        }
    }
    private static func readBack(_ url: URL) -> [Entry]? {
        guard let size = try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize, size < 32768,
              let data = try? Data(contentsOf:url),
              let items = try? JSONDecoder().decode([Entry].self,from:data),
              items.first?.code == .start, items.count <= 150,
              items.allSatisfy({ (0...180).contains($0.seconds) && (-99999...4096).contains($0.value ?? 0) })
        else { return nil }
        return items
    }
    func erase() {
        queue.async { [self] in
            guard !state.recording else { return }
            if let url = file, FileManager.default.fileExists(atPath:url.path) {
                do { try FileManager.default.removeItem(at:url) }
                catch { state.diskError = true; publish(write:false); return }
            }
            state = Snapshot()
            loaded = true
            publish(write:false)
        }
    }

    @MainActor func begin() {
        let active = UIApplication.shared.applicationState == .active
        let bound = Int(JTBoundCount())
        queue.async { [self] in
            guard !state.recording else { return }
            generation &+= 1
            let sequence = generation
            state = Snapshot(entries:[],recording:true)
            loaded = true
            started = ProcessInfo.processInfo.systemUptime
            foreground = active
            pending = nil; probingSince = nil; delayed = false; lastScreen = nil; lastPath = nil
            spinner = nil; spinnerReported = false; lastPulse = -15
            append(.start); append(.bindings,bound); append(active ? .active:.inactive)
            publish()
            let watch = NWPathMonitor()
            watch.pathUpdateHandler = { [weak self] path in
                guard let self, self.generation == sequence, self.state.recording else { return }
                let code: Signal
                switch path.status {
                case .satisfied: code = .pathAvailable
                case .unsatisfied: code = .pathUnavailable
                case .requiresConnection: code = .pathNeedsConnection
                @unknown default: code = .pathUnknown
                }
                if code != self.lastPath { self.lastPath = code; self.append(code); self.publish() }
            }
            network = watch
            watch.start(queue:queue)
            let clock = DispatchSource.makeTimerSource(queue:queue)
            clock.schedule(deadline:.now(),repeating:2,leeway:.milliseconds(200))
            clock.setEventHandler { [weak self] in self?.tick(sequence) }
            timer = clock
            clock.resume()
            probeQueue.async {
                let audit = InstallationAudit.read()
                self.queue.async {
                    guard self.state.recording, sequence == self.generation else { return }
                    self.record(audit)
                    self.append(.keychainProbe)
                    self.probingSince = self.elapsed
                    self.publish()
                }
                let verdict = LocalKeychain.check()
                self.queue.async {
                    guard self.state.recording, sequence == self.generation else { return }
                    self.markSlowProbe()
                    self.probingSince = nil
                    self.record(verdict)
                    self.publish()
                }
            }
        }
    }

    private func record(_ a: InstallationAudit) {
        append(.urlSchemes,min(4096,a.count)); append(.outboundQueries,min(4096,a.queries))
        flag(.intendedBundle,a.intendedID); flag(.signedBundle,a.signingID); flag(.prefixMatches,a.prefix)
        flag(.googleCallback,a.google); flag(.googleBundle,a.googleBundle); flag(.facebookCallback,a.facebook)
        flag(.appleDeclared,a.apple); flag(.groupDeclared,a.sharedContainer); flag(.defaultGroupIsApp,a.primaryGroup)
    }
    private func record(_ result: LocalKeychain.Result) {
        switch result {
        case let .success(group,mismatch):
            append(.keychainReadback); flag(.keychainGroupIsApp,group); flag(.keychainPrefixMismatch,mismatch)
        case let .failure(status,phase):
            let field: Signal
            switch phase {
            case .add: field = .keychainAddFailed
            case .read: field = .keychainReadFailed
            case .delete: field = .keychainDeleteFailed
            case .verify: field = .keychainVerifyFailed
            }
            let code = Int(status)
            append(field,(-99999 ... -1).contains(code) ? code:nil)
        }
    }
    func event(_ code: Signal) {
        queue.async { [self] in
            guard state.recording else { return }
            switch code {
            case .inactive,.background,.active:
                foreground = code == .active
                pingID &+= 1
                pending = nil; delayed = false; lastScreen = nil
                spinner = nil; spinnerReported = false
            default: break
            }
            append(code)
            publish()
        }
    }
    func stop() { queue.async { self.finish(.stop) } }
    func snapshotForExport(_ completion: @escaping (Snapshot) -> Void) {
        queue.async {
            self.finish(.stop)
            let copy = self.state
            DispatchQueue.main.async { completion(copy) }
        }
    }
    private func finish(_ why: Signal) {
        guard state.recording else { return }
        markSlowProbe()
        timer?.cancel(); timer = nil
        network?.cancel(); network = nil
        state.recording = false
        append(why)
        publish()
    }
    @discardableResult private func markSlowProbe() -> Bool {
        guard let since = probingSince, elapsed-since >= 8 else { return false }
        probingSince = nil
        append(.keychainSlow)
        return true
    }
    private func tick(_ sequence: Int) {
        guard generation == sequence, state.recording else { return }
        if elapsed >= 180 { finish(.timeout); return }
        guard foreground else { return }
        if markSlowProbe() { publish() }
        if let pending {
            if !delayed && elapsed-pending >= 6 {
                delayed = true; append(.mainDelayed); publish()
            }
            return // at most one outstanding main-thread callback
        }
        pending = elapsed
        let sent = ProcessInfo.processInfo.systemUptime
        pingID &+= 1
        let current = pingID
        DispatchQueue.main.async {
            let latency = ProcessInfo.processInfo.systemUptime - sent
            let sample = LoginAccess.shared.sample()
            self.queue.async {
                guard sequence == self.generation, self.state.recording, current == self.pingID else { return }
                self.accept(sample,latency:latency)
            }
        }
    }
    private func accept(_ sample: (Signal,Bool)?,latency:TimeInterval) {
        let previous = state.entries.last
        pending = nil
        if !delayed && latency >= 6 { delayed = true; append(.mainDelayed) }
        if delayed { append(.mainRecovered,min(180,max(0,Int(latency)))); delayed = false }
        if elapsed-lastPulse >= 15 { lastPulse = elapsed; append(.mainResponding) }
        if let (screen,loading) = sample {
            if lastScreen != screen { lastScreen = screen; append(screen) }
            if loading && spinner == nil { spinner = elapsed; append(.spinnerVisible) }
            if let since = spinner {
                if !loading { spinner = nil; spinnerReported = false; append(.spinnerGone) }
                else if !spinnerReported && elapsed-since >= 15 {
                    spinnerReported = true; append(.spinnerOver15s)
                }
            }
        }
        if previous != state.entries.last { publish() }
    }

    #if targetEnvironment(simulator)
    func persisted(_ events: [Entry]) -> Bool {
        guard let file else { return false }
        return Self.readBack(file) == events
    }
    #endif
}
