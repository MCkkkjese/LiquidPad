import AppKit

/// 可以指定鍵盤按鍵的輸入：一般按鈕，或搖桿的某個方向。
enum InputTarget: Hashable, Identifiable, Sendable {
    case button(GamepadButton)
    case stick(StickDirection)

    var id: String {
        switch self {
        case .button(let b): return "button.\(b.rawValue)"
        case .stick(let d): return "stick.\(d.rawValue)"
        }
    }

    static let all: [InputTarget] =
        GamepadButton.allCases.map(InputTarget.button) + StickDirection.allCases.map(InputTarget.stick)

    var defaultKeyCode: UInt16 {
        switch self {
        case .button(let b): return b.defaultKeyCode
        case .stick(let d): return d.defaultKeyCode
        }
    }
}

enum StickDirection: String, CaseIterable, Sendable {
    case leftUp, leftDown, leftLeft, leftRight
    case rightUp, rightDown, rightLeft, rightRight

    static let left: [StickDirection] = [.leftUp, .leftDown, .leftLeft, .leftRight]
    static let right: [StickDirection] = [.rightUp, .rightDown, .rightLeft, .rightRight]

    var defaultKeyCode: UInt16 {
        switch self {
        case .leftUp: return 13     // W
        case .leftLeft: return 0    // A
        case .leftDown: return 1    // S
        case .leftRight: return 2   // D
        case .rightUp: return 34    // I
        case .rightLeft: return 38  // J
        case .rightDown: return 40  // K
        case .rightRight: return 37 // L
        }
    }

    var arrow: String {
        switch self {
        case .leftUp, .rightUp: return "arrow.up"
        case .leftDown, .rightDown: return "arrow.down"
        case .leftLeft, .rightLeft: return "arrow.left"
        case .leftRight, .rightRight: return "arrow.right"
        }
    }

    var title: String {
        switch self {
        case .leftUp, .rightUp: return "上"
        case .leftDown, .rightDown: return "下"
        case .leftLeft, .rightLeft: return "左"
        case .leftRight, .rightRight: return "右"
        }
    }

    /// 該方向的單位向量 (y 向下為正)。
    var unit: CGPoint {
        switch self {
        case .leftUp, .rightUp: return CGPoint(x: 0, y: -1)
        case .leftDown, .rightDown: return CGPoint(x: 0, y: 1)
        case .leftLeft, .rightLeft: return CGPoint(x: -1, y: 0)
        case .leftRight, .rightRight: return CGPoint(x: 1, y: 0)
        }
    }

    func amount(in v: StickVector) -> Double {
        v.x * unit.x + v.y * unit.y
    }
}

/// 鍵盤代碼與顯示名稱。
enum KeyCatalog {
    struct Group: Identifiable, Sendable {
        let id: String
        let keys: [(code: UInt16, name: String)]
    }

    static let groups: [Group] = [
        Group(id: "字母", keys: [
            (0, "A"), (11, "B"), (8, "C"), (2, "D"), (14, "E"), (3, "F"), (5, "G"), (4, "H"), (34, "I"),
            (38, "J"), (40, "K"), (37, "L"), (46, "M"), (45, "N"), (31, "O"), (35, "P"), (12, "Q"), (15, "R"),
            (1, "S"), (17, "T"), (32, "U"), (9, "V"), (13, "W"), (7, "X"), (16, "Y"), (6, "Z")
        ]),
        Group(id: "數字與符號", keys: [
            (18, "1"), (19, "2"), (20, "3"), (21, "4"), (23, "5"), (22, "6"), (26, "7"), (28, "8"), (25, "9"),
            (29, "0"), (27, "-"), (24, "="), (33, "["), (30, "]"), (42, "\\"), (41, ";"), (39, "'"),
            (43, ","), (47, "."), (44, "/"), (50, "`")
        ]),
        Group(id: "方向與導覽", keys: [
            (126, "↑"), (125, "↓"), (123, "←"), (124, "→"),
            (115, "Home"), (119, "End"), (116, "PgUp"), (121, "PgDn")
        ]),
        Group(id: "控制鍵", keys: [
            (49, "Space"), (36, "Return"), (48, "Tab"), (53, "Esc"), (51, "Delete"), (117, "Fwd Del"),
            (56, "Shift"), (60, "右 Shift"), (59, "Control"), (62, "右 Control"),
            (58, "Option"), (61, "右 Option"), (55, "Command"), (54, "右 Command"), (57, "Caps Lock")
        ]),
        Group(id: "功能鍵", keys: [
            (122, "F1"), (120, "F2"), (99, "F3"), (118, "F4"), (96, "F5"), (97, "F6"),
            (98, "F7"), (100, "F8"), (101, "F9"), (109, "F10"), (103, "F11"), (111, "F12")
        ]),
        Group(id: "數字鍵盤", keys: [
            (82, "Num 0"), (83, "Num 1"), (84, "Num 2"), (85, "Num 3"), (86, "Num 4"), (87, "Num 5"),
            (88, "Num 6"), (89, "Num 7"), (91, "Num 8"), (92, "Num 9"), (65, "Num ."), (69, "Num +"),
            (78, "Num −"), (67, "Num ×"), (75, "Num ÷"), (76, "Num Enter")
        ])
    ]

    private static let names: [UInt16: String] =
        Dictionary(uniqueKeysWithValues: groups.flatMap(\.keys).map { ($0.code, $0.name) })

    static func name(_ code: UInt16?) -> String {
        guard let code else { return "未設定" }
        return names[code] ?? "鍵 \(code)"
    }

    /// 印在手柄按鈕上的短名稱。
    static func shortName(_ code: UInt16?) -> String {
        guard let code else { return "–" }
        switch code {
        case 36: return "⏎"
        case 48: return "⇥"
        case 53: return "Esc"
        case 51: return "⌫"
        case 56, 60: return "⇧"
        case 59, 62: return "⌃"
        case 58, 61: return "⌥"
        case 55, 54: return "⌘"
        case 57: return "⇪"
        default: return name(code).replacingOccurrences(of: "Num ", with: "#")
        }
    }

    /// 修飾鍵被按下 (而非放開) 時回傳 true。
    static func isModifierPress(_ event: NSEvent) -> Bool {
        let flag: NSEvent.ModifierFlags
        switch event.keyCode {
        case 56, 60: flag = .shift
        case 59, 62: flag = .control
        case 58, 61: flag = .option
        case 55, 54: flag = .command
        case 57: return true
        default: return false
        }
        return event.modifierFlags.contains(flag)
    }
}
