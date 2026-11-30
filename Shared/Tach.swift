import SwiftUI

// RAMTach's dash palette. Fixed colors (same in light and dark), like dashboard lights:
// orange = local AI (the pedal), red = redline, yellow = caution, green = cruising.
enum Tach {
    static let ai = Color(red: 1.00, green: 0.54, blue: 0.00)       // #FF8A00
    static let redline = Color(red: 0.84, green: 0.15, blue: 0.12)  // #D7261E
    static let caution = Color(red: 0.96, green: 0.77, blue: 0.00)  // #F5C400
    static let normal = Color.green

    /// Redline used when a snapshot doesn't carry the user's auto-unload threshold.
    static let defaultRedline = 0.90

    /// Color for the used-memory needle/fill: red at or past redline (or critical pressure),
    /// yellow in the 10% before it (or warning pressure), green otherwise.
    static func zoneColor(used: Double, redline: Double, pressure: PressureLevel) -> Color {
        if pressure == .critical || used >= redline { return Tach.redline }
        if pressure == .warning || used >= redline - 0.10 { return caution }
        return normal
    }
}

/// A car-style tachometer: 240° sweep open at the bottom, tick marks, a red redline band,
/// the used arc in its zone color, a thin inner orange arc for local AI, and a needle.
struct TachGauge: View {
    let used: Double
    let ai: Double
    let redline: Double
    let pressure: PressureLevel

    private static let start = 150.0   // degrees, SwiftUI angles (0 = 3 o'clock, clockwise)
    private static let sweep = 240.0

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let line = max(5, size * 0.09)
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let radius = size / 2 - line / 2
            let zone = Tach.zoneColor(used: used, redline: redline, pressure: pressure)

            ZStack {
                arc(center, radius, 0, 1).stroke(.quaternary, lineWidth: line)
                arc(center, radius, redline, 1).stroke(Tach.redline.opacity(0.35), lineWidth: line)
                arc(center, radius, 0, used).stroke(zone, lineWidth: line)
                // The pedal: local AI's share, a thin orange band along the inner edge.
                arc(center, radius - line * 0.3, 0, min(ai, used)).stroke(Tach.ai, lineWidth: line * 0.4)
                ticks(center: center, radius: radius - line / 2 - 1, size: size)
                needle(center: center, length: radius - line * 0.2)
                    .stroke(.primary, style: StrokeStyle(lineWidth: max(1.5, size * 0.025), lineCap: .round))
                Circle().fill(Tach.redline).frame(width: size * 0.09, height: size * 0.09)
                VStack(spacing: 0) {
                    Text("\(Int(used * 100))%").font(.system(size: size * 0.2, weight: .bold).monospacedDigit())
                    Text("RAM").font(.system(size: size * 0.1)).foregroundStyle(.secondary)
                }
                .offset(y: size * 0.27)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func angle(_ fraction: Double) -> Angle {
        .degrees(Self.start + Self.sweep * min(1, max(0, fraction)))
    }

    private func arc(_ center: CGPoint, _ radius: Double, _ from: Double, _ to: Double) -> Path {
        Path { p in
            p.addArc(center: center, radius: radius, startAngle: angle(from),
                     endAngle: angle(max(from, to)), clockwise: false)
        }
    }

    private func ticks(center: CGPoint, radius: Double, size: Double) -> some View {
        ZStack {
            ForEach(0...10, id: \.self) { i in
                let f = Double(i) / 10
                let major = i % 5 == 0
                Path { p in
                    let a = angle(f).radians
                    let inner = radius - size * (major ? 0.09 : 0.05)
                    p.move(to: CGPoint(x: center.x + cos(a) * inner, y: center.y + sin(a) * inner))
                    p.addLine(to: CGPoint(x: center.x + cos(a) * radius, y: center.y + sin(a) * radius))
                }
                .stroke(f >= redline - 0.001 ? Tach.redline : Color.secondary,
                        lineWidth: major ? max(1.5, size * 0.02) : 1)
            }
        }
    }

    private func needle(center: CGPoint, length: Double) -> Path {
        let a = angle(used).radians
        return Path { p in
            p.move(to: center)
            p.addLine(to: CGPoint(x: center.x + cos(a) * length, y: center.y + sin(a) * length))
        }
    }
}
