//
//  WidgetTheme.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 7/16/25.
//

import SwiftUI
import UIKit

// MARK: Theming

// Share dark-mode behavior so widgets go neutral with an accent header instead of a gradient
enum WidgetTheme {
    // Match the native dark widget background
    static let darkBackground = Color(.systemGray6)

    // Use a flat fill in dark mode to match native widgets and a colored gradient in light mode
    static func background(for colorScheme: ColorScheme, accent: Color) -> AnyShapeStyle {
        colorScheme == .dark ? AnyShapeStyle(darkBackground) : AnyShapeStyle(accent.gradient)
    }

    // Tint the header with the accent in dark mode and white in light mode
    static func header(for colorScheme: ColorScheme, accent: Color) -> Color {
        colorScheme == .dark ? accent : .white
    }
}
