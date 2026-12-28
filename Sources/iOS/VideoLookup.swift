import UIKit

enum VideoLookupError: Error, Sendable {
    case unavailable, quota, network, invalid, noAccess, blocked, busy
    var message: String {
        switch self {
        case .unavailable:
            return tr("Сервис не нашёл копию без знака. Обычная версия доступна в меню, если её разрешил автор.",
                      "No watermark-free copy was found. Check the menu for a standard version if the creator allows it.")
        case .quota:
            return tr("Лимит DrummerDuck исчерпан. Попробуйте позже.",
                      "DrummerDuck’s request limit was reached. Try again later.")
        case .network:
            return tr("Нет ответа от DrummerDuck. Проверьте подключение и повторите попытку.",
                      "DrummerDuck didn’t respond. Check your connection and try again.")
        case .invalid:
            return tr("Не удалось подтвердить, что сервис вернул нужное видео.",
                      "Couldn’t verify that the service returned the requested video.")
        case .noAccess:
            return tr("Для этого ролика резервная загрузка недоступна.",
                      "Backup download is unavailable for this video.")
        case .blocked:
            return tr("DrummerDuck отклонил запрос. Файл не сохранён.",
                      "DrummerDuck declined this request. Nothing was saved.")
        case .busy:
            return tr("Дождитесь завершения текущего запроса.","Wait for the current request to finish.")
        }
    }
}

// The metadata request is the only contact with the optional service. Never
// forward headers, cookies, redirect targets or a playback/download URL to it.
private final class VideoLookupRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession,task: URLSessionTask,willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

actor VideoLookup {
    static let shared = VideoLookup()
    private static let endpoint = URL(string:"https://download-tktk-video.drummerduck.com/api/extract")!
    private var running = false
    private var pauseUntil: TimeInterval = 0

    static func request(_ page: PublicVideo) throws -> URLRequest {
        var request = URLRequest(url:endpoint,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:14)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.setValue("JerkTok/1.0 (iOS)",forHTTPHeaderField:"User-Agent")
        request.httpBody = try JSONEncoder().encode(["url":page.url.absoluteString])
        return request
    }

    func lookup(_ page: PublicVideo,size: VideoSize) async throws -> [MediaSource] {
        try Task.checkCancellation()
        guard !running else { throw VideoLookupError.busy }
        guard ProcessInfo.processInfo.systemUptime >= pauseUntil else { throw VideoLookupError.quota }
        running = true
        defer { running = false }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 14
        config.timeoutIntervalForResource = 20
        let session = URLSession(configuration:config)
        defer { session.invalidateAndCancel() }
        do {
            let (body,response) = try await session.bytes(for:Self.request(page),delegate:VideoLookupRedirects())
            guard let http = response as? HTTPURLResponse, http.url == Self.endpoint else { throw VideoLookupError.invalid }
            defer { body.task.cancel() }
            switch http.statusCode {
            case 200: break
            case 401,403,451: throw VideoLookupError.blocked
            case 404,410,422: throw VideoLookupError.unavailable
            case 429:
                let seconds = http.value(forHTTPHeaderField:"Retry-After").flatMap(TimeInterval.init) ?? 60
                pauseUntil = ProcessInfo.processInfo.systemUptime + min(86_400,max(1,seconds))
                throw VideoLookupError.quota
            case 500...599: throw VideoLookupError.network
            default: throw VideoLookupError.invalid
            }
            let limit = 512 * 1024
            guard http.mimeType?.lowercased() == "application/json",
                  http.expectedContentLength <= limit else { throw VideoLookupError.invalid }
            var data = Data()
            data.reserveCapacity(12 * 1024)
            for try await byte in body {
                if data.count & 4095 == 0 { try Task.checkCancellation() }
                guard data.count < limit else { throw VideoLookupError.invalid }
                data.append(byte)
            }
            try Task.checkCancellation()
            return try page.choices(from:data,size:size)
        } catch is CancellationError { throw CancellationError() }
          catch let error as VideoLookupError { throw error }
          catch JTError.unavailable { throw VideoLookupError.unavailable }
          catch is JTError { throw VideoLookupError.invalid }
          catch {
              try Task.checkCancellation()
              throw VideoLookupError.network
          }
    }
}

@MainActor
private final class BackupPrompt: NSObject, UIAdaptivePresentationControllerDelegate {
    private var waiting: CheckedContinuation<Bool,Never>?
    private weak var alert: UIAlertController?

