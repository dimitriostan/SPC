//
//  MeasureSheet.swift
//  SPC
//

import SwiftData
import SwiftUI

/// Fast entry at the machine: type the size, tap Save, the keyboard stays up for the next part.
struct MeasureSheet: View {
    let feature: Feature

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var lastSaved: SavedResult?
    @State private var saveCount = 0
    @FocusState private var isFieldFocused: Bool

    private struct SavedResult: Equatable {
        let value: Double
        let inTolerance: Bool
        let status: ProcessStatus
    }

    private var value: Double? { LengthUnit.parse(text) }
    private var unit: LengthUnit { feature.unit }

    private func isInTolerance(_ value: Double) -> Bool {
        value >= feature.lsl - 1e-9 && value <= feature.usl + 1e-9
    }

    /// 1-based position of the next part within its subgroup.
    private var partInSample: Int {
        feature.readings.count % feature.subgroupSize + 1
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Text(feature.toleranceText)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)

                    ToleranceGauge(
                        lsl: feature.lsl,
                        usl: feature.usl,
                        nominal: feature.nominal,
                        current: value,
                        recent: feature.orderedReadings.suffix(5).map(\.value)
                    )
                    .frame(height: 56)

                    entryField

                    deviationLine

                    if feature.subgroupSize > 1 {
                        subgroupProgress
                    }

                    if let lastSaved {
                        savedBanner(lastSaved)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .padding()
            }
            .scrollDismissesKeyboard(.never)
            .navigationTitle(feature.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: save) {
                    Label("Save Reading", systemImage: "plus.circle.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)
                .disabled(value == nil)
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
            .sensoryFeedback(trigger: saveCount) { _, _ in
                guard let lastSaved else { return nil }
                if !lastSaved.inTolerance { return .error }
                if case .inControl = lastSaved.status { return .success }
                return .warning
            }
            .onAppear { isFieldFocused = true }
        }
        .presentationDetents([.large])
    }

    private var entryField: some View {
        TextField(unit.format(feature.nominal), text: $text)
            .font(.system(size: 54, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .multilineTextAlignment(.center)
            // Decimal pad has no minus key; use the full keypad if sizes can be negative.
            .keyboardType(feature.lsl < 0 ? .numbersAndPunctuation : .decimalPad)
            .focused($isFieldFocused)
            .onSubmit(save)
            .padding(.vertical, 8)
            .background(.background.secondary, in: .rect(cornerRadius: 20))
            .overlay {
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(fieldColor.opacity(0.6), lineWidth: 2)
            }
            .accessibilityLabel("Measured size in \(unit.name)")
    }

    private var fieldColor: Color {
        guard let value else { return .clear }
        return isInTolerance(value) ? .green : .red
    }

    @ViewBuilder
    private var deviationLine: some View {
        if let value {
            let inTolerance = isInTolerance(value)
            Label {
                let deviation = unit.format(value - feature.nominal, signed: true)
                if inTolerance {
                    Text("\(deviation) from nominal · In tolerance", comment: "The variable is the signed deviation from nominal, e.g. ‘+0.004’")
                } else {
                    Text("\(deviation) from nominal · OUT OF TOLERANCE", comment: "The variable is the signed deviation from nominal, e.g. ‘+0.004’. Upper case for emphasis")
                }
            } icon: {
                Image(systemName: inTolerance ? "checkmark.circle.fill" : "xmark.octagon.fill")
            }
            .font(.headline.monospacedDigit())
            .foregroundStyle(inTolerance ? .green : .red)
            .contentTransition(.numericText())
            .animation(.snappy, value: value)
        } else {
            Text("Type the measured size")
                .font(.headline)
                .foregroundStyle(.secondary)
        }
    }

    private var subgroupProgress: some View {
        VStack(spacing: 8) {
            Text("Part \(partInSample) of \(feature.subgroupSize) in this sample")
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 6) {
                ForEach(1 ... feature.subgroupSize, id: \.self) { index in
                    Capsule()
                        .fill(index < partInSample ? Color.accentColor : Color.secondary.opacity(0.25))
                        .frame(height: 6)
                }
            }
        }
        .animation(.snappy, value: partInSample)
    }

    private func savedBanner(_ result: SavedResult) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: result.inTolerance ? result.status.systemImage : "xmark.octagon.fill")
                .font(.title2)
                .foregroundStyle(result.inTolerance ? result.status.color : .red)
            VStack(alignment: .leading, spacing: 2) {
                Text("Saved \(unit.format(result.value)) \(unit.symbol) · \(result.status.title)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                Text(result.status.message(unit: unit))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding()
        .glassEffect(.regular.tint(result.status.color.opacity(0.15)), in: .rect(cornerRadius: 20))
    }

    private func save() {
        guard let value else { return }
        let reading = Reading(value: value)
        modelContext.insert(reading)
        feature.readings.append(reading)

        let status = feature.analysis.status
        withAnimation(.snappy) {
            lastSaved = SavedResult(value: value, inTolerance: isInTolerance(value), status: status)
            text = ""
        }
        saveCount += 1
        isFieldFocused = true
    }
}

/// Horizontal tolerance band with a marker for the size being typed.
private struct ToleranceGauge: View {
    let lsl: Double
    let usl: Double
    let nominal: Double
    let current: Double?
    let recent: [Double]

    var body: some View {
        GeometryReader { proxy in
            let x = Scale(lsl: lsl, usl: usl, width: proxy.size.width).position

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.red.opacity(0.18))
                    .frame(height: 14)
                Rectangle()
                    .fill(.green.opacity(0.45))
                    .frame(width: x(usl) - x(lsl), height: 14)
                    .offset(x: x(lsl))
                Rectangle()
                    .fill(.primary.opacity(0.5))
                    .frame(width: 1.5, height: 22)
                    .offset(x: x(nominal) - 0.75)

                ForEach(Array(recent.enumerated()), id: \.offset) { _, value in
                    Circle()
                        .fill(.secondary.opacity(0.7))
                        .frame(width: 7, height: 7)
                        .offset(x: x(value) - 3.5, y: 14)
                }

                if let current {
                    let inTolerance = current >= lsl - 1e-9 && current <= usl + 1e-9
                    Image(systemName: "arrowtriangle.down.fill")
                        .font(.title3)
                        .foregroundStyle(inTolerance ? .green : .red)
                        .offset(x: x(current) - 9, y: -20)
                        .animation(.snappy, value: current)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }

    /// Maps sizes to horizontal positions, with 35 % of the tolerance shown either side.
    private struct Scale {
        let lsl: Double
        let usl: Double
        let width: CGFloat

        /// Horizontal position for a size, pinned to the ends when far out.
        func position(_ value: Double) -> CGFloat {
            let margin = (usl - lsl) * 0.35
            let low = lsl - margin, high = usl + margin
            return CGFloat((min(max(value, low), high) - low) / (high - low)) * width
        }
    }
}
