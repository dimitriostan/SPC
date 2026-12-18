//
//  FrameScanView.swift
//  SPC
//
//  Take or choose a photo of a feature control frame and get it explained:
//  what each row controls, the datum reference frame, bonus, and how to inspect it.
//

import PhotosUI
import SwiftUI

struct FrameScanView: View {
    private enum Phase: Equatable {
        case idle
        case reading(String)
        case done(RecognitionSource?)
        case failed(String)
    }

    @State private var photo: UIImage?
    @State private var pickerItem: PhotosPickerItem?
    @State private var showsCamera = false
    @State private var showsEditor = false
    @State private var phase: Phase = .idle
    @State private var callout: Callout?
    /// Symbol compartments found in the photo, shown so the user can see what was matched.
    @State private var symbolCells: [SymbolCell] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let photo {
                    Image(uiImage: photo)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 180)
                        .frame(maxWidth: .infinity)
                        .clipShape(.rect(cornerRadius: 16))
                }

                switch phase {
                case .idle where callout == nil:
                    intro
                case .reading(let status):
                    HStack(spacing: 12) {
                        ProgressView()
                        Text(status).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                case .failed(let message):
                    Card(title: "Couldn’t Read the Frame", systemImage: "exclamationmark.triangle") {
                        Text(message).font(.subheadline)
                        captureButtons
                        Button("Enter It Manually", systemImage: "square.and.pencil") { startManual() }
                    }
                default:
                    EmptyView()
                }

                if let callout, !isReading {
                    result(callout)
                }
            }
            .padding()
            .animation(.smooth, value: phase)
        }
        .navigationTitle("Explain a Frame")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if callout != nil || photo != nil {
                ToolbarItem(placement: .primaryAction) {
                    Menu("New", systemImage: "camera.viewfinder") {
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button("Take Photo", systemImage: "camera") { showsCamera = true }
                        }
                        Button("Choose Photo", systemImage: "photo") { showsPhotoPicker = true }
                        Button("Enter Manually", systemImage: "square.and.pencil") { startManual() }
                        examplesMenu
                    }
                }
            }
        }
        .photosPicker(isPresented: $showsPhotoPicker, selection: $pickerItem, matching: .images)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { await loadPicked(item) }
        }
        .fullScreenCover(isPresented: $showsCamera) {
            CameraPicker { image in
                showsCamera = false
                if let image { Task { await read(image) } }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showsEditor) {
            if callout != nil {
                CalloutEditorView(callout: Binding { callout ?? Callout(segments: []) } set: { callout = $0 })
            }
        }
    }

    @State private var showsPhotoPicker = false

    private var isReading: Bool {
        if case .reading = phase { return true }
        return false
    }

    // MARK: Intro

    private var intro: some View {
        VStack(alignment: .leading, spacing: 16) {
            Card(title: "Photo a Feature Control Frame", systemImage: "camera.viewfinder") {
                Text("Fill the photo with the frame, including any count (4X) and size above it. Stacked and composite frames work too.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Label(CalloutRecognizer.canReadImages
                      ? "Reads symbols with on-device Apple Intelligence — nothing leaves your phone."
                      : "On-device symbol reading needs Apple Intelligence on iOS 27. Text will be read and you pick the symbols.",
                      systemImage: CalloutRecognizer.canReadImages ? "apple.intelligence" : "text.viewfinder")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                captureButtons
            }

            Card(title: "Or", systemImage: "ellipsis") {
                Button("Enter a Frame Manually", systemImage: "square.and.pencil") { startManual() }
                Menu { examplesMenu } label: {
                    Label("Try an Example", systemImage: "lightbulb")
                }
            }
        }
    }

    private var captureButtons: some View {
        HStack(spacing: 12) {
            Button {
                showsCamera = true
            } label: {
                Label("Take Photo", systemImage: "camera").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))

            Button {
                showsPhotoPicker = true
            } label: {
                Label("Choose", systemImage: "photo").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
        }
        .controlSize(.large)
    }

    @ViewBuilder
    private var examplesMenu: some View {
        Section("Examples") {
            ForEach(Callout.examples, id: \.name) { example in
                Button(example.name) {
                    photo = nil
                    symbolCells = []
                    callout = example.callout
                    phase = .done(nil)
                }
            }
        }
    }

    // MARK: Result

    private func result(_ callout: Callout) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Card {
                HStack {
                    Text(photo == nil ? "Frame" : "Read from Photo").font(.headline)
                    Spacer()
                    Button("Edit", systemImage: "square.and.pencil") { showsEditor = true }
                        .buttonStyle(.glass)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    CalloutView(callout: callout, rowHeight: 40).padding(4)
                }
                if case .done(let source?) = phase {
                    if !symbolCells.isEmpty {
                        symbolStrip
                    }
                    Label(source.label, systemImage: source.systemImage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Check it matches the drawing — tap Edit to fix anything.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(callout.readingNotes, id: \.self) { note in
                    Label(note, systemImage: "questionmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                }
            }

            let issues = callout.issues
            if !issues.isEmpty {
                Card(title: "Check", systemImage: "exclamationmark.triangle.fill") {
                    ForEach(issues, id: \.self) { issue in
                        Text(issue).font(.subheadline)
                    }
                }
                .foregroundStyle(.orange)
            }

            ForEach(callout.explanation) { section in
                Card(verbatimTitle: section.title, systemImage: section.systemImage) {
                    // Stacked frames get one wide animation of every zone together, above the text.
                    if let visual = section.visual, visual.isWide {
                        ExplanationAnimation(visual: visual)
                    }
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(Array(section.lines.enumerated()), id: \.offset) { _, line in
                                Text(line.trimmingCharacters(in: .whitespaces))
                                    .font(.subheadline)
                                    .foregroundStyle(line.hasPrefix("    ") ? .secondary : .primary)
                                    .padding(.leading, line.hasPrefix("    ") ? 16 : 0)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if let visual = section.visual, !visual.isWide {
                            ExplanationAnimation(visual: visual)
                        }
                    }
                }
            }

            Text("Explanations follow ASME Y14.5-2018.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
        }
    }

    /// The cropped symbol boxes next to what they were matched as.
    private var symbolStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(Array(symbolCells.enumerated()), id: \.offset) { _, cell in
                    HStack(spacing: 8) {
                        if let crop = cell.crop {
                            Image(decorative: crop, scale: 1)
                                .resizable()
                                .interpolation(.medium)
                                .scaledToFit()
                                .frame(width: 44, height: 44)
                                .clipShape(.rect(cornerRadius: 6))
                        }
                        Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.tertiary)
                        if let characteristic = cell.characteristic {
                            GDTSymbolShape(characteristic: characteristic)
                                .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                                .frame(width: 28, height: 28)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(characteristic.name).font(.caption.weight(.semibold))
                                Text(cell.isComposite ? "Composite box" : "Symbol box")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        } else {
                            Text("Not recognised").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(8)
                    .background(.background.tertiary, in: .rect(cornerRadius: 12))
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: Actions

    private func startManual() {
        photo = nil
        symbolCells = []
        callout = Callout(segments: [CalloutSegment(characteristic: .position, tolerance: 0.1, hasDiameter: true,
                                                    datums: [.init(label: "A"), .init(label: "B"), .init(label: "C")])])
        phase = .done(nil)
        showsEditor = true
    }

    private func loadPicked(_ item: PhotosPickerItem) async {
        defer { pickerItem = nil }
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            phase = .failed(String(localized: "That photo couldn’t be loaded."))
            return
        }
        await read(image)
    }

    private func read(_ image: UIImage) async {
        photo = image
        callout = nil
        symbolCells = []
        phase = .reading(String(localized: "Reading text…", comment: "Progress message while reading a photo"))
        guard let cgImage = CalloutRecognizer.prepare(image) else {
            phase = .failed(String(localized: "That photo couldn’t be processed."))
            return
        }

        let diagnostics = FrameScanDiagnostics()
        diagnostics.log("photo \(Int(image.size.width))x\(Int(image.size.height)) orientation \(image.imageOrientation.rawValue), prepared \(cgImage.width)x\(cgImage.height), model can read images: \(CalloutRecognizer.canReadImages)")

        let ocr: OCRResult?
        do {
            ocr = try await CalloutRecognizer.readText(cgImage)
        } catch {
            ocr = nil
            diagnostics.log("OCR failed: \(error)")
        }
        let rows = ocr?.rowText ?? []
        let image = ocr?.image ?? cgImage
        diagnostics.save(image, as: "image.png")
        diagnostics.log("skew \(String(format: "%.2f", (ocr?.skewAngle ?? 0) * 180 / .pi))°, \(rows.count) OCR rows")
        for box in ocr?.rowBoxes ?? [] {
            diagnostics.log("  ocr \(box.index) \(box.rect.integral): \(rows[box.index])")
        }

        // Find the frame's boxes and match the symbols by shape.
        phase = .reading(String(localized: "Finding the frame and its symbols…", comment: "Progress message while reading a photo"))
        let analysis = await FrameGeometry.analyze(image, rows: ocr?.rowBoxes ?? [], templates: SymbolClassifier.templates)
        symbolCells = analysis.cells
        analysis.log.forEach { diagnostics.log("  geometry " + $0) }
        diagnostics.log("frame rows \(analysis.frameRows), cells \(analysis.cells.count)")
        for (index, cell) in analysis.cells.enumerated() { diagnostics.save(cell.crop, as: "cell\(index).png") }

        if #available(iOS 27.0, *), CalloutRecognizer.canReadImages {
            phase = .reading(String(localized: "Reading the frame with Apple Intelligence…", comment: "Progress message while reading a photo"))
            do {
                var reading = try await CalloutRecognizer.interpret(image, ocrRows: rows)
                diagnostics.log("model: composite \(reading.isComposite), rows " + reading.segments.map { "\($0.characteristic.name) \($0.tolerance) \($0.datums.map(\.label))" }.joined(separator: " | "))
                // Trust the boxes found in the photo over the model's row count.
                let rowsAgree = analysis.frameRows.isEmpty || analysis.frameRows.count == reading.segments.count
                if !reading.segments.isEmpty, rowsAgree {
                    CalloutRecognizer.apply(analysis, to: &reading)
                    diagnostics.log("result (model + shapes): " + reading.segments.map(\.characteristic.name).joined(separator: ", "))
                    callout = reading
                    phase = .done(.onDeviceModel)
                    return
                }
                diagnostics.log("model rows disagree with frame rows — using text reader")
            } catch {
                diagnostics.log("model failed: \(error)")
            }
        }

        if let parsed = CalloutRecognizer.parse(rows: rows, frame: analysis) {
            diagnostics.log("result (text\(analysis.cells.isEmpty ? "" : " + shapes")): " + parsed.segments.map { "\($0.characteristic.name) \($0.tolerance)" }.joined(separator: ", "))
            callout = parsed
            phase = .done(analysis.cells.isEmpty ? .textOnly : .shapeMatched)
        } else {
            diagnostics.log("no frame parsed")
            phase = .failed(String(localized: "No feature control frame was found. Get closer so the frame fills the photo, keep it square-on and in focus."))
        }
    }
}

// MARK: - Camera

/// UIKit camera wrapped for SwiftUI. Calls back with nil when cancelled.
struct CameraPicker: UIViewControllerRepresentable {
    let onFinish: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onFinish: (UIImage?) -> Void

        init(onFinish: @escaping (UIImage?) -> Void) { self.onFinish = onFinish }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onFinish(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onFinish(nil)
        }
    }
}

#Preview {
    NavigationStack { FrameScanView() }
}
