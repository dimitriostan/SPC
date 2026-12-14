//
//  SPCApp.swift
//  SPC
//

import SwiftData
import SwiftUI

@main
struct SPCApp: App {
    var body: some Scene {
        WindowGroup {
            FeatureListView()
        }
        // Features and readings stay on this iPhone.
        .modelContainer(for: [Feature.self, Reading.self])
    }
}
