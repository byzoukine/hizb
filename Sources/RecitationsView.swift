import SwiftUI
import UniformTypeIdentifiers

struct RecitationsView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var picking = false
    @State private var toDelete: Recitation?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(library.recitations) { r in
                        Button {
                            if r.id != library.selectedID { player.stop(); library.select(r.id) }
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(r.name).font(.ui(17, bold: true)).foregroundStyle(theme.ink)
                                    Text(r.detail).font(.ui(13)).foregroundStyle(theme.mut)
                                }
                                Spacer()
                                if r.id == library.selectedID { Image(systemName: "checkmark").fontWeight(.bold) }
                            }
                            .frame(minHeight: 48)
                        }
                        .swipeActions {
                            Button("حذف") { toDelete = r }.tint(.red)
                        }
                    }
                } footer: { Text("يبقى موضعك في الختمة كما هو عند تغيير التلاوة، ويتابع من الآية نفسها إن أمكن.") }
                Section {
                    Button("إضافة تلاوة", systemImage: "folder.badge.plus") { picking = true }
                        .frame(minHeight: 44)
                } footer: { Text("اختر مجلدًا فيه ملف لكل حزب، مرقمة من 01 إلى 60.") }
            }
            .navigationTitle("التلاوة")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("تم") { dismiss() } }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
                switch result {
                case .success(let url): player.stop(); library.importFolder(url); dismiss()
                case .failure(let error): library.message = error.localizedDescription
                }
            }
            .alert("حذف الملفات الصوتية؟", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                   presenting: toDelete) { r in
                Button("حذف", role: .destructive) {
                    if r.id == library.selectedID { player.stop() }
                    library.delete(r.id)
                }
                Button("إلغاء", role: .cancel) {}
            } message: { r in Text("ستُحذف ملفات «\(r.name)» من الآيفون، وتبقى ختمتك محفوظة.") }
        }
    }
}
