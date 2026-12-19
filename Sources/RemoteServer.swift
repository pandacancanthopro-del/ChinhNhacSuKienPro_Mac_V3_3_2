import Foundation
import Network
import Darwin

// This service is opt-in, bound to one private IPv4 address, and never forwards ports.
// Plain HTTP is for a trusted local network only.
struct RemoteCredentials: Codable {
    let pin: String
    let token: String
    static func fresh() -> RemoteCredentials {
        var rng = SystemRandomNumberGenerator()
        let pin = String(Int.random(in: 100000...999999, using: &rng))
        let bytes = (0..<24).map { _ in UInt8.random(in: 0...255, using: &rng) }
        return RemoteCredentials(pin: pin, token: bytes.map { String(format: "%02X", $0) }.joined())
    }
    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("YouTubeMultiScreenPro", isDirectory: true)
            .appendingPathComponent("Remote", isDirectory: true)
    }
    static func load() throws -> RemoteCredentials {
        let url = directory.appendingPathComponent("pairing.json")
        if FileManager.default.fileExists(atPath: url.path) {
            let data = try Data(contentsOf: url)
            let saved = try JSONDecoder().decode(RemoteCredentials.self, from: data)
            guard saved.pin.range(of: "^[0-9]{6}$", options: .regularExpression) != nil,
                  saved.token.range(of: "^[A-F0-9]{48}$", options: .regularExpression) != nil else {
                throw NSError(domain: "Remote", code: 1, userInfo: [NSLocalizedDescriptionKey: "Dữ liệu PIN/QR không hợp lệ. Hãy chọn đặt lại ghép đôi."])
            }
            return saved
        }
        let new = fresh()
        try new.save()
        return new
    }
    func save() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: Self.directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Self.directory.path)
        let url = Self.directory.appendingPathComponent("pairing.json")
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
    func matches(_ other: String) -> Bool {
        let a = Array(token.utf8), b = Array(other.utf8)
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for i in a.indices { diff |= a[i] ^ b[i] }
        return diff == 0
    }
}

struct RemoteAddress {
    let name: String
    let ip: String
    static func isPrivate(_ octets: [UInt8], allowLoopback: Bool = false) -> Bool {
        guard octets.count == 4 else { return false }
        return octets[0] == 10 || (octets[0] == 172 && (16...31).contains(Int(octets[1]))) ||
            (octets[0] == 192 && octets[1] == 168) || (octets[0] == 169 && octets[1] == 254) ||
            (allowLoopback && octets[0] == 127)
    }
    static func interfaces() -> [RemoteAddress] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(first) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        var result: [RemoteAddress] = []
        while let entry = cursor {
            let item = entry.pointee
            cursor = item.ifa_next
            guard (item.ifa_flags & UInt32(IFF_UP)) != 0,
                  let address = item.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: item.ifa_name)
            // en*: Wi-Fi or Ethernet. Do not pick VPN or virtual bridges automatically.
            guard name.hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let code = getnameinfo(address, socklen_t(address.pointee.sa_len), &host,
                                   socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            guard code == 0 else { continue }
            let ip = String(cString: host)
            let octets = ip.split(separator: ".").compactMap { UInt8(String($0)) }
            guard isPrivate(octets), !result.contains(where: { $0.ip == ip }) else { continue }
            result.append(RemoteAddress(name: name, ip: ip))
        }
        return result.sorted { $0.name < $1.name }
    }
}

struct RemoteHTTPRequest {
    let method: String
    let target: String
    let headers: [String: String]
    let body: Data
}
enum RemoteParse {
    case incomplete
    case invalid(Int)
    case request(RemoteHTTPRequest)

