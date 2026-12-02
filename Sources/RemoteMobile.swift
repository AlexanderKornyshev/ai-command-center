import CryptoKit
import Foundation
import Security

struct RelayRegistration: Codable, Equatable {
    let id: UUID
    let token: String
}

struct RelayDevice: Codable, Identifiable {
    let id: UUID
    let name: String
    let approved: Bool

    private var separator: Range<String.Index>? { name.range(of:" · ",options:.backwards) }
    var displayName: String { separator.map { String(name[..<$0.lowerBound]) } ?? name }
    var publicKey: Data? {
        guard let separator, let data = Data(relayBase64:String(name[separator.upperBound...])),
              (try? P256.KeyAgreement.PublicKey(compressedRepresentation:data)) != nil else { return nil }
        return data
    }
    var fingerprint: String? { publicKey?.relayFingerprint }
}

struct RelayPairCode: Decodable {
    let code: String
    let expiresAt: Double
}

private struct RelayHost: Codable {
    let registration: RelayRegistration
    let privateKey: Data
    var devices: [UUID:Data] = [:]
}

private struct RelayFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

private final class RelayRedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor final class RemoteMobile: ObservableObject {
    static let shared = RemoteMobile()
    static let maxPayload = 2 * 1024 * 1024

    @Published private(set) var registered = false
    @Published private(set) var online = false
    @Published private(set) var enabled = false
    @Published private(set) var busy = false
    @Published private(set) var issue: String?
    @Published private(set) var devices: [RelayDevice] = []
    @Published private(set) var invitation: RelayPairCode?

    private struct Peer {
        let keys: RelayKeys
        let session = UUID()
        var index = 0
    }
    private struct DeviceList: Decodable { let devices: [RelayDevice] }
    private struct RelayEvent: Decodable { let type: String; let id: UUID?; let online: Bool? }
    private struct Ack: Decodable { let approved: Bool?; let revoked: Bool? }

    private var api: MobileAPI?
    private var host: RelayHost?
    private var peers: [UUID:Peer] = [:]
    private var connection: Task<Void,Never>?
    private var socket: URLSessionWebSocketTask?
    private let client: URLSession
    private let sockets: URLSession
    @Published private(set) var base: URL?
    private let defaults: UserDefaults
    private let storage: String
    private var loaded = false
    private var enabledKey: String { storage + "-enabled" }

    init(base: URL? = nil, defaults: UserDefaults = .standard, storage: String = "buro-relay-host-v1") {
        self.base = base ?? defaults.string(forKey:storage + "-endpoint").flatMap(Self.endpoint)
        self.defaults = defaults
        self.storage = storage
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 15
        client = URLSession(configuration:config,delegate:RelayRedirectPolicy(),delegateQueue:nil)
        config.timeoutIntervalForRequest = 45
        config.timeoutIntervalForResource = 60 * 60 * 24 * 7
        sockets = URLSession(configuration:config,delegate:RelayRedirectPolicy(),delegateQueue:nil)
    }

    nonisolated static func endpoint(_ input: String) -> URL? {
        guard var url = URLComponents(string:input.trim), url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil, ["","/"].contains(url.path) else { return nil }
        url.scheme = "https"
        url.path = ""
        return url.url
    }

    func configure(_ address: String) {
        guard !busy, !registered, let url = Self.endpoint(address) else { return }
        base = url
        loaded = false
        defaults.set(url.absoluteString,forKey:storage + "-endpoint")
        load()
        if enabled { connect() }
    }

    var pairingLink: String? {
        guard let base, let invitation, invitation.expiresAt > Date().timeIntervalSince1970 * 1000,
              let host, let key = try? P256.KeyAgreement.PrivateKey(rawRepresentation:host.privateKey) else { return nil }
        var link = URLComponents()
        link.scheme = "buropair"
        link.host = "connect"
        link.queryItems = [
            .init(name:"relay",value:base.absoluteString),
            .init(name:"code",value:invitation.code),
            .init(name:"host",value:host.registration.id.uuidString.lowercased()),
            .init(name:"key",value:key.publicKey.x963Representation.relayBase64)
        ]
        return link.string
    }

    func attach(store: Workspace, agents: Agents) {
        api = MobileAPI(store:store,agents:agents,token:"")
        load()
        if enabled { connect() }
    }

