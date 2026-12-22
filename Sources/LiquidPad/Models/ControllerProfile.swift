import SwiftUI

enum ControllerType: String, CaseIterable, Identifiable, Sendable {
    case xbox = "Xbox"
    case switchPro = "Switch"
    case playstation = "PlayStation"
    case retro = "Retro"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .xbox: return "Xbox"
        case .switchPro: return "Switch"
        case .playstation: return "PlayStation"
        case .retro: return "SNES"
        }
    }

    var accentColor: Color {
        switch self {
        case .xbox: return Color(red: 0.12, green: 0.78, blue: 0.32)
        case .switchPro: return Color(red: 0.96, green: 0.24, blue: 0.34)
        case .playstation: return Color(red: 0.22, green: 0.52, blue: 1.0)
        case .retro: return Color(red: 0.58, green: 0.44, blue: 0.96)
        }
    }

    var symbolName: String {
        switch self {
        case .xbox: return "xbox.logo"
        case .switchPro: return "gamecontroller.fill"
        case .playstation: return "playstation.logo"
        case .retro: return "dpad.fill"
        }
    }

    var hasAnalogSticks: Bool {
        self != .retro
    }

    var hasSymmetricSticks: Bool {
        self == .playstation
    }

    func label(for button: GamepadButton) -> String {
        switch self {
        case .xbox:
            switch button {
            case .south: return "A"
            case .east: return "B"
            case .west: return "X"
            case .north: return "Y"
            case .l1: return "LB"
            case .r1: return "RB"
            case .l2: return "LT"
            case .r2: return "RT"
            case .select: return "⧉"
            case .start: return "≡"
            case .home: return "X"
            case .l3: return "LS"
            case .r3: return "RS"
            case .touchpad: return ""
            default: return button.rawValue
            }
        case .switchPro:
            switch button {
            case .south: return "B"
            case .east: return "A"
            case .west: return "Y"
            case .north: return "X"
            case .l1: return "L"
            case .r1: return "R"
            case .l2: return "ZL"
            case .r2: return "ZR"
            case .select: return "−"
            case .start: return "+"
            case .home: return "⌂"
            case .l3: return "L3"
            case .r3: return "R3"
            case .touchpad: return "◉"
            default: return button.rawValue
            }
        case .playstation:
            switch button {
            case .south: return "✕"
            case .east: return "○"
            case .west: return "□"
            case .north: return "△"
            case .l1: return "L1"
            case .r1: return "R1"
            case .l2: return "L2"
            case .r2: return "R2"
            case .select: return "CREATE"
            case .start: return "OPT"
            case .home: return "PS"
            case .l3: return "L3"
            case .r3: return "R3"
            case .touchpad: return "TOUCHPAD"
            default: return button.rawValue
            }
        case .retro:
            switch button {
            case .south: return "B"
            case .east: return "A"
            case .west: return "Y"
            case .north: return "X"
            case .l1: return "L"
            case .r1: return "R"
            case .select: return "SELECT"
            case .start: return "START"
            case .home: return "MENU"
            default: return button.rawValue
            }
        }
    }

    /// 用 SF Symbol 呈現的按鈕圖示；沒有則用 label(for:) 的文字。
    func symbol(for button: GamepadButton) -> String? {
        switch button {
        case .dpadUp: return "chevron.up"
        case .dpadDown: return "chevron.down"
        case .dpadLeft: return "chevron.left"
        case .dpadRight: return "chevron.right"
        default: break
        }
        switch (self, button) {
        case (.xbox, .home): return "xbox.logo"
        case (.xbox, .select): return "square.on.square"
        case (.xbox, .start), (.playstation, .start): return "line.3.horizontal"
        case (.switchPro, .select): return "minus"
        case (.switchPro, .start): return "plus"
        case (.switchPro, .home): return "house.fill"
        case (.switchPro, .touchpad): return "camera.fill"
        case (.playstation, .south): return "xmark"
        case (.playstation, .east): return "circle"
        case (.playstation, .west): return "square"
        case (.playstation, .north): return "triangle"
        case (.playstation, .select): return "square.and.arrow.up"
        case (.playstation, .home): return "playstation.logo"
        default: return nil
        }
    }

    /// 設定頁使用的完整名稱。
    func title(for button: GamepadButton) -> String {
        switch button {
        case .dpadUp: return "十字鍵 上"
        case .dpadDown: return "十字鍵 下"
        case .dpadLeft: return "十字鍵 左"
        case .dpadRight: return "十字鍵 右"
        case .l3: return "\(label(for: .l3))（按下左搖桿）"
        case .r3: return "\(label(for: .r3))（按下右搖桿）"
        case .touchpad: return self == .switchPro ? "截圖鍵" : "觸控板"
        case .home: return "主頁鍵"
        case .select: return ["檢視鍵", "− 鍵", "Create 鍵", "Select"][index]
        case .start: return ["選單鍵", "+ 鍵", "Options 鍵", "Start"][index]
        default: return "\(label(for: button)) 鍵"
        }
    }
    private var index: Int { Self.allCases.firstIndex(of: self)! }

    func title(for target: InputTarget) -> String {
        switch target {
        case .button(let b): return title(for: b)
        case .stick(let d): return (StickDirection.left.contains(d) ? "左搖桿 " : "右搖桿 ") + d.title
        }
    }

    /// 這款手柄實際擁有的按鈕。
    var buttons: [GamepadButton] {
        GamepadButton.allCases.filter {
            switch $0 {
            case .l2, .r2, .l3, .r3: return self != .retro
            case .touchpad: return self == .playstation || self == .switchPro
            default: return true
            }
        }
    }

    var targets: [InputTarget] {
        buttons.map(InputTarget.button) + (hasAnalogSticks ? StickDirection.allCases.map(InputTarget.stick) : [])
    }

    // MARK: 外觀
    var isLightShell: Bool { self == .playstation || self == .retro }

    var shellColors: [Color] {
        switch self {
        case .xbox: return [Color(white: 0.25), Color(white: 0.15)]
        case .switchPro: return [Color(red: 0.27, green: 0.28, blue: 0.31), Color(red: 0.17, green: 0.18, blue: 0.20)]
        case .playstation: return [Color(red: 0.95, green: 0.96, blue: 0.98), Color(red: 0.80, green: 0.82, blue: 0.87)]
        case .retro: return [Color(red: 0.86, green: 0.85, blue: 0.87), Color(red: 0.72, green: 0.71, blue: 0.75)]
        }
    }

    func fillColor(for button: GamepadButton) -> Color {
        if self == .retro {
            switch button {
            case .south: return Color(red: 0.86, green: 0.62, blue: 0.08)
            case .east: return Color(red: 0.80, green: 0.20, blue: 0.24)
            case .west: return Color(red: 0.12, green: 0.55, blue: 0.30)
            case .north: return Color(red: 0.20, green: 0.38, blue: 0.80)
            default: break
            }
        }
        return isLightShell ? Color(red: 0.21, green: 0.22, blue: 0.26) : Color(white: 0.09)
    }

    func inkColor(for button: GamepadButton) -> Color {
        switch (self, button) {
        case (.xbox, .south): return Color(red: 0.40, green: 0.85, blue: 0.42)
        case (.xbox, .east): return Color(red: 1.0, green: 0.42, blue: 0.40)
        case (.xbox, .west): return Color(red: 0.42, green: 0.68, blue: 1.0)
        case (.xbox, .north): return Color(red: 1.0, green: 0.80, blue: 0.28)
        case (.playstation, .south): return Color(red: 0.55, green: 0.73, blue: 1.0)
        case (.playstation, .east): return Color(red: 1.0, green: 0.50, blue: 0.54)
        case (.playstation, .west): return Color(red: 0.95, green: 0.60, blue: 0.90)
        case (.playstation, .north): return Color(red: 0.36, green: 0.88, blue: 0.72)
        default: return .white
        }
    }
}

enum GamepadButton: String, CaseIterable, Hashable, Identifiable, Sendable {
    case north, south, east, west
    case dpadUp, dpadDown, dpadLeft, dpadRight
    case l1, r1, l2, r2
    case l3, r3
    case select, start, home
    case touchpad

    var id: String { rawValue }

    var defaultKeyCode: UInt16 {
        switch self {
        case .south: return 6      // Z
        case .east: return 7       // X
        case .west: return 8       // C
        case .north: return 9      // V
        case .dpadUp: return 126
        case .dpadDown: return 125
        case .dpadLeft: return 123
        case .dpadRight: return 124
        case .l1: return 12        // Q
        case .r1: return 14        // E
        case .l2: return 18        // 1
        case .r2: return 20        // 3
        case .l3: return 56        // Shift
        case .r3: return 49        // Space
        case .select: return 48    // Tab
        case .start: return 36     // Return
        case .home: return 53      // Esc
        case .touchpad: return 46  // M
        }
    }
}

struct StickVector: Equatable, Sendable {
    var x: Double = 0 // -1.0 (left) ... 1.0 (right)
    var y: Double = 0 // -1.0 (up)   ... 1.0 (down)

    static let zero = StickVector(x: 0, y: 0)
}
