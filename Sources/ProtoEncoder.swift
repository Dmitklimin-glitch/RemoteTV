import Foundation

// Ручной кодировщик/декодер protobuf. Схема полей сверена с
// remotemessage.proto и pairingmessage.proto из androidtvremote2.
enum Proto {
    // ——— Кодирование ———
    static func varint(_ value: UInt64) -> [UInt8] {
        var v = value
        var out: [UInt8] = []
        while true {
            var b = v & 0x7F
            v >>= 7
            if v != 0 { b |= 0x80 }
            out.append(UInt8(b))
            if v == 0 { break }
        }
        return out
    }

    static func tag(_ field: Int, _ wire: Int) -> [UInt8] {
        return varint(UInt64((field << 3) | wire))
    }

    static func int32(_ field: Int, _ value: Int32) -> [UInt8] {
        return tag(field, 0) + varint(UInt64(Int64(value)))
    }

    static func string(_ field: Int, _ value: String) -> [UInt8] {
        let bytes = Array(value.utf8)
        return tag(field, 2) + varint(UInt64(bytes.count)) + bytes
    }

    static func bytes(_ field: Int, _ value: [UInt8]) -> [UInt8] {
        return tag(field, 2) + varint(UInt64(value.count)) + value
    }

    static func message(_ field: Int, _ payload: [UInt8]) -> [UInt8] {
        return bytes(field, payload)
    }

    // Кадр протокола: 4 байта длины (big-endian) + сообщение
    static func framed(_ bytes: [UInt8]) -> Data {
        let length = UInt32(bytes.count).bigEndian
        let prefix = withUnsafeBytes(of: length) { Array($0) }
        return Data(prefix + bytes)
    }

    // ——— Декодирование ———
    struct Field {
        let number: Int
        let wire: Int
        let payload: [UInt8]
        let value: UInt64
    }

    static func decode(_ data: Data) -> [Field] {
        var out: [Field] = []
        let b = [UInt8](data)
        var i = 0

        func readVarint() -> UInt64 {
            var result: UInt64 = 0
            var shift: UInt64 = 0
            while i < b.count {
                let byte = b[i]
                i += 1
                result |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { break }
                shift += 7
            }
            return result
        }

        while i < b.count {
            let key = readVarint()
            let number = Int(key >> 3)
            let wire = Int(key & 7)
            switch wire {
            case 0:
                out.append(Field(number: number, wire: wire, payload: [], value: readVarint()))
            case 2:
                let len = Int(readVarint())
                guard len >= 0 && i + len <= b.count else { return out }
                out.append(Field(number: number, wire: wire, payload: Array(b[i..<(i + len)]), value: 0))
                i += len
            default:
                return out
            }
        }
        return out
    }
}
