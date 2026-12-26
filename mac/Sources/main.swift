import SwiftUI
import AVFoundation

final class Model: ObservableObject {
    @Published var controls = Controls()
    @Published var pc = "Waiting for PC"
    @Published var camera: Camera?
    @Published var error = ""
    @Published var focused = false
    @Published var tracking = false
    @Published var running = false
    @Published private(set) var scan: Scan?
    @Published private(set) var awaitingExit = false
    private var menuSession: Bool { requestedAt != nil || scan != nil || awaitingExit }
    @Published private(set) var menuRestricted = false
    private var waitingForWeapons = false
    private var exitWindow = 7.0
    private var requestedAt: Double?, exitAt: Double?
    private var consumed = false, requireNeutral = false
    private var idleOnly: Bool {
        pc == "Disconnected" || pc == "Awaiting reply" ||
        (pc.hasPrefix("Scan ") && scan == nil && !awaitingExit)
    }
    private var last = 0.0
    @Published var usbStatus = "Checking USB…"
    @Published var connected = false
    @Published var suspended = false
    private var local = false, remote = false
    private let usb = USB()
    private let server = Server()
    func start() {
        server.report = { [weak self] in self?.reply($0) }
        server.start()
        usb.status = { [weak self] in self?.usbStatus = $0 }
        usb.edge = { [weak self] in self?.key($0, phone: true) }
        usb.link = { [weak self] up in
            guard let self else { return }
            self.connected = up
            self.suspended = !up
            if !up {
                self.remote = false
                self.release()
            }
            print(up ? "USB F1 connected • neutral" : "USB F1 lost • idle")
            fflush(stdout)
        }
        usb.start()
        let watchdog = Timer(timeInterval: 0.01, repeats: true) { [weak self] _ in
            guard let self else { return }
            let t = now()
            self.tick(t)
        }
        RunLoop.main.add(watchdog, forMode: .common)
    }
    private func tick(_ t: Double) {
        guard menuSession else {
            if tracking && t - last >= 0.22 {
                print("Tracking timeout • idle")
                fflush(stdout)
                release()
            }
            return
        }
        guard focused, !suspended, camera != nil else { release(); return }
        if t - last >= 0.12 { restrictMenu() }
        if let menu = scan, menu.position(t) == nil {
            select(at: t)
        } else if let start = requestedAt, t - start > 0.8 {
            requestedAt = nil
            controls.notice = "No menu reply • Relax, then turn again"
            print("Menu request unconfirmed • PC", pc)
            fflush(stdout)
            finishMenu()
        } else if let start = exitAt, t - start > 0.8 {
            // A delayed Scan reply is not camera loss. Keep input blocked
            // and neutral until the PC acknowledges, within its scan window.
            if t - last >= 0.22 || t - start >= exitWindow {
                print("Menu exit unconfirmed • safety idle")
                fflush(stdout)
                release()
            } else {
                server.update(0, sample: last)
            }
        } else {
            // Refresh only neutral, never a movement bit, independently of Vision.
            server.update(0, sample: t)
        }
    }
    private func restrictMenu() {
        guard !menuRestricted || tracking else { return }
        tracking = false
        menuRestricted = true
        controls.lost()
        requireNeutral = true
    }
    private func finishMenu() {
        requireNeutral = controls.needsRest || menuRestricted
        menuRestricted = false
        // A single missed menu frame locks actions immediately. On exit,
        // restore the normal watchdog deadline, never extend the last sample.
        let age = now() - last
        let live = tracking && age < 0.22
        print("Menu exit • PC", pc, "• tracking", live, "• sample age ms", Int(age * 1000))
        fflush(stdout)
        if age >= 0.22 {
            release()
        } else {
            server.update(0, sample: last)
        }
    }
    private func reply(_ value: String) {
        pc = value
        if value == "Disconnected" || value == "Awaiting reply" {
            release()
            return
        }
        if let menu = Scan(value, at: now()) {
            guard scan == nil, focused, !suspended, camera != nil, controls.phase == .ready else { return }
            if value == "Scan Weapons" {
                // Only W can authorize this transition. Keep the existing
                // tracking lock and consume any switch still down.
                guard awaitingExit, waitingForWeapons else { return }
                waitingForWeapons = false
                awaitingExit = false
                exitAt = nil
            } else {
                guard !awaitingExit, requestedAt != nil || (tracking && now() - last < 0.22) else { return }
                if requestedAt == nil { controls.lost() }
            }
            if now() - last >= 0.12 { restrictMenu() }
            requestedAt = nil
            controls.notice = ""
            requireNeutral = true
            consumed = local || remote
            scan = menu
            server.update(0, sample: now())
        } else if scan != nil || awaitingExit {
            if scan != nil { controls.notice = "PC ended menu • Relax, then turn again" }
            waitingForWeapons = false
            exitAt = nil
            scan = nil
            awaitingExit = false
            finishMenu()
        }
    }
    private func select(at time: Double) {
        guard let menu = scan else { return }
        let code = menu.selection(time)
        if time - last >= 0.12 { restrictMenu() }
        guard code == "X" || (!menuRestricted && tracking) else { return }
        print("Menu", menu.position(time) == nil ? "timeout" : "selection", code)
        fflush(stdout)
        scan = nil
        awaitingExit = true
        waitingForWeapons = code == "W"
        exitWindow = menu.receiverWindow
        exitAt = time
        server.update(0, event: code, sample: time)
    }
    func release() {
        if scan != nil || requestedAt != nil {
            print("Menu interrupted • idle")
            fflush(stdout)
        }
        requestedAt = nil
        menuRestricted = false
        waitingForWeapons = false
        exitAt = nil
        scan = nil
        awaitingExit = false
        consumed = local || remote
        tracking = false; controls.lost()
        server.update(4, sample: now())
    }
    func reset() {
        release()
        let threshold = controls.threshold
        controls = Controls(); controls.threshold = threshold
    }
    func stop() { camera?.stop(); camera = nil; running = false; reset() }
    func enable() {
        guard camera == nil else { return }
        error = ""
        let sensitivity = controls.threshold
        controls = Controls(saved: Calibration.load())
        controls.threshold = sensitivity
        let cam = Camera()
        camera = cam
        cam.result = { [weak self, weak cam] frame, facePresent, t, problem in
            DispatchQueue.main.async {
                guard let self, let cam, self.camera === cam else { return }
                if !problem.isEmpty { self.stop(); self.error = problem; return }
                if !self.running { self.running = true }
                guard self.focused, !self.suspended else {
                    if self.tracking { self.release() }
                    return
                }
                self.receive(frame, at: t, facePresent: facePresent)
            }
        }
        AVCaptureDevice.requestAccess(for: .video) { granted in
            DispatchQueue.main.async {
                guard self.camera === cam else { return }
                if granted { cam.start() }
                else { self.stop(); self.error = "Camera permission is needed to play." }
            }
        }
    }
    func receive(_ frame: Sample?, at t: Double, facePresent: Bool = false) {
        guard now() - t < 0.22 else { return }
        if menuSession {
            if frame == nil || t - last >= 0.12 { restrictMenu() }
        } else if tracking && t - last >= 0.22 { release() }
        guard let frame else { return }
        accept(frame, at: t)
    }
    func accept(_ frame: Sample, at t: Double) {
        last = t
        tracking = true
        if idleOnly && controls.phase == .ready {
            server.update(4, sample: t)
        } else if menuSession {
            controls.observePanel(frame, at: t)
            if !controls.needsRest { menuRestricted = false }
        } else {
            let finishing = controls.phase == .returning
            let event = controls.feed(frame, t)
            if event == "C" {
                requestedAt = now()
                consumed = local || remote
                controls.held = false
                print("Menu requested • PC", pc)
                fflush(stdout)
            }
            if finishing { controls.calibration?.save() }
            if !controls.needsRest { requireNeutral = false }
            server.update(controls.bits, event: event, sample: t)
        }
    }
    func key(_ pressed: Bool, phone: Bool = false) {
        let wasDown = local || remote
        if phone { remote = pressed } else { local = pressed }
        guard wasDown != (local || remote) else { return }
        if consumed {
            if !pressed { consumed = false }
            return
        }
        guard focused else { return }
        if menuSession {
            consumed = pressed
            if pressed { select(at: now()) }
            return
        }
        if suspended {
            if !phone && pressed { suspended = false }
            return
        }
        if controls.phase == .ready && (idleOnly || requireNeutral) {
            consumed = pressed
            return
        }
        if !pressed {
            // Ignore the release of a menu, camera or calibration press.
            guard controls.held else { return }
            controls.held = false
        }
        else if camera == nil { enable(); return }
        else if tracking { controls.press() }
        server.update(tracking ? controls.bits : 4, sample: last)
    }
    func focus(_ value: Bool) {
        focused = value
        if !value {
            print("Window inactive • idle")
            fflush(stdout)
            local = false
            release()
        }
    }
    var modeLabel: String {
        switch pc {
        case "Fight": return "Fight • On foot"
        case "Reverse": return "Drive • Reversing"
        case "Walk", "Drive": return "Mode • " + pc
        default: return "PC • " + pc
        }
    }
    var cameraStatus: String {
        if camera == nil { return "Camera off" }
        if !running { return "Starting camera…" }
        if suspended { return "Camera on • USB lost" }
        if !focused { return "Camera on • Inactive" }
        if !tracking { return "Camera on • Finding face" }
        return "Camera on • Face detected"
    }
    var prompt: String {
        if suspended { return "Open GameSwitch F1 or tap Mac F1" }
        if camera == nil { return "Press F1 to start camera" }
        if !focused { return "Paused • Return to GameSwitch" }
        if !tracking { return "Keep one face in view" }
        if waitingForWeapons { return "Opening Weapons…" }
        if awaitingExit || idleOnly { return "Waiting for PC" }
        if requestedAt != nil { return "Opening actions…" }
        switch controls.phase {
        case .saved: return "Using saved setup • F1 to recalibrate"
        case .neutral: return "Tap F1 and move naturally at rest"
        case .resting: return "Relax • No need to keep still"
        case .turnPrompt: return "Tap F1, then sweep right and back"
        case .measuring: return "Sweep gently right and back"
        case .returning: return "Relax back • F1 to redo setup"
        case .ready:
            if controls.commandLocked { return "\(Controls.commandLabel) reached • Relax to reset" }
            if controls.needsRest { return "Face forward to enable steering" }
            return controls.turning ? "Turning right" : "Ready to play"
        }
    }
}
struct Preview: NSViewRepresentable {
    let camera: Camera
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        let layer = AVCaptureVideoPreviewLayer(session: camera.session)
        layer.videoGravity = .resizeAspectFill
        if let c = layer.connection, c.isVideoMirroringSupported {
            c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = true
        }
        v.layer = layer; v.wantsLayer = true
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {}
}
struct Panel: View {
    @ObservedObject var model: Model
    var body: some View {
        // Keep the same AVCaptureVideoPreviewLayer attached across every
        // menu transition. Only its visibility and interactivity change.
        ZStack {
            dashboard
                .opacity(model.scan == nil ? 1 : 0)
                .allowsHitTesting(model.scan == nil)
                .accessibilityHidden(model.scan != nil)
            if let scan = model.scan {
                ActionPanel(scan: scan, restricted: model.menuRestricted, tracking: model.tracking)
                    .frame(minWidth: 820, maxWidth: .infinity, minHeight: 610, maxHeight: .infinity)
                    .background(.black)
            }
        }.preferredColorScheme(.dark)
    }
    @ViewBuilder private var dashboard: some View {
        let c = model.controls
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("GameSwitch").bold()
                Spacer()
                Text(model.modeLabel)
                    .font(.system(size: 30, weight: .bold)).foregroundStyle(.mint)
            }.font(.system(size: 26))
            Text(model.prompt).font(.system(size: 36, weight: .bold)).minimumScaleFactor(0.7)
            HStack(spacing: 24) {
                Group {
                    if model.running, let camera = model.camera { Preview(camera: camera).id(ObjectIdentifier(camera)) }
                    else { Image(systemName: "video.slash").font(.system(size: 64)).foregroundStyle(.mint) }
                }.frame(width: 336, height: 210).background(.white.opacity(0.07)).clipShape(RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 12) {
                    Text(model.cameraStatus)
                    Text(model.connected ? "Phone • USB connected" : model.usbStatus)
                        .foregroundStyle(model.connected ? Color.mint : Color.secondary)
                    Text(c.held ? "F1 held" : "F1 released")
                    Text(String(format: "Turn %.0f%%", (100 * c.shift).rounded(.towardZero)))
                        .foregroundStyle(c.shift >= Controls.commandThreshold ? Color.mint : Color.primary)
                    Text(String(format: "Steer at %.0f%%", 100 * c.activation))
                }.monospacedDigit()
            }
            Text(model.error.isEmpty ? (c.notice.isEmpty ? (c.phase == .ready ? "Keep this window active." : "Use an easy turn for 100%. Leave room for \(Controls.commandLabel). Never strain.") : c.notice) : model.error)
                .foregroundStyle(.mint).fontWeight(.semibold)
            HStack {
                Text("Easier turn")
                Slider(value: $model.controls.threshold, in: 0.2...0.8, step: 0.02).accessibilityLabel("Steering sensitivity")
                Text("Larger turn")
            }
            VStack(alignment: .leading, spacing: 5) {
                if model.pc == "Fight" {
                    Text("Tap F1 to attack. Hold F1 for left. Turn your face to steer right.").bold()
                    Text("Turn to \(Controls.commandLabel) to stop and open Walk actions. Relax to reset.")
                    Text("Release F1 after selecting Fight. Tap again to attack.")
                } else {
                    Text("Tap and release F1 to start. Hold to go left while moving. Turn right to steer.")
                    Text("One \(Controls.commandLabel) turn stops or brakes and opens actions. Relax to reset.")
                    Text("Release F1, then tap on the highlight to select, including vehicle entry or exit.")
                    Text("Stopped? Hold F1 for 2 seconds to switch Walk / Drive.").bold()
                }
            }.font(.system(size: 19))
            HStack {
                Button(model.camera == nil ? "Start camera" : "Stop camera") {
                    if model.camera == nil { model.enable() } else { model.stop() }
                }.buttonStyle(.borderedProminent).tint(.teal)
                Button("Recalibrate") { model.reset() }.disabled(model.camera == nil)
                Spacer()
                Text("Camera images stay on this Mac.").font(.system(size: 17))
            }.controlSize(.large)
        }.padding(32).frame(minWidth: 820, minHeight: 610)
        .font(.system(size: 22)).background(Color(red: 0.045, green: 0.09, blue: 0.13))
    }
}
final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = Model()
    var window: NSWindow!
    var monitor: Any?
    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0,y: 0,width: 860,height: 650), styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
        window.title = "GameSwitch"
        window.contentView = NSHostingView(rootView: Panel(model: model))
        window.delegate = self
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        model.start()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown,.keyUp]) { [self] e in
            guard window.isKeyWindow, e.keyCode == 122 else { return e }
            if e.type == .keyDown && !e.modifierFlags.intersection([.command,.control,.option]).isEmpty { return e }
            if !e.isARepeat { model.key(e.type == .keyDown) }
            return nil
        }
    }
    func windowDidBecomeKey(_ notification: Notification) { model.focus(true) }
    func windowDidResignKey(_ notification: Notification) { model.focus(false) }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { model.stop() }
}
let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
