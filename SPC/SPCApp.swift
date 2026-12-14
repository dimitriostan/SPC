//
//  SPCApp.swift
//  SPC
//

import SwiftData
import SwiftUI

@main
struct SPCApp: App {
    @State private var showsIntro = true

    var body: some Scene {
        WindowGroup {
            ZStack {
                HubView {
                    withAnimation(.smooth(duration: 0.5)) { showsIntro = true }
                }
                if showsIntro {
                    EntryView {
                        withAnimation(.smooth(duration: 0.6)) { showsIntro = false }
                    }
                    .transition(.asymmetric(insertion: .opacity, removal: .opacity.combined(with: .scale(scale: 1.15))))
                    .zIndex(1)
                }
            }
        }
        // Features and readings stay on this iPhone.
        .modelContainer(for: [Feature.self, Reading.self])
    }
}
