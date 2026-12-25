import Foundation

// Safe defaults for local study. Set environment variables before launching
// the executable, or change the defaults here and rebuild your local copy.
enum Config {
    static let bindIP = ProcessInfo.processInfo.environment["GS_MAC_IP"] ?? "127.0.0.1"
    static let peerIP = ProcessInfo.processInfo.environment["GS_PC_IP"] ?? "127.0.0.1"
    static let phoneModel = ProcessInfo.processInfo.environment["GS_PHONE_MODEL"] ?? ""
    static let adb = ProcessInfo.processInfo.environment["GS_ADB"] ?? ""

    static func address(_ value: String) -> in_addr_t? {
        var ip = in_addr()
        guard inet_pton(AF_INET, value, &ip) == 1, ip.s_addr != 0,
              ip.s_addr != INADDR_NONE else { return nil }
        return ip.s_addr
    }
}
