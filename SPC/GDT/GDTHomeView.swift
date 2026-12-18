//
//  GDTHomeView.swift
//  SPC
//

import SwiftUI

/// Tools available in the GD&T section.
enum GDTTool: String, Hashable, CaseIterable, Identifiable {
    case frameScanner, frameBuilder, positionCalculator, virtualCondition, modifiers

    var id: String { rawValue }

    var title: String {
        switch self {
        case .frameScanner: String(localized: "Explain a Frame")
        case .frameBuilder: String(localized: "Frame Builder")
        case .positionCalculator: String(localized: "True Position")
        case .virtualCondition: String(localized: "Bonus & Virtual Condition")
        case .modifiers: String(localized: "Modifiers & Symbols")
        }
    }

    var subtitle: String {
        switch self {
        case .frameScanner: String(localized: "Photo a frame — datums and controls explained")
        case .frameBuilder: String(localized: "Build a feature control frame and check it’s legal")
        case .positionCalculator: String(localized: "X/Y deviation → position, with bonus at MMC")
        case .virtualCondition: String(localized: "Bonus, virtual and resultant condition")
        case .modifiers: String(localized: "Ⓜ Ⓛ Ⓕ Ⓟ Ⓣ Ⓤ CF ST and more")
        }
    }

    var systemImage: String {
        switch self {
        case .frameScanner: "camera.viewfinder"
        case .frameBuilder: "rectangle.split.3x1"
        case .positionCalculator: "scope"
        case .virtualCondition: "plus.forwardslash.minus"
        case .modifiers: "character.book.closed"
        }
    }
}

/// GD&T library: every symbol by category, plus tools.
struct GDTHomeView: View {
    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                tools

