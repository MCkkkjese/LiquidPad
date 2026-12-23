import SwiftUI

/// 手柄外殼輪廓。
struct ControllerSilhouette: InsettableShape {
    var isRetro: Bool
    var inset: CGFloat = 0

    func inset(by amount: CGFloat) -> ControllerSilhouette {
        ControllerSilhouette(isRetro: isRetro, inset: inset + amount)
    }

    func path(in full: CGRect) -> Path {
        let rect = full.insetBy(dx: inset, dy: inset)
        if isRetro {
            return RoundedRectangle(cornerRadius: rect.height * 0.46, style: .circular).path(in: rect)
        }
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
        var p = Path()
        p.move(to: pt(0.24, 0.02))
        p.addLine(to: pt(0.76, 0.02))
        p.addCurve(to: pt(0.945, 0.24), control1: pt(0.86, 0.02), control2: pt(0.915, 0.08))
        p.addCurve(to: pt(0.998, 0.80), control1: pt(0.975, 0.40), control2: pt(1.0, 0.62))
        p.addCurve(to: pt(0.90, 1.0), control1: pt(0.997, 0.93), control2: pt(0.96, 1.0))
        p.addCurve(to: pt(0.73, 0.89), control1: pt(0.83, 1.0), control2: pt(0.80, 0.89))
        p.addLine(to: pt(0.27, 0.89))
        p.addCurve(to: pt(0.10, 1.0), control1: pt(0.20, 0.89), control2: pt(0.17, 1.0))
        p.addCurve(to: pt(0.002, 0.80), control1: pt(0.04, 1.0), control2: pt(0.003, 0.93))
        p.addCurve(to: pt(0.055, 0.24), control1: pt(0.0, 0.62), control2: pt(0.025, 0.40))
        p.addCurve(to: pt(0.24, 0.02), control1: pt(0.085, 0.08), control2: pt(0.14, 0.02))
        p.closeSubpath()
        return p
    }
}

/// 整支手柄。以固定畫布排版，再等比例縮放填滿可用空間。
struct ControllerBodyView: View {
    let state: GamepadState

    private var type: ControllerType { state.controllerType }
    private var canvas: CGSize { type == .retro ? CGSize(width: 760, height: 364) : CGSize(width: 780, height: 518) }
    private var bodySize: CGSize { type == .retro ? CGSize(width: 740, height: 310) : CGSize(width: 760, height: 440) }

