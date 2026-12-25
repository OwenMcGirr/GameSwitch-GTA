import Foundation
import Darwin

func now() -> Double { ProcessInfo.processInfo.systemUptime }

final class Server {
    private let queue = DispatchQueue(label: "GameSwitch.network", qos: .userInitiated)
    private lazy var timer = DispatchSource.makeTimerSource(queue: queue)
    private var listener: Int32 = -1, peer: Int32 = -1
    private var lastSend = 0.0, lastReply = 0.0, retry = 0.0, freshUntil = 0.0
    private var lastIdle: Bool?
    private var bits = 4, buffer = Data(), status = ""
    var report: (String) -> Void = { _ in }
    private func show(_ value: String) {
        guard status != value else { return }
        status = value
        print("PC — \(value)")
        fflush(stdout)
        DispatchQueue.main.async { self.report(value) }
    }
    func start() {
        timer.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(1))
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
    }
    func update(_ value: Int, event: String = "-", sample: Double) {
        queue.async {
            self.freshUntil = sample + 0.22
            let changed = self.bits != value
            self.bits = value
            if changed || event != "-" { self.sendFrame(event) }
        }
    }
    private func listenForPC() {
        retry = now() + 2
        guard let address = Config.address(Config.bindIP),
              Config.address(Config.peerIP) != nil else {
            show("Check GS_MAC_IP and GS_PC_IP")
            return
        }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        var a = sockaddr_in()
        a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = UInt16(43766).bigEndian
        a.sin_addr.s_addr = address
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, 4)
        let result = withUnsafePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, 16) }
        }
        guard result == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0, listen(fd, 4) == 0 else {
            show("Cannot listen — " + String(cString: strerror(errno)))
            close(fd)
            return
        }
        listener = fd
        show("Waiting for PC")
    }
    private func drop() {
        bits = 4
        freshUntil = 0
        close(peer)
        peer = -1
        buffer.removeAll()
        show("Disconnected")
    }
    static func frame(bits: Int, event: String = "-", idle: Bool = false) -> String {
        return "GS1 \(idle ? 4 : bits) \(idle ? "-" : event)\n"
    }
    private func sendFrame(_ event: String = "-", initial: Bool = false) {
        guard peer >= 0 else { return }
        lastSend = now()
        let idle = initial || lastSend >= freshUntil || bits == 4
        if lastIdle != idle {
            lastIdle = idle
            let reason = initial ? "connection" : bits == 4 ? "app idle" : idle ? "sample expired" : "active"
            print("GS1", reason, "• PC", status)
            fflush(stdout)
        }
        let line = Self.frame(bits: bits, event: event, idle: idle)
        let count = line.utf8.count
        if line.withCString({ send(peer, $0, count, 0) }) != count { drop() }
    }
    private func tick() {
        let t = now()
        if listener < 0 && t >= retry { listenForPC() }
        guard listener >= 0 else { return }
        var a = sockaddr_in(), len: socklen_t = 16
        let fd = withUnsafeMutablePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { accept(listener, $0, &len) }
        }
        if fd >= 0 {
            var yes: Int32 = 1
            if a.sin_addr.s_addr == Config.address(Config.peerIP), peer < 0,
               fcntl(fd, F_SETFL, O_NONBLOCK) == 0,
               setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, 4) == 0,
               setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &yes, 4) == 0 {
                peer = fd
                lastReply = t
                show("Awaiting reply")
                sendFrame(initial: true)
            } else { close(fd) }
        }
        guard peer >= 0 else { return }
        var bytes = [UInt8](repeating: 0, count: 1024)
        let n = recv(peer, &bytes, bytes.count, 0)
        if n == 0 || (n < 0 && errno != EAGAIN && errno != EINTR) || t - lastReply > 2 {
            drop()
            return
        }
        if n > 0 {
            buffer.append(contentsOf: bytes.prefix(n))
            while let end = buffer.firstIndex(of: 10) {
                let line = String(decoding: buffer[..<end], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                buffer.removeSubrange(...end)
                if ["Mac connected","GTA waiting","Walk","Drive","Scan Walk","Scan Drive","Reverse","Fight","Football","Menu","Disconnected"].contains(line) {
                    lastReply = t
                    show(line)
                }
            }
            if buffer.count > 256 { drop(); return }
        }
        if bits != 4 && t >= freshUntil { bits = 4; sendFrame() }
        else if t - lastSend >= 0.059 { sendFrame() }
    }
}
