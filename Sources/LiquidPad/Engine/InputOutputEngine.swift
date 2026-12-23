import ApplicationServices
import Darwin
import Foundation

struct GamepadSnapshot: Sendable {
    var pressedButtons: Set<GamepadButton> = []
    var leftStick: StickVector = .zero
    var rightStick: StickVector = .zero
    var leftTrigger: Double = 0
    var rightTrigger: Double = 0
}

@MainActor
final class InputOutputEngine {
    /// 按鍵要送到哪裡。
    enum Route: Equatable { case front, process(pid_t) }

    /// 每個鍵目前被幾個輸入按住；多個按鈕共用同一鍵時，全部放開才送出 key up。
    /// 放開一定送到當初按下的地方，否則切換視窗後按鍵會卡住。
    private var heldKeys: [UInt16: (count: Int, route: Route)] = [:]
    private let dsuServer = DSUCemuhookServer()

    /// (連線中的模擬器數量, 連接埠是否成功開啟)
    var onDSUStatusUpdate: (@Sendable (Int, Bool) -> Void)? {
        didSet { dsuServer.onStatusUpdate = onDSUStatusUpdate }
    }

    func checkAccessibilityPermission(prompt: Bool) -> Bool {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt" as CFString: prompt] as CFDictionary)
    }

    /// `route` 為 nil 時不送出新的按下，但仍會放開已按住的鍵。
    func setKey(_ keyCode: UInt16, down: Bool, route: Route?) {
        if down {
            if let held = heldKeys[keyCode] {
                heldKeys[keyCode] = (held.count + 1, held.route)
            } else if let route {
                heldKeys[keyCode] = (1, route)
                post(keyCode, down: true, to: route)
            }
        } else if let held = heldKeys[keyCode] {
            heldKeys[keyCode] = held.count == 1 ? nil : (held.count - 1, held.route)
            if held.count == 1 { post(keyCode, down: false, to: held.route) }
        }
    }

    /// 把 App 切到最前面。一般的 activate() 在自己不是前景 App 時會被系統忽略，所以走輔助使用。
    func bringToFront(_ pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        return AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue) == .success
    }

    func releaseAllKeys() {
        for (keyCode, held) in heldKeys { post(keyCode, down: false, to: held.route) }
        heldKeys.removeAll()
    }

    private func post(_ keyCode: UInt16, down: Bool, to route: Route) {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(keyCode), keyDown: down)
        switch route {
        case .front: event?.post(tap: .cghidEventTap)
        case .process(let pid): event?.postToPid(pid)
        }
    }

    func startDSUServer(port: UInt16) {
        dsuServer.start(port: port)
    }

    func stopDSUServer() {
        dsuServer.stop()
    }

    func updateDSUSnapshot(_ snapshot: GamepadSnapshot) {
        dsuServer.updateSnapshot(snapshot)
    }
}

