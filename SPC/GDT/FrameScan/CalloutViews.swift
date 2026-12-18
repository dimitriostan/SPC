//
//  CalloutViews.swift
//  SPC
//
//  Draws a full callout (count, size, stacked or composite frame) and edits it.
//

import SwiftUI

// MARK: - Drawing

/// A callout drawn like on a drawing. Composite frames share one tall symbol cell.
struct CalloutView: View {
    let callout: Callout
    var rowHeight: CGFloat = 40

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if callout.featureCount > 1 || !callout.sizeText.isEmpty {
                Text([callout.featureCount > 1 ? "\(callout.featureCount)X" : nil, callout.sizeText.isEmpty ? nil : callout.sizeText]
                    .compactMap { $0 }.joined(separator: " "))
                    .font(.system(size: rowHeight * 0.45, weight: .medium, design: .rounded))
                    .monospacedDigit()
            }
            frame
        }
        .font(.system(size: rowHeight * 0.5, weight: .medium, design: .rounded))
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(callout.explanation.first?.lines.first ?? String(localized: "Feature control frame"))
    }

    @ViewBuilder
    private var frame: some View {
        if callout.isComposite, let first = callout.segments.first {
            HStack(spacing: 0) {
                symbolCell(first.characteristic)
                    .frame(width: rowHeight, height: rowHeight * CGFloat(callout.segments.count))
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(callout.segments) { row(for: $0, showsSymbol: false) }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(callout.segments) { row(for: $0, showsSymbol: true) }
            }
        }
    }

    private func row(for segment: CalloutSegment, showsSymbol: Bool) -> some View {
        HStack(spacing: 0) {
            if showsSymbol {
                symbolCell(segment.characteristic).frame(width: rowHeight, height: rowHeight)
            }
            cell { toleranceContent(segment) }
            ForEach(segment.datums) { datum in
                cell {
                    HStack(spacing: rowHeight * 0.06) {
                        Text(datum.label)
                        if datum.modifier != .rfs { CircledLetter(letter: datum.modifier.rawValue, size: rowHeight * 0.5) }
                        if datum.translation { Text("▷").font(.system(size: rowHeight * 0.4)) }
                    }
                }
            }
        }
        .frame(height: rowHeight)
    }

    private func toleranceContent(_ segment: CalloutSegment) -> some View {
        let small = rowHeight * 0.5
        return HStack(spacing: rowHeight * 0.08) {
            if segment.isSpherical { Text("SØ") } else if segment.hasDiameter { Text("Ø") }
            Text(segment.toleranceText).monospacedDigit()
            if let unequal = segment.unequalValue {
                CircledLetter(letter: "U", size: small)
                Text(unequal.formatted()).monospacedDigit()
            }
            if segment.material != .rfs { CircledLetter(letter: segment.material.rawValue, size: small) }
            if segment.freeState { CircledLetter(letter: "F", size: small) }
            if segment.tangentPlane { CircledLetter(letter: "T", size: small) }
            if let height = segment.projectedHeight {
                CircledLetter(letter: "P", size: small)
                Text(height.formatted()).monospacedDigit()
            }
            if segment.statistical { Text("ST").font(.system(size: rowHeight * 0.35, weight: .bold)) }
            if segment.dynamicProfile { Text("△").font(.system(size: rowHeight * 0.4)) }
        }
    }

    private func symbolCell(_ characteristic: GDTCharacteristic) -> some View {
        GDTSymbolShape(characteristic: characteristic)
            .stroke(style: StrokeStyle(lineWidth: rowHeight / 18, lineCap: .round, lineJoin: .round))
            .padding(rowHeight * 0.2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .aspectRatio(contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(Rectangle().stroke(lineWidth: max(1, rowHeight / 26)))
    }

    private func cell<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.horizontal, rowHeight * 0.25)
            .frame(minWidth: rowHeight, maxHeight: .infinity)
            .overlay(Rectangle().stroke(lineWidth: max(1, rowHeight / 26)))
    }
}

// MARK: - Editing