    func trusted(_ device: RelayDevice) -> Bool { host?.devices[device.id] != nil }

    func setEnabled(_ value: Bool) {
        guard registered else { return }
        defaults.set(value,forKey:enabledKey)
        enabled = value
        issue = nil
        if value { connect() }
        else {
            connection?.cancel()
            connection = nil
            socket?.cancel(with:.goingAway,reason:nil)
            socket = nil
            peers.removeAll()
            online = false
            invitation = nil
        }
    }

    func register(_ code: String) async {
        await perform {
            load()
            guard host == nil else { return }
            let code = code.trim
            guard Data(relayBase64:code)?.count == 32 else { throw RelayFailure(message:L("Вставь одноразовый код из консоли сервера.")) }
            let registration: RelayRegistration = try await call("v1/hosts/register",method:"POST",body:["code":code])
            try save(.init(registration:registration,privateKey:P256.KeyAgreement.PrivateKey().rawRepresentation))
            setEnabled(true)
        }
    }

    func issueInvitation() async {
        await perform {
            guard let host, enabled else { return }
            invitation = try await call("v1/host/pair-code",method:"POST",token:host.registration.token)
        }
    }

    func refresh() async {
        guard let host, !busy else { return }
        do { try await list(host) }
        catch { issue = error.localizedDescription }
    }

    func approve(_ device: RelayDevice) async {
        await perform {
            guard var host, !device.approved, let key = device.publicKey else { return }
            host.devices[device.id] = key
            try save(host)
            let response: Ack = try await call("v1/host/devices/\(device.id.uuidString.lowercased())/approve",
                                              method:"POST",token:host.registration.token)
            guard response.approved == true else { throw RelayFailure(message:L("Сервер не подтвердил подключение.")) }
            invitation = nil
            try await list(host)
        }
    }

    func revoke(_ device: RelayDevice) async {
        await perform {
            guard var host else { return }
            host.devices[device.id] = nil
            try save(host)
            peers[device.id] = nil
            let _: Ack = try await call("v1/host/devices/\(device.id.uuidString.lowercased())",
                                        method:"DELETE",token:host.registration.token)
            try await list(host)
        }
    }

    private func perform(_ work: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        issue = nil
        defer { busy = false }
        do { try await work() }
        catch { issue = error.localizedDescription }
    }

    private func list(_ host: RelayHost) async throws {
        let result: DeviceList = try await call("v1/host/devices",token:host.registration.token)
        if self.host?.registration == host.registration { devices = result.devices }
    }

