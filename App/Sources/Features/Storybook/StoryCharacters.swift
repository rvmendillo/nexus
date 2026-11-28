import SwiftUI

/// Nexi — an original star-sprite guide: a glowing round body, big eyes, rosy cheeks and a star antenna.
struct NexiCharacter: View {
    var time: Double
    var talking: Bool = false
    var body: some View {
        let bob = sin(time * 2.2) * 6
        let blink = (time.truncatingRemainder(dividingBy: 4.2)) > 4.05
        let wave = sin(time * 5) * 18
        ZStack {
            Circle().fill(RadialGradient(colors: [Theme.gold.opacity(0.7), .clear], center: .center, startRadius: 4, endRadius: 70)).frame(width: 140, height: 140)
            // antenna with star
            Path { p in p.move(to: CGPoint(x: 50, y: 18)); p.addQuadCurve(to: CGPoint(x: 58, y: -4), control: CGPoint(x: 62, y: 8)) }
                .stroke(Theme.gold, lineWidth: 3).frame(width: 100, height: 100)
            StarShape().fill(Theme.gold).frame(width: 18, height: 18).offset(x: 9, y: -54).rotationEffect(.degrees(sin(time * 3) * 10))
            // arms
            Capsule().fill(Color(red: 1, green: 0.85, blue: 0.45)).frame(width: 10, height: 30).rotationEffect(.degrees(-40 + wave), anchor: .top).offset(x: 40, y: 10)
            Capsule().fill(Color(red: 1, green: 0.85, blue: 0.45)).frame(width: 10, height: 30).rotationEffect(.degrees(40), anchor: .top).offset(x: -40, y: 10)
            // body
            Circle().fill(LinearGradient(colors: [Color(red: 1, green: 0.93, blue: 0.6), Color(red: 1, green: 0.74, blue: 0.35)], startPoint: .top, endPoint: .bottom))
                .frame(width: 86, height: 86)
                .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 2))
            // face
            HStack(spacing: 16) { eye(blink); eye(blink) }.offset(y: -6)
            HStack(spacing: 38) { Circle().fill(Theme.pink.opacity(0.55)).frame(width: 12, height: 8); Circle().fill(Theme.pink.opacity(0.55)).frame(width: 12, height: 8) }.offset(y: 10)
            Capsule().fill(Color(red: 0.45, green: 0.2, blue: 0.2))
                .frame(width: talking ? 14 : 18, height: talking ? 6 + abs(sin(time * 14)) * 7 : 5)
                .offset(y: 18)
        }
        .offset(y: bob)
    }

    func eye(_ blink: Bool) -> some View {
        ZStack {
            Ellipse().fill(.white).frame(width: 18, height: blink ? 2 : 22)
            if !blink { Circle().fill(Color(red: 0.15, green: 0.12, blue: 0.3)).frame(width: 10, height: 10).offset(x: 1, y: 2)
                Circle().fill(.white).frame(width: 4, height: 4).offset(x: 3, y: -1) }
        }
    }
}

/// Pip — an original little songbird who flies alongside the hero.
struct PipCharacter: View {
    var time: Double
    var body: some View {
        let flap = sin(time * 14) * 30
        let y = sin(time * 1.7) * 14
        ZStack {
            Ellipse().fill(Theme.cyan).frame(width: 46, height: 38)
            Ellipse().fill(Color.white.opacity(0.85)).frame(width: 26, height: 20).offset(x: 4, y: 6)
            Ellipse().fill(Color(red: 0.25, green: 0.6, blue: 0.95)).frame(width: 30, height: 16).rotationEffect(.degrees(-20 + flap), anchor: .leading).offset(x: -6, y: -4)
            Triangle().fill(Theme.gold).frame(width: 12, height: 9).rotationEffect(.degrees(90)).offset(x: 27, y: 0)
            Circle().fill(.black).frame(width: 6, height: 6).offset(x: 12, y: -6)
            Circle().fill(.white).frame(width: 2, height: 2).offset(x: 13, y: -7)
        }
        .offset(y: y)
    }
}

/// The hero — a friendly, simple figure representing the user, walking through each scene.
struct HeroCharacter: View {
    var time: Double
    var walking: Bool = true
    var body: some View {
        let step = walking ? sin(time * 6) : 0
        ZStack {
            Capsule().fill(Theme.violet).frame(width: 12, height: 36).rotationEffect(.degrees(step * 22), anchor: .top).offset(x: -8, y: 46)
            Capsule().fill(Theme.violet).frame(width: 12, height: 36).rotationEffect(.degrees(-step * 22), anchor: .top).offset(x: 8, y: 46)
            RoundedRectangle(cornerRadius: 16).fill(LinearGradient(colors: [Theme.pink, Theme.coral], startPoint: .top, endPoint: .bottom)).frame(width: 44, height: 54).offset(y: 14)
            Capsule().fill(Color(red: 0.96, green: 0.78, blue: 0.62)).frame(width: 10, height: 30).rotationEffect(.degrees(-step * 25 + 10), anchor: .top).offset(x: -24, y: 8)
            Capsule().fill(Color(red: 0.96, green: 0.78, blue: 0.62)).frame(width: 10, height: 30).rotationEffect(.degrees(step * 25 - 10), anchor: .top).offset(x: 24, y: 8)
            Circle().fill(Color(red: 0.96, green: 0.8, blue: 0.65)).frame(width: 46, height: 46).offset(y: -28)
            Capsule().fill(Color(red: 0.2, green: 0.13, blue: 0.1)).frame(width: 48, height: 18).offset(y: -46)
            HStack(spacing: 12) { Circle().fill(.black).frame(width: 5, height: 5); Circle().fill(.black).frame(width: 5, height: 5) }.offset(y: -28)
            Capsule().fill(Color(red: 0.6, green: 0.25, blue: 0.25)).frame(width: 12, height: 4).offset(y: -18)
        }
        .offset(y: walking ? -abs(sin(time * 6)) * 4 : 0)
    }
}

struct StarShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        for i in 0..<10 {
            let angle = Double(i) * .pi / 5 - .pi / 2
            let rr = i % 2 == 0 ? r : r * 0.45
            let pt = CGPoint(x: c.x + rr * CGFloat(cos(angle)), y: c.y + rr * CGFloat(sin(angle)))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in p.move(to: CGPoint(x: rect.midX, y: rect.minY)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY)); p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY)); p.closeSubpath() }
    }
}

struct HillShape: Shape {
    var amplitude: CGFloat
    var frequency: CGFloat
    var phase: CGFloat
    var baseline: CGFloat
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: rect.height))
        for x in stride(from: 0, through: rect.width, by: 4) {
            let y = rect.height * baseline + sin(x / rect.width * .pi * 2 * frequency + phase) * amplitude
            p.addLine(to: CGPoint(x: x, y: y))
        }
        p.addLine(to: CGPoint(x: rect.width, y: rect.height))
        p.closeSubpath()
        return p
    }
}
