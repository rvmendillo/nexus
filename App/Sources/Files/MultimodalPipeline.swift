import Foundation
import UIKit
import NexusKit

/// Cooperative multimodal analysis: Apple Vision/PDFKit/Speech extract evidence, a vision-language
/// model looks at the pixels, language models interpret, and the chair model synthesizes one answer.
@MainActor
final class MultimodalPipeline: ObservableObject {
    struct Step: Identifiable, Hashable {
        let id = UUID()
        let engine: String
        let role: String
        let output: String
    }

    struct Result {
        var answer: String
        var steps: [Step]
        var usedAI: Bool
    }

    @Published var status = ""

    func analyze(files: [LibraryFile], library: FileLibrary, question: String?, deep: Bool) async -> Result {
        var steps: [Step] = []
        var evidence = ""
        let ai = AIHub.shared
        for file in files.prefix(6) {
            status = "Reading \(file.name)…"
            let content = await MediaAnalyzer.extract(url: library.url(for: file), kind: file.fileKind)
            steps.append(Step(engine: content.tools.isEmpty ? "NEXUS" : content.tools.joined(separator: " + "), role: "Extracted facts from \(file.name)",
                              output: content.facts.joined(separator: "\n")))
            evidence += "FILE: \(file.name) (\(file.fileKind.rawValue), \(ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file)))\n"
            evidence += "FACTS: \(content.facts.joined(separator: "; "))\n"
            if !content.text.isEmpty { evidence += "CONTENT (excerpt):\n\(content.text.prefix(deep ? 6_000 : 3_000))\n" }

            if !content.images.isEmpty, ai.canSee {
                for (i, img) in content.images.prefix(file.fileKind == .video ? 3 : 2).enumerated() {
                    status = "Looking at \(file.name)\(content.images.count > 1 ? " (\(i + 1))" : "")…"
                    guard let rgb = RGBImage(image: img) else { continue }
                    let ask = question.map { "\(Prompts.vision)\nThe user also asks: \($0)" } ?? Prompts.vision
                    if let description = try? await ai.complete(system: "You are a careful visual assistant.", prompt: ask, purpose: .vision, sampling: .precise, images: [rgb]), !description.isEmpty {
                        let modelName = ai.loadedModelID.flatMap { ModelStore.shared.spec($0)?.name } ?? "Vision model"
                        steps.append(Step(engine: modelName, role: "Looked at the \(file.fileKind == .video ? "video frame" : file.fileKind == .pdf ? "page" : "image")", output: description))
                        evidence += "VISUAL DESCRIPTION: \(description)\n"
                    }
                }
            }
            evidence += "\n"
        }
        let q = question?.isEmpty == false ? question! : "Explain what these files are and what matters in them."
        guard ai.canGenerate else {
            let answer = "Here's what I could read on-device:\n\n" + steps.map { "**\($0.role)**\n\($0.output)" }.joined(separator: "\n\n") +
                "\n\nFor a fuller explanation, download an AI model (Qwen3.5 2B can also see images) in AI Models."
            return Result(answer: answer, steps: steps, usedAI: false)
        }
        if deep {
            status = "AI Council is reviewing…"
            let (opinions, answer) = await ai.council(question: q, evidence: String(evidence.prefix(12_000)), analyticFacts: steps.map { $0.output }.joined(separator: "\n")) { [weak self] s in self?.status = s }
            for o in opinions.dropFirst() { steps.append(Step(engine: o.engine, role: "Independent interpretation", output: o.text)) }
            status = ""
            return Result(answer: answer, steps: steps, usedAI: true)
        }
        status = "Writing the explanation…"
        let answer = (try? await ai.complete(system: Prompts.fileAnalyst, prompt: "QUESTION: \(q)\n\n\(evidence.prefix(12_000))", purpose: .analysis, sampling: .balanced))
            ?? steps.map { $0.output }.joined(separator: "\n")
        steps.append(Step(engine: ai.activeEngineName, role: "Synthesized the answer", output: "—"))
        status = ""
        return Result(answer: answer, steps: steps, usedAI: true)
    }
}