                ForEach(GDTCategory.allCases) { category in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(category.name)
                            .font(.title3.bold())
                        Text(category.summary)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(GDTCharacteristic.allCases.filter { $0.category == category }) { characteristic in
                                NavigationLink(value: characteristic) {
                                    SymbolTile(characteristic: characteristic)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .navigationTitle("GD&T")
        .navigationDestination(for: GDTCharacteristic.self) { characteristic in
            GDTSymbolPager(start: characteristic)
        }
        .navigationDestination(for: GDTTool.self) { tool in
            switch tool {
            case .frameScanner: FrameScanView()
            case .frameBuilder: FrameBuilderView()
            case .positionCalculator: PositionCalculatorView()
            case .virtualCondition: VirtualConditionView()
            case .modifiers: ModifiersView()
            }
        }
    }

    private var tools: some View {
        VStack(spacing: 10) {
            ForEach(GDTTool.allCases) { tool in
                NavigationLink(value: tool) {
                    HStack(spacing: 14) {
                        Image(systemName: tool.systemImage)
                            .font(.title3)
                            .foregroundStyle(.tint)
                            .frame(width: 44, height: 44)
                            .glassEffect(.regular.tint(Color.accentColor.opacity(0.2)), in: .circle)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tool.title).font(.headline)
                            Text(tool.subtitle).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                            .foregroundStyle(.tertiary)
                    }
                    .padding(12)
                    .background(.background.secondary, in: .rect(cornerRadius: 20))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Symbol in a rounded tile with its name.
private struct SymbolTile: View {
    let characteristic: GDTCharacteristic

    var body: some View {
        VStack(spacing: 8) {
            AnimatedGDTSymbol(characteristic: characteristic, lineWidth: 2.5)
                .frame(width: 44, height: 44)
                .foregroundStyle(.tint)
            Text(characteristic.name)
                .font(.caption.weight(.semibold))
                .multilineTextAlignment(.center)
                .lineLimit(2, reservesSpace: true)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .background(.background.secondary, in: .rect(cornerRadius: 20))
        .overlay(alignment: .topTrailing) {
            if characteristic.isRemovedIn2018 {
                Text("2009")
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(.orange.opacity(0.2), in: .capsule)
                    .foregroundStyle(.orange)
                    .padding(6)
            }
        }
    }
}

/// Swipe left/right (or use the buttons) to move through all 14 symbols.
struct GDTSymbolPager: View {
    @State private var selection: GDTCharacteristic

    init(start: GDTCharacteristic) {
        _selection = State(initialValue: start)
    }

    var body: some View {
        TabView(selection: $selection) {
            ForEach(GDTCharacteristic.allCases) { characteristic in
                GDTSymbolDetailView(characteristic: characteristic)
                    .tag(characteristic)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .navigationTitle(selection.name)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            GlassEffectContainer(spacing: 16) {
                HStack(spacing: 16) {
                    Button {
                        if let previous = selection.previous { withAnimation(.smooth) { selection = previous } }
                    } label: {
                        Label("Previous", systemImage: "chevron.left").labelStyle(.iconOnly)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.glass)
                    .disabled(selection.previous == nil)

                    Text("\(selection.rawValue + 1) of \(GDTCharacteristic.allCases.count)")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .contentTransition(.numericText(value: Double(selection.rawValue)))
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .glassEffect(.regular, in: .capsule)

                    Button {
                        if let next = selection.next { withAnimation(.smooth) { selection = next } }
                    } label: {
                        Label("Next", systemImage: "chevron.right").labelStyle(.iconOnly)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.glass)
                    .disabled(selection.next == nil)
                }
            }
            .padding(.bottom, 8)
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// Everything about one characteristic.
struct GDTSymbolDetailView: View {
    let characteristic: GDTCharacteristic

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header

                ToleranceZoneIllustration(characteristic: characteristic)
                    .frame(height: 260)
                    .padding(8)
                    .background(.background.secondary, in: .rect(cornerRadius: 24))

                Card(title: "On the Drawing", systemImage: "doc.text") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        FeatureControlFrameView(frame: characteristic.exampleFrame, height: 40, animatesSymbol: true)
                            .padding(.vertical, 4)
                    }
                    Text(characteristic.exampleFrame.plainEnglish)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                infoCard("What It Controls", "scope", characteristic.controls)
                infoCard("Tolerance Zone", "square.dashed", characteristic.zone)
                rulesCard
                infoCard("How to Inspect", "ruler", characteristic.inspection)
                infoCard("Shop Tip", "wrench.adjustable", characteristic.shopTip)
            }
            .padding()
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            AnimatedGDTSymbol(characteristic: characteristic, lineWidth: 3.5)
                .frame(width: 56, height: 56)
                .foregroundStyle(.tint)
                .padding(18)
                .glassEffect(.regular.tint(Color.accentColor.opacity(0.18)), in: .circle)

            VStack(alignment: .leading, spacing: 6) {
                Text(characteristic.name)
                    .font(.title2.bold())
                Text(characteristic.category.name)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.15), in: .capsule)
                if characteristic.isRemovedIn2018 {
                    Label("Removed in ASME Y14.5-2018", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    private func infoCard(_ title: LocalizedStringResource, _ icon: String, _ text: String) -> some View {
        Card(title: title, systemImage: icon) {
            Text(text)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var datumUseText: LocalizedStringResource {
        switch characteristic.datumUse {
        case .never: LocalizedStringResource("Never", comment: "Whether a GD&T characteristic uses datums")
        case .optional: LocalizedStringResource("Optional", comment: "Whether a GD&T characteristic uses datums")
        case .required: LocalizedStringResource("Required", comment: "Whether a GD&T characteristic uses datums")
        }
    }

    private var rulesCard: some View {
        Card(title: "Rules", systemImage: "checklist") {
            ruleRow("Datums", value: datumUseText, ok: characteristic.datumUse != .never)
            ruleRow("Ø cylindrical zone", value: characteristic.allowsDiameter ? "Allowed for an axis" : "No", ok: characteristic.allowsDiameter)
            ruleRow("Ⓜ / Ⓛ modifiers", value: characteristic.allowsMaterialModifier ? "On a feature of size" : "No — always RFS", ok: characteristic.allowsMaterialModifier)
        }
    }

    private func ruleRow(_ title: LocalizedStringResource, value: LocalizedStringResource, ok: Bool) -> some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "minus.circle.fill")
                .foregroundStyle(ok ? .green : .secondary)
            Text(title)
            Spacer()
            Text(value).foregroundStyle(.secondary)
        }
        .font(.subheadline)
    }
}
