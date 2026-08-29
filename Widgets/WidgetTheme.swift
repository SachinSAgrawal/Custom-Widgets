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
    // Sit just above pure black so the widgets read as clearly darker than the wallpaper blur behind them
    static let darkBackground = Color(red: 0.02, green: 0.02, blue: 0.03)

    // Use a flat fill in dark mode to match native widgets and a colored gradient in light mode
    static func background(for colorScheme: ColorScheme, accent: Color) -> AnyShapeStyle {
        colorScheme == .dark ? AnyShapeStyle(darkBackground) : AnyShapeStyle(accent.gradient)
    }

    // Tint the header with the accent in dark mode and white in light mode
    static func header(for colorScheme: ColorScheme, accent: Color) -> Color {
        colorScheme == .dark ? accent : .white
    }
}

// MARK: Accented Rendering

// Clear and tinted modes throw every color away so opacity alone separates the layers
extension WidgetTheme {
    // Draw an emoji into a bitmap so it renders as an Image that can opt into desaturated accent
    static func emojiImage(_ emoji: String, pointSize: CGFloat = 36) -> UIImage {
        let font = UIFont.systemFont(ofSize: pointSize)
        let string = emoji as NSString
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let size = string.size(withAttributes: attributes)
        return UIGraphicsImageRenderer(size: size).image { _ in
            string.draw(at: .zero, withAttributes: attributes)
        }
    }
}
