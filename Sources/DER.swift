import Foundation

// Мини-разбор DER/X.509: достаём из сертификата RSA-модуль и экспоненту
// (нужны для вычисления секрета сопряжения).
enum DERParser {

    static func readTLV(_ bytes: [UInt8], at offset: Int) -> (tag: UInt8, start: Int, end: Int)? {
        guard offset + 2 <= bytes.count else { return nil }
        let tag = bytes[offset]
        var i = offset + 1
        var len = Int(bytes[i])
        i += 1
        if len & 0x80 != 0 {
            let count = len & 0x7F
            guard count <= 4, i + count <= bytes.count else { return nil }
            len = 0
            for _ in 0..<count {
                len = (len << 8) | Int(bytes[i])
                i += 1
            }
        }
        let start = i
        let end = start + len
        guard end <= bytes.count else { return nil }
        return (tag, start, end)
    }

    static func integer(_ bytes: [UInt8], at offset: Int) -> (value: [UInt8], next: Int)? {
        guard let tlv = readTLV(bytes, at: offset), tlv.tag == 0x02 else { return nil }
        return (Array(bytes[tlv.start..<tlv.end]), tlv.end)
    }

    // Ищет подпоследовательность байт (OID rsaEncryption) в DER
    static func find(_ pattern: [UInt8], in bytes: [UInt8]) -> Int? {
        guard pattern.count <= bytes.count else { return nil }
        for i in 0...(bytes.count - pattern.count) {
            if Array(bytes[i..<(i + pattern.count)]) == pattern { return i }
        }
        return nil
    }

    struct RSAKeys {
        let modulus: [UInt8]
        let exponent: [UInt8]
    }

    // X.509 DER -> RSA PKCS#1 SEQUENCE { modulus, exponent }
    static func rsaKeys(fromX509 der: Data) -> RSAKeys? {
        let bytes = [UInt8](der)
        // OID rsaEncryption: 1.2.840.113549.1.1.1
        let rsaOid: [UInt8] = [0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01]
        guard let oidAt = find(rsaOid, in: bytes) else { return nil }
        var i = oidAt + rsaOid.count
        // ждём BIT STRING (03) -> 00 -> SEQUENCE (30)
        while i < bytes.count - 2 {
            guard let tlv = readTLV(bytes, at: i) else { return nil }
            if tlv.tag == 0x03 {
                // BIT STRING: первый байт — число неиспользуемых бит (0)
                var inner = tlv.start
                let unused = bytes[inner]
                guard unused == 0 else { return nil }
                inner += 1
                guard let seq = readTLV(bytes, at: inner), seq.tag == 0x30 else { return nil }
                // внутри SEQUENCE: INTEGER modulus, INTEGER exponent
                guard let (mod, next) = integer(bytes, at: seq.start),
                      let (exp, _) = integer(bytes, at: next) else { return nil }
                return RSAKeys(modulus: mod, exponent: exp)
            }
            i = tlv.end
        }
        return nil
    }

    // PKCS#1 (результат SecKeyCopyExternalRepresentation для RSA)
    static func parseRSAPublicKey(_ bytes: [UInt8]) -> RSAKeys? {
        guard let tlv = readTLV(bytes, at: 0), tlv.tag == 0x30 else { return nil }
        guard let (mod, next) = integer(bytes, at: tlv.start),
              let (exp, _) = integer(bytes, at: next) else { return nil }
        return RSAKeys(modulus: mod, exponent: exp)
    }
}

// Сборка самоподписанного X.509-сертификата (DER) поверх SecKey
enum X509Builder {
    private enum OID {
        static let rsaEncryption: [UInt8] = [0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01]
        static let sha256WithRSA: [UInt8] = [0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x0B]
        static let sha256: [UInt8] = [0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x01]
        static let commonName: [UInt8] = [0x55, 0x04, 0x03]
    }

    private static func length(_ n: Int) -> [UInt8] {
        if n < 0x80 { return [UInt8(n)] }
        var bytes: [UInt8] = []
        var v = n
        while v > 0 { bytes.insert(UInt8(v & 0xFF), at: 0); v >>= 8 }
        return [UInt8(0x80 | bytes.count)] + bytes
    }

    private static func tlv(_ tag: UInt8, _ content: [UInt8]) -> [UInt8] {
        return [tag] + length(content.count) + content
    }

    private static func sequence(_ content: [UInt8]) -> [UInt8] { tlv(0x30, content) }
    private static func set(_ content: [UInt8]) -> [UInt8] { tlv(0x31, content) }
    private static func integer(_ bytes: [UInt8]) -> [UInt8] {
        var b = bytes
        while b.count > 1, b.first == 0 { b.removeFirst() }
        if b.first.map({ $0 >= 0x80 }) == true { b.insert(0, at: 0) }
        return tlv(0x02, b)
    }
    private static func bitString(_ content: [UInt8]) -> [UInt8] { tlv(0x03, [0x00] + content) }
    private static func oid(_ bytes: [UInt8]) -> [UInt8] { tlv(0x06, bytes) }
    private static func utf8(_ s: String) -> [UInt8] { tlv(0x0C, Array(s.utf8)) }
    private static func utcTime(_ s: String) -> [UInt8] { tlv(0x17, Array(s.utf8)) }
    private static func null() -> [UInt8] { [0x05, 0x00] }

    private static func utcString(_ date: Date) -> String {
        let cal = Calendar(identifier: .gregorian)
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second],
                                   from: date, timeZone: TimeZone(identifier: "UTC")!)
        return String(format: "%02d%02d%02d%02d%02d%02dZ",
                      c.year! % 100, c.month!, c.day!, c.hour!, c.minute!, c.second!)
    }

    private static func name(_ cn: String) -> [UInt8] {
        return sequence(set(sequence(oid(OID.commonName) + utf8(cn))))
    }

    static func selfSigned(commonName: String,
                           publicKey: DERParser.RSAKeys,
                           signKey: SecKey) throws -> Data {
        let serial: [UInt8] = [0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08]
        let sigAlg = sequence(oid(OID.sha256WithRSA) + null())
        let subjectName = name(commonName)

        let now = Date()
        let validity = sequence(
            utcTime(utcString(now.addingTimeInterval(-60))) +
            utcTime(utcString(now.addingTimeInterval(3650 * 24 * 3600)))
        )

        let pkcs1 = sequence(integer(publicKey.modulus) + integer(publicKey.exponent))
        let spki = sequence(oid(OID.rsaEncryption) + null() + bitString(pkcs1))

        var tbs: [UInt8] = []
        tbs += tlv(0xA0, integer([0x02]))     // версия v3
        tbs += integer(serial)
        tbs += sigAlg
        tbs += subjectName                    // issuer = subject (самоподписанный)
        tbs += validity
        tbs += subjectName
        tbs += spki
        let tbsBytes = sequence(tbs)

        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(
            signKey,
            .rsaSignatureMessagePKCS1v15SHA256,
            Data(tbsBytes) as CFData,
            &error
        ) as Data? else {
            throw error?.takeRetainedValue() as? Error ?? TVError.keyGeneration
        }

        let cert = sequence(tbsBytes + sigAlg + bitString([UInt8](signature)))
        return Data(cert)
    }
}
