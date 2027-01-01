import Foundation
import Network

/// Маленький локальный HTTP-прокси для видео Animelib.
/// AVPlayer просит http://127.0.0.1:<port>/media/<base64url>,
/// а прокси скачивает настоящий mp4 с Referer animelib.org и отдаёт поток с поддержкой Range.
/// Один общий пул соединений с CDN, отмена загрузки при закрытии соединения плеером
/// и пауза чтения, пока предыдущий кусок не ушёл плееру.
final class LocalMediaProxy: NSObject, URLSessionDataDelegate {
    static let shared = LocalMediaProxy()

    private let queue = DispatchQueue(label: "aninami.local.proxy")
    private let delegateQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "aninami.local.proxy.session"
        q.maxConcurrentOperationCount = 1
        return q
    }()
    private let lock = NSLock()
    private var listener: NWListener?
    private var port: UInt16?
    private var waiters: [CheckedContinuation<UInt16?, Never>] = []
    private var active: [ObjectIdentifier: ProxyTask] = [:]
    private var byTask: [Int: ProxyTask] = [:]

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 6 * 60 * 60
        config.httpMaximumConnectionsPerHost = 6
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        return URLSession(configuration: config, delegate: self, delegateQueue: delegateQueue)
    }()

    private override init() { super.init() }

    static func url(for original: URL, port: UInt16) -> URL? {
        let raw = original.absoluteString
        guard let data = raw.data(using: .utf8) else { return nil }
        let encoded = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return URL(string: "http://127.0.0.1:\(port)/media/\(encoded)")
    }

    func start() async -> UInt16? {
        if let port { return port }
        return await withCheckedContinuation { cont in
            queue.async {
                if let p = self.port {
                    cont.resume(returning: p)
                    return
                }
                self.waiters.append(cont)
                self.begin()
            }
        }
    }

    private func begin() {
        guard listener == nil else { return }
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
        do {
            let l = try NWListener(using: params)
            listener = l
            l.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                self.queue.async {
                    switch state {
                    case .ready:
                        self.port = l.port?.rawValue
                        let p = self.port
                        let ws = self.waiters
                        self.waiters = []
                        ws.forEach { $0.resume(returning: p) }
                    case .failed, .cancelled:
                        self.listener = nil
                        let ws = self.waiters
                        self.waiters = []
                        ws.forEach { $0.resume(returning: nil) }
                    default:
                        break
                    }
                }
            }
            l.newConnectionHandler = { [weak self] conn in
                self?.accept(conn)
            }
            l.start(queue: queue)
        } catch {
            finishWaitersWithNil()
        }
    }

    private func finishWaitersWithNil() {
        queue.async {
            let ws = self.waiters
            self.waiters = []
            ws.forEach { $0.resume(returning: nil) }
        }
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveRequest(connection, buffer: Data())
    }

    private func receiveRequest(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 32 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            var buf = buffer
            if let data { buf.append(data) }
            if let range = buf.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(data: buf.subdata(in: 0..<range.lowerBound), encoding: .utf8) ?? ""
                self.handle(connection: connection, head: head)
                return
            }
            if error != nil || isComplete || buf.count > 64 * 1024 {
                connection.cancel()
                return
            }
            self.receiveRequest(connection, buffer: buf)
        }
    }

    private func handle(connection: NWConnection, head: String) {
        let lines = head.components(separatedBy: "\r\n")
        guard let first = lines.first else { connection.cancel(); return }
        let parts = first.split(separator: " ")
        guard parts.count >= 2 else { connection.cancel(); return }
        let method = String(parts[0]).uppercased()
        let path = String(parts[1])
        guard path.hasPrefix("/media/") else {
            sendSimple(connection, status: "404 Not Found", body: "not found")
            return
        }
        let encoded = String(path.dropFirst("/media/".count))
        guard let target = Self.decode(encoded) else {
            sendSimple(connection, status: "400 Bad Request", body: "bad url")
            return
        }
        var range: String?
        for line in lines.dropFirst() {
            let lower = line.lowercased()
            if lower.hasPrefix("range:") {
                range = line.dropFirst("range:".count).trimmingCharacters(in: .whitespaces)
            }
        }
        let task = ProxyTask(proxy: self, connection: connection, target: target, range: range, method: method)
        lock.lock()
        active[ObjectIdentifier(connection)] = task
        lock.unlock()
        task.start(session: session)
    }

    private func sendSimple(_ connection: NWConnection, status: String, body: String) {
        let data = Data(body.utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(header.utf8), completion: .contentProcessed({ _ in
            connection.send(content: data, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed({ _ in
                connection.cancel()
            }))
        }))
    }

    private static func decode(_ s: String) -> URL? {
        var b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        guard let data = Data(base64Encoded: b),
              let str = String(data: data, encoding: .utf8) else { return nil }
        return URL(string: str)
    }

    // MARK: - URLSession

    fileprivate func register(_ dataTask: URLSessionDataTask, _ task: ProxyTask) {
        lock.lock()
        byTask[dataTask.taskIdentifier] = task
        lock.unlock()
    }

    fileprivate func unregister(_ dataTask: URLSessionDataTask?) {
        guard let dataTask else { return }
        lock.lock()
        byTask.removeValue(forKey: dataTask.taskIdentifier)
        lock.unlock()
    }

    fileprivate func release(_ connection: NWConnection) {
        lock.lock()
        active.removeValue(forKey: ObjectIdentifier(connection))
        lock.unlock()
    }

    /// Возобновляет чтение на очереди делегата: так resume всегда идёт после suspend.
    fileprivate func resume(_ dataTask: URLSessionDataTask?) {
        guard let dataTask else { return }
        delegateQueue.addOperation { dataTask.resume() }
    }

    private func task(for id: Int) -> ProxyTask? {
        lock.lock()
        defer { lock.unlock() }
        return byTask[id]
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let task = task(for: dataTask.taskIdentifier) else {
            completionHandler(.cancel)
            return
        }
        task.receive(response: response, completionHandler: completionHandler)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        task(for: dataTask.taskIdentifier)?.receive(data: data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let dataTask = task as? URLSessionDataTask,
              let proxyTask = self.task(for: dataTask.taskIdentifier) else { return }
        unregister(dataTask)
        proxyTask.complete(error: error)
    }
}

