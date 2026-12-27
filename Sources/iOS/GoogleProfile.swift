import UIKit
import Combine

// Google Sign-In sometimes needs a separate profile fetch after account selection.
// Only subscribe to the three public, payload-free GTMSessionFetcher events.
// Never subscribe to the completion notification: that one carries response data.
@MainActor
final class GoogleProfile: NSObject, ObservableObject {
    static let shared = GoogleProfile()
    private static let started = Notification.Name("kGTMSessionFetcherStartedNotification")
    private static let stopped = Notification.Name("kGTMSessionFetcherStoppedNotification")
    private static let retry = Notification.Name("kGTMSessionFetcherRetryDelayStartedNotification")
    private static let label = "GIDSignIn: fetch basic profile info"
    private weak var current: NSObject?
    private var installed = false
    private weak var context: UIWindow?
    private var origin: LoginScene.Anchor?
    private var version = 0
    private var generation = 0
    private var inRetryDelay = false
    private var waiting: DispatchWorkItem?
    private var clearing: DispatchWorkItem?
    private var notice: LoginNotice?
    private var attempt = 0
    var hasNotice: Bool { notice != nil }
    @Published private(set) var step: Step?

    func isWaiting(in scene: LoginScene) -> Bool {
        step?.waiting == true && scene.window === context && origin?.matches(scene) == true
    }

    enum Step: Equatable {
        case loading, retrying, slow, denied(Int), limited, timedOut, server, rejected
        var waiting: Bool {
            switch self { case .loading,.retrying,.slow: return true; default: return false }
        }
        var title: String {
            switch self {
            case .loading: return tr("Загрузка профиля Google","Loading Google profile")
            case .retrying: return tr("Google повторяет запрос","Google is retrying")
            case .slow: return tr("Долгое ожидание профиля Google","Google profile is taking longer")
            case .limited: return tr("Слишком много запросов","Too many requests")
            case .timedOut: return tr("Не удалось дождаться ответа","Profile request timed out")
            default: return tr("Не удалось загрузить профиль Google","Couldn’t load the Google profile")
            }
        }
        var detail: String {
            switch self {
            case .loading: return tr("Загрузка ещё идёт. Дождитесь ответа перед следующей попыткой.",
                                     "Loading is in progress. Wait for a response before trying again.")
            case .retrying: return tr("Служба входа сама повторит загрузку профиля. Нажимать «Войти» ещё раз не нужно.",
                                      "Google Sign-In scheduled another profile request. No need to tap Sign in again.")
            case .slow: return tr("Загрузка длится более 20 секунд. Проверьте подключение к сети.",
                                  "The request has been running for over 20 seconds. Check your connection.")
            case let .denied(code): return tr("Сервис Google вернул HTTP \(code) при запросе профиля. Причина отказа не указана.",
                                               "The Google profile request returned HTTP \(code). The reason is unknown.")
            case .limited: return tr("Запрос профиля получил HTTP 429. Подождите перед следующей попыткой.",
                                     "The profile request returned HTTP 429. Wait before trying again.")
            case .timedOut: return tr("Истекло время запроса профиля Google. Проверьте соединение и попробуйте позже.",
                                      "The Google profile request timed out. Check your connection and try later.")
            case .server: return tr("Сервер вернул ошибку при загрузке профиля. Попробуйте позже.",
                                    "The server reported an error while loading the profile. Try again later.")
            case .rejected: return tr("Запрос профиля отклонён. Точная причина неизвестна.",
                                      "The profile request was rejected. The exact reason is unknown.")
            }
        }
    }

    func setMonitoring(_ enabled: Bool) {
        guard installed != enabled else { return }
        installed = enabled
        for name in [Self.started,Self.stopped,Self.retry] {
            if enabled {
                NotificationCenter.default.addObserver(self,selector:#selector(changed(_:)),name:name,object:nil)
            } else {
                NotificationCenter.default.removeObserver(self,name:name,object:nil)
            }
        }
        if !enabled { clear() }
    }

    @objc private func changed(_ note: NSNotification) {
        guard Thread.isMainThread, installed, let sender = note.object as? NSObject else { return }
        if note.name == Self.started {
            guard (matches(sender,"GTMSessionFetcher") || matches(sender,"GMSx_GTMSessionFetcher")),
                  string(sender,"comment") == Self.label else { return }
            if sender !== current || step?.waiting != true {
                // A background restore or a different Google feature has no
                // reason to show a banner outside an active login screen.
                let window = LoginAccess.shared.currentWindow()
                let scene = window.flatMap(LoginScene.read)
                guard LoginJournal.shared.snapshot.recording || LoginRecovery.shared.watching ||
                      scene?.known == true else { return }
                clear()
                context = window
                if let scene, scene.known, scene.allowsPanel, !scene.limited { origin = LoginScene.Anchor(scene) }
                current = sender
                LoginJournal.shared.event(.googleProfileStarted)
                let sequence = generation
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.generation == sequence, self.current != nil,
                          self.step?.waiting == true else { return }
                    if !self.inRetryDelay { self.step = .slow }
                    self.showIfVisible()
                }
                waiting = work
                DispatchQueue.main.asyncAfter(deadline:.now()+20,execute:work)
            }
            attempt &+= 1
            inRetryDelay = false
            step = hasNotice ? .slow:.loading
            if hasNotice { showIfVisible() }
            expire(in:120)
            return
        }
        guard sender === current else { return }
        attempt &+= 1
        if note.name == Self.retry {
            inRetryDelay = true
            step = .retrying
            if hasNotice { showIfVisible() }
            LoginJournal.shared.event(.googleProfileRetry)
            expire(in:120)
            return
        }
        guard note.name == Self.stopped, !inRetryDelay else { return }
        let code = number(sender,"statusCode")?.intValue ?? 0
        let thisAttempt = attempt
        // A stopped attempt can immediately lead to a retry. Don't report a
        // final failure while the SDK is still scheduling its own retry.
        DispatchQueue.main.asyncAfter(deadline:.now()+0.8) { [weak self] in
            guard let self, thisAttempt == self.attempt else { return }
            self.respond(to:code)
        }
    }

