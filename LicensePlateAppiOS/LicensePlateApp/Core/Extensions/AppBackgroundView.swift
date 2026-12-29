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

/// One background, filling the space it gets: behind a screen, or small in a reward.
struct AppBackgroundArtView: View {
    let style: AppBackgroundStyle
    let colorScheme: ColorScheme

    var body: some View {
        if let imageName = AppPreferences.backgroundImageName(style: style, colorScheme: colorScheme) {
            // Decorative: VoiceOver skips the background picture (owner 2026-12-05).
            Image(decorative: imageName).resizable()
        } else {
            Color.Theme.background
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
