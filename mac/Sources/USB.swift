import Foundation
import Darwin

// One byte per edge or heartbeat. Require an initial released sample.
final class USB {
    var edge: (Bool) -> Void = { _ in }
    var link: (Bool) -> Void = { _ in }
    var status: (String) -> Void = { _ in }
    private var listener: Int32 = -1, peer: Int32 = -1
    private var last = 0.0
    private var previous: Bool?
    private var timer: Timer?
    func start(setup: Bool = true) {
        listener = socket(AF_INET, SOCK_STREAM, 0)
        var a = sockaddr_in()
        a.sin_len = 16
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = UInt16(43768).bigEndian
        a.sin_addr.s_addr = inet_addr("127.0.0.1")
        var yes: Int32 = 1
        setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &yes, 4)
        let result = withUnsafePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, 16) }
        }
        guard result == 0, fcntl(listener, F_SETFL, O_NONBLOCK) == 0, listen(listener, 2) == 0 else {
            status("USB port unavailable")
            close(listener)
            return
        }
        let t = Timer(timeInterval: 0.008, repeats: true) { [weak self] _ in self?.tick() }
        timer = t
        RunLoop.main.add(t, forMode: .common)
        if setup { DispatchQueue.global(qos: .utility).async { self.watchPhone() } }
    }
    private func drop() {
        close(peer)
        peer = -1
        if previous != nil { link(false) }
        previous = nil
    }
    private func tick() {
        if peer < 0 {
            peer = accept(listener, nil, nil)
            guard peer >= 0 else { return }
            var yes: Int32 = 1
            guard fcntl(peer, F_SETFL, O_NONBLOCK) == 0,
                  setsockopt(peer, SOL_SOCKET, SO_NOSIGPIPE, &yes, 4) == 0,
                  setsockopt(peer, IPPROTO_TCP, TCP_NODELAY, &yes, 4) == 0 else { drop(); return }
            last = now()
        }
        if now() - last > 0.22 { drop(); return }
        var byte: UInt8 = 0
        let n = recv(peer, &byte, 1, 0)
        if n < 0 && (errno == EAGAIN || errno == EINTR) { return }
        guard n == 1, byte == 48 || byte == 49 else { drop(); return }
        let down = byte == 49
        if previous == nil && down { drop(); return }
        var ack: UInt8 = 43
        guard send(peer, &ack, 1, 0) == 1 else { drop(); return }
        last = now()
        if previous == nil { link(true) }
        else if previous != down { edge(down) }
        previous = down
    }
    private func adb(_ args: [String]) -> String? {
        // The polling queue never exits. Drain Foundation temporaries on
        // every call so adb pipes cannot accumulate for the app's lifetime.
        autoreleasepool { runADB(args) }
    }
    private func runADB(_ args: [String]) -> String? {
        let p = Process(), pipe = Pipe()
        defer {
            try? pipe.fileHandleForReading.close()
            try? pipe.fileHandleForWriting.close()
        }
        p.executableURL = URL(fileURLWithPath: Config.adb)
        p.arguments = args
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }
    // Pin the USB transport so plugging in another tablet cannot redirect an install.
    static func galaxy(_ listing: String, model: String = Config.phoneModel) -> String? {
        guard !model.isEmpty else { return nil }
        let targets = listing.split(separator: "\n").compactMap { row -> String? in
            let fields = row.split(whereSeparator: { $0.isWhitespace })
            guard fields.count > 2, fields[1] == "device",
                  fields.contains(where: { $0.hasPrefix("usb:") }),
                  fields.contains(Substring("model:" + model)),
                  let id = fields.first(where: { $0.hasPrefix("transport_id:") }) else { return nil }
            return String(id.dropFirst("transport_id:".count))
        }
        return targets.count == 1 ? targets.first : nil
    }
    private func watchPhone() {
        guard !Config.phoneModel.isEmpty, Config.adb.hasPrefix("/") else {
            DispatchQueue.main.async { self.status("USB setup not configured") }
            return
        }
        var launched = "", message = ""
        func show(_ s: String) {
            if s != message {
                message = s
                DispatchQueue.main.async { self.status(s) }
            }
        }
        while true {
            defer { Thread.sleep(forTimeInterval: 2) }
            guard let list = adb(["devices","-l"]) else { show("adb unavailable"); continue }
            guard let id = Self.galaxy(list) else {
                launched = ""
                show(list.contains("unauthorized") ? "Approve USB on phone" : "Phone • waiting for USB")
                continue
            }
            let target = ["-t",id]
            let name = "localabstract:gameswitch.f1.v1"
            let reverse = adb(target + ["reverse","--list"]) ?? ""
            if !reverse.contains(name + " tcp:43768") {
                guard adb(target + ["reverse","--no-rebind",name,"tcp:43768"]) != nil else {
                    show("USB reverse failed"); continue
                }
            }
            if launched == id { show("Open GameSwitch F1"); continue }
            show("Setting up Phone…")
            guard let apk = Bundle.main.path(forResource: "GameSwitchF1", ofType: "apk") else {
                show("Missing switch APK"); continue
            }
            let pkg = "app.gameswitch.f1"
            if adb(target + ["shell","pm","path",pkg])?.contains("package:") != true {
                guard adb(target + ["install",apk])?.contains("Success") == true else {
                    show("Check phone for install")
                    Thread.sleep(forTimeInterval: 10)
                    continue
                }
            }
            if adb(target + ["shell","am","start","-n",pkg + "/.SwitchActivity"]) != nil {
                launched = id
            }
        }
    }
}
