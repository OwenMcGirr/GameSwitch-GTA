import SwiftUI

struct ActionPanel: View {
    let scan: Scan
    let restricted: Bool
    let tracking: Bool
    private let green = Color(red: 0.25, green: 1, blue: 0.52)

    var body: some View {
        let compact = scan.actions.count > 7
        return TimelineView(.animation(minimumInterval: 1.0 / 60)) { _ in
            if let p = scan.position(now()) {
                VStack(spacing: compact ? 5 : 12) {
                    HStack {
                        Text(compact ? scan.mode : scan.mode + " actions").font(.system(size: 36, weight: .bold))
                        Spacer()
                        Text("Pass \(p.pass) of 3").monospacedDigit()
                    }
                    ForEach(scan.actions.indices, id: \.self) { i in
                        let selected = i == p.index
                        HStack(spacing: 18) {
                            Image(systemName: "arrowtriangle.right.fill")
                                .opacity(selected ? 1 : 0)
                            Text(scan.actions[i].title)
                            Spacer()
                            if restricted && scan.actions[i].code != "X" {
                                Image(systemName: "lock.fill").foregroundStyle(.yellow)
                            }
                        }
                        .font(.system(size: compact ? 26 : 36, weight: .bold))
                        .padding(.horizontal, 28)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(selected ? Color(red: 0.02, green: 0.27, blue: 0.14) : Color(white: 0.11))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(selected ? green : Color(white: 0.35), lineWidth: selected ? (compact ? 5 : 8) : 2)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                    GeometryReader { geo in
                        Capsule().fill(Color(white: 0.25))
                        Capsule().fill(green).frame(width: geo.size.width * p.progress)
                    }.frame(height: 12)
                    if restricted {
                        Text(tracking ? "Relax to unlock • F1 on Cancel still works" :
                             "Tracking lost • Only Cancel is available with F1")
                            .foregroundStyle(.yellow).bold()
                    } else {
                        Text("Tap F1 to select the highlighted action").font(.system(size: 26, weight: .semibold))
                    }
                }
                .font(.system(size: 24))
                .foregroundStyle(.white)
                .padding(compact ? 14 : 26)
                .background(.black)
            }
        }
    }
}