    func request(in window: UIWindow) async -> Bool {
        guard let source = await Transfer.presenter(in:window,saving:true), !Task.isCancelled,
              source.viewIfLoaded?.window === window, Model.shared.videoBackup == .ask else { return false }
        let controller = UIAlertController(
            title:tr("Искать копию без знака?","Look for a watermark-free copy?"),
            message:tr("Чистая копия из TikTok недоступна. DrummerDuck получит публичную ссылку на это видео и увидит ваш IP-адрес. Данные входа и параметры ссылки не передаются. Отсутствие знака не гарантировано.",
                       "TikTok’s watermark-free copy is unavailable. DrummerDuck will see your IP address and the public video link. No login data or link parameters are sent. A watermark-free file isn’t guaranteed."),
            preferredStyle:.alert)
        alert = controller
        controller.addAction(UIAlertAction(title:tr("Отправить один раз","Send once"),style:.default) { [weak self] _ in
            self?.finish(true)
        })
        controller.addAction(UIAlertAction(title:tr("Отмена","Cancel"),style:.cancel) { [weak self] _ in
            self?.finish(false)
        })
        Transfer.lookupPrompt(true)
        defer { Transfer.lookupPrompt(false) }
        return await withTaskCancellationHandler(operation:{
            await withCheckedContinuation { continuation in
                waiting = continuation
                guard !Task.isCancelled, source.presentedViewController == nil,
                      UIApplication.shared.applicationState == .active else { finish(false); return }
                NotificationCenter.default.addObserver(self,selector:#selector(cancel),name:UIApplication.didEnterBackgroundNotification,object:nil)
                NotificationCenter.default.addObserver(self,selector:#selector(cancel),name:.jtVideoBackupChanged,object:nil)
                source.present(controller,animated:true)
                controller.presentationController?.delegate = self
                if controller.presentingViewController == nil { finish(false) }
            }
        },onCancel:{ Task { @MainActor [weak self] in self?.cancel() } })
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) { finish(false) }
    @objc private func cancel() {
        guard waiting != nil else { return }
        if let alert, alert.presentingViewController != nil { alert.dismiss(animated:false) }
        finish(false)
    }
    private func finish(_ granted: Bool) {
        let resume = waiting
        waiting = nil
        NotificationCenter.default.removeObserver(self)
        resume?.resume(returning:granted)
    }
}

extension Media {
    // This guard is independent of parsing a provider's reply. Being public is
    // necessary but is never evidence of permission to download a clean file.
    static func publicVideo(_ post: NSObject,permission policy: PostPermission) -> PublicVideo? {
        guard policy.clean, Model.shared.videoBackup != .never, Model.shared.config[.saveMedia],
              matches(post,"AWEAwemeModel"), !yes(post,"isStory"), !yes(post,"disableShare"),
              let status = obj(post,"status"), matches(status,"AWEAwemeStatusModel"), yes(status,"allowShare"),
              let author = obj(post,"author"), matches(author,"AWEUserModel"),
              number(author,"isPrivateAccount")?.boolValue == false, !yes(author,"privateAccount"),
              let id = string(post,"itemID"), (string(status,"itemID") ?? id) == id,
              let video = obj(post,"video"), matches(video,"AWEVideoModel") else { return nil }
        for key in ["isNotPublic","isPrivate","isFriendVisible","isSelfSeeing","isPublishExclusion",
                    "deleted","inReviewing","isProhibited"] {
            guard number(status,key)?.boolValue == false else { return nil }
        }
        let seconds = number(video,"durationS")?.doubleValue
        let duration = seconds.flatMap { $0.isFinite && $0 > 0 ? $0:nil }
        let links = [string(post,"shareURL"),string(obj(post,"shareInfo"),"shareUrl")]
        var hasShortLink = false
        for raw in links.compactMap({$0}) {
            guard let page = CleanLink.make(raw), let host = page.host?.lowercased() else { continue }
            if let clip = PublicVideo(postID:id,shareLink:page,duration:duration) { return clip }
            if ["vm.tiktok.com","vt.tiktok.com"].contains(host) ||
                (host == "www.tiktok.com" && page.path.hasPrefix("/t/")) { hasShortLink = true }
        }
        // Never send a short link with a share code. A full public path can
        // also be reconstructed from this post's confirmed creator and ID.
        guard hasShortLink, let name = string(author,"uniqueIDForShow") else { return nil }
        let handle = name.hasPrefix("@") ? name:"@"+name
        guard Recognition.isHandle(handle),
              let page = URL(string:"https://www.tiktok.com/\(handle)/video/\(id)") else { return nil }
        return PublicVideo(postID:id,shareLink:page,duration:duration)
    }

    static func saveVideo(_ post: NSObject,from view: UIView,files: [MediaSource],size: VideoSize,
                          stillCurrent: @escaping Validity) {
        let policy = permission(post)
        guard policy.clean, stillCurrent(), Model.shared.config[.saveMedia] else {
            Notice.show(noPermission,in:view)
            return
        }
        let valid: Validity = { [weak post] in
            guard let post, stillCurrent(), Model.shared.config[.saveMedia] else { return false }
            return permission(post).clean
        }
        guard let page = publicVideo(post,permission:policy) else {
            if files.isEmpty { Notice.show(noClean,in:view); return }
            Transfer.start(files,from:view,size:size,clean:true,stillCurrent:valid)
            return
        }
        let matchesPage: Validity = { [weak post] in
            guard let post, valid() else { return false }
            return publicVideo(post,permission:permission(post)) == page
        }
        Transfer.start(files,from:view,size:size,clean:true,stillCurrent:valid,backup:{ [weak view] in
            try Task.checkCancellation()
            guard let window = view?.window, matchesPage(), UIApplication.shared.applicationState == .active else {
                throw VideoLookupError.noAccess
            }
            let consent = Model.shared.videoBackup
            switch consent {
            case .never: throw VideoLookupError.noAccess
            case .ask:
                let gate = BackupPrompt()
                guard await gate.request(in:window) else { throw CancellationError() }
            case .automatic: break
            }
            try Task.checkCancellation()
            guard Model.shared.videoBackup == consent, matchesPage(), window.isKeyWindow,
                  UIApplication.shared.applicationState == .active else { throw VideoLookupError.noAccess }
            let sources = try await VideoLookup.shared.lookup(page,size:size)
            try Task.checkCancellation()
            guard Model.shared.videoBackup == consent, matchesPage() else { throw VideoLookupError.noAccess }
            return sources
        })
    }
}
