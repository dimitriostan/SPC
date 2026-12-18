//
//  HubView.swift
//  SPC
//

import SwiftData
import SwiftUI

enum Module: Hashable {
    case spc, gdt
}

/// Main screen: choose SPC or GD&T. Everything below is pushed on this stack,
/// so Back always returns here.
struct HubView: View {
    let onShowIntro: () -> Void

    @Query private var features: [Feature]
    @State private var path = NavigationPath()
    @State private var language = AppLanguage.selected
    @State private var showsReopenNotice = false

    private var alertCount: Int {
        features.filter {
            switch $0.analysis.status {
            case .outOfControl, .outOfTolerance, .drifting: true
            default: false
            }
        }.count
    }

    /// "3 features · 1 needs attention" under the SPC card.
    private var spcDetail: String {
        guard !features.isEmpty else { return String(localized: "Start charting a feature") }
        let count = String(localized: "\(features.count) features", comment: "Number of monitored features. Needs plural forms")
        let state = alertCount > 0
            ? String(localized: "\(alertCount) need attention", comment: "Number of features with an alert. Needs plural forms (‘1 needs attention’)")
            : String(localized: "all in control", comment: "Shown after the feature count when no feature has an alert")
        return "\(count) · \(state)"
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 18) {
                    ModuleCard(
                        title: "SPC",
                        subtitle: String(localized: "Control charts, capability, normal distribution and import"),
                        detail: spcDetail,
                        detailColor: alertCount > 0 ? .orange : .green,
                        colors: [Color(red: 0.0, green: 0.45, blue: 0.5), Color(red: 0.0, green: 0.25, blue: 0.4)]
                    ) {
                        LiveControlChart()
                    } action: {
                        path.append(Module.spc)
                    }

                    ModuleCard(
                        title: "GD&T",
                        subtitle: String(localized: "All 14 symbols, tolerance zones, frame builder and calculators"),
                        detail: "ASME Y14.5-2018",
                        detailColor: .white.opacity(0.8),
                        colors: [Color(red: 0.25, green: 0.2, blue: 0.55), Color(red: 0.1, green: 0.1, blue: 0.3)]
                    ) {
                        CyclingSymbols()
                    } action: {
                        path.append(Module.gdt)
                    }
                }
                .padding()
            }
            .navigationTitle("Quality Toolbox")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Intro", systemImage: "sparkles", action: onShowIntro)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Language", selection: $language) {
                            ForEach(AppLanguage.allCases) { Text(verbatim: $0.nativeName).tag($0) }
                        }
                    } label: {
                        Label("Language", systemImage: "globe")
                    }
                }
            }
            .onChange(of: language) { _, new in
                new.save()
                showsReopenNotice = new != .running
            }
            .alert("Reopen SPC", isPresented: $showsReopenNotice) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Close SPC and open it again to switch to \(language.nativeName).",
                     comment: "Shown after choosing a language. The variable is the language name in its own language, e.g. ‘Ελληνικά’")
            }
            .navigationDestination(for: Module.self) { module in
                switch module {
                case .spc: FeatureListView()
                case .gdt: GDTHomeView()
                }
            }
        }
    }
}

/// Languages the app is translated into. The choice is stored the same way as the
/// system's per-app language setting, so iOS applies it the next time the app launches.
enum AppLanguage: String, CaseIterable, Identifiable {
    case english = "en"
    case greek = "el"

    var id: String { rawValue }

    /// Always shown in its own language, so it can be found whatever the current one is.
    var nativeName: String {
        switch self {
        case .english: "English"
        case .greek: "Ελληνικά"
        }
    }

    private static let defaultsKey = "AppleLanguages"

    /// The language the app is running in right now.
    static var running: AppLanguage {
        AppLanguage(code: Bundle.main.preferredLocalizations.first)
    }

    /// The language chosen for the next launch (or the running one if nothing was chosen).
    static var selected: AppLanguage {
        AppLanguage(code: UserDefaults.standard.stringArray(forKey: defaultsKey)?.first)
    }

