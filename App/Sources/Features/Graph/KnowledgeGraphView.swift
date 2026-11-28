import SwiftUI
import NexusKit

/// Force-directed layout state (world coordinates, origin at the centre).
final class GraphSimulation: ObservableObject {
    struct Body { var p: CGPoint; var v: CGVector; var pinned: Bool; var radius: CGFloat }
    var tick = 0
    private(set) var bodies: [String: Body] = [:]
    private(set) var nodes: [GraphNode] = []
    private(set) var nodeById: [String: GraphNode] = [:]
    private(set) var edges: [GraphEdge] = []
    private(set) var neighbors: [String: Set<String>] = [:]
    private var alpha: CGFloat = 1

    func load(_ graph: KnowledgeGraph) {
        nodes = graph.nodes
        edges = graph.edges
        nodeById = Dictionary(graph.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        neighbors = [:]
        for e in edges { neighbors[e.source, default: []].insert(e.target); neighbors[e.target, default: []].insert(e.source) }
        var rng = SplitMix(seed: 11)
        bodies = [:]
        for (i, n) in nodes.enumerated() {
            let angle = Double(i) * 2.399963
            let dist = n.kind == .me ? 0 : 60 + Double(i) * 6
            let jitter = rng.next() * 10
            bodies[n.id] = Body(p: CGPoint(x: cos(angle) * (dist + jitter), y: sin(angle) * (dist + jitter)), v: .zero,
                                pinned: n.kind == .me, radius: GraphSimulation.radius(for: n))
        }
        alpha = 1
    }

    static func radius(for n: GraphNode) -> CGFloat {
        switch n.kind {
        case .me: return 26
        case .domain: return 13 + CGFloat(n.weight) * 6
        case .interest: return 10 + CGFloat(n.weight) * 12
        case .person: return 8 + CGFloat(n.weight) * 10
        case .place: return 7 + CGFloat(n.weight) * 6
        default: return 5 + CGFloat(n.weight) * 5
        }
    }

    func reheat() { alpha = max(alpha, 0.6) }

    /// One simulation step: repulsion between all nodes, springs along edges, gentle gravity.
    func step() {
        guard alpha > 0.005, !nodes.isEmpty else { return }
        let ids = nodes.map { $0.id }
        var force: [String: CGVector] = [:]
        for i in 0..<ids.count {
            guard let a = bodies[ids[i]] else { continue }
            for j in (i + 1)..<ids.count {
                guard let b = bodies[ids[j]] else { continue }
                var dx = a.p.x - b.p.x, dy = a.p.y - b.p.y
                var d2 = dx * dx + dy * dy
                if d2 < 1 { dx = 1; dy = 0.5; d2 = 1.25 }
                let d = sqrt(d2)
                let minDist = a.radius + b.radius + 18
                var f = 2_600 / d2
                if d < minDist { f += (minDist - d) * 0.4 }
                let fx = dx / d * f, fy = dy / d * f
                force[ids[i], default: .zero].dx += fx; force[ids[i], default: .zero].dy += fy
                force[ids[j], default: .zero].dx -= fx; force[ids[j], default: .zero].dy -= fy
            }
        }
        for e in edges {
            guard let a = bodies[e.source], let b = bodies[e.target] else { continue }
            let dx = b.p.x - a.p.x, dy = b.p.y - a.p.y
            let d = max(1, sqrt(dx * dx + dy * dy))
            let target: CGFloat = e.source == "me" || e.target == "me" ? 150 - CGFloat(e.weight) * 60 : 85
            let k: CGFloat = 0.02 + CGFloat(e.weight) * 0.03
            let f = (d - target) * k
            force[e.source, default: .zero].dx += dx / d * f; force[e.source, default: .zero].dy += dy / d * f
            force[e.target, default: .zero].dx -= dx / d * f; force[e.target, default: .zero].dy -= dy / d * f
        }
        for id in ids {
            guard var b = bodies[id], !b.pinned else { continue }
            let f = force[id] ?? .zero
            b.v.dx = (b.v.dx + (f.dx - b.p.x * 0.004) * alpha) * 0.82
            b.v.dy = (b.v.dy + (f.dy - b.p.y * 0.004) * alpha) * 0.82
            let speed = sqrt(b.v.dx * b.v.dx + b.v.dy * b.v.dy)
            if speed > 40 { b.v.dx *= 40 / speed; b.v.dy *= 40 / speed }
            b.p.x += b.v.dx; b.p.y += b.v.dy
            bodies[id] = b
        }
        alpha *= 0.985
        tick &+= 1
    }

    func move(_ id: String, to p: CGPoint) {
        guard var b = bodies[id] else { return }
        b.p = p; b.v = .zero; b.pinned = true
        bodies[id] = b
        reheat()
    }

    func release(_ id: String) {
        guard id != "me", var b = bodies[id] else { return }
        b.pinned = false
        bodies[id] = b
    }

    func position(_ id: String) -> CGPoint? { bodies[id]?.p }
}

struct KnowledgeGraphView: View {
    @EnvironmentObject var app: AppState
    @StateObject private var sim = GraphSimulation()
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var selected: GraphNode?
    @State private var focus: String?
    @State private var dragging: String?
    @State private var kinds: Set<GraphNode.Kind> = Set(GraphNode.Kind.allCases)
    @State private var search = ""

