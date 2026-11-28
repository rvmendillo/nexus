import SwiftUI
import NexusKit

/// Animated storybook of the user's life: original cartoon characters, living scenes, narration and music.
struct StorybookView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var ai: AIHub
    @ObservedObject private var speaker = Speaker.shared
    @State private var chapterIndex = 0
    @State private var pageIndex = 0
    @State private var narrate = true
    @State private var music = true
    @State private var autoplay = true
    @State private var rewritten: [String: [String]] = [:]
    @State private var rewriting = false
    @State private var showFacts = false
    @State private var turn: Double = 0

    var chapters: [StoryChapter] { app.analysis.story }
    var chapter: StoryChapter? { chapters.indices.contains(chapterIndex) ? chapters[chapterIndex] : nil }
    var pages: [String] { chapter.map { rewritten[$0.id] ?? $0.pages } ?? [] }
    var pageText: String { pages.indices.contains(pageIndex) ? pages[pageIndex] : "" }

    var body: some View {
        ZStack {
            if let chapter {
                TimelineView(.animation) { ctx in
                    let t = ctx.date.timeIntervalSinceReferenceDate
                    StorySceneView(scene: chapter.scene, time: t, talking: speaker.isSpeaking)
                }
                .ignoresSafeArea()
                .rotation3DEffect(.degrees(turn), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                VStack {
                    header(chapter)
                    Spacer()
                    pageCard
                    controls
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 90)
            } else {
                CosmicBackground()
                EmptyStateView(symbol: "book.closed", title: "Your storybook is empty", message: "Import your data and NEXUS will turn your life into an animated story.").padding()
            }
        }
        .navigationTitle("Storybook")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach(Array(chapters.enumerated()), id: \.offset) { i, c in Button(c.title) { go(chapter: i, page: 0) } }
                } label: { Image(systemName: "list.bullet.rectangle.portrait") }
            }
        }
        .sheet(isPresented: $showFacts) { factsSheet.presentationDetents([.medium]) }
        .onAppear { startMusic(); speakCurrent() }
        .onDisappear { StoryMusic.shared.stop(); speaker.stop(); speaker.onFinish = nil }
        .onChange(of: music) { _, on in if on { startMusic() } else { StoryMusic.shared.stop() } }
        .onChange(of: speaker.isSpeaking) { _, speaking in StoryMusic.shared.duck(speaking) }
    }

    func header(_ c: StoryChapter) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Chapter \(chapterIndex + 1) of \(chapters.count)").font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.85))
                Text(c.title).font(.headline.weight(.heavy)).foregroundStyle(.white).shadow(radius: 3)
            }
            Spacer()
            Button { showFacts = true } label: { Image(systemName: "info.circle.fill").font(.title3).foregroundStyle(.white) }
        }
        .padding(.top, 8)
    }

    var pageCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(highlighted(pageText))
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundStyle(Color(red: 0.2, green: 0.15, blue: 0.3))
                .fixedSize(horizontal: false, vertical: true)
                .animation(.easeInOut(duration: 0.15), value: speaker.spokenRange)
            HStack {
                ForEach(0..<pages.count, id: \.self) { i in Circle().fill(i == pageIndex ? Theme.pink : Color.black.opacity(0.15)).frame(width: 7, height: 7) }
                Spacer()
                if rewriting { ProgressView().tint(Theme.violet) }
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color(red: 1, green: 0.98, blue: 0.93)).shadow(color: .black.opacity(0.25), radius: 12, y: 6))
        .gesture(DragGesture(minimumDistance: 30).onEnded { v in v.translation.width < 0 ? next() : previous() })
        .id("\(chapterIndex)-\(pageIndex)")
        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
    }

    var controls: some View {
        HStack(spacing: 14) {
            Button(action: previous) { Image(systemName: "chevron.left.circle.fill") }
            Button { narrate.toggle(); if narrate { speakCurrent() } else { speaker.stop() } } label: { Image(systemName: narrate ? "speaker.wave.2.circle.fill" : "speaker.slash.circle.fill") }
            Button { music.toggle() } label: { Image(systemName: music ? "music.note.house.fill" : "music.note.house") }
            Button { autoplay.toggle() } label: { Image(systemName: autoplay ? "play.circle.fill" : "pause.circle.fill") }
            if ai.canGenerate {
                Button { Task { await makeMagical() } } label: { Image(systemName: "wand.and.stars") }.disabled(rewriting)
            }
            Button(action: next) { Image(systemName: "chevron.right.circle.fill") }
        }
        .font(.system(size: 30))
        .foregroundStyle(.white)
        .shadow(radius: 4)
        .padding(.top, 10)
    }

    var factsSheet: some View {
        NavigationStack {
            List {
                Section("Facts behind this chapter") { ForEach(chapter?.facts ?? []) { Text($0.text) } }
                if let s = chapter?.start, let e = chapter?.end { Section("When") { Text("\(formatDate(s)) – \(formatDate(e))") } }
                Section { Text("Every page is based on your real data. Characters are original NEXUS mascots: Nexi the star-sprite and Pip the songbird.").font(.caption).foregroundStyle(.secondary) }
            }
            .navigationTitle("Behind the story")
        }
    }

    func highlighted(_ text: String) -> AttributedString {
        var a = AttributedString(text)
        if let r = speaker.spokenRange, speaker.isSpeaking, let range = Range(r, in: text),
           let lower = AttributedString.Index(range.lowerBound, within: a), let upper = AttributedString.Index(range.upperBound, within: a) {
            a[lower..<upper].foregroundColor = Color(red: 0.85, green: 0.2, blue: 0.5)
            a[lower..<upper].backgroundColor = Color.yellow.opacity(0.35)
        }
        return a
    }

    func startMusic() {
        guard music, let c = chapter else { return }
        StoryMusic.shared.start(mood: mood(c))
    }

    func mood(_ c: StoryChapter) -> StoryMusic.Mood { c.scene.mood == "stormy" ? .stormy : c.scene.mood == "bright" ? .bright : .calm }

    func speakCurrent() {
        guard narrate, !pageText.isEmpty else { return }
        speaker.onFinish = {
            guard autoplay else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { next() }
        }
        speaker.speak(pageText, rate: 0.45, pitch: 1.12)
    }

    func go(chapter c: Int, page p: Int) {
        speaker.stop()
        withAnimation(.easeInOut(duration: 0.25)) { turn = c == chapterIndex ? 0 : -12 }
        withAnimation(.spring(duration: 0.55)) {
            chapterIndex = c
            pageIndex = p
            turn = 0
        }
        if let ch = chapter { StoryMusic.shared.setMood(mood(ch)) }
        Haptics.soft()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { speakCurrent() }
    }

    func next() {
        if pageIndex + 1 < pages.count { go(chapter: chapterIndex, page: pageIndex + 1) }
        else if chapterIndex + 1 < chapters.count { go(chapter: chapterIndex + 1, page: 0) }
    }

    func previous() {
        if pageIndex > 0 { go(chapter: chapterIndex, page: pageIndex - 1) }
        else if chapterIndex > 0 { go(chapter: chapterIndex - 1, page: 0) }
    }

    /// Rewrites this chapter's pages in a warmer storybook voice, keeping every fact.
    func makeMagical() async {
        guard let c = chapter else { return }
        rewriting = true
        defer { rewriting = false }
        var out: [String] = []
        for page in c.pages {
            let facts = c.facts.map { $0.text }.joined(separator: "; ")
            if let text = try? await ai.complete(system: Prompts.storyteller, prompt: "FACTS: \(facts)\nPAGE: \(page)\n\nRewrite this page.", purpose: .story, sampling: .creative), !text.isEmpty {
                out.append(text)
            } else { out.append(page) }
        }
        rewritten[c.id] = out
        speakCurrent()
    }
}

