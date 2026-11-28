import SwiftUI
import Charts
import GRDB
import NexusKit

/// Searchable, filterable life timeline with a zoomable activity overview.
struct LifeTimelineView: View {
    @EnvironmentObject var app: AppState
    @State private var items: [Item] = []
    @State private var loading = false
    @State private var exhausted = false
    @State private var sources: Set<String> = []
    @State private var kinds: Set<String> = []
    @State private var search = ""
    @State private var searchResults: [Item]?
    @State private var selectedMonth: String?
    @State private var showOnThisDay = false

    var grouped: [(String, [Item])] {
        let list = searchResults ?? items
        let dict = Dictionary(grouping: list) { DateParsing.dayKey($0.timestamp ?? 0) }
        return dict.sorted { $0.key > $1.key }
    }

    var body: some View {
        List {
            Section {
                overview
                filters
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            if showOnThisDay {
                Section("On this day") { OnThisDayList() }.listRowBackground(Color.white.opacity(0.04))
            }
            ForEach(grouped, id: \.0) { day, dayItems in
                Section {
                    ForEach(dayItems) { item in ItemRow(item: item) }
                } header: {
                    Text(dayTitle(day)).font(.subheadline.weight(.bold)).foregroundStyle(Theme.cyan)
                }
                .listRowBackground(Color.white.opacity(0.04))
            }
            if searchResults == nil && !exhausted {
                HStack { Spacer(); ProgressView().tint(Theme.cyan); Spacer() }
                    .listRowBackground(Color.clear)
                    .onAppear { Task { await loadMore() } }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(CosmicBackground())
        .navigationTitle("Timeline")
        .searchable(text: $search, prompt: "Search everything you've imported")
        .onSubmit(of: .search) { runSearch() }
        .onChange(of: search) { _, v in if v.isEmpty { searchResults = nil } }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { withAnimation { showOnThisDay.toggle() } } label: { Image(systemName: showOnThisDay ? "calendar.badge.clock" : "calendar") }
            }
        }
        .task { if items.isEmpty { await loadMore() } }
    }

    var overview: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Activity over time").font(.headline).foregroundStyle(.white)
            Chart(app.analysis.overview.monthly) { m in
                AreaMark(x: .value("Month", Date(timeIntervalSince1970: m.date), unit: .month), y: .value("Moments", m.count))
                    .foregroundStyle(LinearGradient(colors: [Theme.cyan.opacity(0.6), Theme.violet.opacity(0.1)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.catmullRom)
                LineMark(x: .value("Month", Date(timeIntervalSince1970: m.date), unit: .month), y: .value("Moments", m.count))
                    .foregroundStyle(Theme.cyan).interpolationMethod(.catmullRom)
                if let sel = selectedMonth, sel == m.key {
                    RuleMark(x: .value("Month", Date(timeIntervalSince1970: m.date), unit: .month))
                        .foregroundStyle(.white.opacity(0.5))
                        .annotation(position: .top) { Text("\(m.key): \(m.count)").font(.caption2).padding(4).background(RoundedRectangle(cornerRadius: 6).fill(.black.opacity(0.6))) }
                }
            }
            .chartXSelection(value: Binding(get: { nil as Date? }, set: { d in
                if let d { selectedMonth = DateParsing.monthKey(d.timeIntervalSince1970) }
            }))
            .chartYAxis(.hidden)
            .chartXAxis { AxisMarks(values: .stride(by: .year)) { _ in AxisValueLabel(format: .dateTime.year()).foregroundStyle(.white.opacity(0.6)) } }
            .frame(height: 140)
            if let m = selectedMonth {
                Button("Jump to \(m)") { Task { await jump(to: m) } }.font(.caption.weight(.semibold))
            }
        }
        .glassCard()
    }

    var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(app.analysis.overview.sources.prefix(12)) { s in
                    let src = SourceKind.from(s.name)
                    Button { toggle(&sources, s.name) } label: { Chip(text: src.displayName, symbol: src.symbol, selected: sources.contains(s.name)) }
                }
                Divider().frame(height: 20)
                ForEach(app.analysis.overview.kinds.prefix(12)) { k in
                    let kind = ItemKind.from(k.name)
                    Button { toggle(&kinds, k.name) } label: { Chip(text: kind.displayName, symbol: kind.symbol, selected: kinds.contains(k.name)) }
                }
            }
        }
    }

    func toggle(_ set: inout Set<String>, _ v: String) {
        if set.contains(v) { set.remove(v) } else { set.insert(v) }
        Haptics.tap()
        items = []; exhausted = false
        Task { await loadMore() }
    }

    func loadMore() async {
        guard !loading, !exhausted, let store = app.store else { return }
        loading = true
        let before = items.last?.timestamp
        let s = Array(sources), k = Array(kinds)
        let page = (try? await Task.detached { try store.timeline(before: before, sources: s, kinds: k, limit: 150) }.value) ?? []
        items.append(contentsOf: page)
        exhausted = page.count < 150
        loading = false
    }

    func jump(to month: String) async {
        guard let store = app.store, let ts = DateParsing.parse(month + "-01") else { return }
        let next = ts + 32 * 86_400
        let s = Array(sources), k = Array(kinds)
        items = (try? await Task.detached { try store.timeline(before: next, sources: s, kinds: k, limit: 150) }.value) ?? []
        exhausted = false
    }

    func runSearch() {
        guard let store = app.store, !search.isEmpty else { return }
        let q = search
        Task { searchResults = (try? await Task.detached { try store.search(q, limit: 200) }.value) ?? [] }
    }

    func dayTitle(_ key: String) -> String {
        guard let ts = DateParsing.parse(key) else { return key }
        return Date(timeIntervalSince1970: ts + 43_200).formatted(date: .complete, time: .omitted)
    }
}

