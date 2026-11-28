import SwiftUI
import NexusKit

/// Force-directed layout state (world coordinates, origin at the centre).
/// Bodies live in flat arrays indexed like `nodes`, so a frame's physics is cheap even for big graphs.
final class GraphSimulation: ObservableObject {
    struct Body { var p: CGPoint; var v: CGVector; var pinned: Bool; var radius: CGFloat }
    private struct Link { let a: Int; let b: Int; let target: CGFloat; let k: CGFloat }

    var tick = 0
    /// Auto-fit factor (≤ 1) that keeps the whole universe on screen; eased every frame.
    var fit: CGFloat = 1
    private(set) var nodes: [GraphNode] = []
    private(set) var nodeById: [String: GraphNode] = [:]
    private(set) var edges: [GraphEdge] = []
    private(set) var neighbors: [String: Set<String>] = [:]
    /// Smallest first, so big hubs are drawn on top.
    private(set) var drawOrder: [GraphNode] = []
    /// Nodes labelled at normal zoom (the most important ones), so labels don't pile up.
    private(set) var labelled: Set<String> = []
    private var index: [String: Int] = [:]
    private var bodies: [Body] = []
    private var links: [Link] = []
    private var fx: [CGFloat] = []
    private var fy: [CGFloat] = []
    private var alpha: CGFloat = 1

