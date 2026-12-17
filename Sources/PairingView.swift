import SwiftUI

struct PairingView: View {
    let device: TvDevice
    var onSuccess: () -> Void

    @StateObject private var pairing = Pairing()
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "tv.badge.wifi")
                .font(.system(size: 44))
                .foregroundStyle(.blue)

            Text("Введите код, который появится на экране телевизора")
                .font(.title3)
                .multilineTextAlignment(.center)

            TextField("000000", text: $code)
                .font(.system(size: 44, design: .monospaced))
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280, minHeight: 72)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
                .disabled(!pairing.awaitingCode)

            Button("Подключить") {
                pairing.submit(code: code)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!pairing.awaitingCode || code.isEmpty)

            Text(pairing.statusText)
                .font(.footnote)
                .foregroundStyle(.secondary)

            if let error = pairing.error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
        }
        .padding()
        .onAppear { pairing.start(endpoint: device.endpoint) }
        .onChange(of: pairing.done) { _, finished in
            if finished {
                dismiss()
                onSuccess()
            }
        }
    }
}