struct ItemRow: View {
    let item: Item
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: item.itemKind.symbol).font(.subheadline).foregroundStyle(Theme.cyan).frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(item.sourceKind.displayName).font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.55))
                    if let who = item.isSelf == true ? "You" : item.actor { Text("· \(who)").font(.caption2).foregroundStyle(.white.opacity(0.55)) }
                    Spacer()
                    if let d = item.date { Text(d.formatted(date: .omitted, time: .shortened)).font(.caption2).foregroundStyle(.white.opacity(0.45)) }
                }
                if let t = item.title { Text(t).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(2) }
                if let b = item.body { Text(b).font(.subheadline).foregroundStyle(.white.opacity(0.8)).lineLimit(4) }
                if let c = item.counterpart, item.itemKind != .message { Text(c).font(.caption).foregroundStyle(Theme.violet) }
            }
        }
        .padding(.vertical, 2)
    }
}

struct OnThisDayList: View {
    @EnvironmentObject var app: AppState
    @State private var items: [Item] = []
    var body: some View {
        Group {
            if items.isEmpty { Text("Nothing from this date in past years yet.").font(.caption).foregroundStyle(.white.opacity(0.6)) }
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.date.map { "\(Calendar.current.component(.year, from: $0))" } ?? "").font(.caption.weight(.bold)).foregroundStyle(Theme.gold)
                    ItemRow(item: item)
                }
            }
        }
        .task {
            guard let store = app.store else { return }
            let formatter = DateFormatter()
            formatter.dateFormat = "MM-dd"
            let key = formatter.string(from: Date())
            items = (try? await Task.detached {
                try store.items(sql: "SELECT * FROM item WHERE timestamp IS NOT NULL AND strftime('%m-%d', timestamp, 'unixepoch', 'localtime') = ? AND strftime('%Y', timestamp, 'unixepoch', 'localtime') < strftime('%Y', 'now') ORDER BY timestamp DESC LIMIT 40", arguments: [key])
            }.value) ?? []
        }
    }
}
