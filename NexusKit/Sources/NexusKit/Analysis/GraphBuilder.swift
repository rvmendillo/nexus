import Foundation

enum GraphBuilder {
    static func build(ctx: AnalysisContext, analysis: VaultAnalysis) -> KnowledgeGraph {
        var g = KnowledgeGraph()
        var nodeIds = Set<String>()
        func addNode(_ n: GraphNode) { if nodeIds.insert(n.id).inserted { g.nodes.append(n) } }
        func addEdge(_ a: String, _ b: String, _ w: Double, _ label: String) {
            guard nodeIds.contains(a), nodeIds.contains(b), a != b else { return }
            let id = a < b ? "\(a)~\(b)" : "\(b)~\(a)"
            if let i = g.edges.firstIndex(where: { $0.id == id }) { g.edges[i].weight = max(g.edges[i].weight, w); return }
            g.edges.append(GraphEdge(id: id, source: a, target: b, weight: Stats.clamp(w, 0.05, 1), label: label))
        }

        addNode(GraphNode(id: "me", label: "You", kind: .me, weight: 1, group: 0, detail: analysis.personality.archetype, symbol: "person.crop.circle.fill", evidence: []))

        // Life domains as hubs
        for d in analysis.life.wheel where d.attention >= 30 {
            addNode(GraphNode(id: "domain:\(d.id)", label: d.name, kind: .domain, weight: d.attention / 100, group: 0,
                              detail: String(format: "Attention %.0f/100", d.attention), symbol: d.symbol, evidence: []))
            addEdge("me", "domain:\(d.id)", d.attention / 100, "focus")
        }

        // Interests and their entities
        for c in analysis.interests.categories.prefix(14) where c.score >= 12 {
            let id = "interest:\(c.id)"
            addNode(GraphNode(id: id, label: c.name, kind: .interest, weight: c.score / 100, group: 0,
                              detail: "\(c.signals) signals from \(c.sources.count) source\(c.sources.count == 1 ? "" : "s")", symbol: c.symbol, evidence: c.evidence))
            addEdge("me", id, c.score / 100, "interested in")
            addEdge(id, "domain:\(c.domain)", 0.4, "part of")
            for e in c.entities.prefix(c.score > 60 ? 4 : 2) where e.count >= 2 {
                let eid = "entity:\(StableHash.hex(e.name.lowercased()).prefix(10))"
                addNode(GraphNode(id: eid, label: TextUtils.truncate(e.name, 28), kind: .entity, weight: min(1, log(Double(e.count) + 1) / 5), group: 0,
                                  detail: "\(e.count) mentions in \(c.name)", symbol: "sparkle", evidence: []))
                addEdge(id, eid, min(1, Double(e.count) / 20), "includes")
            }
        }
        // Interest co-occurrence
        let pairs = ctx.categoryPairs.sorted { $0.value > $1.value }.prefix(30)
        let maxPair = Double(pairs.first?.value ?? 1)
        for (k, v) in pairs {
            let parts = k.split(separator: "|").map(String.init)
            guard parts.count == 2 else { continue }
            addEdge("interest:\(parts[0])", "interest:\(parts[1])", Double(v) / maxPair * 0.8, "often together")
        }

        // People
        for p in analysis.people.prefix(22) where p.total >= 10 {
            let id = "person:\(p.id)"
            addNode(GraphNode(id: id, label: p.name, kind: .person, weight: p.closeness / 100, group: 0,
                              detail: "\(p.total.formatted()) messages · \(p.tier)", symbol: "person.fill",
                              evidence: p.topWords.prefix(4).map { Evidence(text: "Often says “\($0)”") }))
            addEdge("me", id, p.closeness / 100, p.tier.lowercased())
            for name in p.sharedInterests.prefix(2) {
                if let cat = InterestTaxonomy.categories.first(where: { $0.name == name }) { addEdge(id, "interest:\(cat.id)", 0.5, "talks about") }
            }
        }
        // People who share group threads
        let groupPeople = analysis.people.prefix(22).filter { $0.total >= 10 }
        for i in 0..<groupPeople.count {
            for j in (i + 1)..<groupPeople.count {
                let shared = Set(groupPeople[i].threadIds).intersection(groupPeople[j].threadIds).filter { id in ctx.conversations[id]?.isGroup == true }
                if !shared.isEmpty { addEdge("person:\(groupPeople[i].id)", "person:\(groupPeople[j].id)", min(1, 0.3 + 0.2 * Double(shared.count)), "same groups") }
            }
        }
        // Places
        for pl in analysis.overview.topPlaces.prefix(8) where pl.count >= 2 {
            let id = "place:\(StableHash.hex(pl.name).prefix(10))"
            addNode(GraphNode(id: id, label: TextUtils.truncate(pl.name, 26), kind: .place, weight: min(1, log(Double(pl.count) + 1) / 4), group: 0,
                              detail: "\(pl.count) visits", symbol: "mappin.circle.fill", evidence: []))
            addEdge("me", id, min(1, Double(pl.count) / 30), "visited")
            addEdge(id, "interest:travel", 0.3, "travel")
        }

        // Communities via weighted label propagation (excluding the central node)
        var labels: [String: Int] = [:]
        for (i, n) in g.nodes.enumerated() { labels[n.id] = i }
        var adjacency: [String: [(String, Double)]] = [:]
        for e in g.edges where e.source != "me" && e.target != "me" {
            adjacency[e.source, default: []].append((e.target, e.weight))
            adjacency[e.target, default: []].append((e.source, e.weight))
        }
        for _ in 0..<8 {
            for n in g.nodes.shuffledDeterministic() where n.id != "me" {
                guard let nbrs = adjacency[n.id], !nbrs.isEmpty else { continue }
                var votes: [Int: Double] = [:]
                for (m, w) in nbrs { votes[labels[m] ?? 0, default: 0] += w }
                if let best = votes.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }) { labels[n.id] = best.key }
            }
        }
        var remap: [Int: Int] = [:]
        for i in g.nodes.indices {
            if g.nodes[i].id == "me" { g.nodes[i].group = 0; continue }
            let l = labels[g.nodes[i].id] ?? 0
            if remap[l] == nil { remap[l] = remap.count + 1 }
            g.nodes[i].group = remap[l]!
        }
        return g
    }
}

