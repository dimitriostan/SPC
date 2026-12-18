//
//  ImportReadingsView.swift
//  SPC
//

import Charts
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// A table read from CSV / TSV / plain text.
nonisolated struct ImportedTable: Sendable {
    struct Column: Identifiable, Sendable {
        let id: Int
        let name: String
        let values: [Double]
    }

    let numericColumns: [Column]
    /// One date per data row, when a date/time column was found.
    let dates: [Date]?
    let rowCount: Int

    /// Reads numbers from pasted or file text. Handles commas, semicolons, tabs or
    /// spaces as separators, an optional header row, and decimal commas.
    static func parse(_ text: String) -> ImportedTable {
        let lines = text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let first = lines.first else { return ImportedTable(numericColumns: [], dates: nil, rowCount: 0) }

        let separator: Character? =
            first.contains("\t") ? "\t" : first.contains(";") ? ";" : (first.contains(",") && !looksLikeDecimalComma(lines)) ? "," : nil

        let rows: [[String]] = lines.map { line in
            let cells = separator.map { line.split(separator: $0, omittingEmptySubsequences: false).map(String.init) }
                ?? line.split(whereSeparator: \.isWhitespace).map(String.init)
            return cells.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" ").union(.whitespaces)) }
        }

        // Header if the first row has text that isn't a number or a date.
        let hasHeader = rows[0].contains { !$0.isEmpty && number($0, separator: separator) == nil && date($0) == nil }
        let header = hasHeader ? rows[0] : []
        let data = hasHeader ? Array(rows.dropFirst()) : rows
        let width = data.map(\.count).max() ?? 0

        var columns: [Column] = []
        var dates: [Date]?
        for index in 0 ..< width {
            let cells = data.map { index < $0.count ? $0[index] : "" }
            let filled = cells.filter { !$0.isEmpty }
            guard !filled.isEmpty else { continue }

            let numbers = cells.map { number($0, separator: separator) }
            if Double(numbers.compactMap { $0 }.count) >= Double(filled.count) * 0.8 {
                let name = index < header.count && !header[index].isEmpty ? header[index] : String(localized: "Column \(index + 1)", comment: "Name for an unnamed column in an imported file")
                columns.append(Column(id: index, name: name, values: numbers.compactMap { $0 }))
                continue
            }
            if dates == nil {
                let parsed = cells.map(date)
                if parsed.allSatisfy({ $0 != nil }) { dates = parsed.compactMap { $0 } }
            }
        }
        return ImportedTable(numericColumns: columns, dates: dates, rowCount: data.count)
    }

    /// "12,005" on every line with no other separators → decimal commas, one column.
    private static func looksLikeDecimalComma(_ lines: [String]) -> Bool {
        lines.allSatisfy { line in
            line.filter { $0 == "," }.count == 1 && Double(line.replacing(",", with: ".")) != nil
        }
    }

    private static func number(_ cell: String, separator: Character?) -> Double? {
        guard !cell.isEmpty else { return nil }
        // With ; or tab separators (European Excel), a comma is a decimal point.
        let normalised = separator == "," ? cell : cell.replacing(",", with: ".")
        return LengthUnit.parse(normalised)
    }

    private static let dateFormats = [
        "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd",
        "dd/MM/yyyy HH:mm:ss", "dd/MM/yyyy HH:mm", "dd/MM/yyyy", "MM/dd/yyyy HH:mm", "MM/dd/yyyy",
        "dd.MM.yyyy HH:mm", "dd.MM.yyyy",
    ]

    private static func date(_ cell: String) -> Date? {
        guard cell.count >= 8, cell.contains(where: { "-/.:T".contains($0) }) else { return nil }
        if let iso = try? Date(cell, strategy: .iso8601) { return iso }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in dateFormats {
            formatter.dateFormat = format
            if let d = formatter.date(from: cell) { return d }
        }
        return nil
    }
}

/// Import readings into a feature from a file or the clipboard.
struct ImportReadingsView: View {
    let feature: Feature

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var table: ImportedTable?
    @State private var columnID: Int?
    @State private var replacesExisting = false
    @State private var isPickingFile = false
    @State private var errorMessage: String?
    @State private var sourceName = ""

