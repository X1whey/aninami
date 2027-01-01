import Foundation
import Network

/// Маленький локальный HTTP-прокси для видео Animelib.
/// AVPlayer просит http://127.0.0.1:<port>/media/<base64url>,
/// а прокси скачивает настоящий mp4 с Referer animelib.org и отдаёт поток с поддержкой Range.
final class LocalMediaProxy: NSObject {
    static let shared = LocalMediaProxy()

    private let queue = DispatchQueue(label: "aninami.local.proxy")
    private var listener: NWListener?
    private var port: UInt16?
    private var waiters: [CheckedContinuation<UInt16?, Never>] = []
    private var tasks: [ObjectIdentifier: ProxyTask] = [:]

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
        let key = ObjectIdentifier(connection)
        let task = ProxyTask(connection: connection, target: target, range: range, isHead: method == "HEAD") { [weak self] in
            guard let self else { return }
            self.queue.async { self.tasks.removeValue(forKey: key) }
        }
        queue.async { self.tasks[key] = task }
        task.start()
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
}

private final class ProxyTask: NSObject, URLSessionDataDelegate {
    private let connection: NWConnection
    private let target: URL
    private let range: String?
    private let isHead: Bool
    private let onFinish: () -> Void
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var headerSent = false
    private var finished = false

    init(connection: NWConnection, target: URL, range: String?, isHead: Bool, onFinish: @escaping () -> Void) {
        self.connection = connection
        self.target = target
        self.range = range
        self.isHead = isHead
        self.onFinish = onFinish
        super.init()
    }

    func start() {
        var req = URLRequest(url: target)
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        req.setValue("https://animelib.org/", forHTTPHeaderField: "Referer")
        req.setValue("https://animelib.org", forHTTPHeaderField: "Origin")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                     forHTTPHeaderField: "User-Agent")
        if let range, !range.isEmpty {
            req.setValue(range, forHTTPHeaderField: "Range")
        }
        if isHead { req.httpMethod = "HEAD" }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 600
        let s = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        session = s
        let t = s.dataTask(with: req)
        task = t
        t.resume()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 || http.statusCode == 206 else {
            completionHandler(.cancel)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 502
            let text = "upstream \(code)"
            let head = "HTTP/1.1 \(code == 403 ? "403 Forbidden" : "502 Bad Gateway")\r\nContent-Length: \(text.utf8.count)\r\nConnection: close\r\n\r\n"
            connection.send(content: Data(head.utf8), completion: .contentProcessed({ _ in
                self.connection.send(content: Data(text.utf8), contentContext: .finalMessage, isComplete: true, completion: .contentProcessed({ _ in
                    self.connection.cancel()
                    self.onFinish()
                }))
            }))
            finished = true
            return
        }
        headerSent = true
        let status = http.statusCode == 206 ? "206 Partial Content" : "200 OK"
        var fields: [String] = []
        fields.append("HTTP/1.1 \(status)")
        let mime = http.mimeType.map { $0.hasPrefix("video/") ? $0 : "video/mp4" } ?? "video/mp4"
        fields.append("Content-Type: \(mime)")
        fields.append("Accept-Ranges: bytes")
        fields.append("Connection: close")
        var length = http.expectedContentLength
        if let cr = http.value(forHTTPHeaderField: "Content-Range") {
            fields.append("Content-Range: \(cr)")
            let parts = cr.split(separator: "/")
            let rangePart = parts.first ?? ""
            let r = rangePart.split(separator: "-")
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

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard headerSent, !isHead else { return }
        connection.send(content: data, completion: .contentProcessed({ _ in }))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        finish()
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        session?.finishTasksAndInvalidate()
        session = nil
        if headerSent && !isHead {
            connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed({ [weak self] _ in
                self?.connection.cancel()
                self?.onFinish()
            }))
        } else {
            connection.cancel()
            onFinish()
        }
    }
}