/// A living, layered scene chosen from the chapter's setting, season, time of day and mood.
struct StorySceneView: View {
    let scene: NexusKit.StoryScene
    let time: Double
    var talking: Bool

    var skyColors: [Color] {
        switch scene.timeOfDay {
        case "night": return [Color(red: 0.06, green: 0.07, blue: 0.25), Color(red: 0.2, green: 0.12, blue: 0.4)]
        case "sunset": return [Color(red: 0.98, green: 0.55, blue: 0.4), Color(red: 0.95, green: 0.45, blue: 0.65), Color(red: 0.45, green: 0.3, blue: 0.7)]
        default: return scene.mood == "stormy" ? [Color(red: 0.45, green: 0.52, blue: 0.62), Color(red: 0.7, green: 0.75, blue: 0.82)] : [Color(red: 0.45, green: 0.78, blue: 1), Color(red: 0.8, green: 0.93, blue: 1)]
        }
    }

    var groundColors: (Color, Color, Color) {
        switch scene.setting {
        case "beach": return (Color(red: 0.98, green: 0.88, blue: 0.62), Color(red: 0.2, green: 0.6, blue: 0.85), Color(red: 0.95, green: 0.82, blue: 0.55))
        case "city": return (Color(red: 0.35, green: 0.38, blue: 0.55), Color(red: 0.28, green: 0.3, blue: 0.45), Color(red: 0.45, green: 0.47, blue: 0.6))
        case "court", "arcade", "stage": return (Color(red: 0.85, green: 0.55, blue: 0.35), Color(red: 0.7, green: 0.42, blue: 0.3), Color(red: 0.92, green: 0.65, blue: 0.4))
        default:
            if scene.season == "festive" { return (Color(red: 0.92, green: 0.95, blue: 1), Color(red: 0.82, green: 0.88, blue: 0.96), Color(red: 0.97, green: 0.98, blue: 1)) }
            return (Color(red: 0.45, green: 0.8, blue: 0.45), Color(red: 0.3, green: 0.65, blue: 0.4), Color(red: 0.55, green: 0.88, blue: 0.5))
        }
    }

