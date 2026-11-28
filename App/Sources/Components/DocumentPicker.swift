import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// UIKit document picker. With `asCopy`, iOS first makes a local copy of every picked file inside the app
/// (downloading it from iCloud, Google Drive, Dropbox… if needed), so imports never depend on
/// security-scoped access to the original location.
struct DocumentPicker: UIViewControllerRepresentable {
    let types: [UTType]
    var allowsMultipleSelection = true
    var asCopy = true
    let onPick: ([URL]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: asCopy)
        picker.allowsMultipleSelection = allowsMultipleSelection
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void
        init(onPick: @escaping ([URL]) -> Void) { self.onPick = onPick }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }
    }
}

extension View {
    /// Presents the document picker as a sheet; picked files arrive as local copies by default.
    func documentPicker(isPresented: Binding<Bool>, types: [UTType], allowsMultipleSelection: Bool = true, asCopy: Bool = true,
                        onPick: @escaping ([URL]) -> Void) -> some View {
        sheet(isPresented: isPresented) {
            DocumentPicker(types: types, allowsMultipleSelection: allowsMultipleSelection, asCopy: asCopy) { urls in
                isPresented.wrappedValue = false
                onPick(urls)
            }
            .ignoresSafeArea()
        }
    }
}

/// File types offered when importing exports.
enum ImportTypes {
    static let exports: [UTType] = {
        var types: [UTType] = [.zip, .json, .commaSeparatedText, .plainText, .html, .xml, .vCard, .calendarEvent, .emailMessage, .pdf, .data, .item]
        for ext in ["mbox", "ics", "vcf", "tsv", "jsonl", "js", "gguf"] {
            if let t = UTType(filenameExtension: ext), !types.contains(t) { types.append(t) }
        }
        return types
    }()
}