// MARK: - Cemuhook DSU UDP Server (Port 26760)
// Natively supported by Ryujinx, Dolphin, Cemu, PCSX2, RPCS3, Citra, etc.
final class DSUCemuhookServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.liquidpad.dsu.server", qos: .userInteractive)
    private let lock = NSLock()
    private var snapshot = GamepadSnapshot()

    private var socketFD: Int32 = -1
    private var isRunning = false
    private var readSource: DispatchSourceRead?
    private var streamTimer: DispatchSourceTimer?

    private struct ClientEntry {
        var addr: sockaddr_in
        var lastSeen: Date
    }
    private var clients: [String: ClientEntry] = [:]
    private var packetCounter: UInt32 = 0
    private let serverID: UInt32 = UInt32.random(in: 1...UInt32.max)

    var onStatusUpdate: (@Sendable (Int, Bool) -> Void)?

    func updateSnapshot(_ newSnapshot: GamepadSnapshot) {
        lock.lock()
        snapshot = newSnapshot
        lock.unlock()
        queue.async { [weak self] in
            self?.broadcastPadData()
        }
    }

    func start(port: UInt16) {
        queue.async { [weak self] in
            guard let self, !self.isRunning else { return }

            let fd = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
            guard fd >= 0 else { return }

            var reuse: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

            var addr = sockaddr_in()
            addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = port.bigEndian
            addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

            let bindResult = withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }

            guard bindResult == 0 else {
                Darwin.close(fd)
                self.onStatusUpdate?(0, false)
                return
            }

            self.socketFD = fd
            self.isRunning = true

            let readSrc = DispatchSource.makeReadSource(fileDescriptor: fd, queue: self.queue)
            readSrc.setEventHandler { [weak self] in
                self?.handleIncomingPacket()
            }
            readSrc.resume()
            self.readSource = readSrc

            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now(), repeating: .milliseconds(16)) // ~60Hz
            timer.setEventHandler { [weak self] in
                self?.pruneAndBroadcast()
            }
            timer.resume()
            self.streamTimer = timer
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self, self.isRunning else { return }
            self.isRunning = false
            self.streamTimer?.cancel()
            self.streamTimer = nil
            self.readSource?.cancel()
            self.readSource = nil
            if self.socketFD >= 0 {
                Darwin.close(self.socketFD)
                self.socketFD = -1
            }
            self.clients.removeAll()
        }
    }

    private func handleIncomingPacket() {
        guard socketFD >= 0 else { return }
        var buffer = [UInt8](repeating: 0, count: 1024)
        var clientAddr = sockaddr_in()
        var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)

        let bytesRead = withUnsafeMutablePointer(to: &clientAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.recvfrom(socketFD, &buffer, buffer.count, 0, sockPtr, &addrLen)
            }
        }
        guard bytesRead >= 20 else { return }
        // Verify magic "DSUC"
        guard buffer[0] == 0x44, buffer[1] == 0x53, buffer[2] == 0x55, buffer[3] == 0x43 else { return }

        let msgType = readUInt32LE(buffer, offset: 16)
        switch msgType {
        case 0x00100000: // Protocol version
            sendVersionResponse(to: clientAddr)
        case 0x00100001: // Connected controllers info
            let count = Int(readInt32LE(buffer, offset: 20))
            let slotsToReport = max(1, min(count, 4))
            for i in 0..<slotsToReport {
                let slot: UInt8 = (24 + i < bytesRead) ? buffer[24 + i] : UInt8(i)
                sendControllerInfo(slot: slot, to: clientAddr)
            }
        case 0x00100002: // Subscribe to pad data
            let key = "\(clientAddr.sin_addr.s_addr):\(clientAddr.sin_port)"
            let isNew = clients[key] == nil
            clients[key] = ClientEntry(addr: clientAddr, lastSeen: Date())
            sendPadData(to: clientAddr)
            if isNew { onStatusUpdate?(clients.count, true) }
        default:
            break
        }
    }

    private func pruneAndBroadcast() {
        let now = Date()
        let before = clients.count
        clients = clients.filter { now.timeIntervalSince($0.value.lastSeen) < 5.0 }
        if clients.count != before {
            onStatusUpdate?(clients.count, true)
        }
        guard !clients.isEmpty else { return }
        broadcastPadData()
    }

    private func broadcastPadData() {
        guard socketFD >= 0, !clients.isEmpty else { return }
        for entry in clients.values {
            sendPadData(to: entry.addr)
        }
    }

    private func sendVersionResponse(to addr: sockaddr_in) {
        var packet = makeHeader(payloadLength: 8)
        writeUInt32LE(&packet, offset: 16, value: 0x00100000)
        writeUInt16LE(&packet, offset: 20, value: 1001)
        finalizeAndSend(&packet, to: addr)
    }

    private func sendControllerInfo(slot: UInt8, to addr: sockaddr_in) {
        var packet = makeHeader(payloadLength: 16)
        writeUInt32LE(&packet, offset: 16, value: 0x00100001)
        packet[20] = slot
        packet[21] = (slot == 0) ? 2 : 0 // 2 = Connected, 0 = Disconnected
        packet[22] = (slot == 0) ? 2 : 0 // 2 = Full Gyro
        packet[23] = (slot == 0) ? 1 : 0 // 1 = USB
        // MAC address (6 bytes)
        packet[24] = 0xAA; packet[25] = 0xBB; packet[26] = 0xCC
        packet[27] = 0xDD; packet[28] = 0xEE; packet[29] = slot
        packet[30] = (slot == 0) ? 0x05 : 0x00 // Battery full
        packet[31] = 0x00
        finalizeAndSend(&packet, to: addr)
    }

    private func sendPadData(to addr: sockaddr_in) {
        lock.lock()
        let state = snapshot
        lock.unlock()

        packetCounter &+= 1

        var packet = makeHeader(payloadLength: 84) // Total 100 bytes
        writeUInt32LE(&packet, offset: 16, value: 0x00100002)
        packet[20] = 0 // Slot 0
        packet[21] = 2 // Connected
        packet[22] = 2 // Full Gyro
        packet[23] = 1 // USB
        packet[24] = 0xAA; packet[25] = 0xBB; packet[26] = 0xCC
        packet[27] = 0xDD; packet[28] = 0xEE; packet[29] = 0x00
        packet[30] = 0x05 // Battery Full
        packet[31] = 1    // Active

        writeUInt32LE(&packet, offset: 32, value: packetCounter)

        // Buttons bitmask 1 (offset 36): Share, L3, R3, Options, DpadUp, DpadRight, DpadDown, DpadLeft
        var btn1: UInt8 = 0
        if state.pressedButtons.contains(.select)    { btn1 |= (1 << 0) }
        if state.pressedButtons.contains(.l3)        { btn1 |= (1 << 1) }
        if state.pressedButtons.contains(.r3)        { btn1 |= (1 << 2) }
        if state.pressedButtons.contains(.start)     { btn1 |= (1 << 3) }
        if state.pressedButtons.contains(.dpadUp)    { btn1 |= (1 << 4) }
        if state.pressedButtons.contains(.dpadRight) { btn1 |= (1 << 5) }
        if state.pressedButtons.contains(.dpadDown)  { btn1 |= (1 << 6) }
        if state.pressedButtons.contains(.dpadLeft)  { btn1 |= (1 << 7) }
        packet[36] = btn1

        // Buttons bitmask 2 (offset 37): L2, R2, L1, R1, North(Triangle), East(Circle), South(Cross), West(Square)
        var btn2: UInt8 = 0
        if state.pressedButtons.contains(.l2) || state.leftTrigger > 0.5  { btn2 |= (1 << 0) }
        if state.pressedButtons.contains(.r2) || state.rightTrigger > 0.5 { btn2 |= (1 << 1) }
        if state.pressedButtons.contains(.l1)    { btn2 |= (1 << 2) }
        if state.pressedButtons.contains(.r1)    { btn2 |= (1 << 3) }
        if state.pressedButtons.contains(.north) { btn2 |= (1 << 4) }
        if state.pressedButtons.contains(.east)  { btn2 |= (1 << 5) }
        if state.pressedButtons.contains(.south) { btn2 |= (1 << 6) }
        if state.pressedButtons.contains(.west)  { btn2 |= (1 << 7) }
        packet[37] = btn2

        packet[38] = state.pressedButtons.contains(.home) ? 1 : 0
        packet[39] = state.pressedButtons.contains(.touchpad) ? 1 : 0

        // Analog sticks (0...255, center 128). Note DSU Y-axis: 255 = up, 0 = down
        packet[40] = toAxisByte(state.leftStick.x)
        packet[41] = toAxisByte(-state.leftStick.y)
        packet[42] = toAxisByte(state.rightStick.x)
        packet[43] = toAxisByte(-state.rightStick.y)

        // Analog D-pad & face buttons (offsets 44..55)
        packet[44] = state.pressedButtons.contains(.dpadLeft) ? 255 : 0
        packet[45] = state.pressedButtons.contains(.dpadDown) ? 255 : 0
        packet[46] = state.pressedButtons.contains(.dpadRight) ? 255 : 0
        packet[47] = state.pressedButtons.contains(.dpadUp) ? 255 : 0
        packet[48] = state.pressedButtons.contains(.west) ? 255 : 0
        packet[49] = state.pressedButtons.contains(.south) ? 255 : 0
        packet[50] = state.pressedButtons.contains(.east) ? 255 : 0
        packet[51] = state.pressedButtons.contains(.north) ? 255 : 0
        packet[52] = state.pressedButtons.contains(.r1) ? 255 : 0
        packet[53] = state.pressedButtons.contains(.l1) ? 255 : 0
        packet[54] = UInt8(clamping: Int(state.rightTrigger * 255.0))
        packet[55] = UInt8(clamping: Int(state.leftTrigger * 255.0))

        // Timestamp microseconds (offset 68, 8 bytes)
        let micros = UInt64(Date().timeIntervalSince1970 * 1_000_000)
        writeUInt64LE(&packet, offset: 68, value: micros)

        finalizeAndSend(&packet, to: addr)
    }

    private func toAxisByte(_ normalized: Double) -> UInt8 {
        let clamped = max(-1.0, min(1.0, normalized))
        return UInt8(clamping: Int(((clamped + 1.0) * 0.5) * 255.0))
    }

    private func makeHeader(payloadLength: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 16 + payloadLength)
        bytes[0] = 0x44; bytes[1] = 0x53; bytes[2] = 0x55; bytes[3] = 0x53 // "DSUS"
        writeUInt16LE(&bytes, offset: 4, value: 1001)
        writeUInt16LE(&bytes, offset: 6, value: UInt16(payloadLength))
        writeUInt32LE(&bytes, offset: 12, value: serverID)
        return bytes
    }

    private func finalizeAndSend(_ packet: inout [UInt8], to addr: sockaddr_in) {
        writeUInt32LE(&packet, offset: 8, value: 0)
        let crc = Self.crc32(packet)
        writeUInt32LE(&packet, offset: 8, value: crc)

        var target = addr
        _ = withUnsafePointer(to: &target) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.sendto(socketFD, packet, packet.count, 0, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
    }

    private static func crc32(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                if (crc & 1) != 0 {
                    crc = (crc >> 1) ^ 0xEDB8_8320
                } else {
                    crc >>= 1
                }
            }
        }
        return ~crc
    }

    private func readUInt32LE(_ bytes: [UInt8], offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    private func readInt32LE(_ bytes: [UInt8], offset: Int) -> Int32 {
        Int32(bitPattern: readUInt32LE(bytes, offset: offset))
    }

    private func writeUInt16LE(_ bytes: inout [UInt8], offset: Int, value: UInt16) {
        bytes[offset] = UInt8(value & 0xFF)
        bytes[offset + 1] = UInt8((value >> 8) & 0xFF)
    }

    private func writeUInt32LE(_ bytes: inout [UInt8], offset: Int, value: UInt32) {
        bytes[offset] = UInt8(value & 0xFF)
        bytes[offset + 1] = UInt8((value >> 8) & 0xFF)
        bytes[offset + 2] = UInt8((value >> 16) & 0xFF)
        bytes[offset + 3] = UInt8((value >> 24) & 0xFF)
    }

    private func writeUInt64LE(_ bytes: inout [UInt8], offset: Int, value: UInt64) {
        for i in 0..<8 {
            bytes[offset + i] = UInt8((value >> (i * 8)) & 0xFF)
        }
    }
}
