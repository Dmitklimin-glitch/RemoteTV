import SwiftUI

struct RemoteView: View {
    let host: String
    @ObservedObject var session: RemoteSession
    @Environment(\.dismiss) private var dismiss
    @State private var showTextInput = false

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Circle()
                    .fill(session.connected ? .green : .red)
                    .frame(width: 8, height: 8)
                Text(session.connected ? "Подключено" : "Соединение…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    session.sendKey(Keycode.menu)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                Button {
                    showTextInput = true
                } label: {
                    Image(systemName: "keyboard")
                }
            }
            .padding(.horizontal)

            Touchpad(
                tap: { session.sendKey(Keycode.dpadCenter) },
                move: { session.sendKey($0) }
            )

            HStack(spacing: 10) {
                HoldButton("⏪", keycode: Keycode.rewind, session: session)
                KeyButton("⏯", keycode: Keycode.playPause, session: session)
                HoldButton("⏩", keycode: Keycode.fastForward, session: session)
            }
            HStack(spacing: 10) {
                HoldButton("🔇", keycode: Keycode.mute, session: session)
                HoldButton("−", keycode: Keycode.volumeDown, session: session)
                HoldButton("+", keycode: Keycode.volumeUp, session: session)
                KeyButton("⏻", keycode: Keycode.power, session: session)
            }
        }
        .padding()
        .background(.black)
        .preferredColorScheme(.dark)
        .navigationTitle(host)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("ТВ") { dismiss() }
            }
        }
        .alert("Ввести текст", isPresented: $showTextInput) {
            TextField("Текст для ТВ", text: $textInputBinding)
            Button("Отправить") { }
            Button("Отмена", role: .cancel) { }
        } message: {
            Text("Отправится на телевизор в активное поле ввода")
        }
    }

    @State private var textDraft = ""
    private var textInputBinding: Binding<String> {
        Binding(
            get: { textDraft },
            set: { textDraft = $0 }
        )
    }
}

// MARK: - Тачпад: свайп -> DPAD с накоплением шагов, тап -> OK

struct Touchpad: View {
    var tap: () -> Void
    var move: (Int) -> Void

    @State private var lastPoint: CGPoint?
    @State private var accumulated = CGSize.zero

    private let step: CGFloat = 42

    var body: some View {
        GeometryReader { geo in
            RoundedRectangle(cornerRadius: 20)
                .fill(.thinMaterial)
                .overlay(
                    Text("Свайп — навигация, тап — OK")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                )
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard let last = lastPoint else {
                                lastPoint = value.location
                                accumulated = .zero
                                return
                            }
                            let dx = value.location.x - last.x
                            let dy = value.location.y - last.y
                            lastPoint = value.location
                            accumulated.width += dx
                            accumulated.height += dy

                            while abs(accumulated.width) >= step
                                    || abs(accumulated.height) >= step {
                                if abs(accumulated.width) >= abs(accumulated.height) {
                                    if accumulated.width > 0 {
                                        move(Keycode.dpadRight)
                                        accumulated.width -= step
                                    } else {
                                        move(Keycode.dpadLeft)
                                        accumulated.width += step
                                    }
                                } else {
                                    if accumulated.height > 0 {
                                        move(Keycode.dpadDown)
                                        accumulated.height -= step
                                    } else {
                                        move(Keycode.dpadUp)
                                        accumulated.height += step
                                    }
                                }
                            }
                        }
                        .onEnded { value in
                            let total = abs(value.translation.width) + abs(value.translation.height)
                            if total < 10 { tap() }
                            lastPoint = nil
                            accumulated = .zero
                        }
                )
        }
    }
}

// MARK: - Обычная кнопка

struct KeyButton: View {
    let label: String
    let keycode: Int
    let session: RemoteSession

    var body: some View {
        Button {
            session.sendKey(keycode, direction: .short)
        } label: {
            Text(label)
                .font(.system(size: 22))
                .frame(maxWidth: .infinity, minHeight: 52)
        }
        .buttonStyle(.bordered)
    }
}

// MARK: - Кнопка с удержанием: шлёт START_LONG, потом короткие повторы, в конце END_LONG

struct HoldButton: View {
    let label: String
    let keycode: Int
    let session: RemoteSession

    @State private var pressed = false
    @State private var repeatTimer: Timer?

    var body: some View {
        Text(label)
            .font(.system(size: 22))
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !pressed else { return }
                        pressed = true
                        session.sendKey(keycode, direction: .startLong)
                        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: true) { _ in
                            session.sendKey(keycode, direction: .short)
                        }
                    }
                    .onEnded { _ in
                        pressed = false
                        session.sendKey(keycode, direction: .endLong)
                        repeatTimer?.invalidate()
                        repeatTimer = nil
                    }
            )
    }
}