/// Correct anything the photo reader got wrong, or enter a frame by hand.
struct CalloutEditorView: View {
    @Binding var callout: Callout
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        CalloutView(callout: callout, rowHeight: 34).padding(4)
                    }
                }

                Section {
                    Stepper(value: $callout.featureCount, in: 1 ... 99) {
                        if callout.featureCount == 1 {
                            Text("Count: none", comment: "Stepper label when the frame applies to a single feature (no 4X count)")
                        } else {
                            Text("Count: \(callout.featureCount)X", comment: "Stepper label, e.g. ‘Count: 4X’ for four features")
                        }
                    }
                    LabeledContent("Size") {
                        TextField("e.g. Ø6.2-6.4", text: $callout.sizeText)
                            .multilineTextAlignment(.trailing)
                            .autocorrectionDisabled()
                    }
                    Picker("Feature", selection: $callout.isInternal) {
                        Text("Hole / slot").tag(true)
                        Text("Pin / boss").tag(false)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Above the Frame")
                } footer: {
                    Text("Size limits are used for MMC, LMC, bonus and virtual condition.")
                }

                if callout.segments.count > 1 {
                    Section {
                        Picker("Frame type", selection: $callout.isComposite) {
                            Text("Composite").tag(true)
                            Text("Separate frames").tag(false)
                        }
                        .pickerStyle(.segmented)
                    } footer: {
                        Text("Composite: one symbol cell spans every row. Separate: each row has its own symbol.")
                    }
                }

                ForEach($callout.segments) { $segment in
                    let index = callout.segments.firstIndex { $0.id == segment.id } ?? 0
                    SegmentEditor(segment: $segment,
                                  title: callout.segmentName(index),
                                  symbolLocked: callout.isComposite && index > 0,
                                  canDelete: callout.segments.count > 1) {
                        withAnimation { callout.segments.removeAll { $0.id == segment.id } }
                    }
                }

                if callout.segments.count < 4 {
                    Section {
                        Button("Add Row Below", systemImage: "plus.rectangle") {
                            let last = callout.segments.last
                            withAnimation {
                                callout.segments.append(CalloutSegment(characteristic: last?.characteristic ?? .position,
                                                                       tolerance: (last?.tolerance ?? 0.2) / 2,
                                                                       hasDiameter: last?.hasDiameter ?? false,
                                                                       material: last?.material ?? .rfs,
                                                                       datums: Array(last?.datums.prefix(1) ?? [])))
                            }
                        }
                    }
                }
            }
            .navigationTitle("Edit Frame")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
            .onChange(of: callout.segments.first?.characteristic) { _, new in
                // Composite rows share the symbol of the top row.
                guard callout.isComposite, let new else { return }
                for index in callout.segments.indices { callout.segments[index].characteristic = new }
            }
        }
    }
}

private struct SegmentEditor: View {
    @Binding var segment: CalloutSegment
    let title: String
    let symbolLocked: Bool
    let canDelete: Bool
    let onDelete: () -> Void

    private let letters = (65 ... 90).compactMap { UnicodeScalar($0).map { String(Character($0)) } }

    var body: some View {
        Section {
            Picker("Symbol", selection: $segment.characteristic) {
                ForEach(GDTCharacteristic.allCases) { Text($0.name).tag($0) }
            }
            .disabled(symbolLocked)

            LabeledContent("Tolerance") {
                TextField("0.1", value: $segment.tolerance, format: .number)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
            }
            Picker("Zone", selection: zoneBinding) {
                Text("Width").tag(0)
                Text("Ø").tag(1)
                Text("SØ").tag(2)
            }
            .pickerStyle(.segmented)
            Picker("Material condition", selection: $segment.material) {
                ForEach(MaterialModifier.allCases) { Text($0.shortName).tag($0) }
            }

            DisclosureGroup("More modifiers") {
                Toggle("Ⓕ Free state", isOn: $segment.freeState)
                Toggle("Ⓣ Tangent plane", isOn: $segment.tangentPlane)
                Toggle("ST Statistical", isOn: $segment.statistical)
                Toggle("△ Dynamic profile", isOn: $segment.dynamicProfile)
                LabeledContent("Ⓟ Projected height") {
                    TextField("none", value: $segment.projectedHeight, format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
                LabeledContent("Ⓤ Unequal value") {
                    TextField("none", value: $segment.unequalValue, format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
            }

            ForEach($segment.datums) { $datum in
                DatumEditor(datum: $datum, letters: letters)
            }
            .onDelete { segment.datums.remove(atOffsets: $0) }

            if segment.datums.count < 3 {
                Button("Add Datum", systemImage: "plus") {
                    let next = letters.first { l in !segment.datums.contains { $0.label == l } } ?? "D"
                    withAnimation { segment.datums.append(CalloutDatum(label: next)) }
                }
            }

            if canDelete {
                Button("Delete Row", systemImage: "trash", role: .destructive, action: onDelete)
            }
        } header: {
            Text(title)
        }
    }

    private var zoneBinding: Binding<Int> {
        Binding {
            segment.isSpherical ? 2 : segment.hasDiameter ? 1 : 0
        } set: {
            segment.hasDiameter = $0 == 1
            segment.isSpherical = $0 == 2
        }
    }
}

private struct DatumEditor: View {
    @Binding var datum: CalloutDatum
    let letters: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("A", text: $datum.label)
                    .font(.headline)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .frame(width: 60)
                Spacer()
                Picker("Boundary", selection: $datum.modifier) {
                    ForEach(MaterialModifier.allCases) { Text($0.datumShortName).tag($0) }
                }
                .pickerStyle(.menu)
                Toggle("▷", isOn: $datum.translation)
                    .toggleStyle(.button)
                    .accessibilityLabel("Translation modifier")
            }
            Picker("Datum feature", selection: $datum.kind) {
                ForEach(DatumFeatureKind.allCases) { Text($0.name).tag($0) }
            }
            .font(.subheadline)
        }
        .padding(.vertical, 2)
    }
}

#Preview("Composite") {
    CalloutView(callout: Callout.examples[0].callout)
        .padding()
}

#Preview("Separate") {
    CalloutView(callout: Callout.examples[2].callout)
        .padding()
}