private extension Array where Element == GraphNode {
    /// Stable pseudo-random order so community detection is reproducible.
    func shuffledDeterministic() -> [GraphNode] {
        sorted { StableHash.hex($0.id) < StableHash.hex($1.id) }
    }
}

enum YearBuilder {
    static func build(ctx: AnalysisContext) -> [YearReview] {
        let monthNames = DateFormatter().monthSymbols ?? []
        return ctx.years.keys.sorted().compactMap { y in
            guard let a = ctx.years[y], a.total > 0 else { return nil }
            func top(_ d: [String: Int], _ n: Int) -> [NamedCount] { d.sorted { $0.value > $1.value }.prefix(n).map { NamedCount(name: $0.key, count: $0.value) } }
            let peopleNames = top(a.people, 5).map { nc -> NamedCount in
                NamedCount(name: ctx.people[nc.name]?.displayName ?? nc.name, count: nc.count)
            }
            let busiest = a.months.max { $0.value < $1.value }.map { $0.key } ?? 1
            let interests = a.interests.sorted { $0.value > $1.value }.prefix(5).compactMap { k, v in InterestTaxonomy.byId[k].map { NamedCount(name: $0.name, count: Int(v)) } }
            var highlights: [String] = []
            if let p = peopleNames.first { highlights.append("Your most-messaged person was \(p.name) (\(p.count.formatted()) messages).") }
            if let ar = top(a.artists, 1).first { highlights.append("Your top artist was \(ar.name) with \(ar.count) plays.") }
            if let i = interests.first { highlights.append("\(i.name) was your biggest interest.") }
            if a.newPeople > 0 { highlights.append("You started talking with \(a.newPeople) new people.") }
            if let w = top(a.words, 1).first { highlights.append("Your word of the year: “\(w.name)”.") }
            return YearReview(year: y, total: a.total, messagesSent: a.sent, topPeople: peopleNames, topArtists: top(a.artists, 5),
                              topWords: top(a.words, 10), topInterests: interests, topPlaces: top(a.places, 5),
                              busiestMonth: busiest >= 1 && busiest <= monthNames.count ? monthNames[busiest - 1] : "",
                              newPeople: a.newPeople, mood: a.sentN > 0 ? a.sentSum / Double(a.sentN) : 0, highlights: highlights)
        }
    }
}
