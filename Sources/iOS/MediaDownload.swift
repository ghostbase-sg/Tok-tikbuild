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
    private let report: @MainActor @Sendable (Int64,Int64) -> Void
    private var completion: CheckedContinuation<Output,Error>?
    private var result: Result<Output,Error>?
    private var lastUpdate: TimeInterval = 0
    private var cancelled = false
    private var redirects = 0

    init(folder: URL,index: Int,kind: MediaSource.Kind,limit: Int,
         report: @escaping @MainActor @Sendable (Int64,Int64) -> Void) {
        self.folder = folder
        self.file = String(format:"TikTok-%03d",index+1)
        self.kind = kind
        self.limit = min(limit,kind == .image ? MediaFiles.maxImageSize:limit)
        self.report = report
    }
    func start(_ url: URL,in session: URLSession) async throws -> Output {
        try Task.checkCancellation()
        guard MyPost.allowed(url) else { throw TransferError.fileExpired }
        guard limit > 12 else { throw JTError.tooLarge }
        let task = session.downloadTask(with:url)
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
        guard !cancelled, redirects <= 6, let url = request.url, MyPost.allowed(url) else { completionHandler(nil); return }
        completionHandler(URLRequest(url:url))
    }

    private func acceptable(_ task: URLSessionDownloadTask) -> Bool {
        guard let response = task.response as? HTTPURLResponse, response.statusCode == 200,
              let url = response.url, MyPost.allowed(url) else { return false }
        return true
    }

    func urlSession(_ session: URLSession,downloadTask task: URLSessionDownloadTask,
                    didWriteData written: Int64,totalBytesWritten bytes: Int64,totalBytesExpectedToWrite expected: Int64) {
        guard !cancelled, result == nil else { return }
        guard acceptable(task) else {
            result = .failure(TransferError.fileExpired)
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
            guard acceptable(task) else { throw TransferError.fileExpired }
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
        if cancelled { completion.resume(throwing:CancellationError()); return }
        if case .failure(let failure) = result { completion.resume(throwing:failure); return }
        if let error {
            if case .success(let output) = result { try? FileManager.default.removeItem(at:output.url) }
            completion.resume(throwing:error)
            return
        }
        completion.resume(with:result ?? .failure(TransferError.fileExpired))
    }
}
