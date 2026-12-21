import Foundation

enum USBError: Error, LocalizedError {
    case missing, multiple, rejected, busy, permission
    var errorDescription: String? {
        switch self {
        case .missing: return "Connect a supported Android phone by USB"
        case .multiple: return "Connect only one Android phone"
        case .rejected: return "USB mode unavailable • unlock and reconnect the phone"
        case .busy: return "USB busy • reconnect the phone"
        case .permission: return "Open Tetherfinch on Android and tap Start USB"
        }
    }
}

final class DirectUSB {
    private let handle: OpaquePointer
    private let token = String(UUID().uuidString.prefix(8)) + String(UUID().uuidString.prefix(8))
    private var buffer = [UInt8](repeating: 0, count: 16384)
    private var pos = 0
    private var end = 0
    private var ready = false
    private let lock = NSLock()
    private var ended = false
    private var heartbeat: DispatchSourceTimer?

    static func prepare() throws {
        switch lb_prepare() {
        case 1, 2: return
        case -1: throw USBError.multiple
        case -2: throw USBError.rejected
        default: throw USBError.missing
        }
    }

    init() throws {
        try Self.prepare()
        var opened: OpaquePointer?
        for _ in 0..<40 {
            opened = lb_open()
            if opened != nil { break }
            Thread.sleep(forTimeInterval: 0.2)
        }
        guard let opened else { throw USBError.busy }
        handle = opened
        send("begin")
    }

    deinit {
        stop()
        lb_close(handle)
    }

    private func write(_ command: String) {
        let bytes = Array("\(token) \(command)\n".utf8)
        _ = lb_write(handle, bytes, Int32(bytes.count))
    }
    func send(_ command: String) {
        lock.lock()
        defer { lock.unlock() }
        if !ended { write(command) }
    }
    func stop() {
        lock.lock()
        defer { lock.unlock() }
        if ended { return }
        ended = true
        heartbeat?.cancel()
        write("end")
    }
    private func receive() throws {
        let until = ProcessInfo.processInfo.systemUptime + (ready ? 5 : 60)
        while ProcessInfo.processInfo.systemUptime < until {
            lock.lock()
            let cancelled = ended
            lock.unlock()
            if cancelled { throw Failure.disconnected }
            let n = Int(lb_read(handle, &buffer))
            if n < 0 { throw Failure.disconnected }
            if n == 0 && !ready {
                send("begin")
                continue
            }
            guard n >= 18, buffer.prefix(16).elementsEqual(token.utf8) else { continue }
            pos = 18
            end = pos + Int(buffer[16]) * 256 + Int(buffer[17])
            guard end <= n && end > pos else { throw Failure.malformed }
            if !ready {
                ready = true
                let timer = DispatchSource.makeTimerSource(queue: .global())
                timer.schedule(deadline: .now() + 1, repeating: 1)
                timer.setEventHandler { [weak self] in self?.send("ping") }
                timer.resume()
                lock.lock()
                if ended { timer.cancel() } else { heartbeat = timer }
                lock.unlock()
            }
            return
        }
        if !ready { throw USBError.permission }
        throw Failure.disconnected
    }
    func read(_ n: Int) throws -> [UInt8] {
        var bytes = [UInt8]()
        bytes.reserveCapacity(n)
        while bytes.count < n {
            if pos == end { try receive() }
            let next = min(end, pos + n - bytes.count)
            bytes.append(contentsOf: buffer[pos..<next])
            pos = next
        }
        return bytes
    }
}

// Hold this descriptor for the lifetime of the host, even when waiting for OBS
// demand. The kernel releases the lock on exit, including after a crash.
enum HostLease {
    static func acquire() {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("dev.tetherfinch.host.lock")
            .path
        let fd = open(path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0, flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            fputs("Cannot reserve the camera. Quit the other Tetherfinch host or benchmark first.\n", stderr)
            exit(75)
        }
    }
}
