import Foundation

/// A download is one rendition, with optional mirrors of that same file.
/// State, including cancellation, is confined to the session's serial delegate
/// queue. This lets us enforce size limits as bytes arrive without buffering a
/// whole video, and move the temporary file before Foundation releases it.
final class MediaDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    typealias Output = (url:URL, bytes:Int)
    private let folder: URL
    private let file: String
    private let kind: MediaSource.Kind
    private let limit: Int
    // nil denotes a non-video export. Empty exclusions still require all
    // direct-video checks on the request, redirects and final response.
    private let directExclusions: VideoExclusions?
    private weak var checkedResponse: HTTPURLResponse?
    private let report: @MainActor @Sendable (Int64,Int64) -> Void
    private var completion: CheckedContinuation<Output,Error>?
    private var result: Result<Output,Error>?
    private var lastUpdate: TimeInterval = 0
    private var cancelled = false
    private var redirects = 0
    // Read only after start() returns or throws. The serial delegate queue
    // publishes this value before resuming the continuation, including on
    // malformed files and partial responses.
    private(set) var completedBytes = 0

    init(folder: URL,index: Int,kind: MediaSource.Kind,limit: Int,directExclusions: VideoExclusions? = nil,
         report: @escaping @MainActor @Sendable (Int64,Int64) -> Void) {
        self.folder = folder
        self.file = String(format:"TikTok-%03d",index+1)
        self.kind = kind
        self.limit = min(limit,kind == .image ? MediaFiles.maxImageSize:limit)
        self.directExclusions = directExclusions
        self.report = report
    }

    private func validation(_ url: URL) -> TransferError? {
        guard let directExclusions else { return MyPost.allowed(url) ? nil:.denied }
        switch DirectVideo.assess(url,excluding:directExclusions) {
        case .clean,.unknown: return nil
        case .ordinary: return .ordinaryCopy
        case .unsupported: return .unsupported
        case .denied: return .denied
        }
    }

    func start(_ url: URL,in session: URLSession) async throws -> Output {
        try Task.checkCancellation()
        if let failure = validation(url) { throw failure }
        guard limit > 12 else { throw JTError.tooLarge }
        let request = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,
                                 timeoutInterval:session.configuration.timeoutIntervalForRequest)
        let task = session.downloadTask(with:request)
        task.delegate = self
        let queue = session.delegateQueue
        return try await withTaskCancellationHandler(operation:{
            try await withCheckedThrowingContinuation { continuation in
                queue.addOperation {
                    guard !self.cancelled else { continuation.resume(throwing:CancellationError()); return }
                    self.completion = continuation
                    task.resume()
                }
            }
        },onCancel:{
            queue.addOperation {
                self.cancelled = true
                task.cancel()
            }
        })
    }

    func urlSession(_ session: URLSession,task: URLSessionTask,willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,completionHandler: @escaping (URLRequest?) -> Void) {
        redirects += 1
        checkedResponse = nil
        guard !cancelled, result == nil else { completionHandler(nil); return }
        guard let url = request.url else {
            result = .failure(TransferError.denied)
            completionHandler(nil)
            return
        }
        if let failure = validation(url) {
            result = .failure(failure)
            completionHandler(nil)
            return
        }
        guard redirects <= 6 else { completionHandler(nil); return }
        completionHandler(URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,
                                     timeoutInterval:session.configuration.timeoutIntervalForRequest))
    }

    private func refusal(_ task: URLSessionDownloadTask) -> TransferError? {
        guard let response = task.response as? HTTPURLResponse else { return .fileExpired }
        // HTTPURLResponse is immutable. Do not parse a long video URL again
        // for every chunk in the same response.
        if response === checkedResponse { return nil }
        switch response.statusCode {
        case 200:
            guard let url = response.url else { return .denied }
            if let failure = validation(url) { return failure }
            checkedResponse = response
            return nil
        case 401,403,407,451: return .denied
        case 429: return .limited
        default: return .fileExpired
        }
    }

    func urlSession(_ session: URLSession,downloadTask task: URLSessionDownloadTask,
                    didWriteData written: Int64,totalBytesWritten bytes: Int64,totalBytesExpectedToWrite expected: Int64) {
        guard !cancelled, result == nil else { return }
        completedBytes = max(completedBytes,Int(bytes))
        if let error = refusal(task) {
            result = .failure(error)
            task.cancel()
            return
        }
        guard bytes <= limit, expected <= limit else {
            result = .failure(JTError.tooLarge)
            task.cancel()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard now-lastUpdate >= 0.25 else { return }
        lastUpdate = now
        DispatchQueue.main.async { [report] in report(bytes,expected) }
    }

    func urlSession(_ session: URLSession,downloadTask task: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard !cancelled, result == nil else { return }
        result = Result {
            if let error = refusal(task) { throw error }
            let (ext,size) = try MediaFiles.inspect(location,kind:kind,limit:limit)
            let destination = folder.appendingPathComponent(file).appendingPathExtension(ext)
            let fm = FileManager.default
            try fm.moveItem(at:location,to:destination)
            do {
                try fm.setAttributes([.protectionKey:FileProtectionType.complete],ofItemAtPath:destination.path)
                return (destination,size)
            } catch {
                try? fm.removeItem(at:destination)
                throw error
            }
        }
    }

    func urlSession(_ session: URLSession,task: URLSessionTask,didCompleteWithError error: Error?) {
        guard let completion else { return }
        self.completion = nil
        completedBytes = max(completedBytes,Int(task.countOfBytesReceived))
        if cancelled { completion.resume(throwing:CancellationError()); return }
        if case .failure(let failure) = result { completion.resume(throwing:failure); return }
        if let download = task as? URLSessionDownloadTask, let refusal = refusal(download),
           refusal == .denied || refusal == .limited {
            completion.resume(throwing:refusal)
            return
        }
        if let error {
            if case .success(let output) = result { try? FileManager.default.removeItem(at:output.url) }
            completion.resume(throwing:error)
            return
        }
        completion.resume(with:result ?? .failure(TransferError.fileExpired))
    }
}
