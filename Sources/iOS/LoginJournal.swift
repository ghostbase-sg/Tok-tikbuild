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
        case start, build, stop, timeout, recoveredAfterRelaunch
        case signedWildcard, signedMalformed, defaultGroupWildcard
        case profileMatchesPrefix, profileAllowsBundle, profileAllowsDeclaration
        case observedGroupIsSignedApp, observedGroupIsDeclaredDefault
        case screenUnavailable, screenWeb, screenLoginView, screenUnifiedLogin, screenScanLimit, screenVerification
        case spinnerReplaced, spinnerInterrupted, waitProlonged, waitOffline, waitDismissed
        case bindings, active, inactive, background, memoryWarning
        case urlSchemes, outboundQueries, intendedBundle, signedBundle, prefixMatches
        case googleCallback, googleBundle, facebookCallback, appleDeclared, groupDeclared, defaultGroupIsApp
        case keychainProbe, keychainAfterFirstUnlockDeviceOnly, keychainSlow, keychainReadback, keychainGroupIsApp, keychainPrefixMismatch
        case keychainAddFailed, keychainReadFailed, keychainDeleteFailed, keychainVerifyFailed
        case pathAvailable, pathUnavailable, pathNeedsConnection, pathUnknown
        case mainResponding, mainDelayed, mainRecovered
        case screenUnknown, screenLogin, screenAccountChoice, screenEmail, screenAlert, screenMessage
        case spinnerVisible, spinnerGone, spinnerOver15s, returnedToChoice, returnUnavailable
        case saveOptionTapped, saveOptionOff
        case googleProfileStarted, googleProfileRetry, googleProfileHTTP2xx
        case googleProfileHTTP401, googleProfileHTTP403, googleProfileHTTP429, googleProfileHTTPTimeout
        case googleProfileHTTP4xx, googleProfileHTTP5xx, googleProfileNoVerdict
    }

    struct Sample {
        let screen: Signal
        let loading: Bool? // nil if this observation was interrupted
        let sameIndicator: Bool
        let limited: Bool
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
        var build: Int { entries.isEmpty || entries.contains(where:{ $0.code == .build && $0.value == 5 }) ? 5:4 }
        var text: String {
            let lines = entries.map { event in
                let field = event.value.map { " \($0)" } ?? ""
                return "+\(event.seconds)s \(event.code.rawValue)" + field
            }
            return (["JerkTok 1.0.0 (\(build)) | TikTok 48.3.0 (483034)",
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
    private var limited = false
    private var lastPulse = -15
    private var loaded = false
    private var elapsed: Int { min(180,max(0,Int(ProcessInfo.processInfo.systemUptime-started))) }
    private var file: URL? {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first?
            .appendingPathComponent("sg.ghostbase.JerkTok.Diagnostics",isDirectory:true)
            .appendingPathComponent("recent.json")
    }

    private func append(_ code: Signal, _ value: Int? = nil) {
        if state.entries.count == 150 { state.entries.remove(at:36) }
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
        DispatchQueue.main.async {
            let changed = self.snapshot.recording != update.recording
            self.snapshot = update
            if changed { LoginAccess.shared.observationChanged() }
        }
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
                if state.entries.count == 150 { state.entries.remove(at:36) }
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
        guard !snapshot.recording else { return }
        LoginRecovery.shared.stop()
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
            spinner = nil; spinnerReported = false; limited = false; lastPulse = -15
            append(.start); append(.build,5); append(.bindings,bound); append(active ? .active:.inactive)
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
                let verdict = LocalKeychain.check(using:audit)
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
        let known = a.signing.identity != .unknown
        flag(.signedWildcard,known ? a.signing.identity == .wildcard:nil)
        flag(.signedMalformed,known ? a.signing.identity == .malformed:nil)
        flag(.defaultGroupWildcard,a.signing.defaultIsWildcard)
        flag(.profileMatchesPrefix,a.signing.profileMatchesPrefix)
        flag(.profileAllowsBundle,a.signing.profileAllowsBundle)
        flag(.profileAllowsDeclaration,a.signing.profileAllowsDeclaration)
        flag(.googleCallback,a.google); flag(.googleBundle,a.googleBundle); flag(.facebookCallback,a.facebook)
        flag(.appleDeclared,a.apple); flag(.groupDeclared,a.sharedContainer); flag(.defaultGroupIsApp,a.primaryGroup)
    }
    private func record(_ result: LocalKeychain.Result) {
        switch result {
        case let .success(access):
            append(.keychainReadback)
            append(.keychainAfterFirstUnlockDeviceOnly)
            flag(.keychainGroupIsApp,access.bundleSuffix)
            flag(.observedGroupIsSignedApp,access.matchesSignedApp)
            flag(.observedGroupIsDeclaredDefault,access.matchesDeclaredDefault)
            flag(.keychainPrefixMismatch,access.prefixMismatch)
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
        DispatchQueue.main.async { LoginRecovery.shared.reset() }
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
        let offline = lastPath == .pathUnavailable
        DispatchQueue.main.async {
            let latency = ProcessInfo.processInfo.systemUptime - sent
            let sample = self.snapshot.recording ? LoginAccess.shared.sample(offline:offline):nil
            self.queue.async {
                guard sequence == self.generation, self.state.recording, current == self.pingID else { return }
                self.accept(sample,latency:latency)
            }
        }
    }
    private func accept(_ sample: Sample?,latency:TimeInterval) {
        let previous = state.entries.last
        pending = nil
        if !delayed && latency >= 6 { delayed = true; append(.mainDelayed) }
        if delayed { append(.mainRecovered,min(180,max(0,Int(latency)))); delayed = false }
        if elapsed-lastPulse >= 15 { lastPulse = elapsed; append(.mainResponding) }
        let screen = sample?.screen ?? .screenUnavailable
        if screen != lastScreen { lastScreen = screen; append(screen) }
        if sample?.limited == true && !limited { append(.screenScanLimit) }
        limited = sample?.limited == true
        if let sample, sample.loading == true {
            if spinner == nil || !sample.sameIndicator {
                append(spinner == nil ? .spinnerVisible:.spinnerReplaced)
                spinner = elapsed
                spinnerReported = false
            }
            if let since = spinner, !spinnerReported && elapsed-since >= 15 {
                spinnerReported = true; append(.spinnerOver15s)
            }
        } else if spinner != nil {
            append(sample?.loading == false ? .spinnerGone:.spinnerInterrupted)
            spinner = nil
            spinnerReported = false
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
