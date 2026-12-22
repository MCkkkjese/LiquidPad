import SwiftUI

// MARK: - 按下手勢
/// 按下立即觸發、放開結束；手勢被系統取消時也保證會放開。
struct PressGesture: ViewModifier {
    let onChange: (Bool) -> Void
    @State private var isDown = false
    @GestureState private var isTracking = false

    func body(content: Content) -> some View {
        content
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isTracking) { _, tracking, _ in tracking = true }
                    .onChanged { _ in
                        guard !isDown else { return }
                        isDown = true
                        onChange(true)
                    }
                    .onEnded { _ in end() }
            )
            .onChange(of: isTracking) { _, tracking in
                if !tracking { end() }
            }
    }

    private func end() {
        guard isDown else { return }
        isDown = false
        onChange(false)
    }
}

// MARK: - 按鈕文字
struct PadLabel: View {
    let state: GamepadState
    let button: GamepadButton
    let size: CGFloat
    var horizontal = false

    var body: some View {
        let mode = state.labelMode
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: 7)) : AnyLayout(VStackLayout(spacing: 1))
        layout {
            if mode != .keyboard { native.font(.system(size: size, weight: .bold, design: .rounded)) }
            if mode != .gamepad {
                Text(KeyCatalog.shortName(state.keyCode(for: .button(button))))
                    .font(.system(size: mode == .both ? max(11, size * 0.62) : size * 0.95, weight: .semibold, design: .rounded))
                    .opacity(mode == .both ? 0.75 : 1)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .padding(.horizontal, 4)
    }

    @ViewBuilder private var native: some View {
        if let symbol = state.controllerType.symbol(for: button) {
            Image(systemName: symbol)
        } else {
            Text(state.controllerType.label(for: button))
        }
    }
}

// MARK: - 通用按鈕
struct PadButton<S: InsettableShape>: View {
    let state: GamepadState
    let button: GamepadButton
    let shape: S
    let width: CGFloat
    let height: CGFloat
    var fontSize: CGFloat = 18
    var horizontal = false

    var body: some View {
        let type = state.controllerType
        let pressed = state.isPressed(button)
        let capturing = state.capturing == .button(button)

        PadLabel(state: state, button: button, size: fontSize, horizontal: horizontal)
            .foregroundStyle(pressed || capturing ? .white : type.inkColor(for: button))
            .frame(width: width, height: height)
            .background(capturing ? Color.orange : pressed ? type.accentColor : type.fillColor(for: button), in: shape)
            .overlay(shape.strokeBorder(.white.opacity(pressed ? 0.7 : 0.16), lineWidth: pressed ? 2 : 1))
            .overlay {
                if state.isEditing && !capturing {
                    shape.strokeBorder(.orange, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                }
            }
            .shadow(color: .black.opacity(state.remoteOptimized ? 0 : 0.35), radius: 3, y: 2)
            .scaleEffect(pressed ? 0.94 : 1)
            .animation(state.remoteOptimized ? nil : .spring(response: 0.15, dampingFraction: 0.7), value: pressed)
            .padding(5) // 比看得到的按鈕稍大，遠端觸控較不容易按空
            .contentShape(Rectangle())
            .modifier(PressGesture { state.touch(button, down: $0) })
            .padding(-5)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(type.title(for: button))
            .accessibilityValue(KeyCatalog.name(state.keyCode(for: .button(button))))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { state.tap(button) }
    }
}

// MARK: - 十字鍵
struct DPad: View {
    let state: GamepadState
    private let arm: CGFloat = 46

    var body: some View {
        ZStack {
            Circle()
                .fill(.black.opacity(state.controllerType.isLightShell ? 0.10 : 0.22))
                .frame(width: 156, height: 156)
            RoundedRectangle(cornerRadius: 8)
                .fill(state.controllerType.fillColor(for: .dpadUp))
                .frame(width: arm + 8, height: arm + 8)
            key(.dpadUp).offset(y: -arm)
            key(.dpadDown).offset(y: arm)
            key(.dpadLeft).offset(x: -arm)
            key(.dpadRight).offset(x: arm)
        }
        .frame(width: 156, height: 156)
    }

