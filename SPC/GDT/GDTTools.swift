//
//  GDTTools.swift
//  SPC
//
//  Frame builder, true position calculator, bonus/virtual condition and modifiers.
//

import Charts
import SwiftUI

// MARK: - Frame Builder

struct FrameBuilderView: View {
    @State private var frame = FeatureControlFrame(characteristic: .position, tolerance: 0.1, hasDiameter: true, material: .mmc,
                                                   datums: [.init(letter: "A"), .init(letter: "B"), .init(letter: "C")])
    @State private var toleranceText = "0.1"

    private let letters = ["A", "B", "C", "D", "E", "F"]

    var body: some View {
        Form {
            Section {
                VStack(spacing: 14) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        FeatureControlFrameView(frame: frame, height: 46, animatesSymbol: true)
                            .padding(4)
                    }
                    .frame(maxWidth: .infinity)
                    .animation(.snappy, value: frame)

                    if frame.problems.isEmpty {
                        Label("Valid frame", systemImage: "checkmark.seal.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.green)
                    }
                    Text(frame.plainEnglish)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 6)
            }

            if !frame.problems.isEmpty {
                Section("Check") {
                    ForEach(frame.problems, id: \.self) { problem in
                        Label(problem, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .font(.subheadline)
                    }
                }
            }

            Section("Characteristic") {
                Picker("Symbol", selection: $frame.characteristic) {
                    ForEach(GDTCharacteristic.allCases) { c in
                        Text(c.name).tag(c)
                    }
                }
                .onChange(of: frame.characteristic) { _, new in
                    // Tidy up so the frame stays sensible for the new symbol.
                    if !new.allowsDiameter { frame.hasDiameter = false }
                    if !new.allowsMaterialModifier { frame.material = .rfs }
                    if new.datumUse == .never { frame.datums = [] }
                    if new.datumUse == .required, frame.datums.isEmpty { frame.datums = [.init(letter: "A")] }
                }
            }

            Section("Tolerance") {
                Toggle("Ø cylindrical zone", isOn: $frame.hasDiameter)
                    .disabled(!frame.characteristic.allowsDiameter)
                LabeledContent("Value") {
                    TextField("0.05", text: $toleranceText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .onChange(of: toleranceText) { _, text in
                            frame.tolerance = LengthUnit.parse(text) ?? 0
                        }
                }
                Picker("Material condition", selection: $frame.material) {
                    ForEach(MaterialModifier.allCases) { m in Text(m.shortName).tag(m) }
                }
                .disabled(!frame.characteristic.allowsMaterialModifier)
            }

            Section {
                ForEach($frame.datums) { $datum in
                    HStack {
                        Picker("Datum", selection: $datum.letter) {
                            ForEach(letters, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.menu)
                        Spacer()
                        Picker("Modifier", selection: $datum.modifier) {
                            ForEach(MaterialModifier.allCases) { m in Text(m.datumShortName).tag(m) }
                        }
                        .pickerStyle(.menu)
                    }
                }
                .onDelete { frame.datums.remove(atOffsets: $0) }

                if frame.datums.count < 3, frame.characteristic.datumUse != .never {
                    Button("Add Datum", systemImage: "plus") {
                        let next = letters.first { l in !frame.datums.contains { $0.letter == l } } ?? "D"
                        withAnimation { frame.datums.append(.init(letter: next)) }
                    }
                }
            } header: {
                Text("Datums (primary, secondary, tertiary)")
            } footer: {
                Text("Order matters: the primary datum is contacted first (3 points), then secondary (2), then tertiary (1).")
            }
        }
        .navigationTitle("Frame Builder")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - True Position

struct PositionCalculatorView: View {
    @State private var dxText = "0.03"
    @State private var dyText = "-0.02"
    @State private var toleranceText = "0.1"
    @State private var isHole = true
    @State private var atMMC = true
    @State private var mmcText = "10.00"
    @State private var actualText = "10.04"

    private var dx: Double { LengthUnit.parse(dxText) ?? 0 }
    private var dy: Double { LengthUnit.parse(dyText) ?? 0 }
    private var tolerance: Double { LengthUnit.parse(toleranceText) ?? 0 }

    /// Ø position = 2 × radial deviation.
    private var position: Double { 2 * (dx * dx + dy * dy).squareRoot() }

    private var bonus: Double {
        guard atMMC, let mmc = LengthUnit.parse(mmcText), let actual = LengthUnit.parse(actualText) else { return 0 }
        return max(0, isHole ? actual - mmc : mmc - actual)
    }

    private var allowed: Double { tolerance + bonus }
    private var passes: Bool { position <= allowed + 1e-9 }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    PositionPlot(dx: dx, dy: dy, tolerance: tolerance, bonus: bonus)
                        .frame(height: 260)
                    HStack {
                        StatTile(title: "Actual position", value: "Ø" + fmt(position), color: passes ? .green : .red)
                        StatTile(title: "Allowed", value: "Ø" + fmt(allowed))
                        StatTile(title: "Bonus", value: fmt(bonus), color: bonus > 0 ? .mint : .secondary)
                    }
                    Label(passes ? "In position — \(fmt(allowed - position)) to spare" : "Out of position by \(fmt(position - allowed))",
                          systemImage: passes ? "checkmark.seal.fill" : "xmark.octagon.fill")
                        .font(.headline)
                        .foregroundStyle(passes ? .green : .red)
                        .contentTransition(.numericText())
                }
                .padding(.vertical, 6)
                .animation(.snappy, value: position)
                .sensoryFeedback(.impact(weight: .light), trigger: passes)
            }

            Section {
                field("X deviation", $dxText)
                field("Y deviation", $dyText)
                field("Position tolerance Ø", $toleranceText)
            } header: {
                Text("Measured vs basic")
            } footer: {
                Text("Deviation = measured − basic location. Position is Ø = 2 × √(X² + Y²).")
            }

            Section {
                Toggle("Tolerance at MMC Ⓜ", isOn: $atMMC.animation())
                if atMMC {
                    Picker("Feature", selection: $isHole) {
                        Text("Hole").tag(true)
                        Text("Pin / Shaft").tag(false)
                    }
                    .pickerStyle(.segmented)
                    field(isHole ? "MMC size (smallest hole)" : "MMC size (largest pin)", $mmcText)
                    field("Actual size", $actualText)
                }
            } header: {
                Text("Bonus Tolerance")
            } footer: {
                Text(isHole
                     ? "For a hole, every bit it’s bigger than MMC is added to the position tolerance."
                     : "For a pin, every bit it’s smaller than MMC is added to the position tolerance.")
            }
        }
        .navigationTitle("True Position")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func field(_ title: LocalizedStringResource, _ text: Binding<String>) -> some View {
        LabeledContent {
            TextField("0.000", text: text)
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
        } label: {
            Text(title)
        }
    }

    private func fmt(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(3))) }
}

