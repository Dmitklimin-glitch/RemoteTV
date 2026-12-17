import Foundation

enum Keycode {
    static let home = 3
    static let back = 4
    static let dpadUp = 19
    static let dpadDown = 20
    static let dpadLeft = 21
    static let dpadRight = 22
    static let dpadCenter = 23
    static let volumeUp = 24
    static let volumeDown = 25
    static let power = 26
    static let rewind = 89
    static let fastForward = 90
    static let playPause = 85
    static let menu = 82
    static let mute = 164
}

enum RemoteDirection: Int {
    case startLong = 1
    case endLong = 2
    case short = 3
}
