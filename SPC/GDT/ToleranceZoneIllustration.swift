//
//  ToleranceZoneIllustration.swift
//  SPC
//
//  Animated drawings of each characteristic's tolerance zone: the green band is the
//  zone, the coloured line is the real (imperfect) part feature moving inside it.
//

import SwiftUI

struct ToleranceZoneIllustration: View {
    let characteristic: GDTCharacteristic

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let t = reduceMotion ? 0.8 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                var drawer = ZoneDrawer(context: context, size: size, t: t)
                drawer.draw(characteristic)
            }
        }
        .accessibilityLabel("Tolerance zone for \(characteristic.name)")
        .accessibilityValue(characteristic.zone)
    }
}

/// Holds the drawing state for one frame.
private struct ZoneDrawer {
    var context: GraphicsContext
    let size: CGSize
    let t: Double

    var w: CGFloat { size.width }
    var h: CGFloat { size.height }

    let zoneFill = Color.green.opacity(0.2)
    let zoneEdge = Color.green
    let actual = Color.accentColor
    let partFill = Color.gray.opacity(0.22)
    let partEdge = Color.primary.opacity(0.55)

    mutating func draw(_ c: GDTCharacteristic) {
        switch c {
        case .straightness: straightness()
        case .flatness: flatness()
        case .circularity: circularity()
        case .cylindricity: cylindricity()
        case .profileOfLine: profileOfLine()
        case .profileOfSurface: profileOfSurface()
        case .angularity: angularity()
        case .perpendicularity: perpendicularity()
        case .parallelism: parallelism()
        case .position: position()
        case .concentricity: concentricity()
        case .symmetry: symmetry()
        case .circularRunout: runout(total: false)
        case .totalRunout: runout(total: true)
        }
    }

    // MARK: - Helpers