/// Target view: tolerance zone, bonus ring and the measured axis.
private struct PositionPlot: View {
    let dx: Double
    let dy: Double
    let tolerance: Double
    let bonus: Double

    var body: some View {
        let zoneR = tolerance / 2, bonusR = (tolerance + bonus) / 2
        let extent = max(bonusR, (dx * dx + dy * dy).squareRoot(), 0.001) * 1.35
        let inside = 2 * (dx * dx + dy * dy).squareRoot() <= tolerance + bonus + 1e-9

        Chart {
            ForEach(circle(bonusR), id: \.0) { point in
                LineMark(x: .value("X", point.1), y: .value("Y", point.2), series: .value("Ring", "Bonus"))
                    .foregroundStyle(.mint)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
            ForEach(circle(zoneR), id: \.0) { point in
                LineMark(x: .value("X", point.1), y: .value("Y", point.2), series: .value("Ring", "Zone"))
                    .foregroundStyle(.green)
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
            RuleMark(x: .value("X", 0)).foregroundStyle(.secondary.opacity(0.5))
            RuleMark(y: .value("Y", 0)).foregroundStyle(.secondary.opacity(0.5))
            PointMark(x: .value("X", dx), y: .value("Y", dy))
                .foregroundStyle(inside ? Color.accentColor : Color.red)
                .symbolSize(140)
                .annotation(position: .top) {
                    Text("Actual axis").font(.caption2.bold())
                }
        }
        .chartXScale(domain: -extent ... extent)
        .chartYScale(domain: -extent ... extent)
        .chartPlotStyle { $0.aspectRatio(1, contentMode: .fit) }
        .animation(.snappy, value: dx)
        .animation(.snappy, value: dy)
    }

    /// Closed ring of points (index, x, y).
    private func circle(_ r: Double) -> [(Int, Double, Double)] {
        (0 ... 72).map { i in
            let a = Double(i) / 72 * 2 * .pi
            return (i, r * cos(a), r * sin(a))
        }
    }
}

// MARK: - Bonus & Virtual Condition

struct VirtualConditionView: View {
    @State private var isHole = true
    @State private var mmcText = "10.00"
    @State private var lmcText = "10.10"
    @State private var toleranceText = "0.1"

    private var mmc: Double { LengthUnit.parse(mmcText) ?? 0 }
    private var lmc: Double { LengthUnit.parse(lmcText) ?? 0 }
    private var tolerance: Double { LengthUnit.parse(toleranceText) ?? 0 }

    /// Worst-case boundary the mating part must clear.
    private var virtualCondition: Double { isHole ? mmc - tolerance : mmc + tolerance }
    private var maxBonus: Double { abs(lmc - mmc) }
    private var resultantCondition: Double { isHole ? lmc + tolerance + maxBonus : lmc - tolerance - maxBonus }

    private struct Row: Identifiable {
        let size: Double
        let allowed: Double
        var id: Double { size }
    }

    private var table: [Row] {
        let steps = 5
        return (0 ... steps).map { i in
            let size = mmc + (lmc - mmc) * Double(i) / Double(steps)
            return Row(size: size, allowed: tolerance + abs(size - mmc))
        }
    }

    var body: some View {
        Form {
            Section {
                Picker("Feature", selection: $isHole) {
                    Text("Hole").tag(true)
                    Text("Pin / Shaft").tag(false)
                }
                .pickerStyle(.segmented)
                field(isHole ? "MMC (smallest hole)" : "MMC (largest pin)", $mmcText)
                field(isHole ? "LMC (largest hole)" : "LMC (smallest pin)", $lmcText)
                field("Geometric tolerance Ø at Ⓜ", $toleranceText)
            }

            Section("Results") {
                LabeledContent("Virtual condition", value: fmt(virtualCondition))
                LabeledContent("Resultant condition", value: fmt(resultantCondition))
                LabeledContent("Maximum bonus", value: fmt(maxBonus))
            }
            .monospacedDigit()

            Section {
                Chart(table) { row in
                    BarMark(x: .value("Size", fmt(row.size)), y: .value("Allowed", row.allowed))
                        .foregroundStyle(Color.accentColor.gradient)
                        .annotation(position: .top) {
                            Text(fmt(row.allowed)).font(.caption2).monospacedDigit()
                        }
                }
                .frame(height: 200)
                .chartYAxisLabel("Allowed Ø tolerance")
                .chartXAxisLabel("Actual size")
            } header: {
                Text("Tolerance vs Size")
            } footer: {
                Text("Virtual condition is the size a fixed gauge pin (for a hole) or ring (for a pin) would be. Every part that fits it will assemble.")
            }
        }
        .navigationTitle("Bonus & Virtual Condition")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func field(_ title: LocalizedStringResource, _ text: Binding<String>) -> some View {
        LabeledContent {
            TextField("0.000", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
        } label: {
            Text(title)
        }
    }

    private func fmt(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(3))) }
}

// MARK: - Modifiers

struct ModifiersView: View {
    var body: some View {
        List {
            Section("Modifiers") {
                ForEach(ModifierInfo.all) { info in
                    HStack(alignment: .top, spacing: 14) {
                        Text(info.symbol)
                            .font(.title2.weight(.semibold))
                            .frame(width: 48, height: 48)
                            .glassEffect(.regular.tint(Color.accentColor.opacity(0.18)), in: .rect(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(info.name).font(.headline)
                            Text(info.meaning).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section("Material Condition Rules") {
                Text("Rule #1 (envelope): a feature of size may not go beyond its MMC perfect-form boundary unless noted otherwise.")
                Text("Rule #2: tolerances apply RFS and datum references apply RMB by default; Ⓜ or Ⓛ must be shown to apply MMC/LMC (or MMB/LMB on a datum).")
            }
            .font(.subheadline)
        }
        .navigationTitle("Modifiers & Symbols")
        .navigationBarTitleDisplayMode(.inline)
    }
}
