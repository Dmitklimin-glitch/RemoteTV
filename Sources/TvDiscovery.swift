import Foundation
import Network

struct TvDevice: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let endpoint: NWEndpoint

    var hostDescription: String {
        switch endpoint {
        case let .service(_, _, domain, _): return domain
        case let .hostPort(host, port): return "\(host):\(port)"
        default: return name
        }
    }
}

final class TvDiscovery: ObservableObject {
    @Published var devices: [TvDevice] = []
    @Published var error: String?

    private var browser: NWBrowser?

    func start() {
        stop()
        let params = NWParameters()
        params.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjour(type: "_androidtvremote2._tcp", domain: nil), using: params)
        self.browser = browser
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            DispatchQueue.main.async {
                self?.devices = results.compactMap { result in
                    guard case let .service(name, _, _, _) = result.endpoint else { return nil }
                    return TvDevice(name: name, endpoint: result.endpoint)
                }
            }
        }
        browser.errorUpdateHandler = { [weak self] in
            self?.error = "Не удалось запустить поиск. Проверьте Wi-Fi и разрешение локальной сети."
        }
        browser.start(queue: .main)
    }

    func stop() {
        browser?.cancel()
        browser = nil
    }

    deinit { stop() }
}
