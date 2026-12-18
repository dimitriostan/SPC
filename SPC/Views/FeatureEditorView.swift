//
//  FeatureEditorView.swift
//  SPC
//

import SwiftData
import SwiftUI

/// Add a new feature, or edit an existing one when `feature` is set.
struct FeatureEditorView: View {
    let feature: Feature?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var partNumber = ""
    @State private var unit = LengthUnit.millimetres
    @State private var nominalText = ""
    @State private var upperText = ""
    @State private var lowerText = ""
    @State private var subgroupSize = 1

    private var nominal: Double? { LengthUnit.parse(nominalText) }
    private var upper: Double? { LengthUnit.parse(upperText) }
    private var lower: Double? { LengthUnit.parse(lowerText) }

    private var toleranceProblem: String? {
        guard let upper, let lower else { return nil }
        return upper > lower ? nil : String(localized: "The upper tolerance must be above the lower tolerance.")
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && nominal != nil && upper != nil && lower != nil && toleranceProblem == nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Feature") {
                    TextField("Name, e.g. Bore Ø12 H7", text: $name)
                        .textInputAutocapitalization(.words)
                    TextField("Part number (optional)", text: $partNumber)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                }

                Section {
                    Picker("Units", selection: $unit) {
                        ForEach(LengthUnit.allCases) { unit in
                            Text(unit.name).tag(unit)
                        }
                    }
                    .pickerStyle(.segmented)

                    numberRow("Nominal", text: $nominalText, placeholder: unit == .millimetres ? "12.000" : "0.5000")
                    numberRow("Upper tolerance", text: $upperText, placeholder: "+0.018")
                    numberRow("Lower tolerance", text: $lowerText, placeholder: "-0.000")
                } header: {
                    Text("Drawing Size")
                } footer: {
                    if let toleranceProblem {
                        Text(toleranceProblem).foregroundStyle(.red)
                    } else if let nominal, let upper, let lower {
                        Text("Accept \(unit.format(nominal + lower)) to \(unit.format(nominal + upper)) \(unit.symbol)")
                            .monospacedDigit()
                    } else {
                        Text("Type tolerances with their sign, e.g. +0.02 and -0.02.")
                    }
                }

                Section {
                    Stepper(value: $subgroupSize, in: 1 ... SPCConstants.maxSubgroup) {
                        LabeledContent("Parts per sample", value: "\(subgroupSize)")
                    }
                } header: {
                    Text("Sampling")
                } footer: {
                    Text(subgroupSize == 1
                         ? "Each part is charted on its own (individuals chart). Best when you check every part or parts are slow to make."
                         : "Readings are grouped \(subgroupSize) at a time and their average is charted (X̄-R chart). Measure \(subgroupSize) parts in a row every check.")
                }
            }
            .navigationTitle(feature == nil ? "New Feature" : "Edit Feature")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark", action: save)
                        .disabled(!canSave)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func numberRow(_ title: LocalizedStringResource, text: Binding<String>, placeholder: String) -> some View {
        LabeledContent {
            TextField(placeholder, text: text)
                // Needs a minus key, which the decimal pad doesn't have.
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
        } label: {
            Text(title)
        }
    }

    private func load() {
        guard let feature, name.isEmpty else { return }
        name = feature.name
        partNumber = feature.partNumber
        unit = feature.unit
        nominalText = feature.unit.format(feature.nominal)
        upperText = feature.unit.format(feature.upperTolerance, signed: true)
        lowerText = feature.unit.format(feature.lowerTolerance, signed: true)
        subgroupSize = feature.subgroupSize
    }

    private func save() {
        guard let nominal, let upper, let lower else { return }
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        let trimmedPart = partNumber.trimmingCharacters(in: .whitespaces)

        if let feature {
            feature.name = trimmedName
            feature.partNumber = trimmedPart
            feature.unit = unit
            feature.nominal = nominal
            feature.upperTolerance = upper
            feature.lowerTolerance = lower
            feature.subgroupSize = subgroupSize
        } else {
            modelContext.insert(Feature(
                name: trimmedName,
                partNumber: trimmedPart,
                nominal: nominal,
                upperTolerance: upper,
                lowerTolerance: lower,
                unit: unit,
                subgroupSize: subgroupSize
            ))
        }
        dismiss()
    }
}

#Preview {
    FeatureEditorView(feature: nil)
        .modelContainer(for: [Feature.self, Reading.self], inMemory: true)
}