    static func cloudWidth(_ i: Int) -> CGFloat { 110 + CGFloat(i) * 20 }

    /// Clouds drift right and wrap around; split out to keep the view body cheap to type-check.
    static func cloudPosition(_ i: Int, time: Double, width w: CGFloat, height h: CGFloat) -> CGPoint {
        let speed: Double = 8 + Double(i) * 4
        let span: Double = Double(w) + 240
        let travel: Double = (time * speed + Double(i) * 160).truncatingRemainder(dividingBy: span)
        let y: CGFloat = h * (0.12 + CGFloat(i) * 0.07)
        return CGPoint(x: CGFloat(travel) - 120, y: y)
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                LinearGradient(colors: skyColors, startPoint: .top, endPoint: .bottom)
                if scene.timeOfDay == "night" || scene.season == "starry" { StarField(count: 60) }
                // Sun or moon
                Group {
                    if scene.timeOfDay == "night" {
                        Circle().fill(Color(red: 1, green: 0.97, blue: 0.85)).frame(width: 64).overlay(Circle().fill(skyColors[0]).frame(width: 52).offset(x: 16, y: -8))
                    } else {
                        Circle().fill(RadialGradient(colors: [Color(red: 1, green: 0.95, blue: 0.6), Color(red: 1, green: 0.75, blue: 0.3)], center: .center, startRadius: 4, endRadius: 46)).frame(width: 84)
                            .shadow(color: .yellow.opacity(0.6), radius: 24)
                            .scaleEffect(1 + sin(time * 1.2) * 0.03)
                    }
                }
                .position(x: w * 0.8, y: h * 0.15)
                // Clouds drift
                let cloudOpacity: Double = scene.mood == "stormy" ? 0.75 : 0.9
                ForEach(0..<4, id: \.self) { i in
                    CloudShape().fill(Color.white.opacity(cloudOpacity))
                        .frame(width: Self.cloudWidth(i), height: 44)
                        .position(Self.cloudPosition(i, time: time, width: w, height: h))
                }
                // Parallax hills / ground
                let g = groundColors
                // Ground fill, so the raised stage never shows sky beneath it.
                Rectangle().fill(g.2).frame(width: w, height: h * 0.32).position(x: w / 2, y: h * 0.84)
                // The stage sits higher than the page card so the characters stay visible above the text.
                Group {
                    HillShape(amplitude: 26, frequency: 1.3, phase: CGFloat(time * 0.05), baseline: 0.62).fill(g.1.opacity(0.8))
                    SceneProps(setting: scene.setting, time: time).frame(width: w, height: h)
                    HillShape(amplitude: 18, frequency: 2.1, phase: CGFloat(-time * 0.08), baseline: 0.72).fill(g.0)
                    HillShape(amplitude: 10, frequency: 3.2, phase: CGFloat(time * 0.12), baseline: 0.8).fill(g.2)
                    // Characters
                    HeroCharacter(time: time, walking: true).scaleEffect(0.95).position(x: w * 0.32 + CGFloat(sin(time * 0.4)) * 12, y: h * 0.64)
                    NexiCharacter(time: time, talking: talking).scaleEffect(0.82).position(x: w * 0.68, y: h * 0.42)
                }
                .offset(y: -h * 0.12)
                if scene.companion == "Pip" || scene.timeOfDay != "night" {
                    PipCharacter(time: time).position(x: w * 0.2 + CGFloat((time * 30).truncatingRemainder(dividingBy: Double(w * 0.6))), y: h * 0.28)
                }
                WeatherLayer(kind: scene.mood == "stormy" ? "rain" : scene.season == "festive" ? "snow" : scene.timeOfDay == "night" ? "fireflies" : scene.season == "summer" ? "petals" : "none", time: time)
            }
        }
    }
}

