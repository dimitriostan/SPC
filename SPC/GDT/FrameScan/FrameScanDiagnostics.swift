//
//  FrameScanDiagnostics.swift
//  SPC
//
//  Keeps a record of the last few frame scans (photo, OCR text, geometry and symbol scores) in
//  Documents/FrameScanDiagnostics so reading problems on real photos can be investigated.
//

import CoreGraphics
import Foundation
import ImageIO
import OSLog
import UniformTypeIdentifiers

nonisolated final class FrameScanDiagnostics: @unchecked Sendable {
    static let logger = Logger(subsystem: "SPC", category: "FrameScan")

    private let folder: URL?
    private var lines: [String] = []
    private let lock = NSLock()

    init() {
        let stamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacing(":", with: "-")
        let root = URL.documentsDirectory.appending(path: "FrameScanDiagnostics", directoryHint: .isDirectory)
        let folder = root.appending(path: stamp, directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            self.folder = folder
            Self.prune(root, keeping: 10)
        } catch {
            self.folder = nil
        }
    }

    func log(_ message: String) {
        Self.logger.notice("\(message, privacy: .public)")
        lock.withLock { lines.append(message) }
        flush()
    }

    func save(_ image: CGImage?, as name: String) {
        guard let image, let folder,
              let destination = CGImageDestinationCreateWithURL(folder.appending(path: name) as CFURL,
                                                                UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
    }

    private func flush() {
        guard let folder else { return }
        let text = lock.withLock { lines.joined(separator: "\n") }
        try? text.write(to: folder.appending(path: "log.txt"), atomically: true, encoding: .utf8)
    }

    private static func prune(_ root: URL, keeping count: Int) {
        guard let items = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return }
        for old in items.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }).dropFirst(count) {
            try? FileManager.default.removeItem(at: old)
        }
    }
}
