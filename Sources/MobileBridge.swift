import Foundation
import Network

/// Разобранный HTTP-запрос телефона.
struct MobileRequest {
    let method: String
    let path: String
    let query: [String:String]
    let headers: [String:String]
    let body: Data

    init(method: String, path: String, query: [String:String] = [:], headers: [String:String] = [:], body: Data = Data()) {
        self.method = method; self.path = path; self.query = query; self.headers = headers; self.body = body
    }
    init?(head: String, body: Data) {
        var lines = head.components(separatedBy:"\r\n")
        let start = lines.removeFirst().split(separator:" ")
        guard start.count >= 2 else { return nil }
        method = String(start[0]).uppercased()
        let target = String(start[1])
        var values: [String:String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of:":") else { continue }
            values[String(line[line.startIndex..<colon]).lowercased()] = String(line[line.index(after:colon)...]).trim
        }
        headers = values
        self.body = body
        guard let mark = target.firstIndex(of:"?") else {
            path = Self.decode(target)
            query = [:]
            return
        }
        path = Self.decode(String(target[target.startIndex..<mark]))
        query = Dictionary(String(target[target.index(after:mark)...]).split(separator:"&").compactMap { pair in
            let parts = pair.split(separator:"=",maxSplits:1)
            guard let name = parts.first else { return nil }
            return (Self.decode(String(name)),Self.decode(parts.count > 1 ? String(parts[1]) : ""))
        },uniquingKeysWith:{ first,_ in first })
    }
    private static func decode(_ value: String) -> String {
        value.replacingOccurrences(of:"+",with:" ").removingPercentEncoding ?? value
    }
    /// Код доступа приходит заголовком, а при первом открытии ссылки — параметром адреса.
    var credential: String? {
        if let header = headers["authorization"], header.lowercased().hasPrefix("bearer ") {
            return String(header.dropFirst(7)).trim
        }
        return query["token"]
    }
    var json: [String:Any] { (try? JSONSerialization.jsonObject(with:body)) as? [String:Any] ?? [:] }
}

struct MobileResponse {
    var status = 200
    var type = "application/json; charset=utf-8"
    var body = Data()
    /// Статические файлы приложения можно держать в кэше телефона, данные доски — нельзя.
    var cacheable = false

    static func json(_ value: Any, status: Int = 200) -> Self {
        let options: JSONSerialization.WritingOptions = [.withoutEscapingSlashes]
        let data = (try? JSONSerialization.data(withJSONObject:value,options:options)) ?? Data("{}".utf8)
        return Self(status:status,body:data)
    }
    static func fault(_ status: Int, _ message: String) -> Self { .json(["error":message],status:status) }
    static func file(_ data: Data, type: String) -> Self { Self(type:type,body:data,cacheable:true) }

    private static let reasons = [200:"OK",201:"Created",202:"Accepted",400:"Bad Request",401:"Unauthorized",403:"Forbidden",
                                  404:"Not Found",405:"Method Not Allowed",409:"Conflict",413:"Payload Too Large",500:"Internal Server Error"]
    var bytes: Data {
        var head = "HTTP/1.1 \(status) \(Self.reasons[status] ?? "OK")\r\n"
        head += "Content-Type: \(type)\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Cache-Control: \(cacheable ? "max-age=600" : "no-store")\r\n"
        head += "Connection: close\r\n\r\n"
        return Data(head.utf8) + body
    }
}

/// Файлы мобильного приложения: из бандла, а при запуске из исходников — из папки проекта.
struct MobileAssets {
    let mobile: URL
    let portraits: URL

    static let standard: MobileAssets = {
        let sources = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources")
        func folder(_ name: String, probe: String) -> URL {
            guard let bundled = Bundle.main.resourceURL?.appendingPathComponent(name),
                  FileManager.default.fileExists(atPath:bundled.appendingPathComponent(probe).path) else {
                return sources.appendingPathComponent(name)
            }
            return bundled
        }
        return MobileAssets(mobile:folder("Mobile",probe:"index.html"),portraits:folder("Portraits",probe:"support.jpg"))
    }()

    func read(_ name: String, from folder: URL) -> Data? {
        guard !name.isEmpty, !name.contains("/"), !name.hasPrefix(".") else { return nil }
        return try? Data(contentsOf:folder.appendingPathComponent(name))
    }
}

