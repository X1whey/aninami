import Foundation
import AVFoundation
import UniformTypeIdentifiers

/// Загружает mp4 Animelib для AVPlayer через свои запросы,
/// чтобы всегда уходили Referer/User-Agent и видео открывалось.
final class AnimelibResourceLoader: NSObject, AVAssetResourceLoaderDelegate {
    static let shared = AnimelibResourceLoader()
    static let scheme = "animelibstream"

    private let queue = DispatchQueue(label: "animelib.resource.loader")
    private var tasks: [ObjectIdentifier: StreamTask] = [:]

    private override init() { super.init() }

    static func proxiedURL(_ url: URL) -> URL? {
        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              comps.scheme == "https" || comps.scheme == "http" else { return nil }
        let host = (comps.host ?? "").lowercased()
        guard host.hasSuffix("imglib.info") || host.hasSuffix("cdnlibs.org") else { return nil }
        comps.scheme = scheme
        return comps.url
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        let key = ObjectIdentifier(loadingRequest)
        let task = StreamTask(loadingRequest: loadingRequest) { [weak self] finished in
            guard let self else { return }
            self.queue.async {
                if finished { self.tasks.removeValue(forKey: key) }
            }
        }
        queue.async { self.tasks[key] = task }
        task.start()
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        let key = ObjectIdentifier(loadingRequest)
        queue.async {
            self.tasks[key]?.cancel()
            self.tasks.removeValue(forKey: key)
        }
    }
}

private final class StreamTask: NSObject, URLSessionDataDelegate {
    private let loadingRequest: AVAssetResourceLoadingRequest
    private let onFinish: (Bool) -> Void
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var finished = false
    private var receivedResponse = false

    init(loadingRequest: AVAssetResourceLoadingRequest, onFinish: @escaping (Bool) -> Void) {
        self.loadingRequest = loadingRequest
        self.onFinish = onFinish
        super.init()
    }

    func start() {
        guard let url = loadingRequest.request.url,
              var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            finish(success: false)
            return
        }
        comps.scheme = "https"
        guard let real = comps.url else {
            finish(success: false)
            return
        }
        var req = URLRequest(url: real)
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        req.setValue("https://animelib.org/", forHTTPHeaderField: "Referer")
        req.setValue("https://animelib.org", forHTTPHeaderField: "Origin")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                     forHTTPHeaderField: "User-Agent")
        req.setValue("bytes=0-", forHTTPHeaderField: "Range")
        if let dataRequest = loadingRequest.dataRequest {
            let start = dataRequest.requestedOffset
            if dataRequest.requestsAllDataToEndOfResource || dataRequest.requestedLength <= 0 {
                req.setValue("bytes=\(start)-", forHTTPHeaderField: "Range")
            } else {
                let end = start + Int64(dataRequest.requestedLength) - 1
                req.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
            }
        }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 300
        let s = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        session = s
        let t = s.dataTask(with: req)
        task = t
        t.resume()
    }

    func cancel() {
        task?.cancel()
        session?.invalidateAndCancel()
        finish(success: false)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse else {
            completionHandler(.cancel)
            finish(success: false)
            return
        }
        guard http.statusCode == 200 || http.statusCode == 206 else {
            completionHandler(.cancel)
            finish(success: false)
            return
        }
        receivedResponse = true
        if let info = loadingRequest.contentInformationRequest {
            info.contentType = UTType.mpeg4Movie.identifier
            info.isByteRangeAccessSupported = true
            var total: Int64 = 0
            if let cr = http.value(forHTTPHeaderField: "Content-Range"),
               let slash = cr.split(separator: "/").last,
               let n = Int64(slash.trimmingCharacters(in: .whitespaces)) {
                total = n
            } else if http.expectedContentLength > 0 {
                total = http.expectedContentLength
            }
            if let dataRequest = loadingRequest.dataRequest, !dataRequest.requestsAllDataToEndOfResource,
               dataRequest.requestedLength > 0 {
                let end = dataRequest.requestedOffset + Int64(dataRequest.requestedLength)
                if total == 0 || end > total { total = end }
            }
            info.contentLength = total
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        if loadingRequest.isCancelled {
            cancel()
            return
        }
        loadingRequest.dataRequest?.respond(with: data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if loadingRequest.isCancelled {
            finish(success: false)
            return
        }
        if receivedResponse {
            finish(success: true)
        } else {
            finish(success: false)
        }
    }

    private func finish(success: Bool) {
        guard !finished else { return }
        finished = true
        session?.finishTasksAndInvalidate()
        session = nil
        if loadingRequest.isFinished || loadingRequest.isCancelled {
            onFinish(true)
            return
        }
        if success {
            loadingRequest.finishLoading()
        } else {
            loadingRequest.finishLoading(with: NSError(domain: "AnimelibStream", code: -1))
        }
        onFinish(true)
    }
}
