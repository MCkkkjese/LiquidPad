import AppKit
import CryptoKit
import Observation
import Security

/// 從 GitHub Releases 檢查、下載並安裝新版本。
@MainActor
@Observable
final class Updater {
    enum Phase: Equatable {
        case idle, checking, upToDate, available, installing
        case failed(String)
    }

    struct Release: Equatable, Sendable {
        var version: String
        var downloadURL: URL
        var sha256: String
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private(set) var phase: Phase = .idle
    /// 比目前新的版本；沒有時為 nil。
    private(set) var release: Release?
    var autoCheck: Bool {
        didSet {
            store.set(autoCheck, forKey: "autoCheckUpdates")
            if autoCheck && !oldValue { check() }
        }
    }

    let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    @ObservationIgnored private let store = UserDefaults.standard
    @ObservationIgnored private var loop: Task<Void, Never>?

    nonisolated static let latestAPI = URL(string: "https://api.github.com/repos/MCkkkjese/LiquidPad/releases/latest")!
    nonisolated static let downloadPrefix = "https://github.com/MCkkkjese/LiquidPad/releases/download/"
    nonisolated static let releasePage = URL(string: "https://github.com/MCkkkjese/LiquidPad/releases/latest")!

    init() {
        store.register(defaults: ["autoCheckUpdates": true])
        autoCheck = store.bool(forKey: "autoCheckUpdates")
    }

    /// 啟動時檢查一次，之後每天一次。
    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                if let self, self.autoCheck { self.check() }
                try? await Task.sleep(for: .seconds(24 * 60 * 60))
            }
        }
    }

    /// 自動檢查失敗時不打擾使用者；手動檢查才顯示錯誤。
    func check(manual: Bool = false) {
        guard phase != .checking, phase != .installing else { return }
        phase = .checking
        Task {
            do {
                let latest = try await Self.fetchLatest()
                release = Self.isVersion(latest.version, newerThan: currentVersion) ? latest : nil
                phase = release == nil ? .upToDate : .available
            } catch {
                phase = manual ? .failed("無法檢查更新") : release == nil ? .idle : .available
            }
        }
    }

    func install() {
        guard let release, phase != .installing, phase != .checking else { return }
        phase = .installing
        let app = Bundle.main.bundleURL
        let identifier = Bundle.main.bundleIdentifier ?? ""
        Task {
            do {
                try await Self.install(release, replacing: app, identifier: identifier)
                store.set(true, forKey: "justUpdated")
                try Self.relaunchAfterExit(app)
                NSApp.terminate(nil)
            } catch {
                phase = .failed((error as? Failure)?.errorDescription ?? "更新失敗")
            }
        }
    }

    func openReleasePage() { NSWorkspace.shared.open(Self.releasePage) }

    /// App 沒有固定的開發者簽章，更新後系統會把舊的輔助使用授權視為無效，清單中卻仍顯示已開啟。
    /// 更新後第一次啟動時清掉自己的舊紀錄，使用者只要重新允許即可。
    func finishUpdate(accessibilityGranted: Bool) {
        guard store.bool(forKey: "justUpdated") else { return }
        store.removeObject(forKey: "justUpdated")
        guard !accessibilityGranted, let identifier = Bundle.main.bundleIdentifier else { return }
        Task { try? await Self.run("/usr/bin/tccutil", ["reset", "Accessibility", identifier]) }
    }

    // MARK: - 檢查
    nonisolated static func fetchLatest() async throws -> Release {
        var request = URLRequest(url: latestAPI, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure("無法檢查更新") }
        return try parse(data)
    }

    nonisolated static func parse(_ data: Data) throws -> Release {
        struct Payload: Decodable {
            struct Asset: Decodable { var name: String; var browser_download_url: URL; var digest: String? }
            var tag_name: String
            var assets: [Asset]
        }
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        let version = payload.tag_name.hasPrefix("v") ? String(payload.tag_name.dropFirst()) : payload.tag_name
        guard let asset = payload.assets.first(where: { $0.name == "LiquidPad-\(version).dmg" }),
              asset.browser_download_url.absoluteString.hasPrefix(downloadPrefix),
              let digest = asset.digest, digest.hasPrefix("sha256:")
        else { throw Failure("找不到可用的下載檔") }
        return Release(version: version, downloadURL: asset.browser_download_url, sha256: String(digest.dropFirst(7)))
    }

    nonisolated static func isVersion(_ a: String, newerThan b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    // MARK: - 安裝
    /// 下載並確認檔案無誤後才替換；任何一步失敗都會保留原本的 App。
    nonisolated static func install(_ release: Release, replacing app: URL, identifier: String) async throws {
        let files = FileManager.default
        // 直接從 DMG 或「下載項目」開啟時，App 位於唯讀位置，無法原地更新。
        guard !app.path.contains("/AppTranslocation/"), files.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            throw Failure("請先把 LiquidPad 移到「應用程式」")
        }

        let (data, response): (Data, URLResponse)
        do { (data, response) = try await URLSession.shared.data(from: release.downloadURL) } catch { throw Failure("下載失敗") }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure("下載失敗") }
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard hash == release.sha256.lowercased() else { throw Failure("下載檔驗證失敗") }

        // 暫存位置與 App 同一個磁碟，最後的替換才能一次完成。
        let stage = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? files.removeItem(at: stage) }
        let dmg = stage.appending(path: "update.dmg"), mount = stage.appending(path: "mount"), fresh = stage.appending(path: "LiquidPad.app")
        try data.write(to: dmg)
        try files.createDirectory(at: mount, withIntermediateDirectories: true)
        try await run("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path])
        do {
            try await run("/usr/bin/ditto", ["--noextattr", mount.appending(path: "LiquidPad.app").path, fresh.path])
        } catch {
            try? await run("/usr/bin/hdiutil", ["detach", mount.path, "-force"])
            throw error
        }
        try? await run("/usr/bin/hdiutil", ["detach", mount.path, "-force"])

        try verify(fresh, version: release.version, identifier: identifier)
        do { _ = try files.replaceItemAt(app, withItemAt: fresh) } catch { throw Failure("無法替換 App") }
    }

    nonisolated static func verify(_ app: URL, version: String, identifier: String) throws {
        let plist = NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))
        var code: SecStaticCode?
        guard plist?["CFBundleIdentifier"] as? String == identifier,
              plist?["CFBundleShortVersionString"] as? String == version,
              SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate), nil) == errSecSuccess
        else { throw Failure("新版本驗證失敗") }
    }

    nonisolated static func run(_ tool: String, _ arguments: [String]) async throws {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
        guard status == 0 else { throw Failure("無法解開下載檔") }
    }

    /// 等目前的程式完全結束後，再開啟新版本。
    nonisolated static func relaunchAfterExit(_ app: URL) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \"$0\" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open -n \"$1\"",
                             String(ProcessInfo.processInfo.processIdentifier), app.path]
        try process.run()
    }
}
