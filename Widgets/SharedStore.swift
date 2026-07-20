//
//  SharedStore.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 7/16/25.
//

import Foundation

// MARK: Shared Storage

// Share data through a common App Group container since the app and widget run in separate sandboxes
enum SharedStore {
    static let suiteName = "group.SachinAgrawal.CustomWidgets"

    // Store the text the Notes page writes and the Notes widget displays
    static let noteKey = "sharedNote"

    // Identify the widget to reload after the app updates shared data
    static let notesWidgetKind = "NotesWidget"

    static var defaults: UserDefaults {
        UserDefaults(suiteName: suiteName) ?? .standard
    }

    static var note: String {
        get { defaults.string(forKey: noteKey) ?? "" }
        set { defaults.set(newValue, forKey: noteKey) }
    }
}