    private func call<T: Decodable>(_ path: String, method: String = "GET", token: String? = nil,
                                    body: [String:String]? = nil) async throws -> T {
        guard let base else { throw RelayFailure(message:"Configure an HTTPS relay first.") }
        var request = URLRequest(url:base.appendingPathComponent(path))
        request.httpMethod = method
        if let token { request.setValue("Bearer " + token,forHTTPHeaderField:"Authorization") }
        if let body {
            request.setValue("application/json",forHTTPHeaderField:"Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data,response) = try await client.data(for:request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode
            if status == 401 {
                throw RelayFailure(message:token == nil ? L("Код регистрации просрочен или уже использован.") : L("Сервер отклонил регистрацию Mac."))
            }
            throw RelayFailure(message:L("Сервер вернул ошибку %d.",status ?? 0))
        }
        return try JSONDecoder().decode(T.self,from:data)
    }

    private func connect() {
        guard connection == nil, let base, let host else { return }
        connection = Task { [weak self] in
            var delay = 1
            while let self, !Task.isCancelled {
                var url = URLComponents(url:base.appendingPathComponent("v1/connect"),resolvingAgainstBaseURL:false)!
                url.scheme = url.scheme == "https" ? "wss" : "ws"
                var request = URLRequest(url:url.url!)
                request.setValue("Bearer " + host.registration.token,forHTTPHeaderField:"Authorization")
                let socket = self.sockets.webSocketTask(with:request)
                socket.maximumMessageSize = Self.maxPayload + 16
                self.socket = socket
                socket.resume()
                let heartbeat = Task {
                    while !Task.isCancelled {
                        try? await Task.sleep(for:.seconds(20))
                        if Task.isCancelled { return }
                        socket.sendPing { error in
                            if error != nil { socket.cancel(with:.goingAway,reason:nil) }
                        }
                    }
                }
                do {
                    while !Task.isCancelled {
                        let frame = try await socket.receive()
                        switch frame {
                        case .string(let text):
                            if let event = try? JSONDecoder().decode(RelayEvent.self,from:Data(text.utf8)) {
                                if event.type == "ready" { self.online = true; delay = 1 }
                                if event.type == "device", event.online == false, let id = event.id { self.peers[id] = nil }
                            }
                        case .data(let frame):
                            if let answer = self.receive(frame) { try await socket.send(.data(answer)) }
                        @unknown default: break
                        }
                    }
                } catch {}
                heartbeat.cancel()
                socket.cancel(with:.goingAway,reason:nil)
                guard !Task.isCancelled, self.socket === socket else { break }
                self.online = false
                self.peers.removeAll()
                self.socket = nil
                try? await Task.sleep(for:.seconds(delay))
                delay = min(delay * 2,30)
            }
        }
    }

    func receive(_ frame: Data) -> Data? {
        guard frame.count > 16, frame.count <= Self.maxPayload + 16, let host, let api else { return nil }
        var rawID = UUID().uuid
        _ = withUnsafeMutableBytes(of:&rawID) { frame.copyBytes(to:$0,count:16) }
        let deviceID = UUID(uuid:rawID)
        guard let pinned = host.devices[deviceID] else { return nil }
        let cipher = Data(frame.dropFirst(16))
        do {
            let keys: RelayKeys
            if let peer = peers[deviceID] { keys = peer.keys }
            else {
                keys = try RelayKeys(host:host.registration.id,device:deviceID,
                                     privateKey:P256.KeyAgreement.PrivateKey(rawRepresentation:host.privateKey),
                                     publicKey:P256.KeyAgreement.PublicKey(compressedRepresentation:pinned))
            }
            let request = try RelayKeys.open(cipher,with:keys.request)
            let reply: RelayFrame
            if request.type == "hello" {
                let peer = Peer(keys:keys)
                peers[deviceID] = peer
                reply = RelayFrame(type:"ready",id:request.id,session:peer.session)
            } else {
                guard request.type == "request", var peer = peers[deviceID], request.session == peer.session,
                      let index = request.index, index > peer.index, let method = request.method,
                      let path = request.path, path.hasPrefix("/api/") else { return nil }
                peer.index = index
                peers[deviceID] = peer
                var result = api.respondAuthenticated(to:.init(method:method,path:path,body:request.body ?? Data()),remote:true)
                if result.body.count > 1_500_000 {
                    result = method == "POST" && result.status == 200
                        ? .json(["accepted":true]) : .fault(413,"Ответ слишком велик для передачи на телефон. Открой его на Mac.")
                }
                reply = RelayFrame(type:"response",id:request.id,session:peer.session,body:result.body,status:result.status)
            }
            return Data(frame.prefix(16)) + (try RelayKeys.seal(reply,with:keys.response))
        } catch { return nil }
    }

    private var keychainQuery: [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:storage + ":" + (base?.absoluteString ?? ""),
         kSecAttrAccount as String:"app.aicommandcenter.desktop"]
    }

    private func load() {
        guard base != nil, !loaded else { return }
        var query = keychainQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary,&found)
        if status == errSecItemNotFound { loaded = true; return }
        if status == errSecSuccess, let data = found as? Data,
           let value = try? JSONDecoder().decode(RelayHost.self,from:data) {
            loaded = true
            host = value
            registered = true
            enabled = defaults.bool(forKey:enabledKey)
        } else {
            issue = L("Не удалось прочитать регистрацию Mac из Связки ключей.")
        }
    }

    private func save(_ value: RelayHost) throws {
        let contents = [kSecValueData as String:try JSONEncoder().encode(value)]
        var status = SecItemUpdate(keychainQuery as CFDictionary,contents as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(keychainQuery.merging(contents,uniquingKeysWith:{ first,_ in first }) as CFDictionary,nil)
        }
        guard status == errSecSuccess else { throw RelayFailure(message:L("Не удалось сохранить регистрацию в Связке ключей (%d).",status)) }
        host = value
        registered = true
    }
}
