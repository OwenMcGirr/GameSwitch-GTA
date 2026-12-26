import Foundation

struct Scan {
    struct Action {
        let title: String
        let code: String
        init(_ title: String, _ code: String) {
            self.title = title
            self.code = code
        }
    }
    let mode: String
    let actions: [Action]
    let start: Double

    init?(_ reply: String, at time: Double) {
        start = time
        switch reply {
        case "Scan Drive":
            mode = "Drive"
            actions = [Action("Reverse","R"), Action("Forward","F"), Action("Exit vehicle","V"),
                       Action("Walk mode","M"), Action("Cancel","X")]
        case "Scan Walk":
            mode = "Walk"
            actions = [Action("Walk forward","F"), Action("Run","S"), Action("Fight","B"),
                       Action("Weapons","W"), Action("Enter vehicle","V"),
                       Action("Drive mode","M"), Action("Cancel","X")]
        case "Scan Weapons":
            mode = "Weapons"
            actions = [Action("Pistol","6"), Action("Assault rifle","8"), Action("SMG","7"),
                       Action("Shotgun","3"), Action("Sniper rifle","9"), Action("Heavy","4"),
                       Action("Special","5"), Action("Melee","2"), Action("Unarmed","1"),
                       Action("Cancel","X")]
        default: return nil
        }
    }

    var receiverWindow: Double { Double(actions.count) * 1.2 + 1 }

    // Use one monotonic clock for rendering, input and timeout. No timer drift.
    func position(_ time: Double) -> (index: Int, pass: Int, progress: Double)? {
        let steps = max(0, time - start) * 2.5
        let slot = Int(steps + 1e-8)
        guard slot < 3 * actions.count else { return nil }
        return (slot % actions.count, slot / actions.count + 1, max(0, steps - Double(slot)))
    }
    func selection(_ time: Double) -> String {
        guard let p = position(time) else { return "X" }
        return actions[p.index].code
    }
}
