import Foundation
import UIKit
import Vision
import PDFKit
import AVFoundation
import Speech
import ImageIO
import QuickLookThumbnailing
import NexusKit

/// What on-device tools could extract from a file before any language model sees it.
struct ExtractedContent {
    var kind: FileKind
    var text: String = ""
    var facts: [String] = []
    var images: [UIImage] = []
    var tools: [String] = []
    var createdAt: Double?
    var latitude: Double?
    var longitude: Double?
}

/// Apple frameworks working together: Vision (OCR, labels, faces, barcodes), PDFKit, Speech,
/// AVFoundation (video frames), QuickLook thumbnails, plus NEXUS parsers for CSV/JSON/Office.
enum MediaAnalyzer {
    static func extract(url: URL, kind: FileKind) async -> ExtractedContent {
        var c = ExtractedContent(kind: kind)
        switch kind {
        case .image: await image(url, into: &c)
        case .pdf: await pdf(url, into: &c)
        case .text: text(url, into: &c)
        case .csv: csv(url, into: &c)
        case .json: json(url, into: &c)
        case .audio: await audio(url, into: &c)
        case .video: await video(url, into: &c)
        case .document: await document(url, into: &c)
        case .archive:
            let names = OfficeText.listArchive(url: url)
            c.facts.append("ZIP archive with \(names.count) files")
            c.text = names.prefix(80).joined(separator: "\n")
            c.tools.append("Archive reader")
        case .model:
            c.facts.append("GGUF AI model file — install it from AI Models › Import.")
        case .other:
            await thumbnailOCR(url, into: &c)
        }
        return c
    }

    // MARK: Images

    static func image(_ url: URL, into c: inout ExtractedContent) async {
        guard let img = UIImage(contentsOfFile: url.path) else { c.facts.append("Couldn't decode this image."); return }
        c.facts.append("Image \(Int(img.size.width * img.scale))×\(Int(img.size.height * img.scale))")
        readMetadata(url, into: &c)
        let small = img.downscaled(maxDimension: 1_600)
        await visionAnalyze(small, into: &c)
        c.images = [small]
    }