struct CloudShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.addEllipse(in: CGRect(x: r.minX, y: r.midY - r.height * 0.2, width: r.width * 0.45, height: r.height * 0.7))
        p.addEllipse(in: CGRect(x: r.minX + r.width * 0.25, y: r.minY, width: r.width * 0.45, height: r.height * 0.9))
        p.addEllipse(in: CGRect(x: r.minX + r.width * 0.5, y: r.midY - r.height * 0.25, width: r.width * 0.5, height: r.height * 0.75))
        return p
    }
}

struct SceneProps: View {
    let setting: String
    let time: Double
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            switch setting {
            case "beach":
                ZStack {
                    Rectangle().fill(LinearGradient(colors: [Color(red: 0.2, green: 0.6, blue: 0.9), Color(red: 0.3, green: 0.75, blue: 0.95)], startPoint: .top, endPoint: .bottom))
                        .frame(height: h * 0.14).position(x: w / 2, y: h * 0.62)
                    HillShape(amplitude: 4, frequency: 8, phase: CGFloat(time * 1.5), baseline: 0.5).fill(Color.white.opacity(0.5)).frame(height: h * 0.14).position(x: w / 2, y: h * 0.6)
                    PalmTree().frame(width: 90, height: 170).position(x: w * 0.12, y: h * 0.55)
                }
            case "city":
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(0..<8, id: \.self) { i in
                        let bh = h * (0.16 + CGFloat((i * 37) % 11) / 60)
                        RoundedRectangle(cornerRadius: 4).fill(Color(red: 0.22, green: 0.25, blue: 0.42))
                            .frame(width: w / 10, height: bh)
                            .overlay(VStack(spacing: 6) { ForEach(0..<4, id: \.self) { r in HStack(spacing: 5) { ForEach(0..<2, id: \.self) { c in Rectangle().fill(Color.yellow.opacity(((i + r + c + Int(time)) % 3 == 0) ? 0.9 : 0.25)).frame(width: 6, height: 6) } } } }.padding(.top, 8), alignment: .top)
                    }
                }
                .position(x: w / 2, y: h * 0.62 - h * 0.08)
            case "forest", "hilltop":
                ForEach(0..<6, id: \.self) { i in
                    TreeShape().fill(Color(red: 0.18, green: 0.5 + Double(i % 3) * 0.05, blue: 0.3)).frame(width: 60, height: 110)
                        .rotationEffect(.degrees(sin(time + Double(i)) * 2), anchor: .bottom)
                        .position(x: w * (0.08 + CGFloat(i) * 0.17), y: h * 0.58)
                }
            case "court":
                ZStack {
                    Rectangle().fill(Color.white.opacity(0.85)).frame(width: 6, height: 120).position(x: w * 0.86, y: h * 0.52)
                    Rectangle().fill(Color.white).frame(width: 46, height: 34).overlay(Rectangle().stroke(Theme.coral, lineWidth: 3)).position(x: w * 0.83, y: h * 0.44)
                    Circle().stroke(Theme.coral, lineWidth: 3).frame(width: 30, height: 8).position(x: w * 0.8, y: h * 0.47)
                    Circle().fill(Color.orange).frame(width: 22).overlay(Circle().stroke(.black.opacity(0.4), lineWidth: 1)).position(x: w * 0.5, y: h * 0.62 - abs(sin(time * 4)) * 60)
                }
            case "stage":
                ZStack {
                    ForEach(0..<3, id: \.self) { i in
                        Triangle().fill(LinearGradient(colors: [Color.yellow.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                            .frame(width: 140, height: h * 0.5).rotationEffect(.degrees(180 + sin(time + Double(i)) * 15))
                            .position(x: w * (0.2 + CGFloat(i) * 0.3), y: h * 0.3)
                    }
                    ForEach(0..<5, id: \.self) { i in
                        Image(systemName: "music.note").font(.title).foregroundStyle(.white.opacity(0.8))
                            .position(x: w * (0.15 + CGFloat(i) * 0.18), y: h * 0.4 - CGFloat((time * 30 + Double(i) * 40).truncatingRemainder(dividingBy: 120)))
                    }
                }
            case "library":
                HStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { s in
                        VStack(spacing: 4) {
                            ForEach(0..<3, id: \.self) { r in
                                HStack(spacing: 2) { ForEach(0..<6, id: \.self) { b in Rectangle().fill(Theme.color(for: s * 7 + r * 3 + b)).frame(width: 9, height: 26) } }
                            }
                        }
                        .padding(6).background(Color(red: 0.55, green: 0.35, blue: 0.2))
                    }
                }
                .position(x: w / 2, y: h * 0.5)
            case "kitchen":
                ZStack {
                    RoundedRectangle(cornerRadius: 8).fill(Color(red: 0.85, green: 0.85, blue: 0.9)).frame(width: 160, height: 70).position(x: w * 0.75, y: h * 0.58)
                    Capsule().fill(Color(red: 0.3, green: 0.3, blue: 0.35)).frame(width: 70, height: 40).position(x: w * 0.75, y: h * 0.5)
                    ForEach(0..<3, id: \.self) { i in
                        Circle().fill(Color.white.opacity(0.5)).frame(width: 14).position(x: w * 0.75 + CGFloat(i * 10 - 10), y: h * 0.45 - CGFloat((time * 20 + Double(i) * 15).truncatingRemainder(dividingBy: 60)))
                    }
                }
            case "arcade":
                HStack(spacing: 16) {
                    ForEach(0..<3, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 8).fill(Color(red: 0.25, green: 0.2, blue: 0.45)).frame(width: 60, height: 110)
                            .overlay(RoundedRectangle(cornerRadius: 4).fill(Theme.color(for: Int(time * 2) + i).opacity(0.8)).frame(width: 44, height: 34).padding(.top, 10), alignment: .top)
                    }
                }
                .position(x: w / 2, y: h * 0.54)
            case "studio":
                ZStack {
                    Path { p in p.move(to: CGPoint(x: 0, y: 120)); p.addLine(to: CGPoint(x: 40, y: 0)); p.addLine(to: CGPoint(x: 80, y: 120)) }.stroke(Color(red: 0.5, green: 0.3, blue: 0.2), lineWidth: 5).frame(width: 80, height: 120).position(x: w * 0.8, y: h * 0.5)
                    RoundedRectangle(cornerRadius: 4).fill(.white).frame(width: 70, height: 56)
                        .overlay(Circle().fill(Theme.pink).frame(width: 18).offset(x: -12, y: -6)).overlay(Rectangle().fill(Theme.cyan).frame(width: 30, height: 10).offset(x: 10, y: 10))
                        .position(x: w * 0.8, y: h * 0.45)
                }
            default:
                ForEach(0..<14, id: \.self) { i in
                    FlowerView(color: Theme.color(for: i)).scaleEffect(0.8).rotationEffect(.degrees(sin(time * 2 + Double(i)) * 8))
                        .position(x: w * (0.04 + CGFloat(i) * 0.07), y: h * (0.7 + CGFloat(i % 3) * 0.03))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct PalmTree: View {
    var body: some View {
        ZStack(alignment: .top) {
            Capsule().fill(Color(red: 0.6, green: 0.4, blue: 0.2)).frame(width: 12, height: 150).rotationEffect(.degrees(6)).offset(y: 20)
            ForEach(0..<5, id: \.self) { i in
                Capsule().fill(Color(red: 0.2, green: 0.65, blue: 0.3)).frame(width: 14, height: 70).rotationEffect(.degrees(Double(i) * 72), anchor: .bottom).offset(y: -50)
            }
        }
    }
}

struct TreeShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY * 0.8))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY * 0.8))
        p.closeSubpath()
        p.addRect(CGRect(x: r.midX - 5, y: r.maxY * 0.8, width: 10, height: r.maxY * 0.2))
        return p
    }
}

