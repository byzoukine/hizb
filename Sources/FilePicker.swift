import SwiftUI
import UniformTypeIdentifiers

/// Choix d'un fichier dans « Fichiers ». iOS en remet une copie à l'app.
/// `fileImporter` donne un accès à l'original, ce qu'iOS refuse en silence quand l'identifiant de l'app n'est pas celui
/// du certificat (app signée par Feather) : le bouton « Ouvrir » ne fait alors rien.
private struct FilePicker: UIViewControllerRepresentable {
    let types: [UTType]
    let done: (URL) -> Void

    func makeCoordinator() -> Delegate { Delegate(done: done) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        Self.clean()
        let c = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: UIDocumentPickerViewController, context: Context) {}

    /// Les copies des choix précédents : l'app a déjà pris ce qu'il lui fallait.
    private static func clean() {
        let fm = FileManager.default, tmp = fm.temporaryDirectory
        for f in (try? fm.contentsOfDirectory(atPath: tmp.path)) ?? [] where f.hasSuffix("-Inbox") { try? fm.removeItem(at: tmp.appendingPathComponent(f)) }
    }

    final class Delegate: NSObject, UIDocumentPickerDelegate {
        let done: (URL) -> Void
        init(done: @escaping (URL) -> Void) { self.done = done }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { if let u = urls.first { done(u) } }
    }
}

extension View {
    func filePicker(isPresented: Binding<Bool>, types: [UTType], done: @escaping (URL) -> Void) -> some View {
        sheet(isPresented: isPresented) {
            FilePicker(types: types) { u in isPresented.wrappedValue = false; done(u) }.ignoresSafeArea()
        }
    }
}