    func load(_ graph: KnowledgeGraph) {
        nodes = graph.nodes
        edges = graph.edges
        nodeById = Dictionary(graph.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        index = [:]
        for (i, n) in nodes.enumerated() where index[n.id] == nil { index[n.id] = i }
        neighbors = [:]
        for e in edges { neighbors[e.source, default: []].insert(e.target); neighbors[e.target, default: []].insert(e.source) }
        drawOrder = nodes.sorted { $0.weight < $1.weight }
        labelled = Set(nodes.filter { $0.kind != .me }.sorted { $0.weight > $1.weight }.prefix(14).map { $0.id })
        var rng = SplitMix(seed: 11)
        var placed: [Body] = []
        placed.reserveCapacity(nodes.count)
        for (i, n) in nodes.enumerated() {
            let angle = Double(i) * 2.399963
            let dist: Double = n.kind == .me ? 0 : 60 + Double(i) * 6
            let jitter: Double = rng.next() * 10
            let p = CGPoint(x: cos(angle) * (dist + jitter), y: sin(angle) * (dist + jitter))
            placed.append(Body(p: p, v: .zero, pinned: n.kind == .me, radius: GraphSimulation.radius(for: n)))
        }
        bodies = placed
        var resolved: [Link] = []
        for e in edges {
            guard let a = index[e.source], let b = index[e.target], a != b else { continue }
            let toMe = e.source == "me" || e.target == "me"
            let target: CGFloat = toMe ? 150 - CGFloat(e.weight) * 60 : 85
            resolved.append(Link(a: a, b: b, target: target, k: 0.02 + CGFloat(e.weight) * 0.03))
        }
        links = resolved
        fx = Array(repeating: 0, count: nodes.count)
        fy = Array(repeating: 0, count: nodes.count)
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
        let count = bodies.count
        guard alpha > 0.005, count > 0, fx.count == count else { return }
        for i in 0..<count { fx[i] = 0; fy[i] = 0 }
        for i in 0..<count {
            let a = bodies[i]
            var j = i + 1
            while j < count {
                let b = bodies[j]
                var dx = a.p.x - b.p.x, dy = a.p.y - b.p.y
                var d2 = dx * dx + dy * dy
                if d2 < 1 { dx = 1; dy = 0.5; d2 = 1.25 }
                let d = d2.squareRoot()
                let minDist = a.radius + b.radius + 26
                var f = 4_200 / d2
                if d < minDist { f += (minDist - d) * 0.45 }
                let px = dx / d * f, py = dy / d * f
                fx[i] += px; fy[i] += py
                fx[j] -= px; fy[j] -= py
                j += 1
            }
        }
        for l in links {
            let a = bodies[l.a].p, b = bodies[l.b].p
            let dx = b.x - a.x, dy = b.y - a.y
            let d = max(1, (dx * dx + dy * dy).squareRoot())
            let f = (d - l.target) * l.k
            fx[l.a] += dx / d * f; fy[l.a] += dy / d * f
            fx[l.b] -= dx / d * f; fy[l.b] -= dy / d * f
        }
        for i in 0..<count where !bodies[i].pinned {
            var b = bodies[i]
            b.v.dx = (b.v.dx + (fx[i] - b.p.x * 0.004) * alpha) * 0.82
            b.v.dy = (b.v.dy + (fy[i] - b.p.y * 0.004) * alpha) * 0.82
            let speed = (b.v.dx * b.v.dx + b.v.dy * b.v.dy).squareRoot()
            if speed > 40 { b.v.dx *= 40 / speed; b.v.dy *= 40 / speed }
            b.p.x += b.v.dx; b.p.y += b.v.dy
            bodies[i] = b
        }
        alpha *= 0.985
        tick &+= 1
    }

    func move(_ id: String, to p: CGPoint) {
        guard let i = index[id] else { return }
        bodies[i].p = p
        bodies[i].v = .zero
        bodies[i].pinned = true
        reheat()
    }

    func release(_ id: String) {
        guard id != "me", let i = index[id] else { return }
        bodies[i].pinned = false
    }

    func position(_ id: String) -> CGPoint? { index[id].map { bodies[$0].p } }

    /// Distance from the centre to the farthest node edge.
    func extent() -> CGFloat {
        var m: CGFloat = 0
        for b in bodies { m = max(m, (b.p.x * b.p.x + b.p.y * b.p.y).squareRoot() + b.radius) }
        return m
    }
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

    /// Effective zoom: the user's pinch scale times the auto-fit factor.
    var zoom: CGFloat { scale * sim.fit }

    func screen(_ p: CGPoint, _ size: CGSize) -> CGPoint {
        CGPoint(x: size.width / 2 + p.x * zoom + offset.width, y: size.height / 2 + p.y * zoom + offset.height)
    }

    func world(_ p: CGPoint, _ size: CGSize) -> CGPoint {
        CGPoint(x: (p.x - size.width / 2 - offset.width) / zoom, y: (p.y - size.height / 2 - offset.height) / zoom)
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
        if dragging == nil {
            let target = min(1, max(0.35, (min(size.width, size.height) * 0.5 - 28) / max(60, sim.extent())))
            sim.fit += (target - sim.fit) * 0.12
        }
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
        for n in sim.drawOrder where visible(n) {
            guard let p = sim.position(n.id) else { continue }
            let s = screen(p, size)
            let r = GraphSimulation.radius(for: n) * max(0.6, min(zoom, 1.8))
            let dimmed = highlightID != nil && highlightID != n.id && !neigh.contains(n.id)
            let matched = !q.isEmpty && n.label.lowercased().contains(q)
            let c = color(n)
            // Soft halo as a radial gradient (a per-node blur filter is far too expensive at 60 fps).
            let halo = r * 2.1
            let glowAlpha: Double = dimmed ? 0.05 : (matched ? 0.9 : 0.4)
            ctx.fill(Path(ellipseIn: CGRect(x: s.x - halo, y: s.y - halo, width: halo * 2, height: halo * 2)),
                     with: .radialGradient(Gradient(colors: [c.opacity(glowAlpha), c.opacity(0)]), center: s, startRadius: r * 0.5, endRadius: halo))
            let rect = CGRect(x: s.x - r, y: s.y - r, width: r * 2, height: r * 2)
            if n.kind == .domain {
                ctx.stroke(Path(ellipseIn: rect), with: .color(c.opacity(dimmed ? 0.2 : 0.85)), lineWidth: 2)
            } else {
                ctx.fill(Path(ellipseIn: rect), with: .radialGradient(Gradient(colors: [.white.opacity(dimmed ? 0.2 : 0.95), c.opacity(dimmed ? 0.15 : 1)]), center: CGPoint(x: s.x - r * 0.3, y: s.y - r * 0.3), startRadius: 0, endRadius: r * 1.4))
            }
            if n.id == highlightID { ctx.stroke(Path(ellipseIn: rect.insetBy(dx: -4, dy: -4)), with: .color(.white), lineWidth: 2) }
            let showLabel = n.kind == .me || sim.labelled.contains(n.id) || zoom > 1.4 || n.id == highlightID || neigh.contains(n.id) || matched || focus != nil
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
            let r = GraphSimulation.radius(for: n) * max(0.6, min(zoom, 1.8)) + 12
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