struct FlowerView: View {
    let color: Color
    var body: some View {
        ZStack {
            Capsule().fill(Color(red: 0.25, green: 0.6, blue: 0.3)).frame(width: 3, height: 22).offset(y: 14)
            ForEach(0..<5, id: \.self) { i in Circle().fill(color).frame(width: 9).offset(y: -6).rotationEffect(.degrees(Double(i) * 72)) }
            Circle().fill(Color.yellow).frame(width: 7)
        }
    }
}

struct WeatherLayer: View {
    let kind: String
    let time: Double
    var body: some View {
        Canvas { ctx, size in
            var rng = SplitMix(seed: 3)
            switch kind {
            case "rain":
                for _ in 0..<90 {
                    let x = rng.next() * size.width
                    let speed = 300 + rng.next() * 200
                    let y = (rng.next() * size.height + time * speed).truncatingRemainder(dividingBy: size.height)
                    var p = Path(); p.move(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x - 3, y: y + 12))
                    ctx.stroke(p, with: .color(.white.opacity(0.5)), lineWidth: 1.2)
                }
            case "snow", "petals":
                for i in 0..<60 {
                    let x = (rng.next() * size.width + sin(time + Double(i)) * 20)
                    let y = (rng.next() * size.height + time * (30 + rng.next() * 30)).truncatingRemainder(dividingBy: size.height)
                    let r = 2 + rng.next() * 3
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r, height: kind == "petals" ? r * 0.6 : r)), with: .color(kind == "snow" ? .white.opacity(0.9) : Theme.pink.opacity(0.8)))
                }
            case "fireflies":
                for i in 0..<25 {
                    let x = rng.next() * size.width + sin(time * 0.7 + Double(i)) * 25
                    let y = size.height * (0.45 + rng.next() * 0.4) + cos(time * 0.9 + Double(i)) * 18
                    let a = 0.4 + 0.6 * abs(sin(time * 2 + Double(i)))
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 4, height: 4)), with: .color(Color(red: 1, green: 0.95, blue: 0.5).opacity(a)))
                }
            default:
                break
            }
        }
        .allowsHitTesting(false)
    }
}
