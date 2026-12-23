import AppKit
import Observation

/// 按鈕上要顯示的文字。
enum LabelMode: String, CaseIterable, Identifiable, Sendable {
    case gamepad, keyboard, both
    var id: String { rawValue }
    var title: String {
        switch self {
        case .gamepad: return "手柄"
        case .keyboard: return "鍵盤"
        case .both: return "兩者"
        }
    }
}

/// 可以指定為輸出目標的 App。
struct OutputApp: Hashable, Identifiable, Sendable {
    let id: String
    let name: String

    // 名稱會隨系統語言改變，只比對識別碼。
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

@MainActor
@Observable
final class GamepadState {
    // MARK: 設定 (自動儲存)
    var controllerType: ControllerType { didSet { releaseAll(); store.set(controllerType.rawValue, forKey: "controllerType") } }
    var labelMode: LabelMode { didSet { store.set(labelMode.rawValue, forKey: "labelMode") } }
    var keyboardEnabled: Bool {
        willSet { if !newValue { releaseAll() } }
        didSet { store.set(keyboardEnabled, forKey: "keyboardEnabled") }
    }
    var dsuEnabled: Bool { didSet { store.set(dsuEnabled, forKey: "dsuEnabled"); applyDSU() } }
    var alwaysOnTop: Bool { didSet { store.set(alwaysOnTop, forKey: "alwaysOnTop"); onAlwaysOnTopChanged?(alwaysOnTop) } }
    var runInBackground: Bool { didSet { store.set(runInBackground, forKey: "runInBackground") } }
    /// 遠端最佳化：關閉動畫與陰影，減少遠端桌面需要傳送的畫面變化。
    var remoteOptimized: Bool { didSet { store.set(remoteOptimized, forKey: "remoteOptimized") } }
    /// 每次按下至少維持的毫秒數，避免遠端的快速點擊被遊戲漏掉。
    var minimumHoldMS: Double { didSet { store.set(minimumHoldMS, forKey: "minimumHoldMS") } }
    /// 點一下按住、再點一下放開。
    var latchMode: Bool { didSet { releaseAll(); store.set(latchMode, forKey: "latchMode") } }
    /// 極簡顯示：只留下手柄本體，視窗其餘部分透明。
    var minimalMode: Bool {
        didSet {
            guard minimalMode != oldValue else { return }
            store.set(minimalMode, forKey: "minimalMode")
            if minimalMode { isEditing = false }
            onMinimalModeChanged?(minimalMode)
        }
    }
    private(set) var bindings: [String: UInt16] = [:]
    /// 指定的輸出目標；nil 代表送到最前面的 App。
    var outputApp: OutputApp? {
        willSet { if newValue != outputApp { releaseAll() } }
        didSet {
            store.set(outputApp?.id, forKey: "outputAppID")
            store.set(outputApp?.name, forKey: "outputAppName")
            refreshApps()
        }
    }

    /// 按下手柄時先把指定的 App 切到最前面；給在背景會忽略鍵盤的遊戲使用。
    var bringToFront: Bool { didSet { store.set(bringToFront, forKey: "bringToFront") } }

    // MARK: 即時狀態
    private(set) var pressedButtons: Set<GamepadButton> = []
    private(set) var leftStick: StickVector = .zero
    private(set) var rightStick: StickVector = .zero
    private(set) var accessibilityGranted = false
    private(set) var dsuClientCount = 0
    private(set) var dsuFailed = false
    private(set) var frontAppName: String?
    private(set) var runningApps: [OutputApp] = []
    /// 指定的 App 目前的 PID；沒有開啟時為 nil。
    private(set) var outputPID: pid_t?
    var isEditing = false {
        didSet {
            guard isEditing != oldValue else { return }
            if isEditing { releaseAll() } else { endCapture() }
            onEditingChanged?(isEditing)
        }
    }
    private(set) var capturing: InputTarget?

    let updater = Updater()
    let dsuPort: UInt16 = 26760
    @ObservationIgnored var onAlwaysOnTopChanged: ((Bool) -> Void)?
    @ObservationIgnored var onEditingChanged: ((Bool) -> Void)?
    @ObservationIgnored var onMinimalModeChanged: ((Bool) -> Void)?
    /// 極簡顯示時縮放視窗；參數為倍率。
    @ObservationIgnored var onResize: ((Double) -> Void)?
    @ObservationIgnored var onHide: (() -> Void)?
    @ObservationIgnored var onOpenSettings: (() -> Void)?
    @ObservationIgnored private let engine = InputOutputEngine()
    @ObservationIgnored private let store = UserDefaults.standard
    @ObservationIgnored private var pressedAt: [String: ContinuousClock.Instant] = [:]
    @ObservationIgnored private var pendingRelease: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var keyMonitor: Any?