    #if targetEnvironment(simulator)
    var monitoring: Bool { installed }
    #endif

    private func respond(to status: Int) {
        let sourceWindow = context
        let sourceController = origin
        clear()
        let journal = LoginJournal.shared
        switch status {
        case 200...299:
            journal.event(.googleProfileHTTP2xx)
            return // This says nothing about account creation or TikTok sign-in.
        case 401,403:
            journal.event(status == 401 ? .googleProfileHTTP401:.googleProfileHTTP403)
            step = .denied(status)
        case 429: journal.event(.googleProfileHTTP429); step = .limited
        case 408,504: journal.event(.googleProfileHTTPTimeout); step = .timedOut
        case 400...499: journal.event(.googleProfileHTTP4xx); step = .rejected
        case 500...599: journal.event(.googleProfileHTTP5xx); step = .server
        default:
            journal.event(.googleProfileNoVerdict)
            return
        }
        context = sourceWindow
        origin = sourceController
        expire(in:45)
        showIfVisible()
    }

    private func expire(in seconds: Double) {
        clearing?.cancel()
        version &+= 1
        let sequence = version
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.version == sequence else { return }
            self.clear()
        }
        clearing = work
        DispatchQueue.main.asyncAfter(deadline:.now()+seconds,execute:work)
    }

    func hide() {
        notice?.removeFromSuperview()
        notice = nil
    }

    // A scheduled retry or delayed response still belongs to the old screen.
    // Keep its categorical event for a running recording, never show a card
    // over a subsequent attempt that happens to reuse the same UIWindow.
    func leave(_ window: UIWindow? = nil) {
        if let window, window !== context { return }
        origin = nil
        hide()
    }

    private func clear() {
        generation &+= 1
        inRetryDelay = false
        version &+= 1
        attempt &+= 1
        waiting?.cancel()
        clearing?.cancel()
        waiting = nil
        clearing = nil
        current = nil
        context = nil
        origin = nil
        step = nil
        hide()
    }

    private func showIfVisible() {
        guard let step, let source = origin, let window = LoginAccess.shared.currentWindow(),
              window === context, let scene = LoginScene.read(window), scene.known, !scene.limited,
              source.matchesPresentation(scene) else { hide(); return }
        let access = LoginAccess.shared
        let canReturn = !step.waiting && access.canReturn(in:window)
        hide()
        LoginRecovery.shared.hideNotice()
        let card = LoginNotice(offline:false,known:true,canReturn:canReturn,profile:step,
            action:{ [weak self,weak window,weak source] in
                guard let self, let source, let window, window.isKeyWindow,
                      window.windowScene?.activationState == .foregroundActive,
                      let fresh = LoginScene.read(window), fresh.known, !fresh.limited,
                      source.matchesPresentation(fresh) else { self?.hide(); return }
                self.hide()
                if canReturn && access.returnToChoice(in:window) { return }
                access.present(over:window)
            },dismiss:{ [weak self] in self?.hide() })
        notice = card
        card.show(in:window)
        watchVisibility(card,source:source)
    }

    private func watchVisibility(_ card: LoginNotice,source: LoginScene.Anchor) {
        DispatchQueue.main.asyncAfter(deadline:.now()+1) { [weak self,weak card,weak source] in
            guard let self, let card, self.notice === card else { return }
            guard let source, let window = card.window, window.isKeyWindow,
                  let scene = LoginScene.read(window), scene.known, !scene.limited,
                  source.matchesPresentation(scene) else { self.hide(); return }
            self.watchVisibility(card,source:source)
        }
    }
}
