//
//  EntryView.swift
//  SPC
//
//  Opening screen: a Galton board. Balls bounce left or right off each peg and pile
//  up into a bell curve — the normal distribution that SPC is built on. Then the
//  curve traces itself over the pile and a GD&T frame draws in under the title.
//

import SwiftUI

struct EntryView: View {
    let onEnter: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now
    @State private var showsTitle = false
    @State private var showsFrame = false
    @State private var showsButton = false

    var body: some View {
        ZStack {
            BlueprintBackground()
                .ignoresSafeArea()

            VStack(spacing: 18) {
                VStack(spacing: 6) {
                    Text("STATISTICAL PROCESS CONTROL  ·  GD&T")
                        .font(.caption.weight(.semibold))
                        .tracking(2)
                        .foregroundStyle(.white.opacity(0.7))
                    Text("SPC")
                        .font(.system(size: 64, weight: .heavy, design: .rounded))
                        .foregroundStyle(
                            LinearGradient(colors: [.white, Color(red: 0.55, green: 1, blue: 0.85)], startPoint: .top, endPoint: .bottom)
                        )
                        .shadow(color: .cyan.opacity(0.5), radius: 18)
                }
                .opacity(showsTitle ? 1 : 0)
                .blur(radius: showsTitle ? 0 : 12)
                .scaleEffect(showsTitle ? 1 : 0.9)

                TimelineView(.animation(paused: reduceMotion)) { timeline in
                    let t = reduceMotion ? GaltonBoard.totalDuration + 2 : timeline.date.timeIntervalSince(start)
                    Canvas { context, size in
                        GaltonBoard.shared.draw(in: &context, size: size, t: t)
                    }
                }
                .frame(maxHeight: 340)
                .accessibilityLabel("Balls falling through pegs into a bell-shaped normal distribution")

                FeatureControlFrameView(frame: GDTCharacteristic.position.exampleFrame, height: 38, animatesSymbol: showsFrame)
                    .foregroundStyle(.white)
                    .opacity(showsFrame ? 1 : 0)
                    .offset(y: showsFrame ? 0 : 16)
                    .accessibilityHidden(true)

                Spacer(minLength: 8)

                Button {
                    onEnter()
                } label: {
                    Label("Enter", systemImage: "arrow.right")
                        .labelStyle(TrailingIconLabelStyle())
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(Color(red: 0.1, green: 0.75, blue: 0.7))
                .controlSize(.extraLarge)
                .phaseAnimator([false, true]) { content, glow in
                    content.shadow(color: .cyan.opacity(glow ? 0.55 : 0.15), radius: glow ? 22 : 8)
                } animation: { _ in .easeInOut(duration: 1.4) }
                .sensoryFeedback(.impact(weight: .medium), trigger: showsButton)
                .opacity(showsButton ? 1 : 0)
                .offset(y: showsButton ? 0 : 30)
                .padding(.horizontal, 32)
                .padding(.bottom, 12)
            }
            .padding(.top, 24)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            start = .now
            withAnimation(.smooth(duration: 0.9).delay(0.1)) { showsTitle = true }
            withAnimation(.spring(duration: 0.8).delay(reduceMotion ? 0.2 : GaltonBoard.totalDuration - 0.4)) { showsFrame = true }
            withAnimation(.spring(duration: 0.7, bounce: 0.3).delay(reduceMotion ? 0.3 : 1.2)) { showsButton = true }
        }
    }
}

private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            configuration.title
            configuration.icon
        }
    }
}

