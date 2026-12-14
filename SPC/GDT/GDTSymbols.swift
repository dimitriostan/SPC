//
//  GDTSymbols.swift
//  SPC
//
//  The 14 geometric characteristic symbols drawn as vector paths, so they render
//  crisply at any size and can be animated stroke by stroke (fonts often lack them).
//

import SwiftUI

/// Path for a characteristic symbol in a square frame.
struct GDTSymbolShape: Shape {
    let characteristic: GDTCharacteristic

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height)
        let o = CGPoint(x: rect.midX - s / 2, y: rect.midY - s / 2)
        /// Point from unit coordinates (0…1, y down).
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + x * s, y: o.y + y * s) }
        func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: o.x + (cx - r) * s, y: o.y + (cy - r) * s, width: 2 * r * s, height: 2 * r * s))
        }

        var path = Path()
        switch characteristic {
        case .straightness:
            path.move(to: p(0.1, 0.5)); path.addLine(to: p(0.9, 0.5))

        case .flatness:
            path.move(to: p(0.28, 0.3)); path.addLine(to: p(0.92, 0.3))
            path.addLine(to: p(0.72, 0.7)); path.addLine(to: p(0.08, 0.7)); path.closeSubpath()

        case .circularity:
            path.addPath(circle(0.5, 0.5, 0.34))

        case .cylindricity:
            path.addPath(circle(0.5, 0.5, 0.26))
            // Two parallel lines at 60°, tangent to the circle.
            let r: CGFloat = 0.26, angle = CGFloat.pi / 3
            let dx = cos(angle), dy = -sin(angle)
            let nx = -dy, ny = dx
            for side in [-1.0, 1.0] as [CGFloat] {
                let cx = 0.5 + nx * r * side, cy = 0.5 + ny * r * side
                path.move(to: p(cx - dx * 0.44, cy - dy * 0.44))
                path.addLine(to: p(cx + dx * 0.44, cy + dy * 0.44))
            }

        case .profileOfLine:
            path.addArc(center: p(0.5, 0.68), radius: 0.36 * s, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)

        case .profileOfSurface:
            path.addArc(center: p(0.5, 0.68), radius: 0.36 * s, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            path.closeSubpath()

        case .angularity:
            path.move(to: p(0.85, 0.75)); path.addLine(to: p(0.12, 0.75)); path.addLine(to: p(0.78, 0.25))

        case .perpendicularity:
            path.move(to: p(0.12, 0.8)); path.addLine(to: p(0.88, 0.8))
            path.move(to: p(0.5, 0.8)); path.addLine(to: p(0.5, 0.15))

        case .parallelism:
            path.move(to: p(0.22, 0.82)); path.addLine(to: p(0.5, 0.18))
            path.move(to: p(0.5, 0.82)); path.addLine(to: p(0.78, 0.18))

        case .position:
            path.addPath(circle(0.5, 0.5, 0.26))
            path.move(to: p(0.5, 0.08)); path.addLine(to: p(0.5, 0.92))
            path.move(to: p(0.08, 0.5)); path.addLine(to: p(0.92, 0.5))

        case .concentricity:
            path.addPath(circle(0.5, 0.5, 0.36))
            path.addPath(circle(0.5, 0.5, 0.18))

        case .symmetry:
            path.move(to: p(0.25, 0.3)); path.addLine(to: p(0.75, 0.3))
            path.move(to: p(0.08, 0.5)); path.addLine(to: p(0.92, 0.5))
            path.move(to: p(0.25, 0.7)); path.addLine(to: p(0.75, 0.7))

        case .circularRunout:
            addArrow(to: &path, from: p(0.2, 0.85), to: p(0.75, 0.2), size: s)

        case .totalRunout:
            addArrow(to: &path, from: p(0.12, 0.85), to: p(0.5, 0.25), size: s)
            addArrow(to: &path, from: p(0.5, 0.85), to: p(0.88, 0.25), size: s)
            path.move(to: p(0.12, 0.85)); path.addLine(to: p(0.5, 0.85))
        }
        return path
    }

    private func addArrow(to path: inout Path, from start: CGPoint, to end: CGPoint, size s: CGFloat) {
        path.move(to: start)
        path.addLine(to: end)
        let angle = atan2(end.y - start.y, end.x - start.x)
        let head = 0.16 * s
        for offset in [CGFloat.pi * 0.85, -CGFloat.pi * 0.85] {
            path.move(to: end)
            path.addLine(to: CGPoint(x: end.x + cos(angle + offset) * head, y: end.y + sin(angle + offset) * head))
        }
    }
}

/// A symbol that draws itself in when it appears.
struct AnimatedGDTSymbol: View {
    let characteristic: GDTCharacteristic
    var lineWidth: CGFloat = 2.5
    var drawsIn = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0

    var body: some View {
        GDTSymbolShape(characteristic: characteristic)
            .trim(from: 0, to: drawsIn && !reduceMotion ? progress : 1)
            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            .aspectRatio(1, contentMode: .fit)
            .onAppear {
                progress = 0
                withAnimation(.easeInOut(duration: 0.9)) { progress = 1 }
            }
            .onChange(of: characteristic) {
                progress = 0
                withAnimation(.easeInOut(duration: 0.9)) { progress = 1 }
            }
            .accessibilityLabel(characteristic.name)
    }
}

/// Circled letter, e.g. Ⓜ, drawn so it matches the frame's line weight.
struct CircledLetter: View {
    let letter: String
    var size: CGFloat = 20

    var body: some View {
        Text(letter)
            .font(.system(size: size * 0.6, weight: .semibold, design: .rounded))
            .frame(width: size, height: size)
            .overlay(Circle().stroke(lineWidth: max(1, size / 16)))
    }
}
