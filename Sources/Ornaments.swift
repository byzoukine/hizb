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

/// Bouton rond dans une étoile, entouré d'un anneau de points qui tourne pendant l'écoute.
struct Medal: View {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var still
    var size: CGFloat = 148
    let icon: String
    let label: String
    var active = false
    let action: () -> Void
    /// Angle déjà parcouru : l'anneau s'arrête et repart d'où il était, sans saut.
    @State private var turned = 0.0
    @State private var since = Date()

    var body: some View {
        ZStack {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !active || still)) { timeline in
                let t = max(0, timeline.date.timeIntervalSince(since))
                ZStack {
                    Circle().inset(by: size * 0.05)
                        .stroke(theme.gold, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, dash: [0.01, .pi * size * 0.9 / 60]))
                        .rotationEffect(.degrees(turned + (active && !still ? t / 16 * 360 : 0)))
                    Star().inset(size * 0.115, fill: theme.bg.opacity(0.78), stroke: theme.red)
                        .rotationEffect(.degrees(active && !still ? 22.5 : 0))
                        .animation(.smooth(duration: 0.6), value: active)
                    if active && !still {
                        ForEach(0..<2, id: \.self) { i in
                            let f = (t / 1.8 + Double(i) / 2).truncatingRemainder(dividingBy: 1)
                            Circle().stroke(theme.b2, lineWidth: 1.2)
                                .frame(width: size / 2, height: size / 2)
                                .scaleEffect(1 + 0.7 * f).opacity(0.45 * (1 - f))
                        }
                    }
                }
            }
            .accessibilityHidden(true)
            Button(action: action) {
                Image(systemName: icon).contentTransition(.symbolEffect(.replace)).font(.system(size: size * 0.2))
                    .foregroundStyle(theme.onb)
                    .frame(width: size / 2, height: size / 2)
                    .background(theme.button, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(Press())
            .accessibilityLabel(label)
        }
        .onAppear { since = Date() }
        .onChange(of: active) { was, now in
            if was && !still { turned = (turned + Date().timeIntervalSince(since) / 16 * 360).truncatingRemainder(dividingBy: 360) }
            if now { since = Date() }
        }
        .frame(width: size, height: size)
        .environment(\.layoutDirection, .leftToRight)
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

/// Image affichée sur l'écran verrouillé.
struct CoverArt: View {
    let hizb: Int
    let theme: Theme
    var body: some View {
        ZStack {
            theme.surf
            Arch(inset: 0).fill(theme.on).frame(width: 258, height: 300).offset(y: 24)
            Arch(inset: 0, closed: false).stroke(theme.gold, lineWidth: 6).frame(width: 258, height: 300).offset(y: 24)
            Text("\(hizb)").font(.ui(110, bold: true)).foregroundStyle(theme.ink).offset(y: 40)
        }
        .frame(width: 320, height: 320)
        .clipped()
    }
}

/// Le bouton s'enfonce légèrement sous le doigt.
struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.spring(duration: 0.22), value: configuration.isPressed)
    }
}