/// Faint engineering-drawing grid that slowly drifts.
private struct BlueprintBackground: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                    Gradient(colors: [Color(red: 0.02, green: 0.07, blue: 0.14), Color(red: 0.0, green: 0.2, blue: 0.24)]),
                    startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))

                let spacing: CGFloat = 28
                let drift = CGFloat((t * 6).truncatingRemainder(dividingBy: Double(spacing)))
                var minor = Path()
                var x = -spacing + drift
                while x < size.width + spacing { minor.move(to: CGPoint(x: x, y: 0)); minor.addLine(to: CGPoint(x: x, y: size.height)); x += spacing }
                var y = -spacing + drift
                while y < size.height + spacing { minor.move(to: CGPoint(x: 0, y: y)); minor.addLine(to: CGPoint(x: size.width, y: y)); y += spacing }
                context.stroke(minor, with: .color(.cyan.opacity(0.06)), lineWidth: 0.5)

                // Soft glow behind the board.
                let glow = Path(ellipseIn: CGRect(x: size.width * 0.1, y: size.height * 0.25, width: size.width * 0.8, height: size.height * 0.45))
                context.fill(glow, with: .radialGradient(Gradient(colors: [.cyan.opacity(0.18), .clear]),
                                                         center: CGPoint(x: size.width / 2, y: size.height * 0.47),
                                                         startRadius: 0, endRadius: size.width * 0.5))
            }
        }
    }
}

/// Deterministic Galton board simulation, drawn as a function of time.
private struct GaltonBoard {
    static let rows = 11
    static let ballCount = 190
    static let spawnInterval = 0.02
    static let rowTime = 0.055
    static let fallTime = 0.3
    static let curveStart = Double(ballCount) * spawnInterval + Double(rows) * rowTime + fallTime + 0.1
    static let curveDuration = 0.9
    static var totalDuration: Double { curveStart + curveDuration }

    static let shared = GaltonBoard()

    struct Ball {
        let spawn: Double
        /// Rights taken after each row (cumulative), rows + 1 entries starting at 0.
        let path: [Int]
        let bin: Int
        let slot: Int
    }

    let balls: [Ball]

    init() {
        var rng = SeededGenerator(seed: 7)
        var binFill = Array(repeating: 0, count: Self.rows + 1)
        var balls: [Ball] = []
        for i in 0 ..< Self.ballCount {
            var rights = 0
            var path = [0]
            for _ in 0 ..< Self.rows {
                if Bool.random(using: &rng) { rights += 1 }
                path.append(rights)
            }
            balls.append(Ball(spawn: Double(i) * Self.spawnInterval, path: path, bin: rights, slot: binFill[rights]))
            binFill[rights] += 1
        }
        self.balls = balls
    }