    static func parse(_ data: Data) -> RemoteParse {
        let headerLimit = 16_384, bodyLimit = 8_192
        let delimiter = Data([13, 10, 13, 10])
        guard let boundary = data.range(of: delimiter) else {
            return data.count >= headerLimit ? .invalid(431) : .incomplete
        }
        guard boundary.lowerBound < headerLimit,
              let text = String(data: data.prefix(boundary.lowerBound), encoding: .ascii) else { return .invalid(431) }
        let lines = text.components(separatedBy: "\r\n")
        guard let first = lines.first else { return .invalid(400) }
        let words = first.split(separator: " ")
        guard words.count == 3, words[2] == "HTTP/1.1" || words[2] == "HTTP/1.0",
              words[1].hasPrefix("/") else { return .invalid(400) }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { return .invalid(400) }
            let key = line[..<colon].lowercased()
            guard !key.isEmpty, headers[key] == nil else { return .invalid(400) }
            headers[key] = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        }
        guard headers["transfer-encoding"] == nil else { return .invalid(400) }
        var size = 0
        if let value = headers["content-length"] {
            guard let n = Int(value), n >= 0 else { return .invalid(400) }
            size = n
        }
        guard size <= bodyLimit else { return .invalid(413) }
        guard words[0] != "POST" || size > 0 else { return .invalid(400) }
        let end = boundary.upperBound + size
        if data.count < end { return .incomplete }
        // One request per socket. Reject pipelining / trailing bytes.
        guard data.count == end else { return .invalid(400) }
        return .request(RemoteHTTPRequest(method: String(words[0]), target: String(words[1]),
                                          headers: headers, body: data.subdata(in: boundary.upperBound..<end)))
    }
}

final class RemoteServer {
    typealias Handler = (String, String, String) -> [String: Any]
    let address: String
    let port: UInt16 = 8765
    var baseURL: String { "http://\(address):\(port)" }
    private let listener: NWListener
    private let io = DispatchQueue(label: "vn.vitinhtrinhnuisap.remote", qos: .utility)
    private let handler: Handler
    private let html: Data
    private let icon: Data?
    private var credentials: RemoteCredentials
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var failedAttempts: [Date] = []
    private var stopped = false

