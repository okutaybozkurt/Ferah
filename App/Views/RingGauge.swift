import FerahCore
import SwiftUI

/// Dilimlerden oluşan halka; bir bölümüne yakınlaşabilir.
struct RingGauge: View {
    struct Arc: Identifiable {
        let id: AnyHashable
        /// Halkanın tamamına oranla, 0 ile 1 arasında.
        var start: Double
        var length: Double
        var isTinted: Bool
        var opacity = 1.0
        var isRaised = false
        /// Silme sürerken yanıp sönen dilim.
        var pulses = false
    }

    var arcs: [Arc]
    var lens = RingLens()
    var lineWidth: CGFloat
    var isBusy = false
    @State private var isDimmed = false
    private var raisedWidth: CGFloat { lineWidth + 5 }

    var body: some View {
        ZStack {
            // Bir dilim öne çıkınca zemin de onunla kalınlaşır; yoksa dilimin kenarında açık bir çizgi kalır.
            Circle().stroke(.quaternary, lineWidth: arcs.contains(where: \.isRaised) ? raisedWidth : lineWidth)
            ForEach(arcs) { arc in
                LensArc(start: arc.start, length: arc.length, lens: lens)
                    .stroke(
                        arc.isTinted ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary),
                        lineWidth: arc.isRaised ? raisedWidth : lineWidth
                    )
                    .opacity(arc.opacity * (arc.pulses && isDimmed ? 0.35 : 1))
            }
        }
        .padding(lineWidth / 2)
        .onChange(of: isBusy, initial: true) {
            withAnimation(isBusy ? .easeInOut(duration: 0.8).repeatForever() : .default) { isDimmed = isBusy }
        }
        .accessibilityHidden(true)
    }
}

/// Merceğin gösterdiği yerdeki yay. Dört değer birlikte canlandırılır, hareket yarıda yön değiştirebilir.
private nonisolated struct LensArc: Shape {
    var start: Double
    var length: Double
    var lens: RingLens

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<Double, Double>> {
        get { .init(.init(start, length), .init(lens.zoom, lens.pull)) }
        set {
            (start, length) = (newValue.first.first, newValue.first.second)
            lens = RingLens(zoom: newValue.second.first, pull: newValue.second.second)
        }
    }

    func path(in rect: CGRect) -> Path {
        let from = lens.place(start), to = lens.place(start + length)
        guard to > from else { return Path() }
        // Yakınlaştıkça dilimlerin arası açılır.
        let gap = min(0.003 * (1 - exp(-lens.zoom)), (to - from) * 0.3)
        return Path {
            $0.addArc(
                center: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2,
                startAngle: .degrees(360 * (from + gap) - 90), endAngle: .degrees(360 * (to - gap) - 90), clockwise: false
            )
        }
    }
}

/// Silinen parça halkadan kopup esintiyle dağılır. Yaklaşık iki buçuk saniye sürer.
struct Breeze: View {
    static let duration = 2.6
    let start: Date
    /// Halkada açılan bölüm, 0 ile 1 arasında.
    let opened: ClosedRange<Double>
    let ringDiameter: CGFloat
    let lineWidth: CGFloat

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let time = timeline.date.timeIntervalSince(start)
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = (ringDiameter - lineWidth) / 2
                drawRipple(context, time: time, center: center, radius: radius)
                for index in 0..<110 { drawParticle(index, context, time: time, center: center, radius: radius) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawRipple(_ context: GraphicsContext, time: Double, center: CGPoint, radius: CGFloat) {
        let progress = min(1, max(0, time / 1.1))
        guard progress < 1 else { return }
        let grown = radius + lineWidth / 2 + 46 * easeOut(progress)
        let circle = Path(ellipseIn: CGRect(x: center.x - grown, y: center.y - grown, width: grown * 2, height: grown * 2))
        context.stroke(circle, with: .style(.tint.opacity(0.35 * (1 - progress))), lineWidth: 2.5)
    }

    private func drawParticle(_ index: Int, _ context: GraphicsContext, time: Double, center: CGPoint, radius: CGFloat) {
        let (a, b, c, d) = (noise(index, 1), noise(index, 2), noise(index, 3), noise(index, 4))
        let progress = (time - a * 0.4) / (1.0 + b * 1.1)
        guard progress > 0, progress < 1 else { return }

        let position = opened.lowerBound + (opened.upperBound - opened.lowerBound) * c
        let angle = position * 2 * .pi - .pi / 2
        let distance = radius + (d - 0.5) * lineWidth + easeOut(progress) * (30 + 75 * b)
        let sway = sin(progress * 5 + a * 6) * 9 * progress
        // Rüzgâr sağa ve hafifçe yukarı eser.
        let wind = progress * progress
        let point = CGPoint(
            x: center.x + cos(angle) * distance + sway + (110 + 130 * c) * wind,
            y: center.y + sin(angle) * distance - 24 * wind
        )
        let size = (3 + 5 * a) * (1 - progress * 0.7)
        let dot = Path(ellipseIn: CGRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size))
        context.fill(dot, with: .style(.tint.opacity(1 - progress)))
    }

    private func easeOut(_ value: Double) -> Double { 1 - pow(1 - value, 3) }

    /// Her karede aynı sonucu veren, 0 ile 1 arasında dağınık sayı.
    private func noise(_ index: Int, _ salt: Int) -> Double {
        let value = sin(Double(index * 127 + salt * 311)) * 43_758.5453
        return value - value.rounded(.down)
    }
}

/// Halka ile esintiyi birleştirir; `trigger` değişince (ya da ekrana gelince) kutlar.
struct CelebratingRing<Center: View>: View {
    let gauge: RingGauge
    let diameter: CGFloat
    let opened: ClosedRange<Double>
    let trigger: Int
    var celebratesOnAppear = false
    @ViewBuilder let center: Center

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var started: Date?

    var body: some View {
        gauge
            .frame(width: diameter, height: diameter)
            .overlay { center }
            .overlay {
                if let started {
                    Breeze(start: started, opened: opened, ringDiameter: diameter, lineWidth: gauge.lineWidth)
                        .padding(-240)
                }
            }
            .onChange(of: trigger) { celebrate() }
            .onAppear { if celebratesOnAppear { celebrate() } }
    }

    private func celebrate() {
        guard !reduceMotion else { return }
        let now = Date.now
        started = now
        Task {
            try? await Task.sleep(for: .seconds(Breeze.duration))
            if started == now { started = nil }
        }
    }
}