/// Код доступа телефона. Хранится рядом с рабочим пространством и доступен только владельцу.
enum MobilePairing {
    static func token(in directory: URL) -> String {
        let file = directory.appendingPathComponent("mobile-token")
        if let saved = try? String(contentsOf:file,encoding:.utf8), saved.trim.count >= 24 { return saved.trim }
        let token = (0..<16).map { _ in String(format:"%02x",UInt8.random(in:0...255)) }.joined()
        try? Data(token.utf8).writeAtomically(to:file)
        try? FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:file.path)
        return token
    }
    static func reset(in directory: URL) -> String {
        try? FileManager.default.removeItem(at:directory.appendingPathComponent("mobile-token"))
        return token(in:directory)
    }
    /// Сравнение без досрочного выхода: по времени ответа нельзя подбирать код.
    static func matches(_ offered: String, _ expected: String) -> Bool {
        let left = Array(offered.utf8), right = Array(expected.utf8)
        guard left.count == right.count, !right.isEmpty else { return false }
        var difference: UInt8 = 0
        for i in right.indices { difference |= left[i] ^ right[i] }
        return difference == 0
    }
}

/// Приём HTTP-соединений телефона. Ответ готовится на главной очереди, где живут доска и запуски.
final class MobileServer {
    typealias Handler = (MobileRequest, @escaping (MobileResponse) -> Void) -> Void
    private let listener: NWListener
    private let queue = DispatchQueue(label:"app.aicommandcenter.desktop.mobile")
    private let handler: Handler
    private let onState: (NWListener.State) -> Void
    private let responseTimeout: TimeInterval

    /// Без адреса мост слушает все интерфейсы Mac; с адресом — только его (используется в проверках).
    init(port: UInt16, host: String? = nil, responseTimeout: TimeInterval = 20,
         handler: @escaping Handler, onState: @escaping (NWListener.State) -> Void) throws {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        let chosen = port == 0 ? NWEndpoint.Port.any : NWEndpoint.Port(rawValue:port)
        guard let chosen else { throw BuroError(L("Порт %d недоступен.",port)) }
        if let host {
            parameters.requiredLocalEndpoint = .hostPort(host:NWEndpoint.Host(host),port:chosen)
            listener = try NWListener(using:parameters)
        } else {
            listener = try NWListener(using:parameters,on:chosen)
        }
        self.handler = handler
        self.onState = onState
        self.responseTimeout = responseTimeout
    }
    var port: UInt16? { listener.port?.rawValue }
    func start() {
        listener.stateUpdateHandler = { [onState] state in DispatchQueue.main.async { onState(state) } }
        listener.newConnectionHandler = { [handler, queue, responseTimeout] connection in
            MobileExchange(connection:connection,queue:queue,responseTimeout:responseTimeout,handler:handler).start()
        }
        listener.start(queue:queue)
    }
    func cancel() {
        listener.stateUpdateHandler = nil
        listener.newConnectionHandler = nil
        listener.cancel()
    }
}

/// Одно соединение: читает запрос целиком, отдаёт ответ и закрывается.
private final class MobileExchange {
    private let connection: NWConnection
    private let queue: DispatchQueue
    private let responseTimeout: TimeInterval
    private let handler: MobileServer.Handler
    private var buffer = Data()
    private var received = false
    /// Соединение живёт само: ссылка снимается после ответа, обрыва или простоя.
    private var retained: MobileExchange?
    private static let limit = 2 << 20

    init(connection: NWConnection, queue: DispatchQueue, responseTimeout: TimeInterval, handler: @escaping MobileServer.Handler) {
        self.connection = connection; self.queue = queue; self.responseTimeout = responseTimeout; self.handler = handler
    }
    func start() {
        retained = self
        connection.start(queue:queue)
        queue.asyncAfter(deadline:.now()+20) { [weak self] in
            if self?.received == false { self?.close() }
        }
        receive()
    }
    private func close() {
        connection.cancel()
        retained = nil
    }
    private func receive() {
        connection.receive(minimumIncompleteLength:1,maximumLength:32768) { [weak self] data,_,complete,error in
            guard let self else { return }
            if let data { buffer.append(data) }
            if buffer.count > Self.limit { finish(.fault(413,"Запрос слишком большой.")); return }
            if error != nil { close(); return }
            guard let separator = buffer.range(of:Data("\r\n\r\n".utf8)) else {
                if complete { close() } else { receive() }
                return
            }
            let head = String(decoding:buffer[buffer.startIndex..<separator.lowerBound],as:UTF8.self)
            let rest = buffer[separator.upperBound...]
            let length = head.components(separatedBy:"\r\n").first { $0.lowercased().hasPrefix("content-length:") }
            let expected = Int(length?.split(separator:":").last.map { String($0).trim } ?? "") ?? 0
            guard (0...Self.limit).contains(expected) else { finish(.fault(413,"Запрос слишком большой.")); return }
            if rest.count < expected {
                if complete { close() } else { receive() }
                return
            }
            guard let request = MobileRequest(head:head,body:Data(rest.prefix(expected))) else {
                finish(.fault(400,"Запрос не разобран."))
                return
            }
            received = true
            queue.asyncAfter(deadline:.now()+responseTimeout) { [weak self] in self?.close() }
            handler(request) { [weak self] response in self?.finish(response) }
        }
    }
    private func finish(_ response: MobileResponse) {
        connection.send(content:response.bytes,completion:.contentProcessed { [weak self] _ in
            guard let self else { return }
            queue.async { self.close() }
        })
    }
}

