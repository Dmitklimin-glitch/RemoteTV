import SwiftUI

struct DevicesView: View {
    @ObservedObject var discovery: TvDiscovery
    var onPick: (TvDevice) -> Void

    var body: some View {
        Group {
            if discovery.devices.isEmpty {
                VStack(spacing: 10) {
                    if let error = discovery.error {
                        Text(error)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                    } else {
                        ProgressView()
                        Text("Ищем телевизоры в сети…")
                            .foregroundStyle(.secondary)
                        Text("iPhone и ТВ должны быть в одной Wi-Fi сети")
                            .font(.footnote)
                            .foregroundStyle(.tertiary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(discovery.devices) { device in
                    Button {
                        onPick(device)
                    } label: {
                        HStack {
                            Image(systemName: "tv")
                                .foregroundStyle(.blue)
                            Text(device.name)
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
        .navigationTitle("TV Remote")
        .onAppear { discovery.start() }
    }
}