    /// Matches "el", "el-GR" and so on; anything else falls back to English.
    private init(code: String?) {
        let base = code?.split(separator: "-").first.map(String.init) ?? ""
        self = AppLanguage(rawValue: base) ?? .english
    }

    func save() {
        UserDefaults.standard.set([rawValue], forKey: Self.defaultsKey)
    }
}

/// Big tappable card with a live illustration.
private struct ModuleCard<Art: View>: View {
    let title: String
    let subtitle: String
    let detail: String
    let detailColor: Color
    let colors: [Color]
    @ViewBuilder let art: Art
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                art
                    .frame(height: 140)
                    .frame(maxWidth: .infinity)

                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title)
                            .font(.system(size: 34, weight: .heavy, design: .rounded))
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.8))
                            .multilineTextAlignment(.leading)
                        Text(detail)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(detailColor)
                    }
                    Spacer()
                    Image(systemName: "arrow.right")
                        .font(.title2.weight(.bold))
                        .frame(width: 52, height: 52)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
            }
            .foregroundStyle(.white)
            .padding(20)
            .background(
                LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                in: .rect(cornerRadius: 32)
            )
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 32))
            .contentShape(.rect(cornerRadius: 32))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title). \(subtitle). \(detail)")
        .accessibilityAddTraits(.isButton)
    }
}

/// A control chart that scrolls by like a live readout.
private struct LiveControlChart: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let mid = size.height / 2, zone = size.height * 0.13
                for (k, color) in [(3.0, Color.orange), (-3.0, Color.orange), (0.0, Color.white)] {
                    var rule = Path()
                    let y = mid - CGFloat(k) * zone
                    rule.move(to: CGPoint(x: 0, y: y)); rule.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(rule, with: .color(color.opacity(k == 0 ? 0.35 : 0.8)),
                                   style: StrokeStyle(lineWidth: 1, dash: k == 0 ? [] : [4, 4]))
                }
                let spacing: CGFloat = 22
                let offset = CGFloat((t * 18).truncatingRemainder(dividingBy: Double(spacing)))
                let firstIndex = Int(t * 18 / Double(spacing))
                var points: [CGPoint] = []
                for i in 0 ... Int(size.width / spacing) + 1 {
                    let n = firstIndex + i
                    // Pseudo-random but repeatable value for sample n.
                    let v = sin(Double(n) * 12.9898) * 43758.5453
                    let z = (v - v.rounded(.down) - 0.5) * 3.6
                    points.append(CGPoint(x: size.width - (CGFloat(i) * spacing + offset), y: mid - CGFloat(z) * zone))
                }
                var line = Path()
                line.addLines(points)
                context.stroke(line, with: .color(.white), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
                for (i, p) in points.enumerated() {
                    let r: CGFloat = i == 0 ? 6 : 3.5
                    context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)),
                                 with: .color(i == 0 ? Color(red: 0.5, green: 1, blue: 0.7) : .white))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Cycles through the 14 symbols, drawing each one in.
private struct CyclingSymbols: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var index = 9

    var body: some View {
        let characteristic = GDTCharacteristic.allCases[index]
        HStack(spacing: 18) {
            AnimatedGDTSymbol(characteristic: characteristic, lineWidth: 4)
                .frame(width: 72, height: 72)
                .padding(18)
                .glassEffect(.regular, in: .circle)
            VStack(alignment: .leading, spacing: 8) {
                Text(characteristic.name)
                    .font(.headline)
                    .contentTransition(.opacity)
                FeatureControlFrameView(frame: characteristic.exampleFrame, height: 26)
            }
            .foregroundStyle(.white)
            Spacer(minLength: 0)
        }
        .animation(.smooth, value: index)
        .task {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.2))
                index = (index + 1) % GDTCharacteristic.allCases.count
            }
        }
        .accessibilityHidden(true)
    }
}