/// Адрес Mac в домашней сети: телефон открывает приложение по нему.
enum MobileNetwork {
    static func localAddress() -> String? {
        var start: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&start) == 0, let first = start else { return nil }
        defer { freeifaddrs(start) }
        var fallback: String?
        for item in sequence(first:first,next:{ $0.pointee.ifa_next }) {
            let flags = Int32(item.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0,
                  let address = item.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating:0,count:Int(NI_MAXHOST))
            guard getnameinfo(address,socklen_t(address.pointee.sa_len),&host,socklen_t(host.count),nil,0,NI_NUMERICHOST) == 0 else { continue }
            let value = String(cString:host)
            let name = String(cString:item.pointee.ifa_name)
            if name == "en0" { return value }
            if fallback == nil { fallback = value }
        }
        return fallback
    }
}

/// Подключение телефона к открытому рабочему пространству Mac.
@MainActor final class MobileBridge: ObservableObject {
    static let shared = MobileBridge()
    static let defaultPort: UInt16 = 8765
    private enum Keys {
        static let enabled = "mobileBridgeEnabled"
        static let port = "mobileBridgePort"
    }
    @Published private(set) var running = false
    @Published private(set) var issue: String?
    @Published private(set) var port: UInt16
    @Published private(set) var token = ""
    private var server: MobileServer?
    private var api: MobileAPI?
    private var store: Workspace?
    private var agents: Agents?
    private var attempts = 0
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.integer(forKey:Keys.port)
        port = (1024...65535).contains(saved) ? UInt16(saved) : Self.defaultPort
    }
    var enabled: Bool { defaults.bool(forKey:Keys.enabled) }
    var address: String? {
        guard let host = MobileNetwork.localAddress() else { return nil }
        return "http://\(host):\(port)"
    }
    var pairingLink: String? { address.map { $0 + "/?token=" + token } }

    /// Доска вызывает при открытии окна: мост получает текущее рабочее пространство и включается, если владелец это разрешил.
    func attach(store: Workspace, agents: Agents) {
        let same = self.store === store && self.agents === agents
        self.store = store
        self.agents = agents
        if token.isEmpty { token = MobilePairing.token(in:store.file.deletingLastPathComponent()) }
        guard !(running && same) else { return }
        if running || enabled { start() }
    }
    func setPort(_ value: UInt16) {
        guard value != port, (1024...65535).contains(value) else { return }
        port = value
        defaults.set(Int(value),forKey:Keys.port)
        if running { restart() }
    }
    func renewToken() {
        guard let store else { return }
        token = MobilePairing.reset(in:store.file.deletingLastPathComponent())
        if running { restart() }
    }
    func start() {
        guard let store, let agents else { issue = L("Рабочее пространство ещё не открыто."); return }
        stopServer()
        let api = MobileAPI(store:store,agents:agents,token:token)
        self.api = api
        do {
            let server = try MobileServer(port:port) { request, reply in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { reply(api.respond(to:request)) }
                }
            } onState: { [weak self] state in
                MainActor.assumeIsolated {
                    guard let bridge = self else { return }
                    switch state {
                    case .ready:
                        bridge.running = true
                        bridge.issue = nil
                        bridge.attempts = 0
                    case .failed(let error):
                        bridge.running = false
                        bridge.stopServer()
                        // Прежний слушатель освобождает порт не мгновенно, поэтому смена порта и кода повторяет попытку.
                        if case .posix(.EADDRINUSE) = error, bridge.attempts < 5 {
                            bridge.attempts += 1
                            bridge.issue = L("Порт %d освобождается…",bridge.port)
                            DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { MainActor.assumeIsolated { bridge.start() } }
                        } else {
                            bridge.issue = L("Порт %d занят или закрыт. ",bridge.port) + error.localizedDescription
                        }
                    case .cancelled:
                        bridge.running = false
                    default: break
                    }
                }
            }
            server.start()
            self.server = server
            defaults.set(true,forKey:Keys.enabled)
        } catch {
            issue = error.localizedDescription
        }
    }
    func stop() {
        defaults.set(false,forKey:Keys.enabled)
        stopServer()
    }
    private func restart() {
        let wasRunning = running
        stopServer()
        if wasRunning || enabled { start() }
    }
    private func stopServer() {
        server?.cancel()
        server = nil
        api = nil
        running = false
    }
}