    init() {
        store.register(defaults: [
            "keyboardEnabled": true, "dsuEnabled": true, "alwaysOnTop": true, "runInBackground": true,
            "remoteOptimized": true, "minimumHoldMS": 80.0, "latchMode": false, "minimalMode": false,
            "bringToFront": false
        ])
        controllerType = ControllerType(rawValue: store.string(forKey: "controllerType") ?? "") ?? .xbox
        labelMode = LabelMode(rawValue: store.string(forKey: "labelMode") ?? "") ?? .both
        keyboardEnabled = store.bool(forKey: "keyboardEnabled")
        dsuEnabled = store.bool(forKey: "dsuEnabled")
        alwaysOnTop = store.bool(forKey: "alwaysOnTop")
        runInBackground = store.bool(forKey: "runInBackground")
        remoteOptimized = store.bool(forKey: "remoteOptimized")
        minimumHoldMS = store.double(forKey: "minimumHoldMS")
        latchMode = store.bool(forKey: "latchMode")
        minimalMode = store.bool(forKey: "minimalMode")
        bringToFront = store.bool(forKey: "bringToFront")

        if let id = store.string(forKey: "outputAppID") {
            outputApp = OutputApp(id: id, name: store.string(forKey: "outputAppName") ?? id)
        }

        let saved = store.dictionary(forKey: "bindings") as? [String: Int]
        for target in InputTarget.all {
            // 存 -1 代表使用者刻意清除。
            let code = saved?[target.id] ?? Int(target.defaultKeyCode)
            bindings[target.id] = UInt16(exactly: code)
        }

        engine.onDSUStatusUpdate = { [weak self] clients, bound in
            Task { @MainActor in
                guard let self else { return }
                if self.dsuClientCount != clients { self.dsuClientCount = clients }
                if self.dsuFailed == bound { self.dsuFailed = !bound }
            }
        }
        refreshAccessibility(prompt: false)
        refreshApps()
        applyDSU()
    }

    // MARK: - 輸出目標
    /// App 開啟、結束或切換到前景時呼叫。
    func refreshApps() {
        let me = ProcessInfo.processInfo.processIdentifier
        let front = NSWorkspace.shared.frontmostApplication
        frontAppName = front?.processIdentifier == me ? nil : front?.localizedName

        var pids: [String: pid_t] = [:]
        var apps: [OutputApp] = []
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular && app.processIdentifier != me && !app.isTerminated {
            guard let id = app.bundleIdentifier ?? app.executableURL?.path else { continue }
            if pids[id] == nil { apps.append(OutputApp(id: id, name: app.localizedName ?? id)) }
            // 同一個 App 開了好幾份時，沿用原本的那一份。
            if pids[id] == nil || app.processIdentifier == outputPID { pids[id] = app.processIdentifier }
        }
        runningApps = apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let pid = outputApp.flatMap { pids[$0.id] }
        if pid != outputPID { outputPID = pid }
    }

    /// 目標就在最前面時走一般途徑，直接讀取鍵盤狀態的遊戲也收得到；在背景時才直接送進該程式。
    private var route: InputOutputEngine.Route? {
        guard outputApp != nil else { return .front }
        guard let outputPID else { return nil }
        return NSWorkspace.shared.frontmostApplication?.processIdentifier == outputPID ? .front : .process(outputPID)
    }

    private func applyDSU() {
        dsuFailed = false
        dsuClientCount = 0
        dsuEnabled ? engine.startDSUServer(port: dsuPort) : engine.stopDSUServer()
    }

    // MARK: - 權限
    func refreshAccessibility(prompt: Bool) {
        let granted = engine.checkAccessibilityPermission(prompt: prompt)
        if granted != accessibilityGranted { accessibilityGranted = granted }
    }