private final class ProxyTask {
    private let proxy: LocalMediaProxy
    private let connection: NWConnection
    private let target: URL
    private let range: String?
    private let method: String
    private var dataTask: URLSessionDataTask?
    private var headerSent = false
    private var finished = false
    private let stateLock = NSLock()

    private let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    init(proxy: LocalMediaProxy, connection: NWConnection, target: URL, range: String?, method: String) {
        self.proxy = proxy
        self.connection = connection
        self.target = target
        self.range = range
        self.method = method
    }

    func start(session: URLSession) {
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.abort()
            default:
                break
            }
        }
        var req = URLRequest(url: target)
        req.httpMethod = method
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        req.setValue("https://animelib.org/", forHTTPHeaderField: "Referer")
        req.setValue("https://animelib.org", forHTTPHeaderField: "Origin")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let range, !range.isEmpty {
            req.setValue(range, forHTTPHeaderField: "Range")
        }
        let t = session.dataTask(with: req)
        dataTask = t
        proxy.register(t, self)
        t.resume()
    }

    func receive(response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse else {
            fail(status: 502, text: "bad response")
            completionHandler(.cancel)
            return
        }
        let code = http.statusCode
        let mime = (http.mimeType ?? "").lowercased()
        let typeOK = mime.isEmpty || mime.hasPrefix("video/") || mime.contains("octet-stream") || mime.contains("mp4")
        guard (code == 200 || code == 206), typeOK else {
            let status: Int
            switch code {
            case 403: status = 403
            case 404: status = 404
            case 416: status = 416
            default: status = 502
            }
            fail(status: status, text: "upstream \(code)")
            completionHandler(.cancel)
            return
        }
        stateLock.lock()
        if finished {
            stateLock.unlock()
            completionHandler(.cancel)
            return
        }
        headerSent = true
        stateLock.unlock()

        var fields: [String] = []
        fields.append("HTTP/1.1 \(code == 206 ? "206 Partial Content" : "200 OK")")
        fields.append("Content-Type: \(mime.hasPrefix("video/") ? mime : "video/mp4")")
        fields.append("Accept-Ranges: bytes")
        fields.append("Connection: close")
        var length = http.expectedContentLength
        if let cr = http.value(forHTTPHeaderField: "Content-Range") {
            fields.append("Content-Range: \(cr)")
            let totalPart = cr.components(separatedBy: "/").first ?? ""
            let cleaned = totalPart.replacingOccurrences(of: "bytes", with: "").trimmingCharacters(in: .whitespaces)
            let r = cleaned.split(separator: "-")
            if r.count == 2, let a = Int64(r[0]), let b = Int64(r[1]) {
                length = b - a + 1
            }
        }
        if length >= 0 {
            fields.append("Content-Length: \(length)")
        }
        let head = fields.joined(separator: "\r\n") + "\r\n\r\n"
        connection.send(content: Data(head.utf8), completion: .contentProcessed({ _ in }))
        completionHandler(.allow)
    }

    func receive(data: Data) {
        guard method != "HEAD" else { return }
        stateLock.lock()
        if finished || !headerSent {
            stateLock.unlock()
            return
        }
        let t = dataTask
        stateLock.unlock()
        // Пауза чтения из сети, пока плеер не забрал предыдущий кусок.
        t?.suspend()
        connection.send(content: data, completion: .contentProcessed({ [weak self] error in
            guard let self else { return }
            if error != nil {
                self.abort()
            } else {
                self.proxy.resume(self.dataTask)
            }
        }))
    }

    func complete(error: Error?) {
        stateLock.lock()
        if finished {
            stateLock.unlock()
            return
        }
        let sent = headerSent
        finished = true
        stateLock.unlock()
        proxy.unregister(dataTask)
        proxy.release(connection)
        if !sent {
            sendSimple(status: 502, text: "upstream failed")
            return
        }
        if method == "HEAD" {
            connection.cancel()
        } else {
            connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed({ [weak self] _ in
                self?.connection.cancel()
            }))
        }
    }

    func abort() {
        stateLock.lock()
        if finished {
            stateLock.unlock()
            return
        }
        finished = true
        let t = dataTask
        stateLock.unlock()
        t?.cancel()
        proxy.unregister(t)
        proxy.release(connection)
        connection.cancel()
        proxy.resume(t)
    }

    private func fail(status: Int, text: String) {
        stateLock.lock()
        if finished {
            stateLock.unlock()
            return
        }
        finished = true
        stateLock.unlock()
        proxy.unregister(dataTask)
        proxy.release(connection)
        sendSimple(status: status, text: text)
    }

    private func sendSimple(status: Int, text: String) {
        let body = Data(text.utf8)
        let reason: String
        switch status {
        case 403: reason = "Forbidden"
        case 404: reason = "Not Found"
        case 416: reason = "Range Not Satisfiable"
        default: reason = "Bad Gateway"
        }
        let head = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: text/plain\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8), completion: .contentProcessed({ [weak self] _ in
            self?.connection.send(content: body, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed({ [weak self] _ in
                self?.connection.cancel()
            }))
        }))
    }
}