    func draw(in context: inout GraphicsContext, size: CGSize, t: Double) {
        let rows = Self.rows
        let cx = size.width / 2
        let sx = min(size.width * 0.84 / CGFloat(rows + 1), 28)
        let top: CGFloat = 14
        let dy = min(size.height * 0.5 / CGFloat(rows), 17)
        let pegBottom = top + CGFloat(rows) * dy
        let floor = size.height - 18
        let d = sx / 3.2

        func pegPoint(row: Int, rights: Int) -> CGPoint {
            CGPoint(x: cx + (CGFloat(rights) - CGFloat(row) / 2) * sx, y: top + CGFloat(row) * dy)
        }
        func binCenter(_ bin: Int) -> CGFloat { cx + (CGFloat(bin) - CGFloat(rows) / 2) * sx }

        // Pegs.
        for row in 0 ..< rows {
            for j in 0 ... row {
                let p = pegPoint(row: row, rights: j)
                context.fill(Path(ellipseIn: CGRect(x: p.x - 2.2, y: p.y - 2.2, width: 4.4, height: 4.4)), with: .color(.white.opacity(0.55)))
            }
        }
        // Bin walls.
        var walls = Path()
        for b in 0 ... rows + 1 {
            let x = binCenter(b) - sx / 2
            walls.move(to: CGPoint(x: x, y: pegBottom + dy * 0.6))
            walls.addLine(to: CGPoint(x: x, y: floor))
        }
        walls.move(to: CGPoint(x: binCenter(0) - sx / 2, y: floor))
        walls.addLine(to: CGPoint(x: binCenter(rows) + sx / 2, y: floor))
        context.stroke(walls, with: .color(.white.opacity(0.18)), lineWidth: 1)

        // Balls.
        for ball in balls {
            let tau = t - ball.spawn
            guard tau >= 0 else { break }
            let point: CGPoint
            let travel = Double(rows) * Self.rowTime
            let stackX = binCenter(ball.bin) + (CGFloat(ball.slot % 3) - 1) * d
            let stackY = floor - (CGFloat(ball.slot / 3) + 0.5) * d

            if tau < travel {
                let k = min(Int(tau / Self.rowTime), rows - 1)
                let f = CGFloat((tau - Double(k) * Self.rowTime) / Self.rowTime)
                let a = pegPoint(row: k, rights: ball.path[k])
                let b = k + 1 < rows
                    ? pegPoint(row: k + 1, rights: ball.path[k + 1])
                    : CGPoint(x: binCenter(ball.bin), y: pegBottom)
                let eased = f * f * (3 - 2 * f)
                let hop = dy * 0.45 * sin(.pi * f)
                point = CGPoint(x: a.x + (b.x - a.x) * eased, y: a.y + (b.y - a.y) * f - hop - d / 2)
            } else if tau < travel + Self.fallTime {
                let f = CGFloat((tau - travel) / Self.fallTime)
                let startY = pegBottom - d / 2
                point = CGPoint(x: binCenter(ball.bin) + (stackX - binCenter(ball.bin)) * f, y: startY + (stackY - startY) * f * f)
            } else {
                point = CGPoint(x: stackX, y: stackY)
            }

            let distance = abs(Double(ball.bin) - Double(rows) / 2) / (Double(rows) / 2)
            let color = Color(hue: 0.47 - 0.4 * distance, saturation: 0.75, brightness: 1)
            let rect = CGRect(x: point.x - d / 2 + 0.4, y: point.y - d / 2 + 0.4, width: d - 0.8, height: d - 0.8)
            context.fill(Path(ellipseIn: rect), with: .color(color))
        }

        // Bell curve tracing over the pile.
        let progress = min(max((t - Self.curveStart) / Self.curveDuration, 0), 1)
        guard progress > 0 else { return }
        let mean = Double(rows) / 2, sigma = (Double(rows) / 4).squareRoot()
        let scale = Double(Self.ballCount) / 3 * Double(d)
        var curve = Path()
        let steps = 120
        for i in 0 ... Int(Double(steps) * progress) {
            let b = -0.5 + (Double(rows) + 1) * Double(i) / Double(steps)
            let z = (b - mean) / sigma
            let height = scale * exp(-0.5 * z * z) / (sigma * (2 * .pi).squareRoot())
            let p = CGPoint(x: cx + (CGFloat(b) - CGFloat(rows) / 2) * sx, y: floor - CGFloat(height))
            if i == 0 { curve.move(to: p) } else { curve.addLine(to: p) }
        }
        var glow = context
        glow.addFilter(.blur(radius: 6))
        glow.stroke(curve, with: .color(.white.opacity(0.8)), lineWidth: 5)
        context.stroke(curve, with: .color(.white), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

        // σ markers fade in after the curve.
        if progress >= 1 {
            let fade = min((t - Self.curveStart - Self.curveDuration) / 0.6, 1)
            for k in -3 ... 3 {
                let x = cx + CGFloat(Double(k) * sigma) * sx
                var tick = Path()
                tick.move(to: CGPoint(x: x, y: floor + 1)); tick.addLine(to: CGPoint(x: x, y: floor - 10))
                context.stroke(tick, with: .color(.white.opacity(0.6 * fade)), lineWidth: 1)
                let label = k == 0 ? "x̄" : "\(k > 0 ? "+" : "−")\(abs(k))σ"
                context.draw(Text(label).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.8 * fade)),
                             at: CGPoint(x: x, y: floor + 10))
            }
        }
    }
}

#Preview {
    EntryView {}
}
