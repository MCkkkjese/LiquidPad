import AppKit
import SwiftUI

/// 不會搶走遊戲焦點的手柄視窗。
final class PadPanel: NSPanel {
    /// 平常不接收鍵盤，否則送出的按鍵會落在手柄自己身上而不是遊戲；只有編輯按鍵時才開啟。
    var acceptsKeyboard = false {
        didSet {
            guard acceptsKeyboard != oldValue, isVisible else { return }
            if acceptsKeyboard {
                makeKey()
            } else if isKeyWindow {
                // 重新排列視窗，把鍵盤焦點還給原本的 App
                orderOut(nil)
                orderFrontRegardless()
            }
        }
    }
    override var canBecomeKey: Bool { acceptsKeyboard }
    override var canBecomeMain: Bool { false }
    override func keyDown(with event: NSEvent) {} // 避免按鍵落在自己身上時發出提示音
}

/// 視窗不在前景時，第一下點擊就要生效。
final class PadHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let state = GamepadState()
    private var panel: PadPanel!
    private var settingsWindow: NSWindow?
    private var statusItem: NSStatusItem!
    private var activity: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 避免 App Nap 讓背景中的手柄輸出變慢
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "手柄輸出")
        setupMainMenu()
        setupStatusItem()
        setupPanel()
        state.onAlwaysOnTopChanged = { [weak self] in self?.applyLevel($0) }
        state.onEditingChanged = { [weak self] in self?.panel.acceptsKeyboard = $0 }
        state.onOpenSettings = { [weak self] in self?.showSettings() }
        observeSystem()
        showPad()
    }

    // MARK: - 視窗
    private func setupPanel() {
        panel = PadPanel(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.title = "LiquidPad"
        panel.titlebarAppearsTransparent = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.backgroundColor = NSColor(ContentView.background)
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
        panel.contentView = PadHostingView(rootView: ContentView(state: state))
        panel.setContentSize(NSSize(width: 900, height: 700))
        panel.center()
        panel.setFrameAutosaveName("PadWindow")
        applyLevel(state.alwaysOnTop)
    }

    private func applyLevel(_ onTop: Bool) {
        panel.level = onTop ? .floating : .normal
        settingsWindow?.level = panel.level
    }

    @objc private func showPad() {
        if panel.isMiniaturized { panel.deminiaturize(nil) }
        panel.orderFrontRegardless()
    }

    /// 手柄視窗平常不是 key window，所以 ⌘W / ⌘M 要自己處理。
    @objc private func closeFrontWindow() { (NSApp.keyWindow ?? panel).performClose(nil) }
    @objc private func minimizeFrontWindow() { (NSApp.keyWindow ?? panel).performMiniaturize(nil) }

    @objc private func togglePad() {
        panel.isVisible ? panel.close() : showPad()
    }

    @objc private func showSettings() {
        state.isEditing = false
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(state: state)))
            window.title = "LiquidPad 設定"
            window.styleMask = [.titled, .closable, .resizable]
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 580, height: 640))
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        settingsWindow?.level = panel.level
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        state.endCapture()
        guard window === panel else { return }
        state.isEditing = false
        state.releaseAll()
        if !state.runInBackground { NSApp.terminate(nil) }
    }

    func windowDidResignKey(_ notification: Notification) {
        state.endCapture()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showPad()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { state.shutdown() }

    // MARK: - 系統狀態
    private func observeSystem() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(frontAppChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        for name in [NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.willSleepNotification] {
            center.addObserver(self, selector: #selector(releaseEverything), name: name, object: nil)
        }
        frontAppChanged()
        Task { [state] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                state.refreshAccessibility(prompt: false)
            }
        }
    }

    @objc private func frontAppChanged() {
        let app = NSWorkspace.shared.frontmostApplication
        state.targetAppName = app?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : app?.localizedName
    }

    @objc private func releaseEverything() { state.releaseAll() }

    // MARK: - 選單
    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "gamecontroller.fill", accessibilityDescription: "LiquidPad")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        add(to: menu, panel.isVisible ? "隱藏手柄" : "顯示手柄", #selector(togglePad))
        add(to: menu, "設定…", #selector(showSettings))
        menu.addItem(.separator())
        add(to: menu, "鍵盤輸出", #selector(toggleKeyboard)).state = state.keyboardEnabled ? .on : .off
        add(to: menu, "DSU 模擬器輸出", #selector(toggleDSU)).state = state.dsuEnabled ? .on : .off
        menu.addItem(.separator())
        menu.addItem(withTitle: "結束 LiquidPad", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    }

    @objc private func toggleKeyboard() { state.keyboardEnabled.toggle() }
    @objc private func toggleDSU() { state.dsuEnabled.toggle() }

    @discardableResult
    private func add(to menu: NSMenu, _ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func setupMainMenu() {
        let app = NSMenu()
        add(to: app, "設定…", #selector(showSettings), key: ",")
        app.addItem(.separator())
        app.addItem(withTitle: "結束 LiquidPad", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let window = NSMenu(title: "視窗")
        add(to: window, "顯示手柄", #selector(showPad), key: "0")
        add(to: window, "縮到最小", #selector(minimizeFrontWindow), key: "m")
        add(to: window, "關閉視窗", #selector(closeFrontWindow), key: "w")

        let main = NSMenu()
        for submenu in [app, window] {
            let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
            item.submenu = submenu
            main.addItem(item)
        }
        NSApp.mainMenu = main
    }
}

@main
struct LiquidPadLauncher {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        // NSApplication 不會保留 delegate，必須確保它活到程式結束
        withExtendedLifetime(delegate) { app.run() }
    }
}