    private var column: ImportedTable.Column? {
        table?.numericColumns.first { $0.id == columnID } ?? table?.numericColumns.first
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        isPickingFile = true
                    } label: {
                        Label("Choose CSV or Text File", systemImage: "doc.badge.plus")
                    }
                    PasteButton(payloadType: String.self) { strings in
                        load(strings.joined(separator: "\n"), from: String(localized: "Clipboard"))
                    }
                    .buttonBorderShape(.capsule)
                } header: {
                    Text("Source")
                } footer: {
                    Text("From Excel use File ▸ Save As ▸ CSV, or copy a column of cells and tap Paste. CMM exports in CSV or TXT work too.")
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }

                if let table, let column {
                    preview(table: table, column: column)
                }
            }
            .navigationTitle("Import Readings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark", role: .cancel) { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let column {
                    Button(action: importReadings) {
                        Text("Import ^[\(column.values.count) Reading](inflect: true)")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.extraLarge)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
                }
            }
            .fileImporter(isPresented: $isPickingFile, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText, .text]) { result in
                switch result {
                case .success(let url): read(url)
                case .failure(let error): errorMessage = error.localizedDescription
                }
            }
        }
    }

    @ViewBuilder
    private func preview(table: ImportedTable, column: ImportedTable.Column) -> some View {
        Section {
            if table.numericColumns.count > 1 {
                Picker("Column", selection: Binding(get: { columnID ?? column.id }, set: { columnID = $0 })) {
                    ForEach(table.numericColumns) { Text($0.name).tag($0.id) }
                }
            }
            Chart(Array(column.values.enumerated()), id: \.offset) { index, value in
                LineMark(x: .value("Reading", index + 1), y: .value("Size", value))
                    .foregroundStyle(Color.accentColor)
                RuleMark(y: .value("USL", feature.usl)).foregroundStyle(.red.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                RuleMark(y: .value("LSL", feature.lsl)).foregroundStyle(.red.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(height: 140)

            let outside = column.values.filter { $0 < feature.lsl - 1e-9 || $0 > feature.usl + 1e-9 }.count
            LabeledContent("Readings", value: "\(column.values.count)")
            LabeledContent("Out of tolerance", value: "\(outside)")
            if let min = column.values.min(), let max = column.values.max() {
                LabeledContent("Range", value: "\(feature.unit.format(min)) – \(feature.unit.format(max))")
            }
            LabeledContent("Times", value: table.dates == nil
                           ? String(localized: "Spaced 1 min apart, in file order", comment: "How reading times are set when the file has no dates")
                           : String(localized: "From the file", comment: "Reading times are taken from the imported file"))
            if outside > column.values.count / 2 {
                Label("Most values are outside \(feature.toleranceText) — check the column and units.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.footnote)
            }
            Toggle("Replace existing \(feature.readings.count) readings", isOn: $replacesExisting)
                .disabled(feature.readings.isEmpty)
        } header: {
            Text("Preview — \(sourceName)")
        }
        .monospacedDigit()
    }

    private func read(_ url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            errorMessage = String(localized: "Couldn’t read that file.")
            return
        }
        load(text, from: url.lastPathComponent)
    }

    private func load(_ text: String, from source: String) {
        let parsed = ImportedTable.parse(text)
        withAnimation {
            sourceName = source
            if parsed.numericColumns.isEmpty {
                table = nil
                errorMessage = String(localized: "No numbers found in \(source).", comment: "The variable is a file name or ‘Clipboard’")
            } else {
                table = parsed
                // Prefer columns that vary (skips a constant "Nominal" column in CMM
                // exports), then the one whose average is closest to nominal.
                let varying = parsed.numericColumns.filter { Set($0.values).count > 1 }
                columnID = (varying.isEmpty ? parsed.numericColumns : varying).min {
                    abs(SPCAnalysis.mean($0.values) - feature.nominal) < abs(SPCAnalysis.mean($1.values) - feature.nominal)
                }?.id
                errorMessage = nil
            }
        }
    }

    private func importReadings() {
        guard let table, let column else { return }
        if replacesExisting {
            for reading in feature.readings { modelContext.delete(reading) }
            feature.readings.removeAll()
        }
        // Use file dates only when they line up one-to-one with the values.
        let dates = table.dates.flatMap { $0.count == column.values.count ? $0 : nil }
        let start = Date.now.addingTimeInterval(-60 * Double(column.values.count))
        for (index, value) in column.values.enumerated() {
            let reading = Reading(value: value, timestamp: dates?[index] ?? start.addingTimeInterval(60 * Double(index)))
            modelContext.insert(reading)
            feature.readings.append(reading)
        }
        dismiss()
    }
}