    private func dashed(_ path: Path, _ color: Color, width: CGFloat = 1.5) {
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, dash: [6, 4]))
    }

    private func line(_ a: CGPoint, _ b: CGPoint) -> Path {
        var p = Path(); p.move(to: a); p.addLine(to: b); return p
    }

    private func polyline(_ points: [CGPoint], closed: Bool = false) -> Path {
        var p = Path()
        p.addLines(points)
        if closed { p.closeSubpath() }
        return p
    }

    private func label(_ text: LocalizedStringResource, at point: CGPoint, color: Color = .secondary, anchor: UnitPoint = .center) {
        context.draw(Text(text).font(.caption2.weight(.semibold)).foregroundStyle(color), at: point, anchor: anchor)
    }

    /// Datum feature symbol: a filled triangle with its base on the surface, a leader,
    /// and the boxed letter below (`pointingUp`) or above the surface.
    private func datum(_ letter: String, at point: CGPoint, pointingUp: Bool = true) {
        let tri = polyline([
            CGPoint(x: point.x - 7, y: point.y),
            CGPoint(x: point.x + 7, y: point.y),
            CGPoint(x: point.x, y: point.y + 9 * (pointingUp ? 1 : -1)),
        ], closed: true)
        context.fill(tri, with: .color(.primary))
        let boxCenter = CGPoint(x: point.x, y: point.y + 24 * (pointingUp ? 1 : -1))
        context.stroke(line(point, CGPoint(x: point.x, y: boxCenter.y - 10 * (pointingUp ? 1 : -1))), with: .color(.primary), lineWidth: 1.2)
        let box = Path(CGRect(x: boxCenter.x - 10, y: boxCenter.y - 10, width: 20, height: 20))
        context.stroke(box, with: .color(.primary), lineWidth: 1.2)
        context.draw(Text(letter).font(.caption.bold()), at: boxCenter)
    }

    /// A band between two curves, filled and edged.
    private func band(upper: [CGPoint], lower: [CGPoint]) {
        let fill = polyline(upper + lower.reversed(), closed: true)
        context.fill(fill, with: .color(zoneFill))
        dashed(polyline(upper), zoneEdge)
        dashed(polyline(lower), zoneEdge)
    }

    private func samples(_ count: Int = 80) -> [CGFloat] {
        (0 ... count).map { CGFloat($0) / CGFloat(count) }
    }

    // MARK: - Form

    private func straightness() {
        let left = w * 0.08, right = w * 0.92
        let top = h * 0.42, bottom = h * 0.78, z: CGFloat = 12
        let surface = samples().map { u -> CGPoint in
            let x = left + (right - left) * u
            let y = top + z * 0.75 * sin(u * 9 + 1.3) * sin(u * 3.1)
            return CGPoint(x: x, y: y)
        }
        let body = polyline(surface + [CGPoint(x: right, y: bottom), CGPoint(x: left, y: bottom)], closed: true)
        context.fill(body, with: .color(partFill))
        band(upper: [CGPoint(x: left, y: top - z), CGPoint(x: right, y: top - z)],
             lower: [CGPoint(x: left, y: top + z), CGPoint(x: right, y: top + z)])
        context.stroke(polyline(surface), with: .color(actual), lineWidth: 2.5)

        // Indicator tip travelling along the line element.
        let u = 0.5 + 0.45 * sin(t * 0.9)
        let x = left + (right - left) * u
        let y = top + z * 0.75 * sin(u * 9 + 1.3) * sin(u * 3.1)
        context.stroke(line(CGPoint(x: x, y: y - 50), CGPoint(x: x, y: y - 3)), with: .color(.primary), lineWidth: 2)
        context.fill(Path(ellipseIn: CGRect(x: x - 4, y: y - 7, width: 8, height: 8)), with: .color(.orange))
        label("Line element must stay between 2 parallel lines", at: CGPoint(x: w / 2, y: h * 0.12))
    }

    private func flatness() {
        let origin = CGPoint(x: w * 0.14, y: h * 0.66)
        let uAxis = CGVector(dx: w * 0.56, dy: 0)
        let vAxis = CGVector(dx: w * 0.22, dy: -h * 0.26)
        let amp: CGFloat = 9, z: CGFloat = 13

        func point(_ u: CGFloat, _ v: CGFloat, _ lift: CGFloat) -> CGPoint {
            CGPoint(x: origin.x + uAxis.dx * u + vAxis.dx * v, y: origin.y + uAxis.dy * u + vAxis.dy * v - lift)
        }
        func height(_ u: CGFloat, _ v: CGFloat) -> CGFloat {
            amp * sin(u * 5 + CGFloat(t) * 1.2) * cos(v * 3 - CGFloat(t) * 0.6)
        }

        // Plate body.
        let thickness: CGFloat = 26
        let front = polyline([point(0, 0, 0), point(1, 0, 0), point(1, 0, -thickness), point(0, 0, -thickness)], closed: true)
        let side = polyline([point(1, 0, 0), point(1, 1, 0), point(1, 1, -thickness), point(1, 0, -thickness)], closed: true)
        context.fill(front, with: .color(partFill))
        context.fill(side, with: .color(Color.gray.opacity(0.32)))

        // Lower plane, surface mesh, upper plane.
        let lower = polyline([point(0, 0, -z), point(1, 0, -z), point(1, 1, -z), point(0, 1, -z)], closed: true)
        context.fill(lower, with: .color(zoneFill))
        dashed(lower, zoneEdge)
        for i in 0 ... 8 {
            let v = CGFloat(i) / 8
            context.stroke(polyline(samples(30).map { point($0, v, height($0, v)) }), with: .color(actual.opacity(0.85)), lineWidth: 1.4)
        }
        for i in 0 ... 8 {
            let u = CGFloat(i) / 8
            context.stroke(polyline(samples(30).map { point(u, $0, height(u, $0)) }), with: .color(actual.opacity(0.45)), lineWidth: 1)
        }
        let upper = polyline([point(0, 0, z), point(1, 0, z), point(1, 1, z), point(0, 1, z)], closed: true)
        context.fill(upper, with: .color(zoneFill))
        dashed(upper, zoneEdge)
        label("Whole surface between 2 parallel planes", at: CGPoint(x: w / 2, y: h * 0.1))
    }

    private func circularity() {
        let c = CGPoint(x: w / 2, y: h * 0.55)
        let r = min(w, h) * 0.3, z: CGFloat = 10
        var ring = Path(ellipseIn: CGRect(x: c.x - r - z, y: c.y - r - z, width: 2 * (r + z), height: 2 * (r + z)))
        ring.addEllipse(in: CGRect(x: c.x - r + z, y: c.y - r + z, width: 2 * (r - z), height: 2 * (r - z)))
        context.fill(ring, with: .color(zoneFill), style: FillStyle(eoFill: true))
        dashed(Path(ellipseIn: CGRect(x: c.x - r - z, y: c.y - r - z, width: 2 * (r + z), height: 2 * (r + z))), zoneEdge)
        dashed(Path(ellipseIn: CGRect(x: c.x - r + z, y: c.y - r + z, width: 2 * (r - z), height: 2 * (r - z))), zoneEdge)

        // A 3-lobed shape, the classic result of a 3-jaw chuck.
        let shape = samples(120).map { u -> CGPoint in
            let a = u * 2 * .pi
            let rr = r + z * 0.8 * sin(3 * a + CGFloat(t) * 0.8)
            return CGPoint(x: c.x + rr * cos(a), y: c.y + rr * sin(a))
        }
        context.stroke(polyline(shape, closed: true), with: .color(actual), lineWidth: 2.5)
        context.fill(Path(ellipseIn: CGRect(x: c.x - 3, y: c.y - 3, width: 6, height: 6)), with: .color(.secondary))
        label("Each cross-section between 2 concentric circles", at: CGPoint(x: w / 2, y: h * 0.08))
    }

    private func cylindricity() {
        let cx = w / 2, top = h * 0.22, bottom = h * 0.85
        let r = w * 0.2, z: CGFloat = 10, ry: CGFloat = 14

        func cylinderOutline(_ radius: CGFloat) -> Path {
            var p = Path()
            p.addEllipse(in: CGRect(x: cx - radius, y: top - ry, width: 2 * radius, height: 2 * ry))
            p.move(to: CGPoint(x: cx - radius, y: top)); p.addLine(to: CGPoint(x: cx - radius, y: bottom))
            p.move(to: CGPoint(x: cx + radius, y: top)); p.addLine(to: CGPoint(x: cx + radius, y: bottom))
            p.addEllipse(in: CGRect(x: cx - radius, y: bottom - ry, width: 2 * radius, height: 2 * ry))
            return p
        }
        let zoneRect = Path(CGRect(x: cx - r - z, y: top, width: 2 * (r + z), height: bottom - top))
        context.fill(zoneRect, with: .color(zoneFill.opacity(0.5)))
        dashed(cylinderOutline(r + z), zoneEdge)
        dashed(cylinderOutline(r - z), zoneEdge.opacity(0.7))

        // Barrel-shaped actual surface, breathing slightly.
        let sides = samples(40).map { u -> (CGPoint, CGPoint) in
            let y = top + (bottom - top) * u
            let bulge = z * 0.8 * sin(u * .pi) * (0.6 + 0.4 * sin(CGFloat(t)))
            let taper = z * 0.3 * (u - 0.5)
            return (CGPoint(x: cx - r - bulge - taper, y: y), CGPoint(x: cx + r + bulge + taper, y: y))
        }
        context.stroke(polyline(sides.map(\.0)), with: .color(actual), lineWidth: 2.5)
        context.stroke(polyline(sides.map(\.1)), with: .color(actual), lineWidth: 2.5)
        context.stroke(Path(ellipseIn: CGRect(x: cx - r, y: top - ry, width: 2 * r, height: 2 * ry)), with: .color(actual), lineWidth: 2)
        label("Whole surface between 2 coaxial cylinders", at: CGPoint(x: w / 2, y: h * 0.06))
    }

    // MARK: - Profile

    private func profileOfLine() {
        let left = w * 0.08, right = w * 0.92, base = h * 0.7, z: CGFloat = 11
        func trueY(_ u: CGFloat) -> CGFloat { base - h * 0.38 * sin(u * .pi) * (0.8 + 0.2 * cos(u * 2 * .pi)) }

        let upper = samples().map { CGPoint(x: left + (right - left) * $0, y: trueY($0) - z) }
        let lower = samples().map { CGPoint(x: left + (right - left) * $0, y: trueY($0) + z) }
        let body = polyline(samples().map { CGPoint(x: left + (right - left) * $0, y: trueY($0)) }
            + [CGPoint(x: right, y: h * 0.9), CGPoint(x: left, y: h * 0.9)], closed: true)
        context.fill(body, with: .color(partFill))
        band(upper: upper, lower: lower)
        let real = samples().map { u in
            CGPoint(x: left + (right - left) * u, y: trueY(u) + z * 0.7 * sin(u * 13 + CGFloat(t)))
        }
        context.stroke(polyline(real), with: .color(actual), lineWidth: 2.5)

        // The section being checked sweeps across.
        let u = CGFloat(0.5 + 0.45 * sin(t * 0.7))
        let x = left + (right - left) * u
        context.stroke(line(CGPoint(x: x, y: h * 0.12), CGPoint(x: x, y: h * 0.92)), with: .color(.orange.opacity(0.7)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
        label("Each section inside a band around the true profile", at: CGPoint(x: w / 2, y: h * 0.06))
    }

    private func profileOfSurface() {
        let c = CGPoint(x: w / 2, y: h * 0.55), r = min(w, h) * 0.28, z: CGFloat = 10
        func radius(_ a: CGFloat) -> CGFloat { r * (1 + 0.18 * cos(3 * a) + 0.06 * sin(5 * a)) }
        func ring(_ offset: CGFloat) -> [CGPoint] {
            samples(160).map { u in
                let a = u * 2 * .pi
                return CGPoint(x: c.x + (radius(a) + offset) * cos(a), y: c.y + (radius(a) + offset) * sin(a) * 0.85)
            }
        }
        var zone = polyline(ring(z), closed: true)
        zone.addPath(polyline(ring(-z), closed: true))
        context.fill(zone, with: .color(zoneFill), style: FillStyle(eoFill: true))
        dashed(polyline(ring(z), closed: true), zoneEdge)
        dashed(polyline(ring(-z), closed: true), zoneEdge)
        context.fill(polyline(ring(-z), closed: true), with: .color(partFill))
        let real = samples(160).map { u -> CGPoint in
            let a = u * 2 * .pi
            let rr = radius(a) + z * 0.7 * sin(7 * a + CGFloat(t) * 0.9)
            return CGPoint(x: c.x + rr * cos(a), y: c.y + rr * sin(a) * 0.85)
        }
        context.stroke(polyline(real, closed: true), with: .color(actual), lineWidth: 2.5)
        label("Surface inside a band around its true shape", at: CGPoint(x: w / 2, y: h * 0.06))
    }

    // MARK: - Orientation

    private func datumBase(_ y: CGFloat) {
        let plate = Path(CGRect(x: w * 0.04, y: y, width: w * 0.92, height: 8))
        context.fill(plate, with: .linearGradient(Gradient(colors: [.gray.opacity(0.5), .gray.opacity(0.15)]),
                                                  startPoint: CGPoint(x: 0, y: y), endPoint: CGPoint(x: 0, y: y + 8)))
        datum("A", at: CGPoint(x: w * 0.14, y: y + 8), pointingUp: true)
    }

    private func angularity() {
        let baseY = h * 0.72, z: CGFloat = 10
        let angle = CGFloat.pi / 6
        let start = CGPoint(x: w * 0.3, y: baseY)
        let length = w * 0.6
        let dir = CGVector(dx: cos(angle), dy: -sin(angle))
        let normal = CGVector(dx: -dir.dy, dy: dir.dx)
        func along(_ u: CGFloat, _ offset: CGFloat) -> CGPoint {
            CGPoint(x: start.x + dir.dx * length * u + normal.dx * offset, y: start.y + dir.dy * length * u + normal.dy * offset)
        }
        let body = polyline([start, along(1, 0), CGPoint(x: along(1, 0).x, y: baseY)], closed: true)
        context.fill(body, with: .color(partFill))
        context.stroke(body, with: .color(partEdge), lineWidth: 1)
        band(upper: [along(0, -z), along(1, -z)], lower: [along(0, z), along(1, z)])
        let real = samples().map { along($0, z * 0.7 * sin($0 * 10 + CGFloat(t))) }
        context.stroke(polyline(real), with: .color(actual), lineWidth: 2.5)

        var arc = Path()
        arc.addArc(center: start, radius: 46, startAngle: .degrees(0), endAngle: .degrees(-30), clockwise: true)
        context.stroke(arc, with: .color(.primary), lineWidth: 1.2)
        label("30°", at: CGPoint(x: start.x + 62, y: start.y - 14), color: .primary)
        datumBase(baseY)
        label("Surface between 2 planes at the basic angle to A", at: CGPoint(x: w / 2, y: h * 0.08))
    }

    private func perpendicularity() {
        let baseY = h * 0.78, top = h * 0.16, x0 = w * 0.6, z: CGFloat = 10
        let body = Path(CGRect(x: w * 0.25, y: top, width: x0 - w * 0.25, height: baseY - top))
        context.fill(body, with: .color(partFill))
        band(upper: [CGPoint(x: x0 - z, y: top), CGPoint(x: x0 - z, y: baseY)],
             lower: [CGPoint(x: x0 + z, y: top), CGPoint(x: x0 + z, y: baseY)])
        let lean = CGFloat(sin(t * 0.8)) * z * 0.7
        let real = samples().map { u in
            CGPoint(x: x0 + lean * (1 - u) * 2 - lean + z * 0.25 * sin(u * 12), y: top + (baseY - top) * u)
        }
        context.stroke(polyline(real), with: .color(actual), lineWidth: 2.5)
        let square = polyline([CGPoint(x: x0 + 28, y: baseY), CGPoint(x: x0 + 28, y: baseY - 16), CGPoint(x: x0 + 12, y: baseY - 16)])
        context.stroke(square, with: .color(.primary), lineWidth: 1.2)
        label("90°", at: CGPoint(x: x0 + 50, y: baseY - 14), color: .primary)
        datumBase(baseY)
        label("Face between 2 planes square to A", at: CGPoint(x: w / 2, y: h * 0.07))
    }

    private func parallelism() {
        let baseY = h * 0.78, topY = h * 0.38, z: CGFloat = 10
        let left = w * 0.18, right = w * 0.86
        let surface = samples().map { u in
            CGPoint(x: left + (right - left) * u, y: topY + z * 0.7 * sin(u * 7 + CGFloat(t) * 0.7) * cos(u * 2))
        }
        let body = polyline(surface + [CGPoint(x: right, y: baseY), CGPoint(x: left, y: baseY)], closed: true)
        context.fill(body, with: .color(partFill))
        band(upper: [CGPoint(x: w * 0.06, y: topY - z), CGPoint(x: w * 0.94, y: topY - z)],
             lower: [CGPoint(x: w * 0.06, y: topY + z), CGPoint(x: w * 0.94, y: topY + z)])
        context.stroke(polyline(surface), with: .color(actual), lineWidth: 2.5)

        // Height gauge indicator sweeping the top face.
        let u = CGFloat(0.5 + 0.45 * sin(t * 0.9))
        let x = left + (right - left) * u
        let y = topY + z * 0.7 * sin(u * 7 + CGFloat(t) * 0.7) * cos(u * 2)
        context.stroke(line(CGPoint(x: x, y: h * 0.14), CGPoint(x: x, y: y - 3)), with: .color(.primary), lineWidth: 2)
        context.fill(Path(ellipseIn: CGRect(x: x - 4, y: y - 7, width: 8, height: 8)), with: .color(.orange))
        datumBase(baseY)
        label("Face between 2 planes parallel to A", at: CGPoint(x: w / 2, y: h * 0.07))
    }

    // MARK: - Location

    private func position() {
        let plate = CGRect(x: w * 0.12, y: h * 0.1, width: w * 0.76, height: h * 0.74)
        context.fill(Path(roundedRect: plate, cornerRadius: 6), with: .color(partFill))
        context.stroke(Path(roundedRect: plate, cornerRadius: 6), with: .color(partEdge), lineWidth: 1)
        let truePos = CGPoint(x: plate.minX + plate.width * 0.58, y: plate.minY + plate.height * 0.45)

        // Basic dimensions from datums B (left edge) and C (bottom edge).
        dashed(line(CGPoint(x: plate.minX, y: truePos.y), truePos), .secondary, width: 1)
        dashed(line(CGPoint(x: truePos.x, y: plate.maxY), truePos), .secondary, width: 1)
        label("B", at: CGPoint(x: plate.minX - 12, y: plate.midY), color: .primary)
        label("C", at: CGPoint(x: plate.midX, y: plate.maxY + 12), color: .primary)

        let zoneR: CGFloat = min(w, h) * 0.09
        let bonus = zoneR * CGFloat(0.35 + 0.35 * sin(t * 0.6))
        let bonusRect = CGRect(x: truePos.x - zoneR - bonus, y: truePos.y - zoneR - bonus, width: 2 * (zoneR + bonus), height: 2 * (zoneR + bonus))
        context.fill(Path(ellipseIn: bonusRect), with: .color(Color.mint.opacity(0.15)))
        dashed(Path(ellipseIn: bonusRect), .mint, width: 1.2)
        let zoneRect = CGRect(x: truePos.x - zoneR, y: truePos.y - zoneR, width: 2 * zoneR, height: 2 * zoneR)
        context.fill(Path(ellipseIn: zoneRect), with: .color(zoneFill))
        dashed(Path(ellipseIn: zoneRect), zoneEdge)

        // Actual hole wandering inside the zone.
        let reach = (zoneR + bonus) * 0.8
        let axis = CGPoint(x: truePos.x + reach * CGFloat(sin(t * 0.9)), y: truePos.y + reach * CGFloat(sin(t * 1.3 + 1)))
        let holeR = min(w, h) * 0.17
        context.stroke(Path(ellipseIn: CGRect(x: axis.x - holeR, y: axis.y - holeR, width: 2 * holeR, height: 2 * holeR)), with: .color(actual), lineWidth: 2.5)
        context.stroke(line(CGPoint(x: truePos.x - zoneR * 2.2, y: truePos.y), CGPoint(x: truePos.x + zoneR * 2.2, y: truePos.y)), with: .color(.primary), lineWidth: 1)
        context.stroke(line(CGPoint(x: truePos.x, y: truePos.y - zoneR * 2.2), CGPoint(x: truePos.x, y: truePos.y + zoneR * 2.2)), with: .color(.primary), lineWidth: 1)
        context.fill(Path(ellipseIn: CGRect(x: axis.x - 4, y: axis.y - 4, width: 8, height: 8)), with: .color(.orange))
        label("bonus at MMC", at: CGPoint(x: truePos.x, y: bonusRect.minY - 8), color: .mint)
        label("Hole axis must stay in the Ø zone at true position", at: CGPoint(x: w / 2, y: h * 0.95))
    }

    private func concentricity() {
        let c = CGPoint(x: w / 2, y: h * 0.52)
        let big = min(w, h) * 0.36
        context.fill(Path(ellipseIn: CGRect(x: c.x - big, y: c.y - big, width: 2 * big, height: 2 * big)), with: .color(partFill))
        context.stroke(Path(ellipseIn: CGRect(x: c.x - big, y: c.y - big, width: 2 * big, height: 2 * big)), with: .color(partEdge), lineWidth: 1)
        let zoneR: CGFloat = 16
        context.fill(Path(ellipseIn: CGRect(x: c.x - zoneR, y: c.y - zoneR, width: 2 * zoneR, height: 2 * zoneR)), with: .color(zoneFill))
        dashed(Path(ellipseIn: CGRect(x: c.x - zoneR, y: c.y - zoneR, width: 2 * zoneR, height: 2 * zoneR)), zoneEdge)

        // Median points: midpoints of opposite surface points.
        for i in 0 ..< 18 {
            let a = Double(i) / 18 * 2 * .pi
            let jitter = CGFloat(sin(t * 1.1 + Double(i) * 1.7))
            let p = CGPoint(x: c.x + cos(a + t * 0.2) * zoneR * 0.7 * jitter, y: c.y + sin(a * 2 + t * 0.3) * zoneR * 0.6)
            context.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)), with: .color(actual))
        }
        context.stroke(line(CGPoint(x: c.x - big - 14, y: c.y), CGPoint(x: c.x + big + 14, y: c.y)), with: .color(.secondary), style: StrokeStyle(lineWidth: 1, dash: [10, 3, 2, 3]))
        context.stroke(line(CGPoint(x: c.x, y: c.y - big - 14), CGPoint(x: c.x, y: c.y + big + 14)), with: .color(.secondary), style: StrokeStyle(lineWidth: 1, dash: [10, 3, 2, 3]))
        label("Median points within Ø zone on datum axis A", at: CGPoint(x: w / 2, y: h * 0.06))
    }

    private func symmetry() {
        let cx = w / 2, top = h * 0.14, bottom = h * 0.86, half = w * 0.14, z: CGFloat = 8
        let outer = Path(CGRect(x: w * 0.1, y: top, width: w * 0.8, height: bottom - top))
        context.fill(outer, with: .color(partFill))
        let leftWall = samples(40).map { u in CGPoint(x: cx - half + 6 * sin(u * 8 + CGFloat(t)), y: top + (bottom - top) * u) }
        let rightWall = samples(40).map { u in CGPoint(x: cx + half + 6 * sin(u * 6 - CGFloat(t) * 0.8 + 1), y: top + (bottom - top) * u) }
        context.fill(polyline(leftWall + rightWall.reversed(), closed: true), with: .color(Color(.systemBackground)))
        context.stroke(polyline(leftWall), with: .color(partEdge), lineWidth: 1.5)
        context.stroke(polyline(rightWall), with: .color(partEdge), lineWidth: 1.5)
        band(upper: [CGPoint(x: cx - z, y: top), CGPoint(x: cx - z, y: bottom)],
             lower: [CGPoint(x: cx + z, y: top), CGPoint(x: cx + z, y: bottom)])
        for (l, r) in zip(leftWall, rightWall) where Int((l.y - top) / ((bottom - top) / 40)) % 3 == 0 {
            let mid = CGPoint(x: (l.x + r.x) / 2, y: l.y)
            context.fill(Path(ellipseIn: CGRect(x: mid.x - 2.5, y: mid.y - 2.5, width: 5, height: 5)), with: .color(actual))
        }
        context.stroke(line(CGPoint(x: cx, y: top - 10), CGPoint(x: cx, y: bottom + 10)), with: .color(.secondary), style: StrokeStyle(lineWidth: 1, dash: [10, 3, 2, 3]))
        label("Slot median points between 2 planes on datum A", at: CGPoint(x: w / 2, y: h * 0.06))
    }

    // MARK: - Runout

    private func runout(total: Bool) {
        let left = w * 0.1, right = w * 0.9, cy = h * 0.62, r = h * 0.17
        let body = CGRect(x: left, y: cy - r, width: right - left, height: 2 * r)

        // Shaft with moving highlights to suggest rotation.
        context.fill(Path(roundedRect: body, cornerRadius: 4), with: .linearGradient(
            Gradient(colors: [.gray.opacity(0.15), .gray.opacity(0.4), .gray.opacity(0.15)]),
            startPoint: CGPoint(x: 0, y: body.minY), endPoint: CGPoint(x: 0, y: body.maxY)))
        for i in 0 ..< 6 {
            let phase = (Double(i) / 6 + t * 0.5).truncatingRemainder(dividingBy: 1)
            let y = body.minY + body.height * CGFloat(0.5 - 0.5 * cos(phase * 2 * .pi))
            let alpha = sin(phase * .pi)
            context.stroke(line(CGPoint(x: left, y: y), CGPoint(x: right, y: y)), with: .color(.white.opacity(0.35 * alpha)), lineWidth: 1)
        }
        context.stroke(Path(roundedRect: body, cornerRadius: 4), with: .color(partEdge), lineWidth: 1)
        context.stroke(line(CGPoint(x: left - 12, y: cy), CGPoint(x: right + 12, y: cy)), with: .color(.secondary),
                       style: StrokeStyle(lineWidth: 1, dash: [10, 3, 2, 3]))

        // Rotation arrow at the end.
        var arc = Path()
        arc.addArc(center: CGPoint(x: right + 4, y: cy), radius: r * 0.7, startAngle: .degrees(-60), endAngle: .degrees(60), clockwise: false)
        context.stroke(arc, with: .color(.orange), lineWidth: 2)

        // Dial indicator: fixed (circular) or travelling (total).
        let u = total ? CGFloat(0.5 + 0.4 * sin(t * 0.6)) : 0.55
        let x = left + (right - left) * u
        let surfaceY = body.minY
        let dialC = CGPoint(x: x, y: h * 0.2), dialR = min(w, h) * 0.1
        if total {
            dashed(line(CGPoint(x: left + (right - left) * 0.1, y: surfaceY - 4), CGPoint(x: left + (right - left) * 0.9, y: surfaceY - 4)), zoneEdge)
        }
        context.stroke(line(CGPoint(x: x, y: dialC.y + dialR), CGPoint(x: x, y: surfaceY)), with: .color(.primary), lineWidth: 2)
        context.fill(Path(ellipseIn: CGRect(x: dialC.x - dialR, y: dialC.y - dialR, width: 2 * dialR, height: 2 * dialR)), with: .color(Color(.systemBackground)))
        context.stroke(Path(ellipseIn: CGRect(x: dialC.x - dialR, y: dialC.y - dialR, width: 2 * dialR, height: 2 * dialR)), with: .color(.primary), lineWidth: 2)
        for tick in 0 ..< 12 {
            let a = Double(tick) / 12 * 2 * .pi
            context.stroke(line(CGPoint(x: dialC.x + cos(a) * dialR * 0.8, y: dialC.y + sin(a) * dialR * 0.8),
                                CGPoint(x: dialC.x + cos(a) * dialR * 0.95, y: dialC.y + sin(a) * dialR * 0.95)),
                           with: .color(.secondary), lineWidth: 1)
        }
        let needle = -Double.pi / 2 + sin(t * 3) * 0.6
        context.stroke(line(dialC, CGPoint(x: dialC.x + cos(needle) * dialR * 0.85, y: dialC.y + sin(needle) * dialR * 0.85)),
                       with: .color(.red), lineWidth: 2)
        label("FIM", at: CGPoint(x: dialC.x + dialR + 18, y: dialC.y), color: .red)
        datum("A", at: CGPoint(x: left + 30, y: body.maxY), pointingUp: true)
        label(total ? "Indicator travels the whole length while the part spins" : "Indicator at each spot while the part spins on A",
              at: CGPoint(x: w / 2, y: h * 0.97))
    }
}
