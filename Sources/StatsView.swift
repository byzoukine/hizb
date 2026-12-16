import SwiftUI

struct StatsView: View {
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var grown = false

    var body: some View {
        let stats = player.stats
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("الإحصائيات").font(.ruqaa(38)).padding(.top, 14)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(grown ? stats.minutes(0) : 0)").contentTransition(.numericText()).font(.ui(72, bold: true)).foregroundStyle(theme.gold)
                    Text("دقائق الاستماع اليوم")
                }
                .accessibilityElement(children: .combine)
                Text("هذا الأسبوع").foregroundStyle(theme.mut)
                week(stats).padding(.vertical, 14)
                HStack(spacing: 8) {
                    card(stats.streak, "أيام متتالية")
                    card(stats.total, "أحزاب كاملة")
                    card(player.tour.rounds, "ختمات")
                }
                heading("مرات المراجعة", "كلما قوي اللون زادت مرات سماع الحزب كاملًا")
                grid(stats)
                heading("الأقل مراجعة", "ابدأ بها إن أردت تثبيتها")
                ForEach(Array(stats.weakest.prefix(3)), id: \.self) { h in
                    let n = stats.counts[h] ?? 0
                    HizbRow(hizb: h, note: (n == 0 ? "لم تسمعه كاملًا بعد" : "مرات السماع: \(n)") + "، " + Quran.shared.firstSurah(h).ar)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .onAppear { withAnimation(still ? nil : .smooth(duration: 0.7)) { grown = true } }
    }

    private func card(_ n: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(n)").font(.ui(30, bold: true))
            Text(label).font(.ui(13)).foregroundStyle(theme.mut).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surf, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private func heading(_ title: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.ruqaa(28))
            Text(note).foregroundStyle(theme.mut)
        }
        .padding(.top, 26)
    }

    private func week(_ stats: Stats) -> some View {
        let values = (0..<7).map { stats.minutes(6 - $0) }
        let most = max(values.max() ?? 0, 1)
        let names = ["أحد", "اثنين", "ثلاثاء", "أربعاء", "خميس", "جمعة", "سبت"]
        return HStack(alignment: .bottom, spacing: 10) {
            ForEach(0..<7, id: \.self) { i in
                let today = i == 6
                let weekday = Calendar(identifier: .gregorian).component(.weekday, from: Stats.day(6 - i)) - 1
                VStack(spacing: 4) {
                    Text("\(values[i])")
                    UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 4, bottomTrailingRadius: 4, topTrailingRadius: 16)
                        .fill(today ? theme.gold : theme.off)
                        .frame(maxWidth: 32)
                        .frame(height: max(4, 112 * CGFloat(values[i]) / CGFloat(most)))
                        .scaleEffect(y: grown ? 1 : 0, anchor: .bottom)
                        .animation(still ? nil : .smooth(duration: 0.55).delay(Double(i) * 0.045), value: grown)
                    Text(today ? "اليوم" : names[weekday]).lineLimit(1).minimumScaleFactor(0.7)
                }
                .font(.ui(12, bold: today))
                .foregroundStyle(today ? theme.ink : theme.mut)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(height: 170, alignment: .bottom)
    }

    private func grid(_ stats: Stats) -> some View {
        let most = max(stats.counts.values.max() ?? 0, 1)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 10), spacing: 4) {
            ForEach(1...60, id: \.self) { h in
                let n = stats.counts[h] ?? 0
                let share = Double(n) / Double(most)
                Button {
                    if h == player.tour.hizb { player.resumeTour() } else { player.open(h, inTour: false) }
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8).fill(n == 0 ? theme.surf : theme.bg)
                        if n > 0 { RoundedRectangle(cornerRadius: 8).fill(theme.gold.opacity(0.25 + 0.75 * share)) }
                        Text("\(h)").font(.ui(13, bold: true)).foregroundStyle(share > 0.5 ? theme.onb : theme.ink)
                    }
                    .aspectRatio(1, contentMode: .fit)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("الحزب \(h)، مرات السماع \(n)")
            }
        }
        .padding(.top, 10)
    }
}
