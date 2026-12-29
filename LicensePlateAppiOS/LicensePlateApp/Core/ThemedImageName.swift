//
//  ThemedImageName.swift
//  LicensePlateApp
//
//  An image that has one version for light mode and one for dark mode.
//

import SwiftUI

struct ThemedImageName: Equatable, Sendable {
    let light: String
    let dark: String

    func name(for colorScheme: ColorScheme) -> String {
        colorScheme == .dark ? dark : light
    }
}
