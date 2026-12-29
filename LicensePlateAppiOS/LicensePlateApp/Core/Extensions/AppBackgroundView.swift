//
//  AppBackgroundView.swift
//  LicensePlateApp
//
//  Created by Christopher Hammers on 11/11/25.
//

import SwiftUI

/// A view wrapper that applies the appropriate background based on user preferences
struct AppBackgroundView<Content: View>: View {
    @ObservedObject private var backgroundStore = AppBackgroundStore.shared
    @AppStorage("appDarkMode") private var darkModeRaw: String = AppDarkMode.system.rawValue
    @Environment(\.colorScheme) private var systemColorScheme
    
    let content: Content
    
    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }
    
    private var effectiveColorScheme: ColorScheme? {
        AppPreferences.colorSchemeFromPreference(rawValue: darkModeRaw)
    }
    
    var body: some View {
        ZStack {
            AppBackgroundArtView(
                style: backgroundStore.selected,
                colorScheme: effectiveColorScheme ?? systemColorScheme
            )
            .ignoresSafeArea()
            
            content
        }
    }
}

/// One background, filling the space it gets: behind a screen, or small in a picker.
struct AppBackgroundArtView: View {
    let style: AppBackgroundStyle
    let colorScheme: ColorScheme

    var body: some View {
        if let imageName = AppPreferences.backgroundImageName(style: style, colorScheme: colorScheme) {
            // Decorative: VoiceOver skips the background picture (owner 2026-12-05).
            let image = Image(decorative: imageName).resizable()
            if style == .bluePaths {
                bluePaths(image)
            } else {
                image
            }
        } else {
            Color.Theme.background
        }
    }

    /// The Paths art in blue. The tints keep the theme's text colors within about 0.2 of the
    /// contrast they have on Paths in light, and above 4.5:1 in dark (worked out from the image pixels).
    @ViewBuilder private func bluePaths(_ image: Image) -> some View {
        if colorScheme == .dark {
            image.overlay(Color(red: 0.10, green: 0.20, blue: 0.42).opacity(0.35))
        } else {
            image
                .saturation(0)
                .brightness(0.02)
                .colorMultiply(Color(red: 0.93, green: 0.97, blue: 1.0))
        }
    }
}

/// A small picture of a background, in the current appearance.
struct AppBackgroundThumbnailView: View {
    let style: AppBackgroundStyle
    let width: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        AppBackgroundArtView(style: style, colorScheme: colorScheme)
            .frame(width: width, height: width * 1.5)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.Theme.softBrown.opacity(0.4), lineWidth: 1))
            .accessibilityHidden(true)
    }
}

#Preview("Backgrounds, light") {
    HStack {
        ForEach(AppBackgroundStyle.allCases, id: \.self) { AppBackgroundThumbnailView(style: $0, width: 80) }
    }
}

#Preview("Backgrounds, dark") {
    HStack {
        ForEach(AppBackgroundStyle.allCases, id: \.self) { AppBackgroundThumbnailView(style: $0, width: 80) }
    }
    .preferredColorScheme(.dark)
}
