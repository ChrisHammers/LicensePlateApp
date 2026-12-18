//
//  VoicePlaceNameHintView.swift
//  LicensePlateApp
//
//  SRS L11, 3 of 3: place names are shown in the app language, but voice still takes the
//  English names. This caption on the Voice tab says so (in Spanish and French it says
//  "in English"; the examples are English names in every language).
//

import SwiftUI

struct VoicePlaceNameHintView: View {
    var body: some View {
        Text("voice.hint.place_names".localized)
            .font(.system(.caption, design: .rounded))
            .foregroundStyle(Color.Theme.softBrown)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.horizontal)
    }
}

#Preview("Voice place-name hint") {
    VoicePlaceNameHintView()
        .padding(.vertical)
        .background(Color.Theme.background)
}

#Preview("Voice place-name hint - Dark") {
    VoicePlaceNameHintView()
        .padding(.vertical)
        .background(Color.Theme.background)
        .preferredColorScheme(.dark)
}

#Preview("Voice place-name hint - Dynamic Type") {
    VoicePlaceNameHintView()
        .padding(.vertical)
        .background(Color.Theme.background)
        .dynamicTypeSize(.accessibility5)
}