    func requestAccessibility() {
        refreshAccessibility(prompt: true)
        if !accessibilityGranted,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - 按鈕輸入
    func isPressed(_ button: GamepadButton) -> Bool { pressedButtons.contains(button) }

    /// 滑鼠或觸控在按鈕上按下 / 放開。
    func touch(_ button: GamepadButton, down: Bool) {
        if isEditing {
            if down { beginCapture(.button(button)) }
            return
        }
        if latchMode {
            if down { setButton(button, pressed: !isPressed(button)) }
            return
        }
        let id = button.rawValue
        if down {
            if let pending = pendingRelease.removeValue(forKey: id) {
                pending.cancel()
                setButton(button, pressed: false) // 連點時仍要是兩次獨立的按下
            }
            pressedAt[id] = .now
            setButton(button, pressed: true)
        } else {
            release(id) { $0.setButton(button, pressed: false) }
        }
    }

    /// 輔助使用動作等「一次點擊」。
    func tap(_ button: GamepadButton) {
        touch(button, down: true)
        touch(button, down: false)
    }

    private func release(_ id: String, action: @escaping @MainActor (GamepadState) -> Void) {
        let held = pressedAt[id].map { ContinuousClock.now - $0 } ?? .zero
        let remaining = Duration.milliseconds(minimumHoldMS) - held
        guard remaining > .zero else { action(self); return }
        pendingRelease[id]?.cancel()
        pendingRelease[id] = Task { [weak self] in
            try? await Task.sleep(for: remaining)
            guard !Task.isCancelled, let self else { return }
            self.pendingRelease[id] = nil
            action(self)
        }
    }

    private func setButton(_ button: GamepadButton, pressed: Bool) {
        guard isPressed(button) != pressed else { return }
        if pressed { pressedButtons.insert(button) } else { pressedButtons.remove(button) }
        sendKey(.button(button), down: pressed)
        syncDSU()
    }

    // MARK: - 搖桿輸入
    func stick(isLeft: Bool) -> StickVector { isLeft ? leftStick : rightStick }

    func moveStick(isLeft: Bool, to vector: StickVector) {
        guard !isEditing else { return }
        let id = isLeft ? "ls" : "rs"
        pendingRelease.removeValue(forKey: id)?.cancel()
        if stick(isLeft: isLeft) == .zero { pressedAt[id] = .now }
        setStick(isLeft: isLeft, vector)
    }

    /// 放開搖桿；鎖定模式下會停在原位，原地點一下才回中。
    func endStick(isLeft: Bool, wasTap: Bool) {
        guard !isEditing, !latchMode || wasTap else { return }
        release(isLeft ? "ls" : "rs") { $0.setStick(isLeft: isLeft, .zero) }
    }

    private func setStick(isLeft: Bool, _ vector: StickVector) {
        let old = stick(isLeft: isLeft)
        guard old != vector else { return }
        if isLeft { leftStick = vector } else { rightStick = vector }
        for direction in isLeft ? StickDirection.left : StickDirection.right {
            let was = heldDirections.contains(direction)
            // 放開門檻較低，避免遠端游標抖動時一直重複按放。
            let now = direction.amount(in: vector) > (was ? 0.25 : 0.38)
            guard was != now else { continue }
            if now { heldDirections.insert(direction) } else { heldDirections.remove(direction) }
            sendKey(.stick(direction), down: now)
        }
        syncDSU()
    }
    @ObservationIgnored private var heldDirections: Set<StickDirection> = []

    func releaseAll() {
        pendingRelease.values.forEach { $0.cancel() }
        pendingRelease.removeAll()
        for button in pressedButtons { setButton(button, pressed: false) }
        setStick(isLeft: true, .zero)
        setStick(isLeft: false, .zero)
        engine.releaseAllKeys()
    }

    private func sendKey(_ target: InputTarget, down: Bool) {
        guard keyboardEnabled, let code = bindings[target.id] else { return }
        var route = route
        if down, bringToFront, case .process(let pid) = route, engine.bringToFront(pid) { route = .front }
        engine.setKey(code, down: down, route: route)
    }

    private func syncDSU() {
        guard dsuEnabled else { return }
        engine.updateDSUSnapshot(GamepadSnapshot(
            pressedButtons: pressedButtons, leftStick: leftStick, rightStick: rightStick,
            leftTrigger: isPressed(.l2) ? 1 : 0, rightTrigger: isPressed(.r2) ? 1 : 0
        ))
    }

    // MARK: - 按鍵對應
    func keyCode(for target: InputTarget) -> UInt16? { bindings[target.id] }

    func setBinding(_ code: UInt16?, for target: InputTarget) {
        releaseAll()
        bindings[target.id] = code
        saveBindings()
        if capturing == target { endCapture() }
    }

    func resetBindings() {
        releaseAll()
        endCapture()
        for target in InputTarget.all { bindings[target.id] = target.defaultKeyCode }
        saveBindings()
    }

    /// 與指定項目使用同一個鍵的其他項目 (只看目前手柄有的按鈕)。
    func conflicts(for target: InputTarget) -> [InputTarget] {
        guard let code = bindings[target.id] else { return [] }
        return controllerType.targets.filter { $0 != target && bindings[$0.id] == code }
    }

    private func saveBindings() {
        var out: [String: Int] = [:]
        for target in InputTarget.all { out[target.id] = bindings[target.id].map(Int.init) ?? -1 }
        store.set(out, forKey: "bindings")
    }

    /// 開始等待使用者按下鍵盤按鍵；再次點同一項則取消。
    func beginCapture(_ target: InputTarget) {
        if capturing == target { endCapture(); return }
        releaseAll()
        capturing = target
        NSApp.keyWindow?.makeFirstResponder(nil)
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self, let target = self.capturing else { return event }
            if event.type == .flagsChanged && !KeyCatalog.isModifierPress(event) { return nil }
            self.setBinding(event.keyCode, for: target)
            return nil
        }
    }

    func endCapture() {
        capturing = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    func shutdown() {
        releaseAll()
        engine.stopDSUServer()
    }
}
