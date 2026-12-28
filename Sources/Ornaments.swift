import SwiftUI

/// Arche de mihrab, dessinée dans un cadre de 340 × 396. `inset` la resserre vers l'intérieur.
struct Arch: Shape {
    var inset: CGFloat = 0
    var closed = true
    static let ratio: CGFloat = 340 / 396

    func path(in rect: CGRect) -> Path {
        let i = inset, l = 14 + i, r = 326 - i, t = 10 + i * 1.45, s = 176 + i * 0.35
        var p = Path()
        p.move(to: CGPoint(x: r, y: 396))
        p.addLine(to: CGPoint(x: r, y: s))
        p.addCurve(to: CGPoint(x: 170, y: t), control1: CGPoint(x: r, y: 104 + i * 0.6), control2: CGPoint(x: 246 - i * 0.3, y: 78 + i))
        p.addCurve(to: CGPoint(x: l, y: s), control1: CGPoint(x: 94 + i * 0.3, y: 78 + i), control2: CGPoint(x: l, y: 104 + i * 0.6))
        p.addLine(to: CGPoint(x: l, y: 396))
        if closed { p.closeSubpath() }
        let fit = CGAffineTransform(scaleX: rect.width / 340, y: rect.height / 396)
            .concatenating(CGAffineTransform(translationX: rect.minX, y: rect.minY))
        return p.applying(fit)
    }
}

