import Foundation
var c = Controls()
func sample(_ x: Double = 0) -> Sample {
    Sample(yaw: x)
}
@discardableResult func frame(_ t: Double, _ x: Double = 0) -> String {
    c.feed(sample(x),t)
}
func geometry(_ yaw: Double, _ scale: Double, _ tilt: Double, _ offset: Double) -> Double {
    func point(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: offset + scale * (x*cos(tilt) - y*sin(tilt)),
                y: 200 + scale * (x*sin(tilt) + y*cos(tilt)))
    }
    return faceYaw(point(-0.5,0), point(0.5,0), [point(0,0), point(yaw,0.48)])!
}
assert(faceYaw(CGPoint(x:0,y:0), CGPoint(x:0,y:0), []) == nil)
assert(faceYaw(CGPoint(x:0,y:0), CGPoint(x:100,y:0), [CGPoint(x:0,y:0), CGPoint(x:0,y:0)]) == nil)
func rest() {
    c = Controls()
    assert(c.bits == 4)
    c.press()
    for i in 0..<42 { frame(-10+Double(i)/30, i == 0 ? 0.3 : 0) }
    assert(c.phase == .turnPrompt)
}
func turn(_ span: Double) {
    c.press()
    assert(c.phase == .measuring && !c.held)
    for i in 0..<69 { frame(-8+Double(i)/30, span) }
}
rest(); turn(0.001); assert(c.phase == .turnPrompt)
turn(0.08); assert(c.phase == .returning)
func calibrate(_ span: Double) {
    rest(); turn(span)
    frame(-3,span); frame(-2,span)
    assert(c.phase == .returning && c.bits == 4)
    frame(-1); frame(-0.7)
    assert(c.phase == .ready && c.bits == 0)
}
for span in [-0.032, 0.032, -0.15, 0.15] {
    calibrate(span)
    for i in 0..<100 {
        let v = Double(i)
        let yaw = geometry(0, 80+v, sin(v)*0.45, v*8)
        assert(abs(yaw) < 1e-10)
        frame(3+v/30, yaw + span*(v/400 + sin(v)*0.12))
        assert(!c.turning)
    }
    frame(7,-span); frame(7.2,-span); assert(!c.turning)
    frame(8,span); frame(8.09,span); assert(!c.turning)
    frame(8.1,0); assert(!c.turning)
    for i in 0..<300 {
        frame(9+Double(i)/30, geometry(span,120,0.25,Double(i)))
        if i >= 4 { assert(c.turning) }
    }
    frame(19,span*0.45); assert(c.turning)
    frame(19.1,span*0.25); assert(!c.turning)
    frame(20,span); frame(20.2,span); assert(c.turning)
    frame(20.3,.nan); assert(!c.turning)
    frame(21,span); frame(21.3,span); assert(!c.turning)
    frame(22); frame(22.3); frame(23,span); frame(23.2,span)
    assert(c.turning); c.lost(); assert(!c.turning)
}
calibrate(0.1)
c.press()
frame(2.5,0.043); frame(2.7,0.065); frame(2.79,0.065)
assert(c.bits == 1)
frame(2.81,0.065); assert(c.bits == 3)
frame(2.9,0.04); assert(c.bits == 3)
frame(3,0.029); assert(c.bits == 1)
c.lost(); assert(c.bits == 0)
calibrate(0.1)
c.press()
for i in 0...80 {
    let event = frame(Double(i)/30)
    assert(Server.frame(bits: c.bits, event: event) == "GS1 1 -\n")
}
c.held = false
assert(Server.frame(bits: c.bits) == "GS1 0 -\n")
assert(Server.frame(bits: 2, event: "C", idle: true) == "GS1 4 -\n")
for sign in [-1.0, 1.0] {
    for sensitivity in [0.2, 0.56, 0.8] {
        let span = sign * 0.125
        calibrate(span)
        c.threshold = sensitivity
        func send(_ t: Double, _ ratio: Double) -> String {
            let event = frame(t,span * ratio)
            return Server.frame(bits: c.bits, event: event)
        }
        assert(send(0,-1.5) == "GS1 0 -\n")
        assert(send(0.2,-1.5) == "GS1 0 -\n")
        frame(1,span)
        assert(send(1.1,1) == "GS1 2 -\n")
        for i in 0..<40 {
            assert(send(2+Double(i)*0.05, i.isMultiple(of:2) ? 1.11 : 1.09999) == "GS1 2 -\n")
        }
        assert(send(4,1.10) == "GS1 2 -\n")
        assert(send(4.099,1.10) == "GS1 2 -\n")
        assert(send(4.1,1.10) == "GS1 0 C\n")
        for i in 0..<100 { assert(send(5+Double(i)*0.06,1.5) == "GS1 0 -\n") }
        for (i,v) in [1.09999,1.0,0.6,0.1,0.0,0.6,1.5,1.5].enumerated() {
            assert(send(12+Double(i)*0.11,v) == "GS1 0 -\n")
        }
        c.lost()
        assert(send(13,1.5) == "GS1 0 -\n")
        assert(send(13.2,1.5) == "GS1 0 -\n")
        frame(14); frame(14.25)
        assert(!c.needsRest && !c.commandLocked)
        c.press()
        assert(send(15,1.4) == "GS1 1 -\n")
        assert(send(15.1,1.4) == "GS1 1 C\n")
        assert(send(15.3,1) == "GS1 1 -\n")
        c.held = false
        frame(16); frame(16.3)
        frame(17,span*1.4); c.lost()
        assert(send(17.2,1.4) == "GS1 0 -\n")
        assert(send(17.4,1.4) == "GS1 0 -\n")
    }
}
print("Passed calibration, geometry, F1 hold, B/C, threshold, jitter, lockout, tracking and GS1 tests")
for (reply, codes) in [("Scan Walk",["F","S","B","W","V","M","X"]), ("Scan Weapons",["6","8","7","3","9","4","5","2","1","X"]), ("Scan Drive",["R","F","V","M","X"])] {
    let menu = Scan(reply, at: 12345)!
    let windows = ["Scan Drive":7.0, "Scan Walk":9.4, "Scan Weapons":13.0]
    assert(abs(menu.receiverWindow - windows[reply]!) < 0.00001)
    if reply == "Scan Weapons" {
        assert(menu.actions.map { $0.title } == ["Pistol","Assault rifle","SMG","Shotgun","Sniper rifle","Heavy","Special","Melee","Unarmed","Cancel"])
    }
    if reply == "Scan Walk" {
        assert(menu.actions[3].title == "Weapons")
        assert(menu.actions[1].title == "Run")
        assert(menu.actions[2].title == "Fight")
        assert(Server.frame(bits: 0, event: menu.selection(menu.start+0.8)) == "GS1 0 B\n")
        assert(Server.frame(bits: 0, event: menu.selection(menu.start+0.4)) == "GS1 0 S\n")
    }
    for i in 0..<(codes.count*3) {
        let start = menu.start + Double(i)*0.4
        assert(menu.selection(start) == codes[i % codes.count])
        assert(menu.selection(start+0.39999) == codes[i % codes.count])
        assert(menu.position(start)!.pass == i / codes.count + 1)
        assert(abs(menu.position(start+0.2)!.progress - 0.5) < 0.00001)
    }
    let end = menu.start + Double(codes.count)*1.2
    assert(menu.position(end) == nil && menu.selection(end) == "X")
}
assert(Scan("Reverse", at: 0) == nil)
print("Scan boundaries, progress, three passes and all action mappings passed")

