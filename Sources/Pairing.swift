import Foundation
import Network
import CryptoKit

// Сопряжение с ТВ: TLS на порту 6467.
// Последовательность (по pairingmessage.proto):
//   PairingRequest -> RequestAck -> PairingOption -> OptionAck
//   -> PairingConfiguration -> ConfigurationAck -> (ввод кода)
//   -> PairingSecret -> SecretAck (STATUS_OK = 200)
final class Pairing: ObservableObject {
    @Published var statusText = "Подключение к телевизору…"
    @Published var awaitingCode = false
    @Published var done = false
    @Published var error: String?

    // Сертификат сервера (ТВ) заполняет NetworkFactory из verify-блока
    static var sharedServerKeys: DERParser.RSAKeys?
    private var serverKeys: DERParser.RSAKeys?

    private var connection: NWConnection?
    private var gotConfigurationAck = false
    private var code: String?

    func start(endpoint: NWEndpoint) {
        let conn = NWConnection(to: endpoint, using: NetworkFactory.tlsParameters())
        connection = conn
        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.statusText = "Отправляем запрос сопряжения…"
                self?.sendPairingRequest()
            case .failed(let err):
                self?.error = "Ошибка подключения: \(err.localizedDescription)"
            default:
                break
            }
        }
        conn.start(queue: .main)
    }

    // Вызывается из экрана, когда пользователь ввёл код с ТВ
    func submit(code: String) {
        self.code = code
        if gotConfigurationAck {
            sendPairingSecret()
        }
    }

    // MARK: - Отправка

    private func send(_ bytes: [UInt8]) {
        connection?.send(content: Proto.framed(bytes), completion: .contentProcessed { _ in })
    }

    private func sendPairingRequest() {
        let request = Proto.string(1, "com.google.android.tv.remote")
            + Proto.string(2, "TV Remote iPhone")
        let message = pairingMessage(payloadField: 10, payload: request)
        send(message)
    }

    private func sendPairingOption() {
        // Просим ТВ показать код: HEXADECIMAL (3), 6 символов
        let encoding = Proto.int32(1, 3) + Proto.int32(2, 6)
        let option = Proto.message(1, encoding)
        let message = pairingMessage(payloadField: 14, payload: option)
        send(message)
    }

    private func sendPairingConfiguration() {
        let encoding = Proto.int32(1, 3) + Proto.int32(2, 6)
        let configuration = Proto.message(1, encoding)
            + Proto.message(2, encoding)
            + Proto.int32(3, 2)   // client_role = CLIENT
        let message = pairingMessage(payloadField: 12, payload: configuration)
        send(message)
    }

    private func sendPairingSecret() {
        guard let code, let server = serverKeys ?? Pairing.sharedServerKeys else {
            error = "Нет данных сертификата ТВ"
            return
        }
        statusText = "Проверяем код…"

        let secret: [UInt8]
        do {
            let client = TVIdentity.shared
            guard !client.modulus.isEmpty else {
                throw TVError.keyGeneration
            }
            var hasher = SHA256()
            hasher.update(data: Data(minimalBigEndian(client.modulus)))
            hasher.update(data: Data(minimalBigEndian(client.exponent)))
            hasher.update(data: Data(minimalBigEndian(server.modulus)))
            hasher.update(data: Data(minimalBigEndian(server.exponent)))
            hasher.update(data: Data(hexBytes(code)))
            secret = Array(hasher.finalize())
        } catch {
            self.error = "Не удалось вычислить секрет сопряжения"
            return
        }

        let payload = Proto.bytes(1, secret)
        let message = pairingMessage(payloadField: 40, payload: payload)
        send(message)
    }

    private func pairingMessage(payloadField: Int, payload: [UInt8]) -> [UInt8] {
        return Proto.int32(1, 2)                 // protocol_version = 2
            + Proto.int32(2, 200)                // status = STATUS_OK
            + Proto.message(payloadField, payload)
    }

    // MARK: - Приём

    private func receiveLoop() {
        connection?.receive(minimumIncompleteLength: 4, maximumLength: 65536) { [weak self] data, _, _, error in
            guard let self else { return }
            if let data { self.buffer.append(data) }
            if error == nil { self.processBuffer() }
            if error == nil { self.receiveLoop() }
        }
    }

    private func processBuffer() {
        while buffer.count >= 4 {
            let length = buffer.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
            guard length > 0 && length < 1_000_000 else { buffer.removeAll(); return }
            guard buffer.count >= 4 + length else { return }
            let payload = buffer.subdata(in: 4..<(4 + length))
            buffer.removeSubrange(0..<(4 + length))
            handle(Proto.decode(payload))
        }
    }

    private func handle(_ fields: [Proto.Field]) {
        var statusOk = false
        var hasSecretAck = false
        var hasConfigurationAck = false
        for f in fields {
            if f.number == 2 { statusOk = (f.value == 200) }
            if f.number == 41 { hasSecretAck = true }
            if f.number == 13 { hasConfigurationAck = true }
        }
        guard statusOk else {
            if !fields.isEmpty {
                error = "ТВ отклонил сопряжение (код \(statusOf(fields)))"
            }
            return
        }

        if hasConfigurationAck {
            gotConfigurationAck = true
            serverKeys = Pairing.sharedServerKeys
            awaitingCode = true
            statusText = "Введите код с экрана телевизора"
            if code != nil { sendPairingSecret() }
        } else if hasSecretAck {
            done = true
            statusText = "Сопряжение выполнено!"
            connection?.cancel()
        }
    }

    private func statusOf(_ fields: [Proto.Field]) -> UInt64 {
        fields.first(where: { $0.number == 2 })?.value ?? 0
    }

    // MARK: - Утилиты

    private func minimalBigEndian(_ bytes: [UInt8]) -> [UInt8] {
        var b = bytes
        while b.count > 1, b.first == 0 { b.removeFirst() }
        return b
    }

    private func hexBytes(_ s: String) -> [UInt8] {
        var hex = s.uppercased().replacingOccurrences(of: " ", with: "")
        if hex.count % 2 == 1 { hex.insert("0", at: hex.startIndex) }
        var out: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2, limitedBy: hex.endIndex) ?? hex.endIndex
            out.append(UInt8(hex[index..<next], radix: 16) ?? 0)
            index = next
        }
        return out
    }
}
