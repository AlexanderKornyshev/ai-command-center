import CryptoKit
import Foundation

extension Data {
    var relayBase64: String {
        base64EncodedString().replacingOccurrences(of:"+",with:"-")
            .replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")
    }

    init?(relayBase64 value: String) {
        guard !value.isEmpty, value.utf8.allSatisfy({
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        }) else { return nil }
        let base64 = value.replacingOccurrences(of:"-",with:"+").replacingOccurrences(of:"_",with:"/")
        self.init(base64Encoded:base64 + String(repeating:"=",count:(4 - base64.count % 4) % 4))
        guard relayBase64 == value else { return nil }
    }

    var relayFingerprint: String {
        SHA256.hash(data:self).prefix(6).map { String(format:"%02X",$0) }.joined()
    }
}

struct RelayFrame: Codable {
    let type: String
    let id: UUID
    var session: UUID?
    var index: Int?
    var method: String?
    var path: String?
    var body: Data?
    var status: Int?
}

struct RelayKeys {
    let request: SymmetricKey
    let response: SymmetricKey

    init(host: UUID, device: UUID, privateKey: P256.KeyAgreement.PrivateKey,
         publicKey: P256.KeyAgreement.PublicKey) throws {
        let secret = try privateKey.sharedSecretFromKeyAgreement(with:publicKey)
        let context = host.uuidString.lowercased() + ":" + device.uuidString.lowercased() + ":"
        func key(_ direction: String) -> SymmetricKey {
            secret.hkdfDerivedSymmetricKey(using:SHA256.self,salt:Data("buro-relay-v1".utf8),
                                            sharedInfo:Data((context + direction).utf8),outputByteCount:32)
        }
        request = key("request")
        response = key("response")
    }

    static func open(_ data: Data, with key: SymmetricKey) throws -> RelayFrame {
        let plain = try AES.GCM.open(.init(combined:data),using:key)
        return try JSONDecoder().decode(RelayFrame.self,from:plain)
    }

    static func seal(_ frame: RelayFrame, with key: SymmetricKey) throws -> Data {
        guard let data = try AES.GCM.seal(JSONEncoder().encode(frame),using:key).combined else {
            throw CryptoKitError.incorrectParameterSize
        }
        return data
    }
}
