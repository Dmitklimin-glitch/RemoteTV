import SwiftUI

struct ContentView: View {
    @StateObject private var discovery = TvDiscovery()
    @StateObject private var session = RemoteSession()
    @State private var pairingDevice: TvDevice?
    @State private var connectedHost: String?

    var body: some View {
        NavigationStack {
            if let host = connectedHost {
                RemoteView(host: host, session: session)
            } else {
                DevicesView(discovery: discovery) { device in
                    pairingDevice = device
                }
            }
        }
        .sheet(item: $pairingDevice) { device in
            PairingView(device: device) {
                connectedHost = device.hostDescription
                session.connect(endpoint: device.endpoint)
            }
        }
    }
}
