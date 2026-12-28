import SwiftUI

/// Choix des hizbs appris, qui passent dans la tournée.
struct ScopeView: View {
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    @State private var chosen: Set<Int> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("محفوظي").font(.ruqaa(38)).rise(0)
                Text("اختر الأحزاب التي تدخل في ختمتك. الباقي يبقى متاحًا للاستماع الحر.").foregroundStyle(theme.mut).rise(1)
                HStack(spacing: 8) {
                    quick("الكل") { chosen = Set(1...60) }
                    quick("مسح") { chosen = [] }
                    Spacer()
                    Text("\(chosen.count) من 60").font(.ui(15, bold: true)).foregroundStyle(theme.gold)
                        .contentTransition(.numericText(value: Double(chosen.count))).animation(.snappy(duration: 0.3), value: chosen.count)
                }
                .rise(2)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                    ForEach(1...60, id: \.self) { tile($0) }
                }
                .rise(3)
            }
            .padding(20)
        }
        .scrollIndicators(.hidden)
        .onAppear { chosen = player.tour.scope }
        // Enregistré à chaque appui. Un choix vide est ignoré : la tournée garde le dernier choix valable.
        .onChange(of: chosen) { _, new in if new != player.tour.scope { player.setScope(new) } }
    }

    private func quick(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(Press(scale: 0.97))
            .padding(.horizontal, 18).frame(minHeight: 44)
            .overlay(Capsule().stroke(theme.off, lineWidth: 1))
    }

    private func tile(_ h: Int) -> some View {
        let on = chosen.contains(h)
        return Button { chosen.formSymmetricDifference([h]) } label: {
            VStack(spacing: 0) {
                Text("\(h)").font(.ui(18, bold: true))
                Text(Quran.shared.firstSurah(h).ar).font(.ui(11.5)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 2)
            .foregroundStyle(on ? (theme.light ? Color.white : theme.onb) : theme.mut)
            .frame(maxWidth: .infinity, minHeight: 62)
            .background(on ? theme.gold : Color.clear, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? theme.gold : theme.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(Press()).animation(.easeOut(duration: 0.2), value: on)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct SheetTitle: View {
    @Environment(\.dismiss) private var dismiss
    let text: String
    var body: some View {
        HStack {
            Text(text).font(.ruqaa(30))
            Spacer()
            Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44) }
                .buttonStyle(Press(scale: 0.97)).accessibilityLabel("إغلاق")
        }
    }
}

struct WideButton: View {
    @Environment(\.theme) private var theme
    let title: String
    var disabled = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.ui(17, bold: true)).foregroundStyle(theme.onb)
                .frame(maxWidth: .infinity, minHeight: 54).background(theme.button, in: Capsule())
        }
        .buttonStyle(Press(scale: 0.97)).disabled(disabled).opacity(disabled ? 0.4 : 1)
    }
}
