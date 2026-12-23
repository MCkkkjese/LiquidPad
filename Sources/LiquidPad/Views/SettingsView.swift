import SwiftUI

struct SettingsView: View {
    @Bindable var state: GamepadState

    var body: some View {
        TabView {
            Tab("按鍵對應", systemImage: "keyboard") { KeyMapSettings(state: state) }
            Tab("一般", systemImage: "gearshape") { general }
            Tab("遠端使用", systemImage: "display") { remote }
            Tab("關於", systemImage: "info.circle") { about }
        }
        .padding(.top, 10)
        .frame(minWidth: 560, minHeight: 520)
    }

    private var general: some View {
        Form {
            Section("外觀") {
                Picker("手柄樣式", selection: $state.controllerType) {
                    ForEach(ControllerType.allCases) { Text($0.displayName).tag($0) }
                }
                Picker("顯示方式", selection: $state.labelMode) {
                    ForEach(LabelMode.allCases) { Text($0.title).tag($0) }
                }
                Toggle("視窗保持在最上層", isOn: $state.alwaysOnTop)
            }
            Section("輸出") {
                Toggle("鍵盤輸出", isOn: $state.keyboardEnabled)
                OutputPicker(state: state)
                if state.outputApp != nil {
                    Toggle(isOn: $state.bringToFront) {
                        Text("按下時切到該 App")
                        Text("有些遊戲在背景會忽略鍵盤，沒反應時請開啟。")
                    }
                }
                LabeledContent("輔助使用權限") {
                    if state.accessibilityGranted {
                        Text("已授權").foregroundStyle(.green)
                    } else {
                        Button("開啟權限設定") { state.requestAccessibility() }
                    }
                }
                Toggle(isOn: $state.dsuEnabled) {
                    Text("DSU 模擬器輸出")
                    Text("在 Ryujinx、Dolphin、Cemu 等模擬器中連線到 127.0.0.1:\(String(state.dsuPort))，可使用真正的類比搖桿。")
                }
            }
            Section("背景") {
                Toggle(isOn: $state.runInBackground) {
                    Text("關閉視窗後繼續在背景執行")
                    Text("可從選單列的手柄圖示重新開啟視窗。")
                }
            }
        }
        .formStyle(.grouped)
    }

    private var about: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 112, height: 112)
                .accessibilityHidden(true)
            Text("LiquidPad").font(.system(size: 26, weight: .bold)).padding(.top, 6)
            Text("版本 \(state.updater.currentVersion)").foregroundStyle(.secondary).padding(.top, 2)
            Form {
                Section("GitHub") {
                    LabeledContent("作者") { Link("MCkkkjese", destination: URL(string: "https://github.com/MCkkkjese")!) }
                    LabeledContent("專案") { Link("MCkkkjese/LiquidPad", destination: URL(string: "https://github.com/MCkkkjese/LiquidPad")!) }
                }
                updates
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
        .padding(.top, 20)
    }

    private var updates: some View {
        @Bindable var updater = state.updater
        return Section("更新") {
            Toggle("自動檢查更新", isOn: $updater.autoCheck)
            LabeledContent("軟體更新") {
                switch updater.phase {
                case .checking: Text("正在檢查…")
                case .installing: Text("正在更新…")
                case .available: Button("更新到 \(updater.release?.version ?? "")") { updater.install() }
                case .failed(let message):
                    HStack {
                        Text(message).foregroundStyle(.orange)
                        Button("手動下載") { updater.openReleasePage() }
                        Button("重試") { updater.release == nil ? updater.check(manual: true) : updater.install() }
                    }
                case .idle, .upToDate:
                    HStack {
                        if updater.phase == .upToDate { Text("已是最新版本") }
                        Button("檢查更新") { updater.check(manual: true) }
                    }
                }
            }
        }
    }

    private var remote: some View {
        Form {
            Section {
                Toggle(isOn: $state.remoteOptimized) {
                    Text("低流量畫面")
                    Text("關閉動畫與陰影，讓遠端桌面的畫面更新更快、更清楚。")
                }
                Toggle(isOn: $state.latchMode) {
                    Text("點按鎖定")
                    Text("點一下按住，再點一下放開；搖桿會停在推到的位置，點中央回正。適合只有一個游標、無法同時按多個按鈕時使用。")
                }
                LabeledContent {
                    HStack {
                        Slider(value: $state.minimumHoldMS, in: 0...200, step: 10).frame(width: 200)
                        Text("\(Int(state.minimumHoldMS)) 毫秒").monospacedDigit().frame(width: 70, alignment: .trailing)
                    }
                } label: {
                    Text("最短按住時間")
                    Text("遠端點擊常常太短，遊戲會漏掉。若按鍵沒反應，請調高。")
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct KeyMapSettings: View {
    let state: GamepadState

    private static let sections: [(String, [GamepadButton])] = [
        ("主要按鈕", [.south, .east, .west, .north]),
        ("十字鍵", [.dpadUp, .dpadDown, .dpadLeft, .dpadRight]),
        ("肩鍵與扳機", [.l1, .r1, .l2, .r2]),
        ("其他", [.l3, .r3, .select, .start, .home, .touchpad])
    ]

    var body: some View {
        VStack(spacing: 0) {
            Form {
                ForEach(Self.sections, id: \.0) { title, buttons in
                    Section(title) {
                        ForEach(buttons.filter(state.controllerType.buttons.contains)) { row(.button($0)) }
                    }
                }
                if state.controllerType.hasAnalogSticks {
                    Section("左搖桿") { ForEach(StickDirection.left, id: \.self) { row(.stick($0)) } }
                    Section("右搖桿") { ForEach(StickDirection.right, id: \.self) { row(.stick($0)) } }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Text("點一下按鍵欄位，再按鍵盤上的按鍵。").foregroundStyle(.secondary)
                Spacer()
                Button("全部恢復預設") { state.resetBindings() }
            }
            .padding(12)
        }
        .onDisappear { state.endCapture() }
    }

    private func row(_ target: InputTarget) -> some View {
        let type = state.controllerType
        let capturing = state.capturing == target
        let conflicts = state.conflicts(for: target)
        return LabeledContent {
            HStack(spacing: 8) {
                Button { state.beginCapture(target) } label: {
                    Text(capturing ? "請按鍵…" : KeyCatalog.name(state.keyCode(for: target)))
                        .fontWeight(.semibold)
                        .frame(width: 100)
                }
                .tint(capturing ? .orange : nil)
                .buttonStyle(.bordered)
                KeyMenu(state: state, target: target).frame(width: 76)
            }
        } label: {
            Text(type.title(for: target))
            if !conflicts.isEmpty {
                Text("與\(conflicts.map(type.title(for:)).joined(separator: "、"))使用同一個鍵").foregroundStyle(.orange)
            }
        }
    }
}
