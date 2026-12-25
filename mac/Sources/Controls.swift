import Foundation

func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
// Project the low end of the nose bridge onto the eye axis, in inter-eye distances.
// Translation, uniform scale and in-plane rotation cancel in the dot product.
func faceYaw(_ a: CGPoint, _ b: CGPoint, _ bridge: [CGPoint]) -> Double? {
    let dx = b.x - a.x, dy = b.y - a.y
    let d2 = dx*dx + dy*dy
    guard d2.isFinite, d2 > 38*38, dx > 0, bridge.count >= 2 else { return nil }
    func depth(_ p: CGPoint) -> Double { ((p.y-a.y)*dx - (p.x-a.x)*dy)/d2 }
    guard let tip = bridge.max(by: { depth($0) < depth($1) }),
          (0.12...1.2).contains(depth(tip)) else { return nil }
    let yaw = ((tip.x-a.x)*dx + (tip.y-a.y)*dy)/d2 - 0.5
    return abs(yaw) <= 0.8 ? yaw : nil
}

struct Sample {
    let yaw: Double
}
struct Calibration: Codable, Equatable {
    let center, span, noise: Double
    private static let key = "yawCalibration.v1"
    var valid: Bool {
        abs(center) <= 0.8 && noise >= 0 && abs(span) >= max(0.022, 2.4 * noise)
            && abs(center + Controls.commandThreshold * span) <= 0.8
    }
    func save(to defaults: UserDefaults = .standard) {
        guard valid, let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }
    static func load(from defaults: UserDefaults = .standard) -> Calibration? {
        guard let data = defaults.data(forKey: key),
              let value = try? JSONDecoder().decode(Self.self, from: data), value.valid else { return nil }
        return value
    }
}

struct Controls {
    enum Phase { case saved, neutral, resting, turnPrompt, measuring, returning, ready }
    var phase = Phase.neutral
    var threshold = 0.56
    var held = false, turning = false
    var shift = 0.0
    var notice = ""
    private var samples = [Double]()
    private var center = 0.0, span = 1.0, noise = 0.0
    private var previous: Double?, centered: Double?, outside: Double?
    private var elapsed = 0.0
    private var retries = 0
    private(set) var needsRest = true
    static let commandThreshold = 1.10
    static let commandLabel = String(Int((commandThreshold * 100).rounded())) + "%"
    private var moved: Double?
    private var evidence: [(time: Double, high: Bool)] = []
    private(set) var commandLocked = false
    var bits: Int { phase == .ready ? (held ? 1 : 0) + (turning ? 2 : 0) : 4 }
    var calibration: Calibration? {
        guard phase == .ready else { return nil }
        return Calibration(center: center, span: span, noise: noise)
    }
    init(saved: Calibration? = nil) {
        if let saved, saved.valid {
            center = saved.center
            span = saved.span
            noise = saved.noise
            phase = .saved
        }
    }
    mutating func press() {
        notice = ""
        switch phase {
        case .neutral, .saved, .returning:
            retries = 0
            begin(.resting)
        case .turnPrompt:
            begin(.measuring)
        case .ready: held = true
        default: break
        }
    }
    private mutating func begin(_ next: Phase) {
        samples.removeAll()
        previous = nil
        elapsed = 0
        phase = next
        disarm()
    }
    mutating func lost() {
        held = false
        shift = 0
        previous = nil
        disarm()
    }
    var activation: Double { max(threshold, 1.8 * noise / abs(span)) }
    private mutating func checkRest(_ yaw: Double, _ t: Double) {
        // Accept a loose return toward rest, including overshoot to the left.
        let fraction = (yaw - center) / span
        if fraction <= min(activation * 0.9, max(0.40, 1.25 * noise / abs(span))) {
            if let outside, t - outside > 0.09 { centered = nil }
            outside = nil
            if centered == nil { centered = t }
            if t - centered! >= 0.16 { needsRest = false }
        } else {
            if outside == nil { outside = t }
            if t - outside! > 0.09 { centered = nil }
        }
    }
    private mutating func disarm() {
        needsRest = true
        centered = nil
        outside = nil
        turning = false
        moved = nil
        evidence.removeAll()
    }
    // Keep observing the return during a scan, without generating input.
    // A turn begun under the panel must never carry into gameplay.
    mutating func observePanel(_ s: Sample, at time: Double) {
        shift = (s.yaw - center) / span
        if shift >= activation {
            disarm()
        } else if needsRest {
            checkRest(s.yaw, time)
            if !needsRest { commandLocked = false }
        }
    }