    init(address: String, credentials: RemoteCredentials, handler: @escaping Handler) throws {
        self.address = address; self.credentials = credentials; self.handler = handler
        guard let host = IPv4Address(address), RemoteAddress.isPrivate(Array(host.rawValue)) else {
            throw NSError(domain: "Remote", code: 2, userInfo: [NSLocalizedDescriptionKey: "Chỉ cho phép IP Wi-Fi/Ethernet nội bộ."])
        }
        guard let resource = Bundle.main.url(forResource: "Remote", withExtension: "html") else {
            throw NSError(domain: "Remote", code: 3, userInfo: [NSLocalizedDescriptionKey: "Thiếu tài nguyên Remote.html trong ứng dụng."])
        }
        html = try Data(contentsOf: resource)
        icon = Bundle.main.url(forResource: "apple-touch-icon", withExtension: "png").flatMap { try? Data(contentsOf: $0) }
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(host), port: NWEndpoint.Port(rawValue: 8765)!)
        params.allowLocalEndpointReuse = true
        listener = try NWListener(using: params)
    }
    func start(onState: @escaping (String, Bool, Bool) -> Void) {
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready: DispatchQueue.main.async { onState("Remote đang mở — cùng Wi-Fi", true, false) }
            case .failed(let error): DispatchQueue.main.async { onState("Không mở được Remote: \(error.localizedDescription)", false, true) }
            case .waiting(let error): DispatchQueue.main.async { onState("Remote đang chờ mạng: \(error.localizedDescription)", false, false) }
            case .cancelled: DispatchQueue.main.async { onState("Remote đã tắt", false, true) }
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] conn in self?.accept(conn) }
        listener.start(queue: io)
    }
    func stop() {
        io.async { [self] in
            self.stopped = true
            self.listener.cancel()
            for connection in self.connections.values { connection.cancel() }
            self.connections.removeAll()
        }
    }
    func replaceCredentials(_ value: RemoteCredentials) {
        io.async { [weak self] in
            self?.credentials = value
            self?.failedAttempts.removeAll()
        }
    }
    private func isPrivatePeer(_ host: NWEndpoint.Host) -> Bool {
        switch host {
        case .ipv4(let ipv4): return RemoteAddress.isPrivate(Array(ipv4.rawValue))
        case .ipv6(let ipv6):
            // A listener on an IPv4 endpoint may report an IPv4-mapped IPv6 address.
            let bytes=Array(ipv6.rawValue)
            return bytes.count==16 && bytes.prefix(10).allSatisfy { $0==0 } && bytes[10]==255 && bytes[11]==255 &&
                RemoteAddress.isPrivate(Array(bytes.suffix(4)))
        default: return false
        }
    }
    private func accept(_ conn: NWConnection) {
        guard !stopped, connections.count < 24,
              case .hostPort(let host, _) = conn.endpoint,
              isPrivatePeer(host) else { conn.cancel(); return }
        let key = ObjectIdentifier(conn)
        connections[key] = conn
        conn.stateUpdateHandler = { [weak self, weak conn] state in
            guard let conn = conn else { return }
            switch state {
            case .failed(_), .cancelled: self?.finish(conn)
            default: break
            }
        }
        conn.start(queue: io)
        io.asyncAfter(deadline: .now() + 12) { [weak self, weak conn] in
            if let conn = conn { self?.finish(conn) }
        }
        read(conn, buffered: Data())
    }
    private func finish(_ conn: NWConnection) {
        guard connections.removeValue(forKey: ObjectIdentifier(conn)) != nil else { return }
        conn.stateUpdateHandler = nil
        conn.cancel()
    }
    private func read(_ conn: NWConnection, buffered: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self, weak conn] chunk, _, ended, error in
            guard let self = self, let conn = conn, self.connections[ObjectIdentifier(conn)] != nil else { return }
            if error != nil { self.finish(conn); return }
            var data = buffered
            if let chunk = chunk { data.append(chunk) }
            switch RemoteParse.parse(data) {
            case .incomplete:
                if ended || data.count > 24_576 { self.replyError(conn, 400, "Yêu cầu không đầy đủ") }
                else { self.read(conn, buffered: data) }
            case .invalid(let status):
                self.replyError(conn, status, "Yêu cầu HTTP không hợp lệ")
            case .request(let req):
                self.handle(conn, req)
            }
        }
    }
    private func handle(_ conn: NWConnection, _ req: RemoteHTTPRequest) {
        let authority = "\(address):\(port)"
        // Host/Origin checks prevent a random web origin from treating this as its own LAN API.
        guard req.headers["host"] == authority,
              req.headers["origin"].map({ $0 == baseURL }) ?? true else {
            replyError(conn, 403, "Địa chỉ Remote không hợp lệ"); return
        }
        let path = req.target.components(separatedBy: "?")[0]
        if req.method == "GET" {
            if path == "/" || path == "/index.html" { reply(conn, 200, "text/html; charset=utf-8", html); return }
            if path == "/apple-touch-icon.png", let icon = icon { reply(conn, 200, "image/png", icon); return }
            replyError(conn, 404, "Không tìm thấy"); return
        }
        guard req.method == "POST", path == "/api",
              req.headers["content-type"]?.lowercased().hasPrefix("application/json") == true,
              let obj = (try? JSONSerialization.jsonObject(with: req.body)) as? [String: Any],
              let command = obj["command"] as? String, command.count <= 40 else {
            replyError(conn, 400, "Lệnh không hợp lệ"); return
        }
        let pin = obj["pin"] as? String ?? ""
        let token = obj["token"] as? String ?? ""
        if command == "pairDevice" {
            failedAttempts.removeAll { Date().timeIntervalSince($0) >= 60 }
            guard failedAttempts.count < 8 else { replyError(conn, 429, "Thử PIN quá nhiều lần. Chờ 60 giây."); return }
            guard pin == credentials.pin else {
                failedAttempts.append(Date()); replyError(conn, 403, "PIN không đúng"); return
            }
            failedAttempts.removeAll()
            replyJSON(conn, 200, ["token": credentials.token])
            return
        }
        guard credentials.matches(token) else { replyError(conn, 403, "Cần ghép đôi lại"); return }
        let value = obj["value"] as? String ?? ""
        let expected = obj["expected"] as? String ?? ""
        guard value.count <= 2048, expected.count <= 2048 else { replyError(conn, 400, "Dữ liệu quá dài"); return }
        // Only UI thread can access the player and queue. No network calls touch AppKit directly.
        DispatchQueue.main.async { [weak self, weak conn] in
            guard let self = self, let conn = conn else { return }
            let result = self.handler(command, value, expected)
            self.io.async { [weak self, weak conn] in
                guard let self = self, let conn = conn else { return }
                self.replyJSON(conn, result["error"] == nil ? 200 : 400, result)
            }
        }
    }
    private func replyError(_ conn: NWConnection, _ code: Int, _ message: String) {
        replyJSON(conn, code, ["error": message])
    }
    private func replyJSON(_ conn: NWConnection, _ code: Int, _ obj: [String: Any]) {
        guard let bytes = try? JSONSerialization.data(withJSONObject: obj) else {
            reply(conn, 500, "application/json", Data("{\"error\":\"Internal error\"}".utf8)); return
        }
        reply(conn, code, "application/json; charset=utf-8", bytes)
    }
    private func reply(_ conn: NWConnection, _ code: Int, _ type: String, _ bytes: Data) {
        guard connections[ObjectIdentifier(conn)] != nil else { return }
        let reasons = [200:"OK",400:"Bad Request",403:"Forbidden",404:"Not Found",413:"Payload Too Large",429:"Too Many Requests",431:"Request Header Fields Too Large",500:"Internal Server Error"]
        let headers = [
            "HTTP/1.1 \(code) \(reasons[code] ?? "Error")",
            "Content-Type: \(type)", "Content-Length: \(bytes.count)",
            "Cache-Control: no-store", "X-Content-Type-Options: nosniff", "Referrer-Policy: no-referrer",
            "X-Frame-Options: DENY",
            "Content-Security-Policy: default-src 'self'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src 'self' https://i.ytimg.com; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'",
            "Connection: close", "", ""
        ].joined(separator: "\r\n")
        var packet = Data(headers.utf8); packet.append(bytes)
        conn.send(content: packet, completion: .contentProcessed { [weak self, weak conn] _ in
            if let conn = conn { self?.finish(conn) }
        })
    }
}