    var body: some View {
        ZStack {
            CosmicBackground()
            if app.analysis.graph.nodes.count <= 1 {
                EmptyStateView(symbol: "point.3.filled.connected.trianglepath.dotted", title: "Your graph is empty", message: "Import data and NEXUS will map your interests, people and places here.").padding()
            } else {
                GeometryReader { geo in
                    TimelineView(.animation) { timeline in
                        Canvas { ctx, size in
                            draw(ctx: &ctx, size: size, time: timeline.date.timeIntervalSinceReferenceDate)
                        }
                    }
                    .gesture(dragGesture(size: geo.size))
                    .simultaneousGesture(magnify)
                    .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { v in
                        if let n = hit(v.location, size: geo.size) { withAnimation { focus = focus == n.id ? nil : n.id; selected = n } }
                        else { withAnimation { focus = nil } }
                    })
                    .simultaneousGesture(SpatialTapGesture().onEnded { v in
                        withAnimation(.spring(duration: 0.3)) { selected = hit(v.location, size: geo.size) }
                        if selected != nil { Haptics.tap() }
                    })
                }
                .ignoresSafeArea(edges: .bottom)
                VStack(spacing: 10) {
                    controls
                    Spacer()
                    if let n = selected { detail(n).transition(.move(edge: .bottom).combined(with: .opacity)) }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 96)
            }
        }
        .navigationTitle("Knowledge Graph")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { withAnimation(.spring) { scale = 1; lastScale = 1; offset = .zero; lastOffset = .zero; focus = nil }; sim.load(app.analysis.graph) } label: { Image(systemName: "scope") }
            }
        }
        .onAppear { sim.load(app.analysis.graph) }
        .onChange(of: app.analysis.dataVersion) { _, _ in sim.load(app.analysis.graph) }
    }

    // MARK: Drawing

    func visible(_ n: GraphNode) -> Bool {
        if n.kind == .me { return true }
        if !kinds.contains(n.kind) { return false }
        if let focus, focus != n.id, !(sim.neighbors[focus]?.contains(n.id) ?? false) { return false }
        return true
    }

    func screen(_ p: CGPoint, _ size: CGSize) -> CGPoint {
        CGPoint(x: size.width / 2 + p.x * scale + offset.width, y: size.height / 2 + p.y * scale + offset.height)
    }

    func world(_ p: CGPoint, _ size: CGSize) -> CGPoint {
        CGPoint(x: (p.x - size.width / 2 - offset.width) / scale, y: (p.y - size.height / 2 - offset.height) / scale)
    }

    func color(_ n: GraphNode) -> Color {
        switch n.kind {
        case .me: return Theme.gold
        case .person: return Theme.pink
        case .place: return Theme.mint
        case .domain: return Color.white
        case .entity: return Theme.violet.opacity(0.9)
        default: return Theme.color(for: n.group)
        }
    }

    func draw(ctx: inout GraphicsContext, size: CGSize, time: Double) {
        sim.step()
        let q = search.lowercased()
        let highlightID = selected?.id
        let neigh = highlightID.flatMap { sim.neighbors[$0] } ?? []
        // Edges + flowing particles
        for (i, e) in sim.edges.enumerated() {
            guard let a = sim.position(e.source), let b = sim.position(e.target),
                  let na = sim.nodeById[e.source], let nb = sim.nodeById[e.target],
                  visible(na), visible(nb) else { continue }
            let pa = screen(a, size), pb = screen(b, size)
            let active = highlightID == nil || e.source == highlightID || e.target == highlightID
            var path = Path(); path.move(to: pa); path.addLine(to: pb)
            ctx.stroke(path, with: .color(.white.opacity(active ? 0.08 + e.weight * 0.3 : 0.03)), lineWidth: active ? 0.6 + e.weight * 1.8 : 0.5)
            if active {
                let phase = (time * (0.15 + e.weight * 0.25) + Double(i) * 0.137).truncatingRemainder(dividingBy: 1)
                let pt = CGPoint(x: pa.x + (pb.x - pa.x) * phase, y: pa.y + (pb.y - pa.y) * phase)
                ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 1.6, y: pt.y - 1.6, width: 3.2, height: 3.2)), with: .color(Theme.cyan.opacity(0.75)))
            }
        }
        // Nodes, smallest first so big hubs sit on top
        for n in sim.nodes.sorted(by: { $0.weight < $1.weight }) where visible(n) {
            guard let p = sim.position(n.id) else { continue }
            let s = screen(p, size)
            let r = GraphSimulation.radius(for: n) * max(0.6, min(scale, 1.8))
            let dimmed = highlightID != nil && highlightID != n.id && !neigh.contains(n.id)
            let matched = !q.isEmpty && n.label.lowercased().contains(q)
            let c = color(n)
            var glow = ctx
            glow.addFilter(.blur(radius: r * 0.8))
            glow.fill(Path(ellipseIn: CGRect(x: s.x - r * 1.3, y: s.y - r * 1.3, width: r * 2.6, height: r * 2.6)), with: .color(c.opacity(dimmed ? 0.05 : (matched ? 0.9 : 0.35))))
            let rect = CGRect(x: s.x - r, y: s.y - r, width: r * 2, height: r * 2)
            if n.kind == .domain {
                ctx.stroke(Path(ellipseIn: rect), with: .color(c.opacity(dimmed ? 0.2 : 0.85)), lineWidth: 2)
            } else {
                ctx.fill(Path(ellipseIn: rect), with: .radialGradient(Gradient(colors: [.white.opacity(dimmed ? 0.2 : 0.95), c.opacity(dimmed ? 0.15 : 1)]), center: CGPoint(x: s.x - r * 0.3, y: s.y - r * 0.3), startRadius: 0, endRadius: r * 1.4))
            }
            if n.id == highlightID { ctx.stroke(Path(ellipseIn: rect.insetBy(dx: -4, dy: -4)), with: .color(.white), lineWidth: 2) }
            let showLabel = n.kind == .me || n.weight > 0.45 || scale > 1.3 || n.id == highlightID || neigh.contains(n.id) || matched || focus != nil
            if showLabel && !dimmed {
                let text = Text(n.label).font(.system(size: n.kind == .me ? 13 : 10, weight: n.kind == .me || n.kind == .interest ? .bold : .medium)).foregroundColor(.white)
                ctx.draw(text, at: CGPoint(x: s.x, y: s.y + r + 9), anchor: .center)
            }
        }
    }

    func hit(_ location: CGPoint, size: CGSize) -> GraphNode? {
        var best: (GraphNode, CGFloat)?
        for n in sim.nodes where visible(n) {
            guard let p = sim.position(n.id) else { continue }
            let s = screen(p, size)
            let d = hypot(s.x - location.x, s.y - location.y)
            let r = GraphSimulation.radius(for: n) * max(0.6, min(scale, 1.8)) + 12
            if d < r, best == nil || d < best!.1 { best = (n, d) }
        }
        return best?.0
    }

    func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { v in
                if dragging == nil, let n = hit(v.startLocation, size: size), n.kind != .me {
                    dragging = n.id
                }
                if let id = dragging {
                    sim.move(id, to: world(v.location, size))
                } else {
                    offset = CGSize(width: lastOffset.width + v.translation.width, height: lastOffset.height + v.translation.height)
                }
            }
            .onEnded { _ in
                if let id = dragging { sim.release(id) }
                dragging = nil
                lastOffset = offset
            }
    }

    var magnify: some Gesture {
        MagnifyGesture()
            .onChanged { v in scale = min(4, max(0.35, lastScale * v.magnification)) }
            .onEnded { _ in lastScale = scale }
    }

    // MARK: Overlays

    var controls: some View {
        VStack(spacing: 8) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.6))
                TextField("Find a person, interest or place", text: $search).foregroundStyle(.white)
            }
            .padding(10).background(RoundedRectangle(cornerRadius: 14).fill(.ultraThinMaterial))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach([(GraphNode.Kind.interest, "Interests", "star.fill"), (.person, "People", "person.fill"), (.entity, "Things", "sparkle"), (.place, "Places", "mappin"), (.domain, "Life areas", "circle.circle")], id: \.0) { kind, label, symbol in
                        Button {
                            if kinds.contains(kind) { kinds.remove(kind) } else { kinds.insert(kind) }
                            Haptics.tap()
                        } label: { Chip(text: label, symbol: symbol, selected: kinds.contains(kind)) }
                    }
                    if focus != nil { Button { withAnimation { focus = nil } } label: { Chip(text: "Show all", symbol: "arrow.uturn.left") } }
                }
            }
            Text("Pinch to zoom · drag to move · tap to inspect · double-tap to focus").font(.caption2).foregroundStyle(.white.opacity(0.45))
        }
        .padding(.top, 8)
    }

    func detail(_ n: GraphNode) -> some View {
        let connected = (sim.neighbors[n.id] ?? []).compactMap { sim.nodeById[$0] }.sorted { $0.weight > $1.weight }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                GradientIcon(symbol: n.symbol, colors: [color(n), Theme.violet], size: 38)
                VStack(alignment: .leading) {
                    Text(n.label).font(.headline).foregroundStyle(.white)
                    Text(n.detail).font(.caption).foregroundStyle(.white.opacity(0.65))
                }
                Spacer()
                Button { withAnimation { selected = nil } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.5)) }
            }
            if !connected.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack { ForEach(connected.prefix(12)) { c in Button { withAnimation { selected = c } } label: { Chip(text: c.label) } } }
                }
            }
            ForEach(n.evidence.prefix(3)) { e in Text("“\(e.text)”").font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(2) }
            HStack {
                Button { withAnimation { focus = n.id } } label: { Label("Focus", systemImage: "scope").font(.caption.weight(.semibold)) }
                Spacer()
                NavigationLink { ChatView(initialQuestion: "Tell me about \(n.label) in my life — what does my data say?") } label: {
                    Label("Ask NEXUS", systemImage: "sparkles").font(.caption.weight(.semibold))
                }
            }
        }
        .glassCard(padding: 14, cornerRadius: 20)
    }
}