    var body: some View {
        GeometryReader { geo in
            let scale = min(geo.size.width / canvas.width, geo.size.height / canvas.height, 1.8)
            ZStack(alignment: .bottom) {
                shoulders.frame(maxHeight: .infinity, alignment: .top)
                ZStack {
                    shell
                    switch type {
                    case .xbox, .switchPro: asymmetric
                    case .playstation: symmetric
                    case .retro: retro
                    }
                    if state.minimalMode { MinimalControls(state: state).offset(y: type == .retro ? 104 : 146) }
                }
                .frame(width: bodySize.width, height: bodySize.height)
            }
            .frame(width: canvas.width, height: canvas.height)
            .scaleEffect(scale)
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private var shell: some View {
        let shape = ControllerSilhouette(isRetro: type == .retro)
        return shape
            .fill(LinearGradient(colors: type.shellColors, startPoint: .top, endPoint: .bottom))
            .contentShape(shape)
            .gesture(WindowDragGesture(), isEnabled: state.minimalMode)
            .allowsWindowActivationEvents(true)
            .overlay(shape.strokeBorder(.white.opacity(type.isLightShell ? 0.7 : 0.14), lineWidth: 1.5))
            .shadow(color: .black.opacity(state.remoteOptimized ? 0 : 0.45), radius: 22, y: 12)
    }

    // MARK: 肩鍵
    private var shoulders: some View {
        HStack {
            shoulder(trigger: .l2, bumper: .l1)
            Spacer()
            shoulder(trigger: .r2, bumper: .r1)
        }
        .padding(.horizontal, 92)
    }

    private func shoulder(trigger: GamepadButton, bumper: GamepadButton) -> some View {
        VStack(spacing: 6) {
            if type != .retro { wide(trigger, width: 150, height: 42) }
            wide(bumper, width: 190, height: type == .retro ? 60 : 42)
        }
    }

    private func wide(_ button: GamepadButton, width: CGFloat, height: CGFloat) -> some View {
        PadButton(state: state, button: button, shape: RoundedRectangle(cornerRadius: 14, style: .continuous),
                  width: width, height: height, fontSize: 17, horizontal: true)
    }

    // MARK: 版面
    private var asymmetric: some View {
        ZStack {
            AnalogStick(state: state, isLeft: true).offset(x: -238, y: -84)
            DPad(state: state).offset(x: -116, y: 78)
            faceButtons.offset(x: 238, y: -84)
            AnalogStick(state: state, isLeft: false).offset(x: 116, y: 78)

            round(.home, 56, 24).offset(y: -140)
            round(.select, 44, 15).offset(x: -58, y: -76)
            round(.start, 44, 15).offset(x: 58, y: -76)
            if type == .switchPro { round(.touchpad, 44, 14).offset(y: -58) }
            round(.l3, 46, 14).offset(x: -258, y: 44)
            round(.r3, 46, 14).offset(x: 258, y: 44)
        }
    }

    private var symmetric: some View {
        ZStack {
            DPad(state: state).offset(x: -238, y: -84)
            AnalogStick(state: state, isLeft: true).offset(x: -112, y: 88)
            faceButtons.offset(x: 238, y: -84)
            AnalogStick(state: state, isLeft: false).offset(x: 112, y: 88)

            PadButton(state: state, button: .touchpad, shape: RoundedRectangle(cornerRadius: 16, style: .continuous),
                      width: 200, height: 92, fontSize: 13).offset(y: -128)
            round(.select, 40, 14).offset(x: -130, y: -170)
            round(.start, 40, 14).offset(x: 130, y: -170)
            round(.home, 50, 20).offset(y: 20)
            round(.l3, 46, 14).offset(x: -236, y: 52)
            round(.r3, 46, 14).offset(x: 236, y: 52)
        }
    }

    private var retro: some View {
        ZStack {
            DPad(state: state).offset(x: -235)
            faceButtons.offset(x: 235)
            wide(.select, width: 88, height: 40).offset(x: -52, y: 22)
            wide(.start, width: 88, height: 40).offset(x: 52, y: 22)
            wide(.home, width: 88, height: 34).offset(y: -44)
        }
    }

    private var faceButtons: some View {
        ZStack {
            round(.north, 64, 23).offset(y: -56)
            round(.south, 64, 23).offset(y: 56)
            round(.west, 64, 23).offset(x: -56)
            round(.east, 64, 23).offset(x: 56)
        }
    }

    private func round(_ button: GamepadButton, _ size: CGFloat, _ font: CGFloat) -> some View {
        PadButton(state: state, button: button, shape: Circle(), width: size, height: size, fontSize: font)
    }
}

/// 極簡顯示時留在手柄上的兩個小按鈕：回到完整視窗，以及常用選單。
private struct MinimalControls: View {
    @Bindable var state: GamepadState

    private var needsPermission: Bool { state.keyboardEnabled && !state.accessibilityGranted }

    var body: some View {
        HStack(spacing: 6) {
            Button { state.minimalMode = false } label: { icon("macwindow") }
                .buttonStyle(.plain)
                .help("回到完整視窗")
                .accessibilityLabel("結束極簡顯示")

            Menu {
                if needsPermission {
                    Button("需要輔助使用權限…") { state.requestAccessibility() }
                    Divider()
                }
                if state.updater.phase == .available, let release = state.updater.release {
                    Button("更新到 \(release.version)") { state.updater.install() }
                    Divider()
                }
                Button("放大") { state.onResize?(1.15) }
                Button("縮小") { state.onResize?(1 / 1.15) }
                Divider()
                Picker("手柄樣式", selection: $state.controllerType) {
                    ForEach(ControllerType.allCases) { Text($0.displayName).tag($0) }
                }
                Picker("顯示方式", selection: $state.labelMode) {
                    ForEach(LabelMode.allCases) { Text($0.title).tag($0) }
                }
                OutputPicker(state: state)
                Toggle("點按鎖定", isOn: $state.latchMode)
                Button("全部放開") { state.releaseAll() }
                Divider()
                Button("設定…") { state.onOpenSettings?() }
                Button("隱藏手柄") { state.onHide?() }
                Button("結束極簡顯示") { state.minimalMode = false }
            } label: {
                icon(needsPermission ? "exclamationmark" : "ellipsis")
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("選單")
        }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 34, height: 34)
            .background(needsPermission && name == "exclamationmark" ? Color.orange : .black.opacity(0.45), in: Circle())
            .contentShape(Circle())
    }
}