// Headless checks run before AppKit initialization, never launch the licensed application.
enum RemoteSelfTest {
    static func run() -> Bool {
        let creds = RemoteCredentials.fresh()
        guard creds.pin.count == 6, creds.token.count == 48, creds.matches(creds.token), !creds.matches("bad") else { return false }
        guard RemoteAddress.isPrivate([192,168,1,20]), !RemoteAddress.isPrivate([8,8,8,8]), !RemoteAddress.isPrivate([127,0,0,1]) else { return false }
        let body = Data("{\"command\":\"searchMac\",\"value\":\"nhạc Việt\"}".utf8)
        let header = "POST /api HTTP/1.1\r\nHost: 192.168.1.20:8765\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\n\r\n"
        var packet = Data(header.utf8)
        if case .incomplete = RemoteParse.parse(packet) {} else { return false }
        packet.append(body)
        guard case .request(let request) = RemoteParse.parse(packet), request.body == body, request.method == "POST" else { return false }
        let oversized = Data("POST /api HTTP/1.1\r\nHost: x\r\nContent-Length: 99999\r\n\r\n".utf8)
        if case .invalid(413) = RemoteParse.parse(oversized) {} else { return false }
        let malformed = Data("POST /api HTTP/1.1\r\nContent-Length: 1\r\nContent-Length: 2\r\n\r\nx".utf8)
        if case .invalid(400) = RemoteParse.parse(malformed) {} else { return false }
        return true
    }
}