    private func key(_ button: GamepadButton) -> some View {
        PadButton(state: state, button: button, shape: RoundedRectangle(cornerRadius: 9, style: .continuous),
                  width: arm, height: arm, fontSize: 17)
    }
}

// MARK: - 類比搖桿
struct AnalogStick: View {
    let state: GamepadState
    let isLeft: Bool

    private let well: CGFloat = 136
    private let knob: CGFloat = 66
    private let travel: CGFloat = 32
    private let reach: CGFloat = 46
    @State private var isDown = false
    @GestureState private var isTracking = false

    private var directions: [StickDirection] { isLeft ? StickDirection.left : StickDirection.right }

    var body: some View {
        let type = state.controllerType
        let vector = state.stick(isLeft: isLeft)
        let active = vector != .zero

        ZStack {
            Circle()
                .fill(type.isLightShell ? Color(red: 0.30, green: 0.31, blue: 0.36) : Color(white: 0.07))
                .overlay(Circle().strokeBorder(active ? type.accentColor : .white.opacity(0.14), lineWidth: active ? 3 : 1.5))

            Circle()
                .fill(active ? type.accentColor : Color(white: 0.24))
                .overlay(Circle().inset(by: 7).strokeBorder(.white.opacity(0.18), lineWidth: 2))
                .overlay(
                    Text(isLeft ? "L" : "R")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                )
                .frame(width: knob, height: knob)
                .shadow(color: .black.opacity(state.remoteOptimized ? 0 : 0.5), radius: 5, y: 3)
                .offset(x: vector.x * travel, y: vector.y * travel)
                .animation(state.remoteOptimized ? nil : .interactiveSpring(response: 0.14, dampingFraction: 0.75), value: vector)

            if !state.isEditing { rim }
        }
        .frame(width: well, height: well)
        .contentShape(Circle())
        .gesture(drag)
        .onChange(of: isTracking) { _, tracking in
            if !tracking && isDown { isDown = false; state.endStick(isLeft: isLeft, wasTap: false) }
        }
        .overlay { if state.isEditing { editKeys } }
        .accessibilityElement(children: state.isEditing ? .contain : .ignore)
        .accessibilityLabel(isLeft ? "左搖桿" : "右搖桿")
    }

    /// 邊緣的方向提示：手柄模式顯示圓點，其他模式顯示對應按鍵。
    private var rim: some View {
        ForEach(directions, id: \.self) { d in
            Group {
                if state.labelMode == .gamepad {
                    Circle().frame(width: 5, height: 5)
                } else {
                    Text(KeyCatalog.shortName(state.keyCode(for: .stick(d))))
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                }
            }
            .foregroundStyle(.white.opacity(0.75))
            .offset(x: d.unit.x * 54, y: d.unit.y * 54)
            .allowsHitTesting(false)
        }
    }

    private var editKeys: some View {
        ZStack {
            ForEach(directions, id: \.self) { d in
                let capturing = state.capturing == .stick(d)
                Button { state.beginCapture(.stick(d)) } label: {
                    Text(KeyCatalog.shortName(state.keyCode(for: .stick(d))))
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .minimumScaleFactor(0.5)
                        .frame(width: 40, height: 40)
                        .background(capturing ? Color.orange : Color(white: 0.16), in: Circle())
                        .overlay(Circle().strokeBorder(.orange, style: StrokeStyle(lineWidth: 2, dash: [5, 4])))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(state.controllerType.title(for: .stick(d)))
                .offset(x: d.unit.x * 46, y: d.unit.y * 46)
            }
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTracking) { _, tracking, _ in tracking = true }
            .onChanged { value in
                isDown = true
                let dx = value.location.x - well / 2, dy = value.location.y - well / 2
                let distance = hypot(dx, dy)
                // 點在正中央視為沒有推動
                guard distance > 6 else { state.moveStick(isLeft: isLeft, to: .zero); return }
                let scale = 1 / max(distance, reach)
                state.moveStick(isLeft: isLeft, to: StickVector(x: dx * scale, y: dy * scale))
            }
            .onEnded { value in
                isDown = false
                let center = hypot(value.location.x - well / 2, value.location.y - well / 2) < 16
                state.endStick(isLeft: isLeft, wasTap: center)
            }
    }
}
