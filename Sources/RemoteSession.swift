import Foundation
import Network

// Рабочая сессия: TLS на порту 6466 (RemoteMessage).
// Входящие пинги (поле 8) отвечаем пинг-ответом (поле 9),
// клавиши шлём через RemoteKeyInject (поле 10),
// запуск приложений — RemoteAppLinkLaunchRequest (поле 90).
final class RemoteSession: ObservableObject {
    @Published var connected = false

    private var connection: NWConnection?
    private var buffer = Data()

    func connect(endpoint: NWEndpoint) {
        disconnect()
        let conn = NWConnection(to: endpoint, using: NetworkFactory.tlsParameters())
        connection = conn
        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.connected = true
                self?.sendInit()
                self?.receiveLoop()
            case .failed, .cancelled:
                self?.connected = false
            default:
                break
            }
        }
        conn.start(queue: .main)
    }

    func disconnect() {
        connection?.cancel()
        connection = nil
        connected = false
        buffer.removeAll()
    }

    // MARK: - Публичные команды

    func sendKey(_ keycode: Int, direction: RemoteDirection = .short) {
        let inject = Proto.int32(1, Int32(keycode)) + Proto.int32(2, Int32(direction.rawValue))
        send(Proto.message(10, inject))
    }

    func launchApp(url: String) {
        send(Proto.message(90, Proto.string(1, url)))
    }

    // Экспериментально: ввод текста через IME (поле 21). На некоторых
    // моделях требует, чтобы поле ввода на ТВ было в фокусе.
    func sendText(_ text: String) {
        let status = Proto.int32(1, 0) + Proto.int32(2, 0) + Proto.string(3, text)
        let editInfo = Proto.int32(1, 1) + Proto.message(2, status)
        let batch = Proto.int32(1, 0) + Proto.int32(2, 0) + Proto.message(3, editInfo)
        send(Proto.message(21, batch))
    }

    // MARK: - Внутреннее

    private func send(_ bytes: [UInt8]) {
        connection?.send(content: Proto.framed(bytes), completion: .contentProcessed { _ in })
    }

    private func sendInit() {
        // RemoteConfigure (поле 1): code1 + RemoteDeviceInfo
        let deviceInfo = Proto.string(1, "iPhone")
            + Proto.string(2, "Apple")
            + Proto.string(5, "com.tvremote.iphone")
            + Proto.string(6, "1.0")
        let configure = Proto.int32(1, 0) + Proto.message(2, deviceInfo)
        send(Proto.message(1, configure))
    }

    private func receiveLoop() {
        connection?.receive(minimumIncompleteLength: 4, maximumLength: 65536) { [weak self] data, _, _, error in
            guard let self else { return }
            if let data {
                self.buffer.append(data)
                self.processBuffer()
            }
            if error == nil {
                self.receiveLoop()
            } else {
                self.connected = false
            }
        }
    }

    private func processBuffer() {
        while buffer.count >= 4 {
            let length = buffer.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
            guard length > 0 && length < 1_000_000 else { buffer.removeAll(); return }
            guard buffer.count >= 4 + length else { return }
            let payload = buffer.subdata(in: 4..<(4 + length))
            buffer.removeSubrange(0..<(4 + length))
            for field in Proto.decode(payload) {
                if field.number == 8 { respondToPing() }
            }
        }
    }

    // RemotePingResponse (поле 9): val1
    private func respondToPing() {
        send(Proto.message(9, Proto.int32(1, 0)))
    }
}
