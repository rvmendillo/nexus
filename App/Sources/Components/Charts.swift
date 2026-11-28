import SwiftUI

/// Radar (spider) chart with an optional uncertainty band.
struct RadarChart: View {
    let labels: [String]
    let values: [Double]          // 0…100
    var low: [Double]? = nil
    var high: [Double]? = nil
    var color: Color = Theme.cyan
    var secondary: [Double]? = nil
    var secondaryColor: Color = Theme.gold
    @State private var appear: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let radius = size / 2 * 0.72
            ZStack {
                ForEach(1...4, id: \.self) { ring in
                    polygon(Array(repeating: Double(ring) * 25, count: labels.count), center: center, radius: radius)
                        .stroke(Color.white.opacity(0.1), lineWidth: 1)
                }
                ForEach(0..<labels.count, id: \.self) { i in
                    Path { p in p.move(to: center); p.addLine(to: point(i, 100, center, radius)) }.stroke(Color.white.opacity(0.08))
                }
                if let low, let high {
                    polygon(high.map { $0 * Double(appear) }, center: center, radius: radius).fill(color.opacity(0.12))
                    polygon(low.map { $0 * Double(appear) }, center: center, radius: radius).fill(Color.black.opacity(0.25))
                }
                polygon(values.map { $0 * Double(appear) }, center: center, radius: radius)
                    .fill(LinearGradient(colors: [color.opacity(0.45), Theme.violet.opacity(0.35)], startPoint: .top, endPoint: .bottom))
                polygon(values.map { $0 * Double(appear) }, center: center, radius: radius)
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                    .shadow(color: color.opacity(0.8), radius: 6)
                if let secondary {
                    polygon(secondary.map { $0 * Double(appear) }, center: center, radius: radius)
                        .stroke(secondaryColor, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
                ForEach(0..<labels.count, id: \.self) { i in
                    let p = point(i, values[i] * Double(appear), center, radius)
                    Circle().fill(.white).frame(width: 7, height: 7).position(p)
                    Text(labels[i])
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .frame(width: 84)
                        .position(point(i, 128, center, radius))
                }
            }
        }
        .onAppear { withAnimation(.spring(duration: 1.0)) { appear = 1 } }
    }

    func point(_ i: Int, _ value: Double, _ c: CGPoint, _ r: CGFloat) -> CGPoint {
        let angle = Double(i) / Double(labels.count) * 2 * .pi - .pi / 2
        let d = r * CGFloat(value / 100)
        return CGPoint(x: c.x + d * CGFloat(cos(angle)), y: c.y + d * CGFloat(sin(angle)))
    }

    func polygon(_ vals: [Double], center: CGPoint, radius: CGFloat) -> Path {
        Path { p in
            for (i, v) in vals.enumerated() {
                let pt = point(i, v, center, radius)
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            p.closeSubpath()
        }
    }
}

/// A bipolar style axis (e.g. Casual ↔ Formal).
struct AxisRow: View {
    let left: String
    let right: String
    let value: Double   // -1…1
    var detail: String = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(left).font(.caption.weight(value < -0.2 ? .bold : .regular)).foregroundStyle(.white.opacity(value < -0.2 ? 1 : 0.6))
                Spacer()
                Text(right).font(.caption.weight(value > 0.2 ? .bold : .regular)).foregroundStyle(.white.opacity(value > 0.2 ? 1 : 0.6))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(LinearGradient(colors: [Theme.violet.opacity(0.35), Color.white.opacity(0.08), Theme.cyan.opacity(0.35)], startPoint: .leading, endPoint: .trailing))
                    Rectangle().fill(Color.white.opacity(0.3)).frame(width: 1).offset(x: geo.size.width / 2)
                    Circle().fill(.white).frame(width: 14, height: 14).shadow(color: Theme.cyan, radius: 5)
                        .offset(x: (geo.size.width - 14) * CGFloat((value + 1) / 2))
                }
            }.frame(height: 14)
            if !detail.isEmpty { Text(detail).font(.caption2).foregroundStyle(.white.opacity(0.5)) }
        }
    }
}

/// 7×24 heatmap of activity by weekday and hour.
struct HeatmapView: View {
    let grid: [[Int]]
    var body: some View {
        let maxV = max(1, grid.flatMap { $0 }.max() ?? 1)
        let days = Calendar.current.shortWeekdaySymbols
        VStack(alignment: .leading, spacing: 3) {
            ForEach(0..<min(7, grid.count), id: \.self) { d in
                HStack(spacing: 3) {
                    Text(days[d].prefix(2)).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.6)).frame(width: 18, alignment: .leading)
                    ForEach(0..<24, id: \.self) { h in
                        let v = Double(grid[d][h]) / Double(maxV)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(v == 0 ? Color.white.opacity(0.05) : Theme.cyan.opacity(0.15 + 0.85 * sqrt(v)))
                            .frame(height: 12)
                    }
                }
            }
            HStack {
                Text("12am").font(.system(size: 8)); Spacer(); Text("6am").font(.system(size: 8)); Spacer()
                Text("12pm").font(.system(size: 8)); Spacer(); Text("6pm").font(.system(size: 8)); Spacer(); Text("11pm").font(.system(size: 8))
            }
            .foregroundStyle(.white.opacity(0.5)).padding(.leading, 21)
        }
    }
}