let suite = "GameSwitchTests." + UUID().uuidString
let prefs = UserDefaults(suiteName: suite)!
defer { prefs.removePersistentDomain(forName: suite) }
for direction in [-1.0,1.0] {
    for rate in [15,30,60] {
        c = Controls()
        c.press()
        var t = 0.0
        let baseline = 0.04
        let span = direction * 0.14
        let dt = 1.0 / Double(rate)
        while c.phase == .resting {
            let v = t < dt ? -0.65 : baseline + 0.036 * sin(t * 15)
            frame(t,v)
            if t > 0.4 && t < 0.5 { c.lost(); t += 0.2 }
            t += dt
            assert(t < 3)
        }
        assert(c.phase == .turnPrompt)
        c.press()
        let start = t
        while c.phase == .measuring {
            let x = t - start
            let wave = sin(Double.pi * min(1,max(0,(x-0.4)/0.95)))
            let v = baseline + span * wave + 0.006 * cos(x * 35)
            frame(t, x < dt ? direction * -0.7 : v)
            if x > 1.5 && x < 1.6 { c.lost(); t += 0.15 }
            t += dt
            assert(x < 4)
        }
        assert(c.phase == .returning)
        for k in 0..<12 { frame(t+0.03*Double(k),baseline + span*(k == 3 ? 0.62 : 0.22)) }
        assert(c.phase == .ready)
        let saved = c.calibration!
        assert(abs(saved.center-baseline) < 0.012 && abs(saved.span/span - 1) < 0.17)
        saved.save(to:prefs)
        Calibration(center:0,span:0,noise:0).save(to:prefs)
        assert(Calibration.load(from:prefs) == saved)
        c = Controls(saved: Calibration.load(from:prefs))
        assert(c.phase == .saved && c.bits == 4)
        for i in 0..<80 { frame(10+Double(i)/30,saved.center+saved.span) }
        assert(c.phase == .returning && c.bits == 4)
        frame(13,saved.center); frame(13.2,saved.center+0.3*saved.span)
        assert(c.phase == .ready)
        for i in 0..<12 {
            assert(frame(13.4 + Double(i)/30,saved.center + saved.span*1.09999) == "-")
        }
        assert(c.turning)
        frame(14,saved.center + saved.span*1.10)
        assert(frame(14.11,saved.center + saved.span*1.10) == "C")
        assert(frame(15,saved.center + saved.span*1.10) == "-")
        c = Controls(saved:saved)
        c.press()
        assert(c.phase == .resting)
    }
}
print("Moving calibration, brief loss, outliers, reuse and recalibration passed")

// A near-threshold dip or a brief camera gap must not lose a deliberate turn.
for sign in [-1.0,1.0] {
    let span = sign * 0.1
    calibrate(span)
    for i in 0..<50 { assert(frame(Double(i)/30, span*1.09999) == "-") }
    frame(2,span*1.45)
    frame(2.03,span*1.07)
    frame(2.07,span*1.32)
    assert(frame(2.11,span*1.35) == "C")
    c.lost()
    for i in 0..<30 { c.observePanel(sample(span*1.4),at:3+Double(i)/30) }
    assert(c.needsRest && c.bits == 0)
    for i in 0..<30 { c.observePanel(sample(span*0.25),at:4+Double(i)/30) }
    assert(!c.needsRest)
    frame(5,span*1.4); frame(5.04,span*1.32)
    assert(frame(5.18,span*1.34) == "C")
    for i in 0..<100 { assert(frame(6+Double(i)/30, span*1.36) == "-") }
    frame(10);frame(10.2)
    frame(11,span*1.5)
    assert(frame(11.04,span) == "-")
    assert(frame(11.12,span*1.5) == "-")
}
print("Menu dip, gap, held-turn protection and rearm during scan passed")
