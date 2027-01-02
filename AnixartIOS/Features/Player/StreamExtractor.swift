import Foundation

/// Качество потока, полученное из источника.
struct PlayableQuality: Identifiable, Equatable, Hashable {
    let id: String
    let height: Int
    let url: URL

    var label: String {
        if height >= 2160 { return "4K" }
        if height >= 1440 { return "1440p" }
        return height > 0 ? "\(height)p" : id
    }
}

/// Готовый к воспроизведению набор: страница-источник, качества и заголовки для AVPlayer.
struct PreparedStream {
    let pageURL: URL
    let qualities: [PlayableQuality]
    let headers: [String: String]
}

enum StreamError: LocalizedError {
    case page
    case empty

    var errorDescription: String? {
        switch self {
        case .page: return "Источник не отвечает."
        case .empty: return "Не удалось получить ссылку на видео."
        }
    }
}

/// Достаёт прямые ссылки на видео из страниц источников Anixart.
/// Kodik: страница kodikplayer.com -> urlParams и id видео -> скрипт плеера -> /ftor -> ссылки на качества.
/// AniLibria: страница iframe.php -> Playerjs -> готовые m3u8 (480p/720p).
enum StreamExtractor {
    /// Kodik пока полностью выключен: код остаётся, но источник не используется.
    static let kodikEnabled = false
    static let safariUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        cfg.httpCookieAcceptPolicy = .always
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 20
        return URLSession(configuration: cfg)
    }()

    static func prepare(pageURL: URL, position: Int) async throws -> PreparedStream {
        let s = pageURL.absoluteString.lowercased()
        if s.hasPrefix("http"), s.contains(".m3u8") || s.contains(".mp4") {
            return PreparedStream(
                pageURL: pageURL,
                qualities: [PlayableQuality(id: "auto", height: 0, url: pageURL)],
                headers: ["User-Agent": safariUA]
            )
        }
        if s.contains("kodik") {
            guard kodikEnabled else { throw StreamError.empty }
            return try await extractKodik(pageURL)
        }
        if let stream = try? await extractLibria(pageURL, position: position), !stream.qualities.isEmpty {
            return stream
        }
        throw StreamError.empty
    }

    // MARK: - Kodik

    private static func extractKodik(_ pageURL: URL) async throws -> PreparedStream {
        var pageReq = URLRequest(url: pageURL)
        pageReq.setValue(safariUA, forHTTPHeaderField: "User-Agent")
        pageReq.setValue("https://anixmirai.com/", forHTTPHeaderField: "Referer")
        pageReq.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        pageReq.setValue("ru-RU,ru;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        pageReq.timeoutInterval = 15
        let (pdata, presp) = try await session.data(for: pageReq)
        guard let http = presp as? HTTPURLResponse, http.statusCode == 200 else { throw StreamError.page }
        let html = String(data: pdata, encoding: .utf8) ?? ""

        guard let rawParams = firstMatch("urlParams\\s*=\\s*'([\\s\\S]*?)'", html)
                ?? firstMatch("urlParams\\s*=\\s*\"([\\s\\S]*?)\"", html),
              let paramsData = rawParams.data(using: .utf8),
              let params = try? JSONSerialization.jsonObject(with: paramsData) as? [String: Any] else {
            throw StreamError.page
        }

        var video: [String: String] = [:]
        if let re = try? NSRegularExpression(pattern: "\\.(type|hash|id)\\s*=\\s*['\"]([^'\"]+)['\"]", options: []) {
            let ns = html as NSString
            for m in re.matches(in: html, options: [], range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges > 2 {
                let k = ns.substring(with: m.range(at: 1))
                if video[k] == nil { video[k] = ns.substring(with: m.range(at: 2)) }
            }
        }
        guard let type = video["type"], let hash = video["hash"], let id = video["id"] else {
            throw StreamError.page
        }

        guard let scriptPath = firstMatch("(/assets/js/app\\.player[^\"']+\\.js)", html)
                ?? firstMatch("<script[^>]+src=[\"'](/assets/js/[^\"']+\\.js)[\"']", html) else {
            throw StreamError.page
        }
        let base = (pageURL.scheme ?? "https") + "://" + (pageURL.host ?? "kodikplayer.com")
        guard let scriptURL = URL(string: base + scriptPath) else { throw StreamError.page }
        var scriptReq = URLRequest(url: scriptURL)
        scriptReq.setValue(safariUA, forHTTPHeaderField: "User-Agent")
        scriptReq.setValue(pageURL.absoluteString, forHTTPHeaderField: "Referer")
        scriptReq.timeoutInterval = 15
        let (sdata, _) = try await session.data(for: scriptReq)
        let script = String(data: sdata, encoding: .utf8) ?? ""

        guard let enc = firstMatch("url:\\s*atob\\([\"']([^\"']+)[\"']\\)", script),
              let pathData = Data(base64Encoded: enc),
              let postPath = String(data: pathData, encoding: .utf8),
              let postURL = URL(string: base + postPath) else {
            throw StreamError.page
        }

        var ref = (params["ref"] as? String) ?? ""
        ref = ref.removingPercentEncoding ?? ref
        let pairs: [(String, String)] = [
            ("hash", hash), ("id", id), ("type", type),
            ("d", (params["d"] as? String) ?? ""),
            ("d_sign", (params["d_sign"] as? String) ?? ""),
            ("pd", (params["pd"] as? String) ?? ""),
            ("pd_sign", (params["pd_sign"] as? String) ?? ""),
            ("ref", ref),
            ("ref_sign", (params["ref_sign"] as? String) ?? ""),
            ("bad_user", "true"), ("cdn_is_working", "true")
        ]
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")
        let bodyStr = pairs.map { $0.0 + "=" + ($0.1.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0.1) }.joined(separator: "&")

        var postReq = URLRequest(url: postURL)
        postReq.httpMethod = "POST"
        postReq.httpBody = bodyStr.data(using: .utf8)
        postReq.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        postReq.setValue(safariUA, forHTTPHeaderField: "User-Agent")
        postReq.setValue(pageURL.absoluteString, forHTTPHeaderField: "Referer")
        postReq.setValue(base, forHTTPHeaderField: "Origin")
        postReq.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        postReq.setValue("application/json, text/javascript, */*; q=0.01", forHTTPHeaderField: "Accept")
        postReq.setValue("ru-RU,ru;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        postReq.setValue("same-origin", forHTTPHeaderField: "Sec-Fetch-Site")
        postReq.setValue("cors", forHTTPHeaderField: "Sec-Fetch-Mode")
        postReq.setValue("empty", forHTTPHeaderField: "Sec-Fetch-Dest")
        if let cookie = cookieHeader(for: pageURL) {
            postReq.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        postReq.timeoutInterval = 15

        let (rdata, rresp) = try await session.data(for: postReq)
        guard let rhttp = rresp as? HTTPURLResponse, rhttp.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: rdata) as? [String: Any],
              let rawLinks = obj["links"] as? [String: Any] else {
            throw StreamError.page
        }

        var out: [PlayableQuality] = []
        for (q, val) in rawLinks {
            guard let variants = val as? [[String: Any]] else { continue }
            // Сначала прямой mp4: его можно скачать и смотреть офлайн.
            // HLS (mpegURL) оставляем только если mp4 у качества нет.
            var chosen: [String: Any]?
            for v in variants where ((v["type"] as? String) ?? "").contains("mp4") {
                chosen = v; break
            }
            if chosen == nil {
                for v in variants where ((v["type"] as? String) ?? "").contains("mpegURL") {
                    chosen = v; break
                }
            }
            if chosen == nil { chosen = variants.first }
            guard let v = chosen, let src = v["src"] as? String, var link = decodeCaesar(src) else { continue }
            if link.hasPrefix("//") { link = "https:" + link }
            guard let url = URL(string: link) else { continue }
            out.append(PlayableQuality(id: q, height: Int(q) ?? 0, url: url))
        }
        guard !out.isEmpty else { throw StreamError.empty }
        out.sort { $0.height > $1.height }
        return PreparedStream(
            pageURL: pageURL,
            qualities: out,
            headers: ["User-Agent": safariUA, "Referer": "https://kodikplayer.com/", "Origin": "https://kodikplayer.com"]
        )
    }

    private static func cookieHeader(for url: URL) -> String? {
        let cookies = HTTPCookieStorage.shared.cookies(for: url) ?? []
        guard !cookies.isEmpty else { return nil }
        return cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    // MARK: - AniLibria

    private static func extractLibria(_ pageURL: URL, position: Int) async throws -> PreparedStream {
        var req = URLRequest(url: pageURL)
        req.setValue(safariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 15
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { throw StreamError.page }
        let html = String(data: data, encoding: .utf8) ?? ""

        var blocks: [(id: Int, file: String)] = []
        if let re = try? NSRegularExpression(pattern: "\\{\"id\":\"s(\\d+)\"[^}]*?\"file\":\"([^\"]+)\"", options: []) {
            let ns = html as NSString
            for m in re.matches(in: html, options: [], range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges > 2 {
                let sid = Int(ns.substring(with: m.range(at: 1))) ?? 0
                blocks.append((sid, ns.substring(with: m.range(at: 2))))
            }
        }
        guard let block = blocks.first(where: { $0.id == position }) ?? blocks.first else {
            throw StreamError.empty
        }

        var out: [PlayableQuality] = []
        if let re = try? NSRegularExpression(pattern: "\\[(\\d+)p\\]([^\\[]+)", options: []) {
            let file = block.file as NSString
            for m in re.matches(in: block.file, options: [], range: NSRange(location: 0, length: file.length)) where m.numberOfRanges > 2 {
                let h = Int(file.substring(with: m.range(at: 1))) ?? 0
                var link = file.substring(with: m.range(at: 2))
                link = link.replacingOccurrences(of: "\\/", with: "/")
                link = link.trimmingCharacters(in: CharacterSet(charactersIn: ", "))
                if link.hasPrefix("//") { link = "https:" + link }
                guard let url = URL(string: link), url.scheme != nil else { continue }
                out.append(PlayableQuality(id: "\(h)", height: h, url: url))
            }
        }
        guard !out.isEmpty else { throw StreamError.empty }
        out.sort { $0.height > $1.height }
        return PreparedStream(pageURL: pageURL, qualities: out, headers: ["User-Agent": safariUA])
    }

    // MARK: - Helpers

    private static func firstMatch(_ pattern: String, _ text: String, _ group: Int = 1) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)), m.numberOfRanges > group else { return nil }
        return ns.substring(with: m.range(at: group))
    }

    /// Ссылки Kodik приходят base64 со сдвигом букв (шифр Цезаря), сдвиг подбирается перебором.
    private static func decodeCaesar(_ src: String) -> String? {
        if src.contains(":hls:manifest.m3u8") || src.hasPrefix("http") || src.hasPrefix("//") { return src }
        let alph = Array("abcdefghijklmnopqrstuvwxyz")
        for sh in 0..<26 {
            var t = ""
            for ch in src {
                let low = Character(ch.lowercased())
                if let idx = alph.firstIndex(of: low) {
                    let c = alph[(idx + sh) % 26]
                    t.append(ch.isUppercase ? Character(c.uppercased()) : c)
                } else {
                    t.append(ch)
                }
            }
            t = t.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            while t.count % 4 != 0 { t += "=" }
            if let data = Data(base64Encoded: t), let dec = String(data: data, encoding: .utf8), dec.hasPrefix("http") || dec.hasPrefix("//") {
                return dec
            }
        }
        return nil
    }
}