    private mutating func confirmedTurn(at t: Double) -> Bool {
        // Require an actual crossing at both ends. Allow a short dip, but
        // reject alternating threshold noise and isolated peaks.
        guard shift > 1.0 else { evidence.removeAll(); return false }
        evidence.removeAll { t - $0.time > 0.21 }
        let high = shift >= Self.commandThreshold
        if !high && evidence.suffix(3).contains(where: { !$0.high }) {
            evidence.removeAll()
            return false
        }
        evidence.append((t, high))
        guard high, let first = evidence.firstIndex(where: { $0.high }),
              t >= evidence[first].time + 0.1 else { return false }
        let window = evidence[first...]
        let hits = window.filter { $0.high }.count
        return hits * 3 >= window.count * 2 && (hits >= 3 || (window.count == 2 && t - evidence[first].time <= 0.14))
    }

    private mutating func finishSweep() {
        // A rolling median rejects isolated spikes. Estimate the comfortable
        // excursion from the 95th percentile, independent of camera orientation.
        let offsets = (1..<(samples.count - 1)).map { i in
            median(Array(samples[(i-1)...(i+1)])) - center
        }.sorted()
        let trim = max(1, offsets.count / 20)
        let low = offsets[trim], high = offsets[offsets.count - 1 - trim]
        let candidate = abs(low) > abs(high) ? low : high
        let opposite = max(0, candidate > 0 ? -low : high)
        let result = Calibration(center: center, span: candidate, noise: noise)
        let support = offsets.filter { $0 * candidate > 0.5 * candidate * candidate }.count
        guard result.valid, abs(candidate) > 1.35 * opposite,
              support >= max(3, offsets.count / 10) else {
            retries += 1
            if retries == 1 {
                begin(.turnPrompt)
                notice = "Turn unclear. Tap F1 to try the sweep again."
            } else {
                begin(.neutral)
                notice = "Let’s refresh your relaxed position. Tap F1."
            }
            return
        }
        span = candidate
        begin(.returning)
    }
    mutating func feed(_ s: Sample, _ t: Double) -> String {
        guard s.yaw.isFinite, abs(s.yaw) <= 0.8 else { lost(); return "-" }
        if phase == .saved || phase == .resting || phase == .measuring {
            // Count only time with usable samples. A dropped frame pauses setup.
            if let previous { elapsed += min(0.12, max(0, t - previous)) }
            previous = t
            if phase == .saved {
                if elapsed >= 2 { begin(.returning) }
                return "-"
            }
            samples.append(s.yaw)
            if phase == .resting && elapsed >= 1.2 && samples.count >= 12 {
                center = median(samples)
                noise = median(samples.map { abs($0 - center) })
                begin(.turnPrompt)
            } else if phase == .measuring && elapsed >= 2.2 && samples.count >= 16 {
                finishSweep()
            }
        } else if phase == .returning {
            checkRest(s.yaw, t)
            if !needsRest {
                phase = .ready
                notice = ""
            }
        } else if phase == .ready {
            shift = (s.yaw - center) / span
            // Avoid losing an exact crossing to subtraction/division roundoff.
            if s.yaw == center + Self.commandThreshold * span { shift = Self.commandThreshold }
            if needsRest {
                checkRest(s.yaw, t)
                if !needsRest { commandLocked = false }
                return "-"
            }

            // Both thresholds use the signed personal span. Only B uses the slider.
            if confirmedTurn(at: t) {
                commandLocked = true
                disarm()
                notice = "\(Self.commandLabel) reached • Waiting for menu"
                return "C"
            }

            if shift < activation * 0.60 { turning = false }
            if shift >= activation {
                if moved == nil { moved = t }
                if t >= moved! + 0.1 { turning = true }
            } else { moved = nil }
            return "-"
        }
        return "-"
    }
}
