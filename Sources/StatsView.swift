import SwiftUI

struct StatsView: View {
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var grown = false
    @State private var period = Period.week
    @State private var touched: Int?
    @State private var confirming = false
    @State private var saving = false

    var body: some View {
        let stats = player.stats, s = stats.summary(period)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header.rise(0)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(grown ? Int(stats.today / 60) : 0)").contentTransition(.numericText()).font(.ui(72, bold: true)).foregroundStyle(theme.gold)
                    Text("دقائق الاستماع اليوم")
                }
                .accessibilityElement(children: .combine).rise(1)
                periods.padding(.top, 4).rise(2)
                total(s).rise(3)
                chart(stats.bars(period)).padding(.vertical, 14).rise(4)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) {
                    card("\(s.completed)", "أحزاب كاملة")
                    card("\(s.rounds)", "ختمات")
                    card(spoken(s.average), "معدل يوم الاستماع")
                    card(period.length.map { "\(s.activeDays) من \($0)" } ?? "\(s.activeDays)", "أيام الاستماع")
                    card(s.best.map { spoken($0.seconds) } ?? "0 د", s.best.map { "أفضل يوم، \(Stats.short($0.day))" } ?? "أفضل يوم")
                    card("\(s.longest)", "أطول تتابع بالأيام")
                }
                .rise(5)
                HStack {
                    Image(systemName: "flame.fill").foregroundStyle(theme.red)
                    Text("تتابعك الآن: \(stats.streak)").font(.ui(15, bold: true))
                }
                .padding(.top, 14)
                .accessibilityElement(children: .combine)
                heading("مرات المراجعة", "\(period.title): كلما قوي اللون زادت مرات سماع الحزب كاملًا")
                grid(s.counts)
                heading("الأقل مراجعة", "من محفوظك، ابدأ بها إن أردت تثبيتها")
                ForEach(Array(stats.weakest(player.tour.scope).prefix(5)), id: \.self) { h in
                    HizbRow(hizb: h, note: note(stats, h))
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .onAppear { withAnimation(still ? nil : .smooth(duration: 0.7)) { grown = true } }
        .sheet(isPresented: $saving) { BackupView().arabic(theme).presentationDragIndicator(.visible).presentationCornerRadius(28) }
        .alert("تصفير كل الإحصائيات؟", isPresented: $confirming) {
            Button("تصفير", role: .destructive) { withAnimation(still ? nil : .smooth(duration: 0.5)) { player.resetStats() } }
            Button("إلغاء", role: .cancel) {}
        } message: {
            Text("ستُحذف أوقات الاستماع وعدد المراجعات نهائيًا. ختمتك ومحفوظك ومقاطعك لن تتغير.")
        }
    }

    private var header: some View {
        HStack {
            Text("الإحصائيات").font(.ruqaa(38))
            Spacer()
            Menu {
                Button { saving = true } label: { Label("النسخ الاحتياطي والاستعادة", systemImage: "externaldrive") }
                Button(role: .destructive) { confirming = true } label: { Label("تصفير الإحصائيات", systemImage: "arrow.counterclockwise") }
            } label: {
                Image(systemName: "ellipsis").font(.title3).foregroundStyle(theme.mut).frame(width: 48, height: 48).contentShape(Rectangle())
            }
            .accessibilityLabel("خيارات")
        }
        .padding(.top, 14)
    }

    private var periods: some View {
        HStack(spacing: 4) {
            ForEach(Period.allCases, id: \.self) { p in
                let on = p == period
                Button {
                    touched = nil
                    withAnimation(still ? nil : .snappy(duration: 0.3)) { period = p }
                } label: {
                    Text(p.title).font(.ui(14, bold: on)).foregroundStyle(on ? theme.ink : theme.mut)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background { if on { Capsule().fill(theme.on) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(Press(scale: 0.97))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(theme.surf, in: Capsule())
    }

    private func total(_ s: Stats.Summary) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(spoken(s.seconds)).font(.ui(30, bold: true)).lineLimit(1).fixedSize()
            Text("المجموع").foregroundStyle(theme.mut)
            Spacer()
            if let before = s.before {
                let change = Int(((s.seconds - before) / before * 100).rounded())
                Label("\(abs(change))%", systemImage: change >= 0 ? "arrow.up" : "arrow.down")
                    .font(.ui(15, bold: true)).foregroundStyle(change >= 0 ? theme.gold : theme.red)
                    .accessibilityLabel(Text(verbatim: (change >= 0 ? "زيادة " : "نقص ") + "\(abs(change))%"))
                Text("عن الفترة السابقة").font(.ui(12)).foregroundStyle(theme.mut).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .padding(.top, 18)
    }

    private func chart(_ bars: [Bar]) -> some View {
        let most = max(bars.map(\.seconds).max() ?? 0, 60), thin = bars.count > 12
        let chosen = bars.first { $0.id == touched }
        return VStack(spacing: 8) {
            Text(chosen.map { "\($0.detail): \(spoken($0.seconds))" } ?? "المس عمودًا لترى مدته")
                .font(.ui(13, bold: chosen != nil)).foregroundStyle(chosen == nil ? theme.mut : theme.gold)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(alignment: .bottom, spacing: thin ? 3 : 8) {
                ForEach(bars) { bar in
                    Button { touched = touched == bar.id ? nil : bar.id } label: {
                        VStack(spacing: 4) {
                            Spacer(minLength: 0)
                            UnevenRoundedRectangle(topLeadingRadius: thin ? 4 : 14, bottomLeadingRadius: 3, bottomTrailingRadius: 3, topTrailingRadius: thin ? 4 : 14)
                                .fill(bar.id == touched ? theme.ink : bar.now ? theme.gold : theme.off)
                                .frame(maxWidth: 32)
                                .frame(height: max(4, 120 * CGFloat(bar.seconds / most)))
                                .scaleEffect(y: grown ? 1 : 0, anchor: .bottom)
                            Color.clear.frame(height: 16).overlay {
                                Text(bar.label).font(.ui(thin ? 10 : 12, bold: bar.now)).foregroundStyle(bar.now ? theme.ink : theme.mut)
                                    .lineLimit(1).minimumScaleFactor(thin ? 1 : 0.6).fixedSize(horizontal: thin, vertical: false)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(Press(scale: 0.97))
                    .accessibilityLabel("\(bar.detail)، \(spoken(bar.seconds))")
                }
            }
            .frame(height: 144)
        }
        .id(period)
        .transition(.opacity)
    }

    private func card(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.ui(24, bold: true)).lineLimit(1).minimumScaleFactor(0.6)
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

    private func note(_ stats: Stats, _ h: Int) -> String {
        let n = stats.counts[h] ?? 0
        if n == 0 { return "لم تسمعه كاملًا بعد" }
        return "مرات السماع: \(n)" + (stats.last(h).map { "، آخرها \(Stats.short($0))" } ?? "")
    }

    private func grid(_ counts: [Int: Int]) -> some View {
        let most = max(counts.values.max() ?? 0, 1)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 10), spacing: 4) {
            ForEach(1...60, id: \.self) { h in
                let n = counts[h] ?? 0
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
                .buttonStyle(Press(scale: 0.97))
                .accessibilityLabel("الحزب \(h)، مرات السماع \(n)")
            }
        }
        .padding(.top, 10)
    }
}