/// Étoile à huit branches.
struct Star: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY), r = min(rect.width, rect.height) / 2
        var p = Path()
        for i in 0..<16 {
            let a = CGFloat(i) * .pi / 8, q = i % 2 == 0 ? r : r * 0.83
            let pt = CGPoint(x: c.x + q * sin(a), y: c.y - q * cos(a))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

/// L'arche éclairée, avec son contenu. Le contenu reçoit la largeur de l'arche.
struct ArchScene<Content: View>: View {
    @Environment(\.theme) private var theme
    var tour: Tour?
    @ViewBuilder let content: (CGFloat) -> Content

    var body: some View {
        GeometryReader { geo in
            let w = min(geo.size.width, geo.size.height * Arch.ratio), h = w / Arch.ratio
            ZStack {
                ZStack {
                    Arch(inset: 12).fill(theme.surf)
                    Arch(inset: 25).fill(theme.bg)
                    Arch(inset: 25).fill(RadialGradient(
                        stops: [.init(color: theme.lamp.opacity(0.5), location: 0),
                                .init(color: theme.lamp.opacity(0.18), location: 0.3),
                                .init(color: theme.hi.opacity(0.35), location: 0.65),
                                .init(color: theme.hi.opacity(0.5), location: 1)],
                        center: UnitPoint(x: 0.5, y: 0.94), startRadius: 0, endRadius: h * 0.83))
                    Arch(inset: 12, closed: false).stroke(theme.gold.opacity(0.38), lineWidth: 1)
                    Arch(inset: 25, closed: false).stroke(theme.gold, lineWidth: 1.6)
                }
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.78), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                if let tour { Beads(done: tour.done, scope: tour.scope, current: tour.hizb) }
                Lamp().frame(width: w * 0.8, height: h * 0.52).offset(y: h * 0.22)
                content(w)
            }
            .frame(width: w, height: h)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }
}

/// Lueur qui respire lentement dans l'arche.
struct Lamp: View {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var bright = false
    var body: some View {
        EllipticalGradient(colors: [theme.lamp.opacity(0.3), .clear], center: .center)
            .opacity(still || bright ? 1 : 0.35)
            .animation(still ? nil : .easeInOut(duration: 2.5).repeatForever(autoreverses: true), value: bright)
            .onAppear { bright = true }
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Les perles s'allument l'une après l'autre à l'arrivée.
struct Beads: View {
    @Environment(\.accessibilityReduceMotion) private var still
    let done: Set<Int>
    let scope: Set<Int>
    let current: Int
    @State private var lit = 0.0
    var body: some View {
        BeadRow(done: done, scope: scope, current: current, lit: still ? 60 : lit)
            .onAppear { withAnimation(.easeOut(duration: 1.1)) { lit = 60 } }
    }
}

/// Les 60 hizbs en perles autour de l'arche.
struct BeadRow: View, Animatable {
    @Environment(\.theme) private var theme
    let done: Set<Int>
    let scope: Set<Int>
    let current: Int
    var lit: Double
    var animatableData: Double {
        get { lit }
        set { lit = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let line = Arch(inset: 0, closed: false).path(in: CGRect(origin: .zero, size: size))
            let u = size.width / 340
            for h in 1...60 {
                let shown = min(1, max(0, lit - Double(h) + 1))
                guard shown > 0, let p = line.trimmedPath(from: 0, to: (CGFloat(h) - 0.5) / 60).currentPoint else { continue }
                func dot(_ r: CGFloat, _ color: Color) {
                    let r = r * u
                    context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(color.opacity(shown)))
                }
                if h == current {
                    dot(11, theme.gold.opacity(0.25))
                    dot(6, theme.ink)
                } else if !scope.contains(h) {
                    dot(1.2, theme.off)
                } else if done.contains(h) {
                    dot(4, theme.gold)
                } else {
                    dot(3, theme.off)
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

/// Bouton rond dans une étoile, entouré d'un anneau fin. Pendant l'écoute, l'anneau s'éclaire et l'étoile respire doucement.
struct Medal: View {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var still
    var size: CGFloat = 148
    let icon: String
    let label: String
    var active = false
    let action: () -> Void
    @State private var since = Date()
    @State private var taps = 0

    var body: some View {
        ZStack {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !active || still)) { timeline in
                let t = active && !still ? max(0, timeline.date.timeIntervalSince(since)) : 0
                let breath = active && !still ? (1 - cos(t * 2 * .pi / 4)) / 2 : 0
                ZStack {
                    // Anneau fin et fixe : plus marqué pendant l'écoute, sans rien qui tourne.
                    Circle().stroke(theme.gold.opacity(active ? 0.75 : 0.3), lineWidth: active ? 1.6 : 1)
                        .padding(size * 0.05)
                    // Lueur douce derrière l'étoile.
                    Circle().fill(RadialGradient(colors: [theme.gold.opacity(0.28 + 0.18 * breath), .clear],
                                                 center: .center, startRadius: 0, endRadius: size * 0.42))
                        .opacity(active ? 1 : 0)
                    Star().inset(size * 0.115, fill: theme.bg.opacity(0.78), stroke: theme.gold)
                        .scaleEffect(1 + 0.022 * breath)
                    Star().stroke(theme.gold.opacity(active ? 0.45 : 0), lineWidth: 1)
                        .padding(size * 0.165)
                        .scaleEffect(1 + 0.022 * breath)
                }
                .animation(.smooth(duration: 0.5), value: active)
            }
            .accessibilityHidden(true)
            Button {
                taps += 1
                action()
            } label: {
                Image(systemName: icon).contentTransition(.symbolEffect(.replace)).font(.system(size: size * 0.2))
                    .foregroundStyle(theme.onb)
                    .frame(width: size / 2, height: size / 2)
                    .background(theme.button, in: Circle())
                    .shadow(color: .black.opacity(active ? 0.25 : 0.12), radius: active ? 10 : 4, y: 3)
                    .contentShape(Circle())
            }
            .buttonStyle(Press())
            .sensoryFeedback(.impact(weight: .medium), trigger: taps)
            .accessibilityLabel(label)
        }
        .onChange(of: active) { _, now in if now { since = Date() } }
        .frame(width: size, height: size)
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Soixante points en cercle. `lit` fait passer sur eux une lueur qui avance avec `head` (en tours).
struct Ring: View, Animatable {
    var head: Double
    var lit: Double
    let color: Color
    var animatableData: Double {
        get { lit }
        set { lit = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2), r = min(size.width, size.height) / 2
            for i in 0..<60 {
                let a = Double(i) / 60
                // Distance derrière la tête de la lueur, entre 0 et 1 tour.
                let behind = (head - a) - (head - a).rounded(.down)
                let glow = lit * max(0, 1 - behind / 0.28)
                let d = 1.3 + 1.4 * glow
                let p = CGPoint(x: c.x + r * sin(a * 2 * .pi), y: c.y - r * cos(a * 2 * .pi))
                context.fill(Path(ellipseIn: CGRect(x: p.x - d, y: p.y - d, width: 2 * d, height: 2 * d)),
                             with: .color(color.opacity(0.55 + 0.45 * glow)))
            }
        }
    }
}

extension Star {
    func inset(_ d: CGFloat, fill: Color, stroke: Color) -> some View {
        ZStack {
            self.fill(fill)
            self.stroke(stroke, style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
        }
        .padding(d)
    }
}

/// Fond commun : lumière douce en haut de l'écran.
struct Backdrop: View {
    @Environment(\.theme) private var theme
    var body: some View {
        theme.bg
            .overlay(alignment: .top) {
                RadialGradient(colors: [theme.hi, theme.hi.opacity(0)], center: UnitPoint(x: 0.5, y: 0.2), startRadius: 0, endRadius: 460)
                    .frame(height: 620)
            }
            .ignoresSafeArea()
    }
}

/// Image affichée sur l'écran verrouillé : le numéro du hizb dans l'étoile, sous l'arche, avec la sourate.
struct CoverArt: View {
    let hizb: Int
    let surah: Surah
    let theme: Theme
    var body: some View {
        ZStack {
            RadialGradient(colors: [theme.hi, theme.bg], center: UnitPoint(x: 0.5, y: 0.42), startRadius: 0, endRadius: 330)
            // Arche en filigrane.
            Arch(inset: 0).fill(theme.bg.opacity(theme.light ? 0.5 : 0.55)).frame(width: 300, height: 349).offset(y: 34)
            Arch(inset: 0, closed: false).stroke(theme.gold.opacity(0.9), lineWidth: 3).frame(width: 300, height: 349).offset(y: 34)
            Arch(inset: 0, closed: false).stroke(theme.gold.opacity(0.35), lineWidth: 1.5).frame(width: 322, height: 375).offset(y: 34)
            ZStack {
                Star().fill(theme.surf)
                Star().stroke(theme.gold, style: StrokeStyle(lineWidth: 4, lineJoin: .round))
                Star().stroke(theme.gold.opacity(0.4), lineWidth: 1.5).padding(13)
                VStack(spacing: -6) {
                    Text("الحزب").font(.ruqaa(26)).foregroundStyle(theme.gold)
                    Text("\(hizb)").font(.ui(hizb > 9 ? 76 : 88, bold: true)).foregroundStyle(theme.ink)
                        .minimumScaleFactor(0.5)
                }
                .padding(.horizontal, 34).offset(y: -4)
            }
            .frame(width: 204, height: 204).offset(y: 10)
            Text(surah.cal).font(.surah(64)).foregroundStyle(theme.gold).offset(y: 140)
        }
        .frame(width: 400, height: 400)
        .clipped()
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Une ligne de liste s'enfonce à peine et s'assombrit sous le doigt.
struct RowPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.smooth(duration: 0.2), value: configuration.isPressed)
    }
}

/// À l'arrivée sur une page, ses blocs montent doucement l'un après l'autre.
private struct Rise: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still
    let order: Int
    @State private var shown = false
    func body(content: Content) -> some View {
        content
            .opacity(shown || still ? 1 : 0).offset(y: shown || still ? 0 : 18)
            .onAppear { withAnimation(.smooth(duration: 0.45).delay(Double(order) * 0.05)) { shown = true } }
    }
}

/// Le bouton s'enfonce légèrement sous le doigt.
struct Press: ButtonStyle {
    var scale: CGFloat = 0.95
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .brightness(configuration.isPressed ? -0.03 : 0)
            .animation(configuration.isPressed ? .easeOut(duration: 0.1) : .spring(duration: 0.32, bounce: 0.35), value: configuration.isPressed)
            .sensoryFeedback(trigger: configuration.isPressed) { _, down in down ? .impact(flexibility: .soft, intensity: 0.45) : nil }
    }
}

extension View {
    func rise(_ order: Int) -> some View { modifier(Rise(order: order)) }

    /// Les lignes qui entrent ou sortent par le bord de l'écran s'estompent un peu.
    func edgeFade() -> some View {
        scrollTransition(.interactive, axis: .vertical) { content, phase in
            content
                .opacity(phase.isIdentity ? 1 : 0.35)
                .scaleEffect(phase.isIdentity ? 1 : 0.97)
        }
    }
}