    static func readMetadata(_ url: URL, into c: inout ExtractedContent) {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return }
        if let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any], let d = exif[kCGImagePropertyExifDateTimeOriginal] as? String {
            let f = DateFormatter()
            f.dateFormat = "yyyy:MM:dd HH:mm:ss"
            if let date = f.date(from: d) { c.createdAt = date.timeIntervalSince1970; c.facts.append("Taken \(date.formatted(date: .abbreviated, time: .shortened))") }
        }
        if let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any], var lat = gps[kCGImagePropertyGPSLatitude] as? Double, var lon = gps[kCGImagePropertyGPSLongitude] as? Double {
            if (gps[kCGImagePropertyGPSLatitudeRef] as? String) == "S" { lat = -lat }
            if (gps[kCGImagePropertyGPSLongitudeRef] as? String) == "W" { lon = -lon }
            c.latitude = lat; c.longitude = lon
            c.facts.append(String(format: "Location %.4f, %.4f", lat, lon))
        }
        if let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any], let model = tiff[kCGImagePropertyTIFFModel] as? String {
            c.facts.append("Camera: \(model)")
        }
    }

    static func visionAnalyze(_ image: UIImage, into c: inout ExtractedContent) async {
        guard let cg = image.normalizedCGImage() else { return }
        let result: (String, [String], Int, [String]) = await Task.detached(priority: .userInitiated) {
            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            let text = VNRecognizeTextRequest()
            text.recognitionLevel = .accurate
            text.usesLanguageCorrection = true
            text.automaticallyDetectsLanguage = true
            let classify = VNClassifyImageRequest()
            let faces = VNDetectFaceRectanglesRequest()
            let barcodes = VNDetectBarcodesRequest()
            try? handler.perform([text, classify, faces, barcodes])
            let lines = (text.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            let labels = (classify.results ?? []).filter { $0.confidence > 0.35 }.prefix(10).map { $0.identifier.replacingOccurrences(of: "_", with: " ") }
            let faceCount = faces.results?.count ?? 0
            let codes = (barcodes.results ?? []).compactMap { $0.payloadStringValue }
            return (lines.joined(separator: "\n"), Array(labels), faceCount, codes)
        }.value
        c.tools.append("Apple Vision")
        if !result.0.isEmpty { c.text += (c.text.isEmpty ? "" : "\n") + result.0; c.facts.append("Contains readable text (\(result.0.split(separator: "\n").count) lines)") }
        if !result.1.isEmpty { c.facts.append("Looks like: \(result.1.joined(separator: ", "))") }
        if result.2 > 0 { c.facts.append("\(result.2) face\(result.2 == 1 ? "" : "s") detected") }
        if !result.3.isEmpty { c.facts.append("Codes: \(result.3.prefix(3).joined(separator: ", "))") }
    }

    // MARK: PDF

    static func pdf(_ url: URL, into c: inout ExtractedContent) async {
        guard let doc = PDFDocument(url: url) else { c.facts.append("Couldn't open this PDF."); return }
        c.tools.append("PDFKit")
        c.facts.append("PDF with \(doc.pageCount) page\(doc.pageCount == 1 ? "" : "s")")
        if let title = doc.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String, !title.isEmpty { c.facts.append("Title: \(title)") }
        let text = doc.string ?? ""
        c.text = String(text.prefix(150_000))
        // Render the first pages: for scanned PDFs we OCR them; vision models can also read layout/charts.
        for i in 0..<min(2, doc.pageCount) {
            guard let page = doc.page(at: i) else { continue }
            let thumb = page.thumbnail(of: CGSize(width: 1_200, height: 1_600), for: .mediaBox)
            c.images.append(thumb)
            if text.trimmingCharacters(in: .whitespacesAndNewlines).count < 40 { await visionAnalyze(thumb, into: &c) }
        }
    }

    // MARK: Text, CSV, JSON

    static func readText(_ url: URL) -> String {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return "" }
        return String(data: data.prefix(4_000_000), encoding: .utf8) ?? String(data: data.prefix(4_000_000), encoding: .isoLatin1) ?? ""
    }

    static func text(_ url: URL, into c: inout ExtractedContent) {
        var t = readText(url)
        if ["html", "htm", "xml"].contains(url.pathExtension.lowercased()) { t = TextUtils.stripHTML(t) }
        c.text = String(t.prefix(150_000))
        let words = TextUtils.words(t)
        c.facts.append("\(words.count.formatted()) words, \(t.split(separator: "\n").count.formatted()) lines")
        c.tools.append("Text reader")
    }

    static func csv(_ url: URL, into c: inout ExtractedContent) {
        let (summary, table) = OfficeText.describeCSV(readText(url))
        c.facts.append(summary)
        c.text = ([table.header.joined(separator: " | ")] + table.rows.prefix(40).map { $0.joined(separator: " | ") }).joined(separator: "\n")
        c.tools.append("NEXUS table analyzer")
    }

    static func json(_ url: URL, into c: inout ExtractedContent) {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return }
        c.facts.append("Structure: " + OfficeText.describeJSON(data))
        c.text = String(String(decoding: data.prefix(60_000), as: UTF8.self))
        c.tools.append("NEXUS JSON analyzer")
    }

    // MARK: Audio & video

    static func audio(_ url: URL, into c: inout ExtractedContent) async {
        let asset = AVURLAsset(url: url)
        if let d = try? await asset.load(.duration) { c.facts.append("Audio, \(formatDuration(d.seconds))") }
        if let transcript = await transcribe(url) {
            c.text = transcript
            c.facts.append("Transcribed \(TextUtils.words(transcript).count) words")
            c.tools.append("Apple Speech")
        }
    }

    static func video(_ url: URL, into c: inout ExtractedContent) async {
        let asset = AVURLAsset(url: url)
        let seconds = (try? await asset.load(.duration))?.seconds ?? 0
        c.facts.append("Video, \(formatDuration(seconds))")
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1_024, height: 1_024)
        let count = seconds > 20 ? 4 : 2
        for i in 0..<count {
            let t = CMTime(seconds: max(0.1, seconds * (Double(i) + 0.5) / Double(count)), preferredTimescale: 600)
            if let frame = try? await generator.image(at: t) { c.images.append(UIImage(cgImage: frame.image)) }
        }
        if let first = c.images.first { await visionAnalyze(first, into: &c) }
        c.tools.append("AVFoundation frames")
        if seconds < 900, let transcript = await transcribe(url) {
            c.text += "\nSPOKEN: " + transcript
            c.tools.append("Apple Speech")
        }
    }

    static func transcribe(_ url: URL) async -> String? {
        let status = await withCheckedContinuation { (cont: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
        }
        guard status == .authorized, let recognizer = SFSpeechRecognizer() ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")), recognizer.isAvailable else { return nil }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        return await withCheckedContinuation { cont in
            var finished = false
            _ = recognizer.recognitionTask(with: request) { result, error in
                if finished { return }
                if let result, result.isFinal { finished = true; cont.resume(returning: result.bestTranscription.formattedString) }
                else if error != nil { finished = true; cont.resume(returning: nil) }
            }
        }
    }

    // MARK: Documents

    static func document(_ url: URL, into c: inout ExtractedContent) async {
        if let text = OfficeText.extract(url: url) {
            c.text = text
            c.facts.append("\(url.pathExtension.uppercased()) document, \(TextUtils.words(text).count.formatted()) words")
            c.tools.append("NEXUS document reader")
        }
        await thumbnailOCR(url, into: &c)
    }

    static func thumbnailOCR(_ url: URL, into c: inout ExtractedContent) async {
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 1_000, height: 1_300), scale: 1, representationTypes: .thumbnail)
        if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
            let img = rep.uiImage
            c.images.append(img)
            c.tools.append("QuickLook preview")
            if c.text.isEmpty { await visionAnalyze(img, into: &c) }
        }
    }

    static func formatDuration(_ s: Double) -> String {
        guard s.isFinite else { return "unknown length" }
        let m = Int(s) / 60, sec = Int(s) % 60
        return m > 0 ? "\(m)m \(sec)s" : "\(sec)s"
    }
}
