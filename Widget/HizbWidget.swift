import AppIntents
import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    let date: Date
    let state: WidgetState
    /// Faux tant que l'app n'a encore rien envoyé.
    let linked: Bool
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, state: WidgetState(hizb: 12, surah: 6, done: 23), linked: true) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(current() ?? placeholder(in: context))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [current() ?? Entry(date: .now, state: WidgetState(), linked: false)],
                            policy: .after(.now + 1800)))
    }
    private func current() -> Entry? { WidgetState.load().map { Entry(date: .now, state: $0, linked: true) } }
}

/// Étoile à huit branches, la même que dans l'app.
struct WStar: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2
        for i in 0..<16 {
            let a = Double(i) * .pi / 8, q = i % 2 == 0 ? R : R * 0.83
            let pt = CGPoint(x: c.x + q * sin(a), y: c.y - q * cos(a))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

struct HizbWidgetView: View {
    let entry: Entry
    var body: some View {
        let s = entry.state, t = Theme.at(s.theme)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: -4) {
                    Text("الحزب").font(.ruqaa(17)).foregroundStyle(t.gold)
                    Text("\(s.hizb)").font(.ui(40, bold: true)).foregroundStyle(t.ink)
                        .minimumScaleFactor(0.6).contentTransition(.numericText(value: Double(s.hizb)))
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    if !entry.linked {
                        Text("افتح التطبيق").font(.ui(12, bold: true)).foregroundStyle(t.ink.opacity(0.85)).lineLimit(1)
                    } else if !s.surahName.isEmpty {
                        Text(s.surahName).font(.ui(12, bold: true)).foregroundStyle(t.ink.opacity(0.85)).lineLimit(1)
                    }
                    Text(verbatim: "\(s.done) / \(s.total)").font(.ui(11)).foregroundStyle(t.mut)
                        .environment(\.layoutDirection, .leftToRight)
                }
                Spacer(minLength: 0)
                Button(intent: ToggleTourIntent()) {
                    ZStack {
                        Circle().stroke(t.gold.opacity(0.25), lineWidth: 3)
                        Circle().trim(from: 0, to: Double(s.done) / Double(max(s.total, 1)))
                            .stroke(t.gold, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        WStar().fill(t.bg.opacity(0.8)).padding(6)
                        WStar().stroke(s.playing ? t.gold : t.red, lineWidth: 1.5).padding(6)
                        Circle().fill(t.button).padding(15)
                        Image(systemName: s.playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 15, weight: .bold)).foregroundStyle(t.onb)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .frame(width: 62, height: 62)
                    .environment(\.layoutDirection, .leftToRight)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(s.playing ? "إيقاف مؤقت" : "تشغيل الجولة")
            }
        }
        .containerBackground(for: .widget) {
            ZStack {
                RadialGradient(colors: [t.hi, t.bg], center: UnitPoint(x: 0.8, y: 0.15), startRadius: 0, endRadius: 190)
                WStar().stroke(t.gold.opacity(0.10), lineWidth: 1).frame(width: 150, height: 150).offset(x: -55, y: -40)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
}

struct HizbWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetState.kind, provider: Provider()) { HizbWidgetView(entry: $0) }
            .configurationDisplayName("الحزب")
            .description("الحزب الحالي من الجولة، وزر التشغيل.")
            .supportedFamilies([.systemSmall])
    }
}

@main
struct HizbWidgets: WidgetBundle {
    var body: some Widget { HizbWidget() }
}
