import Foundation
import Security

enum TVError: Error {
    case keyGeneration
    case identityCreation
}

final class TVIdentity {
    static let shared = TVIdentity()

    private(set) var privateKey: SecKey?
    private(set) var modulus: [UInt8] = []
    private(set) var exponent: [UInt8] = []
    private(set) var certificateData = Data()
    private var identity: SecIdentity?

    // Возвращает SecIdentity, создав ключ и сертификат при первом вызове
    func makeIdentity() -> SecIdentity? {
        if let identity { return identity }
        do {
            try generateIfNeeded()
            guard let key = privateKey else { return nil }
            guard let cert = SecCertificateCreateWithData(nil, certificateData as CFData) else {
                return nil
            }
            let created = SecIdentityCreateWithCertificate(nil, cert, key)
            identity = created
            return created
        } catch {
            return nil
        }
    }

    private func generateIfNeeded() throws {
        guard privateKey == nil else { return }

        let params: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 2048
        ]
        var err: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(params as CFDictionary, &err) else {
            throw err?.takeRetainedValue() as? Error ?? TVError.keyGeneration
        }
        privateKey = key

        // SecKeyCopyExternalRepresentation для RSA возвращает PKCS#1
        guard let pub = try? SecKeyCopyExternalRepresentation(key, &err) as Data else {
            throw err?.takeRetainedValue() as? Error ?? TVError.keyGeneration
        }
        guard let parsed = DERParser.parseRSAPublicKey([UInt8](pub)) else {
            throw TVError.keyGeneration
        }
        modulus = parsed.modulus
        exponent = parsed.exponent

        certificateData = try X509Builder.selfSigned(
            commonName: "TVRemote iPhone",
            publicKey: parsed,
            signKey: key
        )
    }
}
