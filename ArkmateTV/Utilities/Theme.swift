import SwiftUI

struct Theme {
    static let accent = Color("ThemeAccent")
    static let background = Color.black.opacity(0.6)
    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.7)
    static let glassEffect = Material.ultraThinMaterial
}

extension Color {
    static var themeAccent: Color {
        return Color("AccentColor", bundle: nil)
    }
    
    static var fallbackAccent: Color {
        return Color(red: 0.20, green: 0.50, blue: 1.00)
    }
}
