import SwiftUI

struct ContentView: View {
    @Bindable var state: GamepadState

    static let background = Color(red: 0.105, green: 0.115, blue: 0.14)

    var body: some View {
        Group {
            if state.minimalMode {
                ControllerBodyView(state: state)
                    .padding(8)
                    .frame(minWidth: 360, minHeight: 250)
            } else {
                full
            }
        }
        .tint(state.controllerType.accentColor)
        .environment(\.colorScheme, .dark)
        .transaction { if state.remoteOptimized { $0.animation = nil } }
    }

    private var full: some View {
        VStack(spacing: 0) {
            toolbar.padding(.horizontal, 16).padding(.vertical, 10)
            if state.isEditing { editBanner } else if state.keyboardEnabled && !state.accessibilityGranted { permissionBanner }
            ControllerBodyView(state: state).padding(.horizontal, 20).padding(.vertical, 14)
            statusBar
        }
        .frame(minWidth: 780, minHeight: 540)
        .background(Self.background)
    }

    private var toolbar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Picker("手柄", selection: $state.controllerType) {
                ForEach(ControllerType.allCases) { Text($0.displayName).tag($0) }
            }
            .frame(maxWidth: 300)

            Spacer(minLength: 0)

            VStack(spacing: 4) {
                Text("顯示方式")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Picker("顯示方式", selection: $state.labelMode) {
                    ForEach(LabelMode.allCases) { Text($0.title).tag($0) }
                }
            }
            .frame(width: 180)
            .help("按鈕上要顯示手柄標示、鍵盤按鍵，或兩者都顯示")

            Toggle(isOn: $state.isEditing) { Label("編輯按鍵", systemImage: "keyboard") }
                .toggleStyle(.button)

            Button { state.minimalMode = true } label: { Label("極簡顯示", systemImage: "gamecontroller.fill") }
                .help("只顯示手柄，隱藏視窗其他部分")

            Button { state.onOpenSettings?() } label: { Label("設定", systemImage: "gearshape.fill").labelStyle(.iconOnly) }
                .help("設定")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .labelStyle(.titleAndIcon)
        .controlSize(.large)
    }

    private var editBanner: some View {
        HStack {
            if let target = state.capturing {
                Text("「\(state.controllerType.title(for: target))」：請按下鍵盤按鍵").bold()
                Spacer()
                KeyMenu(state: state, target: target, title: "從清單選擇").fixedSize()
                Button("取消") { state.endCapture() }
            } else {
                Text("點手柄按鈕，再按鍵盤按鍵")
                Spacer()
                Button("完成") { state.isEditing = false }
            }
        }
        .banner(.orange)
    }

    private var permissionBanner: some View {
        HStack {
            Label("需要「輔助使用」權限才能輸出按鍵", systemImage: "exclamationmark.triangle.fill")
            Spacer()
            Button("前往開啟") { state.requestAccessibility() }
        }
        .banner(.yellow)
    }

    private var statusBar: some View {
        HStack(spacing: 16) {
            Menu {
                OutputPicker(state: state).pickerStyle(.inline)
                if state.outputApp != nil {
                    Divider()
                    Toggle("按下時切到該 App", isOn: $state.bringToFront)
                }
            } label: {
                Label(outputTitle, systemImage: outputMissing ? "exclamationmark.triangle.fill" : "arrow.right.circle.fill")
                    .labelStyle(.titleAndIcon)
                    .lineLimit(1)
            }
            .fixedSize()
            .tint(outputMissing ? .orange : nil)
            .help("選擇按鍵要送到哪個 App；指定後，遊戲在背景也能操作")
            // 待命時不顯示，只在連線或出錯時提示。
            if state.dsuEnabled && (state.dsuFailed || state.dsuClientCount > 0) {
                Label(state.dsuFailed ? "DSU 連接埠被占用" : "DSU 已連線",
                      systemImage: "antenna.radiowaves.left.and.right")
                    .foregroundStyle(state.dsuFailed ? .orange : .green)
                    .lineLimit(1)
            }
            updateStatus
            Spacer(minLength: 0)
            Toggle("點按鎖定", isOn: $state.latchMode).help("點一下按住，再點一下放開；適合無法同時按多個按鈕的遠端操作")
            Toggle("置頂", isOn: $state.alwaysOnTop)
            Button("全部放開") { state.releaseAll() }
        }
        .toggleStyle(.checkbox)
        .font(.system(size: 13))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.black.opacity(0.25))
    }

    private var outputMissing: Bool { state.outputApp != nil && state.outputPID == nil }

    private var outputTitle: String {
        if let app = state.outputApp { return outputMissing ? "\(app.name) 未開啟" : "只輸出到：\(app.name)" }
        return state.frontAppName.map { "輸出到：\($0)" } ?? "選擇輸出 App"
    }

    /// 只在有新版本時出現。
    @ViewBuilder
    private var updateStatus: some View {
        if let release = state.updater.release {
            switch state.updater.phase {
            case .installing:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("正在更新…")
                }
            case .failed(let message):
                Button("更新失敗，手動下載") { state.updater.openReleasePage() }
                    .help(message)
            default:
                Button("更新到 \(release.version)") { state.updater.install() }
                    .buttonStyle(.borderedProminent)
                    .help("下載並安裝新版本，完成後會自動重新開啟")
            }
        }
    }
}

private extension View {
    func banner(_ color: Color) -> some View {
        font(.system(size: 13))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 42)
            .background(color.opacity(0.22), in: RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal, 16)
    }
}

/// 選擇按鍵要送到哪個 App。
struct OutputPicker: View {
    @Bindable var state: GamepadState

    var body: some View {
        Picker("輸出到", selection: $state.outputApp) {
            Text("最前面的 App").tag(OutputApp?.none)
            Divider()
            if let app = state.outputApp, !state.runningApps.contains(app) {
                Text("\(app.name)（未開啟）").tag(Optional(app))
            }
            ForEach(state.runningApps) { Text($0.name).tag(Optional($0)) }
        }
    }
}

/// 從清單挑按鍵；給遠端無法直接送出的按鍵使用。
struct KeyMenu: View {
    let state: GamepadState
    let target: InputTarget
    var title = "選擇"

    var body: some View {
        Menu(title) {
            ForEach(KeyCatalog.groups) { group in
                Menu(group.id) {
                    ForEach(group.keys, id: \.code) { key in
                        Button(key.name) { state.setBinding(key.code, for: target) }
                    }
                }
            }
            Divider()
            Button("恢復預設（\(KeyCatalog.name(target.defaultKeyCode))）") {
                state.setBinding(target.defaultKeyCode, for: target)
            }
            Button("清除") { state.setBinding(nil, for: target) }
        }
    }
}
