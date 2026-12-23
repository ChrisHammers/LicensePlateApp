//
//  HelpAboutView.swift
//  LicensePlateApp
//
//  Created by Christopher Hammers on 11/11/25.
//

import GoogleMaps
import SwiftUI
import UIKit

struct HelpAboutView: View {
    @Environment(\.dismiss) private var dismiss
    // F-35(a): child sessions get no unmanaged exit (mailto/App Store) from these rows.
    @ObservedObject private var childPostures = ChildSessionPostureCoordinator.shared

    @State private var showAbout = false
    @State private var showAcknowledgements = false
    @State private var showFAQ = false
    @State private var showTerms = false
    @State private var showSafeDriving = false
    @State private var showPrivacy = false
    
    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "x.x"
    }
    
    private var appBuild: String {
        return Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
    }
    
    private var appVersionAndBuild: String {
        return "\(appVersion) (\(appBuild))"
    }
    
    var body: some View {
        AppBackgroundView {
            List {
                    Section {
                        VStack(spacing: 12) {
                            SettingNavigationRow(
                                title: "About".localized,
                                description: "Learn about RoadTrip Royale and Hammers Tech LLC".localized,
                                icon: "info.circle.fill"
                            ) {
                                showAbout = true
                            }
                          
                            Divider()
                            
                            SettingNavigationRow(
                                title: "Acknowledgements".localized,
                                description: "Open source libraries and SDKs we use".localized,
                                icon: "doc.text.fill"
                            ) {
                                showAcknowledgements = true
                            }
                          
                            Divider()
                            
                            SettingNavigationRow(
                                title: "FAQ".localized,
                                description: "Frequently asked questions".localized,
                                icon: "questionmark.bubble.fill"
                            ) {
                                showFAQ = true
                            }
                          
                            Divider()
                            
                            if childPostures.suppressesUnmanagedExits {
                                childGateRow(
                                    icon: "ladybug",
                                    title: "Report a Bug".localized,
                                    subtitle: "help_about.child_gate.contact_support".localized
                                )
                            } else {
                            Button {
                                sendEmail(to: "support@roadtriproyale.com", subject: "RoadTrip Royale Bug Report")
                            } label: {
                                HStack(spacing: 16) {
                                    Image(systemName: "ladybug")
                                        .font(.system(size: 20))
                                        .foregroundStyle(Color.Theme.primaryBlue)
                                        .frame(width: 24)
                                        .accessibilityHidden(true)
                                    
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("Report a Bug".localized)
                                            .font(.system(.body, design: .rounded))
                                            .fontWeight(.semibold)
                                            .foregroundStyle(Color.Theme.primaryBlue)
                                        
                                        Text("Help us improve by reporting issues".localized)
                                            .font(.system(.caption, design: .rounded))
                                            .foregroundStyle(Color.Theme.softBrown)
                                    }
                                    
                                    Spacer()
                                }
                                .padding(.vertical, 12)
                                .padding(.horizontal, 16)
                                .background(
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .fill(Color.Theme.cardBackground)
                                )
                            }
                            .buttonStyle(.plain)
                            .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                            .accessibilityLabel("Report a Bug".localized)
                            .accessibilityHint("Opens email to report a bug".localized)
                            .accessibilityAddTraits(.isButton)
                            }

                            Divider()

                            if childPostures.suppressesUnmanagedExits {
                                childGateRow(
                                    icon: "lightbulb",
                                    title: "Suggest a Feature".localized,
                                    subtitle: "help_about.child_gate.contact_support".localized
                                )
                            } else {
                            Button {
                                sendEmail(to: "support@roadtriproyale.com", subject: "RoadTrip Royale Feature Suggestion")
                            } label: {
                                HStack(spacing: 16) {
                                    Image(systemName: "lightbulb")
                                        .font(.system(size: 20))
                                        .foregroundStyle(Color.Theme.primaryBlue)
                                        .frame(width: 24)
                                        .accessibilityHidden(true)
                                    
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("Suggest a Feature".localized)
                                            .font(.system(.body, design: .rounded))
                                            .fontWeight(.semibold)
                                            .foregroundStyle(Color.Theme.primaryBlue)
                                        
                                        Text("Share your ideas for new features".localized)
                                            .font(.system(.caption, design: .rounded))
                                            .foregroundStyle(Color.Theme.softBrown)
                                    }
                                    
                                    Spacer()
                                }
                                .padding(.vertical, 12)
                                .padding(.horizontal, 16)
                                .background(
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .fill(Color.Theme.cardBackground)
                                )
                            }
                            .buttonStyle(.plain)
                            .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                            .accessibilityLabel("Suggest a Feature".localized)
                            .accessibilityHint("Opens email to suggest a new feature".localized)
                            .accessibilityAddTraits(.isButton)
                            }

                            Divider()

                            if childPostures.suppressesUnmanagedExits {
                                childGateRow(
                                    icon: "star.fill",
                                    title: "Rate RoadTrip Royale".localized,
                                    subtitle: "help_about.child_gate.rate_app".localized
                                )
                            } else {
                            Button {
                                openRateApp()
                            } label: {
                                HStack(spacing: 16) {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 20))
                                        .foregroundStyle(Color.Theme.primaryBlue)
                                        .frame(width: 24)
                                        .accessibilityHidden(true)
                                    
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("Rate RoadTrip Royale".localized)
                                            .font(.system(.body, design: .rounded))
                                            .fontWeight(.semibold)
                                            .foregroundStyle(Color.Theme.primaryBlue)
                                        
                                        Text("Share your App Store review".localized)
                                            .font(.system(.caption, design: .rounded))
                                            .foregroundStyle(Color.Theme.softBrown)
                                    }
                                    
                                    Spacer()
                                }
                                .padding(.vertical, 12)
                                .padding(.horizontal, 16)
                                .background(
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .fill(Color.Theme.cardBackground)
                                )
                            }
                            .buttonStyle(.plain)
                            .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                            .accessibilityLabel("Rate RoadTrip Royale".localized)
                            .accessibilityHint("Opens the App Store so you can leave a review".localized)
                            .accessibilityAddTraits(.isButton)
                            }

                            Divider()

                            if childPostures.suppressesUnmanagedExits {
                                childGateRow(
                                    icon: "envelope",
                                    title: "Contact Support".localized,
                                    subtitle: "help_about.child_gate.contact_support".localized
                                )
                            } else {
                            Button {
                                sendEmail(to: "support@roadtriproyale.com", subject: "RoadTrip Royale Support Issue")
                            } label: {
                                HStack(spacing: 16) {
                                    Image(systemName: "envelope")
                                        .font(.system(size: 20))
                                        .foregroundStyle(Color.Theme.primaryBlue)
                                        .frame(width: 24)
                                        .accessibilityHidden(true)
                                    
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("Contact Support".localized)
                                            .font(.system(.body, design: .rounded))
                                            .fontWeight(.semibold)
                                            .foregroundStyle(Color.Theme.primaryBlue)
                                        
                                        Text("Get help with the app".localized)
                                            .font(.system(.caption, design: .rounded))
                                            .foregroundStyle(Color.Theme.softBrown)
                                    }
                                    
                                    Spacer()
                                }
                                .padding(.vertical, 12)
                                .padding(.horizontal, 16)
                                .background(
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .fill(Color.Theme.cardBackground)
                                )
                            }
                            .buttonStyle(.plain)
                            .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                            .accessibilityLabel("Contact Support".localized)
                            .accessibilityHint("Opens email to contact support".localized)
                            .accessibilityAddTraits(.isButton)
                            }

                            Divider()
                            
                            // App Version and Legal
                            VStack(spacing: 12) {
                                Text("RoadTrip Royale - App Version - %@".localized(appVersionAndBuild))
                                    .font(.system(.caption, design: .rounded))
                                    .foregroundStyle(Color.Theme.softBrown)
                                
                                // Three legal links. One row when it fits; otherwise
                                // (small phones, French, large Dynamic Type) a column.
                                ViewThatFits(in: .horizontal) {
                                    HStack(spacing: 8) {
                                        legalLinks(showsSeparators: true)
                                    }
                                    VStack(spacing: 4) {
                                        legalLinks(showsSeparators: false)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                            .listRowSeparator(.hidden)
                            .contentShape(Rectangle())
                            .allowsHitTesting(true)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                        .background(Color.Theme.cardBackground)
                        .cornerRadius(20)
                        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                        .listRowBackground(Color.clear)
                    }
                    .textCase(nil)
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Help & About".localized)
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done".localized) {
                        dismiss()
                    }
                    .font(.system(.body, design: .rounded))
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.Theme.primaryBlue)
                    .accessibilityLabel("Done".localized)
                    .accessibilityHint("Closes this view".localized)
                }
            }
            .navigationDestination(isPresented: $showAbout) {
                AboutView()
            }
            .navigationDestination(isPresented: $showAcknowledgements) {
                AcknowledgementsView()
            }
            .navigationDestination(isPresented: $showFAQ) {
                FAQView()
            }
            .navigationDestination(isPresented: $showTerms) {
                TermsView()
            }
            .navigationDestination(isPresented: $showSafeDriving) {
                SafeDrivingGuidelinesView()
            }
            .navigationDestination(isPresented: $showPrivacy) {
                PrivacyView()
            }
        }
    
    
    /// The three legal links in the card's footer — Terms · Safe Driving · Privacy — as one row
    /// when it fits and as a column when it does not (large text, long translations).
    @ViewBuilder
    private func legalLinks(showsSeparators: Bool) -> some View {
        legalLink("Terms".localized,
                  label: "Terms of Use".localized,
                  hint: "Opens Terms of Use".localized) { showTerms = true }
        if showsSeparators { legalSeparator }
        legalLink("Safe Driving".localized,
                  label: "Safe Driving Guidelines".localized,
                  hint: "Opens Safe Driving Guidelines".localized) { showSafeDriving = true }
        if showsSeparators { legalSeparator }
        legalLink("Privacy".localized,
                  label: "Privacy Policy".localized,
                  hint: "Opens Privacy Policy".localized) { showPrivacy = true }
    }

    // Isolated tap area per link (same tap-text control as before).
    private func legalLink(_ title: String, label: String, hint: String, action: @escaping () -> Void) -> some View {
        Text(title)
            .font(.system(.caption, design: .rounded))
            .foregroundStyle(Color.Theme.primaryBlue)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
            .accessibilityLabel(label)
            .accessibilityHint(hint)
            .accessibilityAddTraits(.isButton)
    }

    private var legalSeparator: some View {
        Text("·")
            .font(.system(.caption, design: .rounded))
            .foregroundStyle(Color.Theme.softBrown)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// F-35(a): the non-interactive stand-in a child session sees instead of a
    /// mailto/App Store exit. Same visual chrome as the buttons it replaces; the
    /// guidance lives in the subtitle so it is always visible, and the row carries
    /// no button traits — there is nothing to activate.
    private func childGateRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundStyle(Color.Theme.softBrown)
                .frame(width: 24)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.system(.body, design: .rounded))
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.Theme.softBrown)

                Text(subtitle)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown)
            }

            Spacer()
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.Theme.cardBackground)
        )
        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
        .accessibilityElement(children: .combine)
    }

    private func sendEmail(to email: String, subject: String) {
        let encodedSubject = subject.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? subject
        if let url = URL(string: "mailto:\(email)?subject=\(encodedSubject)") {
            UIApplication.shared.open(url)
        }
    }

    /// Prefer App Store write-review URL when an Apple ID is configured (Info.plist or update-policy store URL).
    /// Otherwise fall back to the system review prompt so the control still does something pre-listing.
    private func openRateApp() {
        let storeURLString = AppUpdatePolicy.parse(json: RemoteConfigService.shared.appUpdatePolicyJSON)?
            .ios?
            .storeUrl
        if let url = AppStoreLinks.writeReviewURL(storeURLString: storeURLString) {
            AnalyticsService.shared.log(.reviewLinkOpened(source: "help_about", method: "app_store"))
            UIApplication.shared.open(url)
            return
        }
        AnalyticsService.shared.log(.reviewLinkOpened(source: "help_about", method: "system_prompt"))
        StoreKitReviewPromptPresenter().requestReview()
    }
}

// MARK: - Help & About Sub-Views

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        AppBackgroundView {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("RoadTrip Royale".localized)
                        .font(.system(.largeTitle, design: .rounded))
                        .fontWeight(.bold)
                        .foregroundStyle(Color.Theme.primaryBlue)
                    
                    Text("About the App".localized)
                        .font(.system(.title2, design: .rounded))
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.Theme.primaryBlue)
                    
                    Text("RoadTrip Royale is a fun and engaging license plate tracking game that lets you collect license plates from across the United States, Canada, and Mexico during your road trips. Spot plates, track your progress, and see your collection grow on an interactive map!".localized)
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                    
                    Text("About Hammers Tech LLC".localized)
                        .font(.system(.title2, design: .rounded))
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.Theme.primaryBlue)
                        .padding(.top)
                    
                    Text("RoadTrip Royale is developed by Hammers Tech LLC, a software development company dedicated to creating innovative and user-friendly mobile applications. We're passionate about building apps that make everyday activities more enjoyable and engaging.".localized)
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                    
                    Text("Contact".localized)
                        .font(.system(.title3, design: .rounded))
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.Theme.primaryBlue)
                        .padding(.top)
                    
                    Text("Email: support@roadtriproyale.com".localized)
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                }
                .padding()
            }
        }
        .navigationTitle("About".localized)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done".localized) {
                    dismiss()
                }
                .font(.system(.body, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
            }
        }
    }
}

struct AcknowledgementsView: View {
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        AppBackgroundView {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Acknowledgements".localized)
                        .font(.system(.largeTitle, design: .rounded))
                        .fontWeight(.bold)
                        .foregroundStyle(Color.Theme.primaryBlue)
                    
                    Text("RoadTrip Royale uses the following libraries, SDKs, and data sources:".localized)
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                    
                    VStack(alignment: .leading, spacing: 16) {
                        GoogleMapsAcknowledgementItem()
                        
                        AcknowledgementItem(
                            name: "Simplemaps".localized,
                            description: "Administrative boundary data for US states, Canadian provinces, and Mexican states.".localized,
                            url: "https://simplemaps.com"
                        )
                        
                        AcknowledgementItem(
                            name: "Natural Earth".localized,
                            description: "Public-domain country boundary data used for map context.".localized,
                            url: "https://www.naturalearthdata.com"
                        )
                        
                        AcknowledgementItem(
                            name: "Firebase".localized,
                            description: "Backend services including Authentication, Firestore, Storage, and Analytics".localized,
                            url: "https://firebase.google.com"
                        )
                        
                        AcknowledgementItem(
                            name: "Google Sign-In".localized,
                            description: "OAuth authentication for Google accounts".localized,
                            url: "https://developers.google.com/identity/sign-in/ios"
                        )
                        
                        AcknowledgementItem(
                            name: "RevenueCat".localized,
                            description: "In-app purchases and subscription management; see RevenueCat privacy policy.".localized,
                            url: "https://www.revenuecat.com/privacy"
                        )
                        
                        AcknowledgementItem(
                            name: "Google Mobile Ads (AdMob)".localized,
                            description: "Banner advertising in the app; see Google Mobile Ads privacy policy.".localized,
                            url: "https://policies.google.com/technologies/ads"
                        )
                        
                        AcknowledgementItem(
                            name: "Apple Authentication Services".localized,
                            description: "Sign in with Apple integration".localized,
                            url: "https://developer.apple.com/sign-in-with-apple/"
                        )
                        
                        AcknowledgementItem(
                            name: "SwiftUI".localized,
                            description: "Apple's declarative UI framework".localized,
                            url: "https://developer.apple.com/xcode/swiftui/"
                        )
                        
                        AcknowledgementItem(
                            name: "SwiftData".localized,
                            description: "Apple's data persistence framework".localized,
                            url: "https://developer.apple.com/documentation/swiftdata"
                        )
                        
                        AcknowledgementItem(
                            name: "MapKit".localized,
                            description: "Apple's mapping and location services".localized,
                            url: "https://developer.apple.com/mapkit/"
                        )
                        
                        AcknowledgementItem(
                            name: "Speech Framework".localized,
                            description: "Apple's speech recognition framework".localized,
                            url: "https://developer.apple.com/documentation/speech"
                        )
                    }
                }
                .padding()
            }
        }
        .navigationTitle("Acknowledgements".localized)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done".localized) {
                    dismiss()
                }
                .font(.system(.body, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
            }
        }
    }
}

private struct GoogleMapsAcknowledgementItem: View {
    @State private var isLicenseExpanded = false
    @State private var licenseText: String?
    @State private var isLoadingLicense = false
    
    private var openSourceLicensesLabel: String {
        "Open-source licenses".localized
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Google Maps SDK".localized)
                .font(.system(.headline, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
            
            Text("Maps and location display for trip tracking and region visualization.".localized)
                .font(.system(.body, design: .rounded))
                .foregroundStyle(Color.Theme.softBrown)
            
            DisclosureGroup(
                isExpanded: $isLicenseExpanded
            ) {
                Group {
                    if let licenseText {
                        GoogleMapsLicenseTextView(text: licenseText)
                            .frame(maxWidth: .infinity)
                            .frame(height: 280)
                            .accessibilityLabel("Google Maps SDK open-source licenses".localized)
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .accessibilityLabel("Loading".localized)
                    }
                }
                .padding(.top, 4)
            } label: {
                Text(openSourceLicensesLabel)
                    .font(.system(.subheadline, design: .rounded))
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.Theme.primaryBlue)
                    .accessibilityHint(
                        isLicenseExpanded
                            ? "Collapses Google Maps open-source license text".localized
                            : "Expands Google Maps open-source license text".localized
                    )
            }
            .animation(nil, value: isLicenseExpanded)
            .onChange(of: isLicenseExpanded) { _, expanded in
                guard expanded else { return }
                loadLicenseTextIfNeeded()
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.Theme.cardBackground)
        )
    }
    
    private func loadLicenseTextIfNeeded() {
        guard licenseText == nil, !isLoadingLicense else { return }
        isLoadingLicense = true
        // Yield so the disclosure can paint a spinner before the large string/UITextView attach.
        // GMSServices must be used on the main thread.
        Task { @MainActor in
            await Task.yield()
            licenseText = GMSServices.openSourceLicenseInfo()
            isLoadingLicense = false
        }
    }
}

/// UIKit text view — SwiftUI `Text` chokes on the Maps SDK license dump.
private struct GoogleMapsLicenseTextView: UIViewRepresentable {
    let text: String
    
    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        textView.textContainer.lineFragmentPadding = 0
        textView.alwaysBounceVertical = true
        textView.font = UIFont.monospacedSystemFont(
            ofSize: UIFont.preferredFont(forTextStyle: .caption1).pointSize,
            weight: .regular
        )
        textView.adjustsFontForContentSizeCategory = true
        textView.textColor = UIColor(Color.Theme.softBrown)
        textView.text = text
        return textView
    }
    
    func updateUIView(_ textView: UITextView, context: Context) {
        if textView.text != text {
            textView.text = text
        }
    }
}

private struct AcknowledgementItem: View {
    let name: String
    let description: String
    let url: String
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name)
                .font(.system(.headline, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
            
            Text(description)
                .font(.system(.body, design: .rounded))
                .foregroundStyle(Color.Theme.softBrown)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.Theme.cardBackground)
        )
    }
}

struct FAQView: View {
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        AppBackgroundView {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                Text("Frequently Asked Questions".localized)
                    .font(.system(.largeTitle, design: .rounded))
                    .fontWeight(.bold)
                    .foregroundStyle(Color.Theme.primaryBlue)
                
                FAQItem(
                    question: "How do I play RoadTrip Royale?".localized,
                    answer: "RoadTrip Royale is a license plate tracking game! During your road trips, keep an eye out for license plates from different states, provinces, or regions. When you spot one, use the app to mark it as found. You can use the List tab to manually select plates, or the Voice tab to speak the state/province name. Track your progress and see your collection grow on the interactive map!".localized
                )
                
                FAQItem(
                    question: "How do I create a trip?".localized,
                    answer: "On the main screen, tap the 'Create Trip' button. You can give your trip a custom name, or leave it blank to use the date and time automatically. Once created, tap on the trip to start tracking license plates!".localized
                )
                
                FAQItem(
                    question: "How does the Voice feature work?".localized,
                    answer: "Tap the Voice tab, then press the microphone button. Speak the name of the state or province you see (e.g., 'California' or 'Ontario'). The app will listen and try to match what you said to a valid license plate region. If a match is found, you'll be asked to confirm before adding it to your collection.".localized
                )
                
                FAQItem(
                    question: "Can I track plates from multiple countries?".localized,
                    answer: "Yes! RoadTrip Royale supports license plates from the United States, Canada, and Mexico. The map will automatically switch to show the correct country as you scroll through the list of regions.".localized
                )
                
                FAQItem(
                    question: "How do I see my progress?".localized,
                    answer: "Each trip and each individual game has its own map and summary. On the trip or game screen, summary chips show how many plates you've found and how many remain. The map highlights found regions in yellow — tap it for a full-screen view.".localized
                )
                
                FAQItem(
                    question: "Can I share my trips with others?".localized,
                    answer: "Yes! You can invite friends to play with you on a trip, and after the trip is complete you can share the journey. Trips are stored both on your device and online (except for children who are not in a family), so you can keep playing offline and stay in sync when you reconnect.".localized
                )
                
                FAQItem(
                    question: "Do I need an internet connection?".localized,
                    answer: "RoadTrip Royale works offline! You can create trips and track license plates without an internet connection. Your data syncs to the cloud when you're online (except for children who are not in a family). Create an account to use it on other devices.".localized
                )
                }
                .padding()
            }
        }
        .navigationTitle("FAQ".localized)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done".localized) {
                    dismiss()
                }
                .font(.system(.body, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
            }
        }
    }
}

private struct FAQItem: View {
    let question: String
    let answer: String
    @State private var isExpanded = false
    
    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            Text(answer)
                .font(.system(.body, design: .rounded))
                .foregroundStyle(Color.Theme.softBrown)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
                .multilineTextAlignment(.leading)
        } label: {
            Text(question)
                .font(.system(.headline, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .tint(Color.Theme.primaryBlue)
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.Theme.cardBackground)
        )
        .accessibilityHint(
            isExpanded
                ? "Collapses the answer".localized
                : "Expands the answer".localized
        )
    }
}

struct TermsView: View {
    @Environment(\.dismiss) private var dismiss

    /// COPPA F-8: the parental-consent block links straight to the section it cites, so
    /// a parent can read it without hunting through the whole document. `nil` keeps the
    /// document's normal top-of-page behavior for every other entry point.
    var scrollToSectionTitle: String?

    /// The section the child-consent copy references (ToS section 2).
    static var childEligibilitySectionTitle: String {
        "2. Eligibility and Age Requirements".localized
    }

    /// SRS L133: a published text shown in place of the compiled one. `nil` (every real
    /// entry point) asks `LegalDocumentProvider`; previews pass a sample.
    var publishedTextOverride: LegalDocumentText? = nil

    private var publishedText: LegalDocumentText? {
        publishedTextOverride ?? LegalDocumentProvider.shared.text(for: .termsOfService)
    }

    private struct TermsSection: Identifiable {
        let id: String
        let title: String
        let body: String

        init(title: String, body: String) {
            self.id = title
            self.title = title
            self.body = body
        }

        init(_ published: LegalDocumentSection) {
            self.id = published.scrollId
            self.title = published.title
            self.body = published.bodyWithBullets
        }
    }

    /// The published text when the device holds a newer one, else the compiled text.
    private var shownSections: [TermsSection] {
        publishedText?.sections.map(TermsSection.init) ?? sections
    }

    private var sections: [TermsSection] {
        [
            TermsSection(
                title: "1. Acceptance of These Terms".localized,
                body: "These Terms of Service (“Terms”) are a binding agreement between you and Hammers Tech LLC (“HammersTech”, “we”, “us”) governing your use of the RoadTrip Royale app and related services (the “Service”). By downloading, accessing, or using the Service, you agree to these Terms and acknowledge our Privacy Policy. If you do not agree, do not use the Service.".localized
            ),
            TermsSection(
                title: "2. Eligibility and Age Requirements".localized,
                body: "You must be at least 13 years old, or the minimum age of digital consent in your jurisdiction if higher, to accept these Terms and create an account yourself. Children under that age may play on their own device without an account. To play online in a family group, a child needs a parent or legal guardian who gives consent, accepts these Terms on the child’s behalf, and supervises the child’s use of the Service. Parents and guardians are responsible for the activity of children playing through their family group or devices.".localized
            ),
            TermsSection(
                title: "3. Safe Driving Comes First".localized,
                body: "RoadTrip Royale is designed for passengers — never for drivers. If you are driving, let a passenger handle the app. You agree to never interact with the app while operating a vehicle, to always follow traffic laws, and to use the app only when it is safe to do so. You are solely responsible for your conduct on the road, and HammersTech is not responsible for accidents, violations, or injuries arising from unsafe or unlawful use of the Service.".localized
            ),
            TermsSection(
                title: "4. Your Account".localized,
                body: "You can play as a guest without registering, or register an account to protect your progress and sync it across devices. Guest progress is stored on your device. The Privacy Policy (sections 2 and 12) says when it is also stored on our servers. Guest progress can be used only on that device (a parent or the family’s adult can move a child’s account to a new device with a transfer code) and may be lost if the app is deleted before you register. You are responsible for keeping your credentials secure and for all activity under your account. We may require you to change account or profile names that are offensive, misleading, or infringing.".localized
            ),
            TermsSection(
                title: "5. License to Use the App".localized,
                body: "HammersTech grants you a limited, personal, non-exclusive, non-transferable, revocable license to install and use the app on devices you own or control, for personal, non-commercial entertainment. You may not copy, modify, distribute, sell, lease, or reverse engineer the Service, or create derivative works from it, except to the extent applicable law expressly permits. The Service — including its software, artwork, game design, characters, logos, audio, and text — belongs to HammersTech or its licensors and is protected by intellectual property laws. All rights not expressly granted are reserved.".localized
            ),
            TermsSection(
                title: "6. Fair Play".localized,
                body: "RoadTrip Royale rewards honest, real-world play. You agree not to cheat, spoof or falsify GPS or location data, use bots, automation, or modified versions of the app, exploit bugs, manipulate scores or duplicate detection, or disrupt other players’ games. We may remove or adjust discoveries, XP, achievements, ranks, or other progress that we determine to be illegitimate. Our decisions about competitive integrity are final.".localized
            ),
            TermsSection(
                title: "7. Location Services and GPS Accuracy".localized,
                body: "Some features use your device’s location, including optional background location during active trips. You control location permissions in your device settings, and some features may be limited or unavailable without them. GPS is inherently imprecise: positions, routes, and discoveries may be inaccurate, delayed, or unavailable, and we do not guarantee the accuracy of location-based gameplay.".localized
            ),
            TermsSection(
                title: "8. Your Content".localized,
                body: "You keep ownership of the content you submit to the Service, such as profile names, trip names, and shared trip summaries. You grant HammersTech a non-exclusive, worldwide, royalty-free license to host, store, reproduce, display, and distribute that content solely to operate and improve the Service. We will not sell your content on a standalone basis. You confirm you have the rights to what you submit. We may remove or refuse content or names that are unlawful, offensive, infringing, or otherwise inappropriate. If you send us feedback or suggestions, we may use them to improve the Service without restriction or obligation to you. To report content or conduct, or to submit a claim of copyright infringement (including under the U.S. Digital Millennium Copyright Act), email support@roadtriproyale.com.".localized
            ),
            TermsSection(
                title: "9. Multiplayer, Family, and Conduct".localized,
                body: "Multiplayer and Friends & Family features let you play with people you invite. Treat other players with respect. Do not harass, threaten, or impersonate anyone, misuse invitations or share codes, or intentionally disrupt other players’ trips. Parents and guardians who create or manage a family group are responsible for choosing its members, managing its settings, and supervising children’s participation.".localized
            ),
            TermsSection(
                title: "10. Virtual Items and Progression".localized,
                body: "XP, ranks, achievements, avatars, and other virtual items are licensed to you, not sold. They have no monetary value, cannot be redeemed for cash, and are not transferable. As part of operating a live game, we may modify, rebalance, rotate, retire, or discontinue virtual items, seasonal content, and progression systems at any time.".localized
            ),
            TermsSection(
                title: "11. Purchases, Subscriptions, and Ads".localized,
                body: "Subscriptions and other purchases are processed by the app store through which you download the app (currently the Apple App Store). Subscriptions renew automatically until you cancel them in your app store account settings; cancellation takes effect at the end of the current billing period. Refunds are handled by the app store under its policies. Prices and offerings may change for future billing periods. Free play may be supported by advertising.".localized
            ),
            TermsSection(
                title: "12. Third-Party Services".localized,
                body: "The Service relies on third-party services with their own terms and privacy policies, including Firebase services provided by Google (authentication, database, cloud functions, analytics, crash reporting, and push notifications), Google Maps, Apple Maps, Google Sign-In, Sign in with Apple, Apple’s speech recognition for voice input, RevenueCat (purchases), Google AdMob (advertising), and Resend (service emails). We do not control third-party services and are not responsible for them. Your mobile carrier’s rates and terms apply when you use the Service over a cellular connection, including any roaming charges.".localized
            ),
            TermsSection(
                title: "13. Offline Play and Sync".localized,
                body: "The Service is designed to work offline during trips. Progress made offline is reconciled when your device reconnects, which can take time and can adjust results — for example, when duplicate or conflicting discoveries are resolved. Temporary differences between devices or players during sync are a normal part of the Service.".localized
            ),
            TermsSection(
                title: "14. Updates and Changes to the Service".localized,
                body: "We may add, change, or remove features, rebalance gameplay, fix exploits, and update the app over time. Some updates are required to keep playing, and outdated versions may stop working. We do not promise that any particular feature will remain available, and we may suspend or discontinue all or part of the Service.".localized
            ),
            TermsSection(
                title: "15. Suspension and Termination".localized,
                body: "We may suspend or terminate your access if you materially breach these Terms — including cheating, abuse of other players, or unlawful activity — or where necessary to protect the Service, our players, or our legal obligations. For serious violations we may act immediately; otherwise we will give notice and a reasonable opportunity to fix the problem where practical. You may stop using the Service at any time, and you may delete your account and associated data as described in our Privacy Policy. On termination, your license ends and access to virtual items and progression may be lost, without refund except where required by law or by the applicable app store’s policies.".localized
            ),
            TermsSection(
                title: "16. Disclaimers".localized,
                body: "The Service is provided “as is” and “as available”. To the fullest extent permitted by law, we disclaim all warranties, express or implied, including merchantability, fitness for a particular purpose, and non-infringement. We do not warrant uninterrupted or error-free operation, the accuracy of GPS or game data, or compatibility with every device. Some jurisdictions do not allow certain exclusions, so parts of this section may not apply to you.".localized
            ),
            TermsSection(
                title: "17. Limitation of Liability".localized,
                body: "To the fullest extent permitted by law, HammersTech will not be liable for indirect, incidental, special, consequential, punitive, or exemplary damages, or for lost profits, data, or goodwill. Our total liability for all claims relating to the Service will not exceed the greater of the amount you paid us in the 12 months before the claim or fifty U.S. dollars. Nothing in these Terms limits liability for death or personal injury caused by negligence, for fraud, or for anything else that cannot be excluded by law, and nothing limits non-waivable consumer rights.".localized
            ),
            TermsSection(
                title: "18. Indemnification".localized,
                body: "To the extent permitted by the laws of your jurisdiction, you agree to indemnify and hold harmless HammersTech and its officers, employees, and agents from claims, damages, and expenses (including reasonable attorneys’ fees) arising from your breach of these Terms, the content you submit, or your intentional misuse of the Service. This does not apply to the extent a claim arises from our own negligence or breach.".localized
            ),
            TermsSection(
                title: "19. App Store and Platform Terms".localized,
                body: "If you downloaded the app from the Apple App Store, these Terms are between you and HammersTech, not Apple. Apple has no obligation to provide maintenance or support for the app, and is not responsible for warranties, product claims, third-party intellectual property claims, or legal compliance relating to the app. If the app fails to conform to an applicable warranty, you may notify Apple for a refund of any purchase price; Apple has no other warranty obligations. Apple and its subsidiaries are third-party beneficiaries of these Terms and may enforce them. If the app becomes available through other platforms, such as Google Play, these Terms are likewise between you and HammersTech, not the platform provider, and the platform provider is not responsible for the app or its content. You represent that you are not located in a country subject to a U.S. government embargo and are not on any U.S. government list of prohibited or restricted parties.".localized
            ),
            TermsSection(
                title: "20. Governing Law and Disputes".localized,
                body: "These Terms are governed by the laws of the State of Connecticut, United States, excluding its conflict-of-law rules. Before filing a claim, you agree to contact us at support@roadtriproyale.com and work with us in good faith to resolve the dispute informally within 60 days. Either of us may bring an individual claim in small claims court where permitted. To the fullest extent permitted by law, disputes must be brought on an individual basis only — not as a plaintiff or class member in any class, consolidated, or representative proceeding — and any claim must be filed within one year after it arises. Other disputes will be resolved in the state or federal courts located in Connecticut, and you and HammersTech consent to their jurisdiction. If you live in a jurisdiction — including Canada or Mexico — whose mandatory consumer protection laws give you additional rights, or the right to bring proceedings in your local courts, nothing in this section takes those rights away.".localized
            ),
            TermsSection(
                title: "21. General Terms".localized,
                body: "If any provision of these Terms is found unenforceable, it will be modified to the minimum extent necessary and the rest will remain in effect. Our failure to enforce a provision is not a waiver. You may not assign these Terms; we may assign them as part of a merger, acquisition, or sale of assets. We are not responsible for delays or failures caused by events beyond our reasonable control. Provisions that by their nature should survive termination — including intellectual property, disclaimers, limitations of liability, indemnification, and dispute terms — survive. These Terms, together with the Privacy Policy, are the entire agreement between you and HammersTech about the Service.".localized
            ),
            TermsSection(
                title: "22. Changes to These Terms".localized,
                body: "We may update these Terms from time to time. If we make material changes, we will notify you through the app or by other reasonable means before they take effect, and we will update the date at the top of this page. Continued use of the Service after changes take effect means you accept the updated Terms. Previous versions are available on request.".localized
            ),
            TermsSection(
                title: "23. Contact Us".localized,
                body: "Questions about these Terms? Contact Hammers Tech LLC at support@roadtriproyale.com.".localized
            ),
        ]
    }

    var body: some View {
        AppBackgroundView {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Text("Terms of Service".localized)
                            .font(.system(.largeTitle, design: .rounded))
                            .fontWeight(.bold)
                            .foregroundStyle(Color.Theme.primaryBlue)
                            .accessibilityAddTraits(.isHeader)

                        Group {
                            if let lastUpdated = publishedText?.lastUpdated {
                                Text(lastUpdated)
                            } else {
                                Text("Last updated: December 20, 2026".localized)
                            }
                        }
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)

                        ForEach(shownSections) { section in
                            Text(section.title)
                                .font(.system(.headline, design: .rounded))
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.Theme.primaryBlue)
                                .padding(.top)
                                .accessibilityAddTraits(.isHeader)
                                .id(section.id)

                            Text(section.body)
                                .font(.system(.body, design: .rounded))
                                .foregroundStyle(Color.Theme.softBrown)
                        }
                    }
                    .padding()
                }
                .onAppear {
                    guard let scrollToSectionTitle else { return }
                    // A published text names the section by anchor: its title may differ.
                    let target = publishedText == nil
                        ? scrollToSectionTitle
                        : LegalDocumentAnchor.termsEligibility
                    proxy.scrollTo(target, anchor: .top)
                }
            }
        }
        .navigationTitle("Terms of Service".localized)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done".localized) {
                    dismiss()
                }
                .font(.system(.body, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
            }
        }
    }
}

/// Help & About's read-only copy of the safe-driving policy shown in onboarding.
/// Reuses `SafeDrivingPolicyBody` (same text, same translations) without the
/// onboarding acceptance checkbox or its "By continuing…" acknowledgement.
struct SafeDrivingGuidelinesView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        AppBackgroundView {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Safe Driving Guidelines".localized)
                        .font(.system(.largeTitle, design: .rounded))
                        .fontWeight(.bold)
                        .foregroundStyle(Color.Theme.primaryBlue)
                        .accessibilityAddTraits(.isHeader)

                    SafeDrivingPolicyBody(
                        onShowTerms: {},
                        onShowPrivacy: {},
                        showsAcknowledgement: false
                    )
                }
                .padding()
            }
        }
        .navigationTitle("Safe Driving Guidelines".localized)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done".localized) {
                    dismiss()
                }
                .font(.system(.body, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
            }
        }
    }
}

struct PrivacyView: View {
    @Environment(\.dismiss) private var dismiss

    /// COPPA F-8: see `TermsView.scrollToSectionTitle`.
    var scrollToSectionTitle: String?

    /// FR-103(c): a consent card's "Read this part of the Privacy Policy" opens its own
    /// section 12 subsection. Takes precedence over `scrollToSectionTitle` when both are set.
    var scrollToAnchor: ConsentScopePolicyAnchor?

    /// The section the child-consent copy references (Privacy Policy section 12).
    static var childrenSectionTitle: String {
        "12. Children".localized
    }

    /// SRS L133: see `TermsView.publishedTextOverride`.
    var publishedTextOverride: LegalDocumentText? = nil

    private var publishedText: LegalDocumentText? {
        publishedTextOverride ?? LegalDocumentProvider.shared.text(for: .privacyPolicy)
    }

    struct PolicySection: Identifiable {
        var id: String { publishedScrollId ?? anchor?.rawValue ?? title }
        let title: String
        let body: String
        /// Set on the section 12 subsections only; it is their scroll id.
        var anchor: ConsentScopePolicyAnchor? = nil
        /// SRS L133: the scroll id of a section of a published text.
        var publishedScrollId: String? = nil
    }

    /// The published text when the device holds a newer one, else the compiled text.
    private var shownSections: [PolicySection] {
        guard let publishedText else { return Self.sections }
        return publishedText.sections.map { section in
            PolicySection(
                title: section.title,
                body: section.bodyWithBullets,
                publishedScrollId: section.scrollId
            )
        }
    }

    /// One section 12 subsection per consent scope, in catalog order. Semantic keys rather
    /// than the sentence keys the rest of this document uses, on purpose: this is versioned
    /// consent text (`CONSENT_TEXT_VERSION`).
    struct ChildrenSubsection: Equatable {
        let anchor: ConsentScopePolicyAnchor
        let titleKey: String
        let bodyKey: String
    }

    static let childrenIntroBodyKey = "privacy.section12.intro.body"
    static let lastUpdatedKey = "privacy.last_updated"

    static let childrenSubsections: [ChildrenSubsection] = [
        ChildrenSubsection(anchor: .core, titleKey: "privacy.section12.core.title", bodyKey: "privacy.section12.core.body"),
        ChildrenSubsection(anchor: .analytics, titleKey: "privacy.section12.analytics.title", bodyKey: "privacy.section12.analytics.body"),
        ChildrenSubsection(anchor: .ads, titleKey: "privacy.section12.ads.title", bodyKey: "privacy.section12.ads.body"),
        ChildrenSubsection(anchor: .location, titleKey: "privacy.section12.location.title", bodyKey: "privacy.section12.location.body"),
        ChildrenSubsection(anchor: .crossFamily, titleKey: "privacy.section12.cross_family.title", bodyKey: "privacy.section12.cross_family.body"),
    ]

    /// The anchors the rendered section list actually registers as scroll ids
    /// (PrivacyPolicyAnchorTests pins this to every `ConsentScopePolicyAnchor`).
    static var sectionAnchors: [ConsentScopePolicyAnchor] {
        sections.compactMap(\.anchor)
    }

    static var sections: [PolicySection] {
        [
            PolicySection(
                title: "1. Who We Are".localized,
                body: "This Privacy Policy explains how Hammers Tech LLC (“HammersTech”, “we”, “us”) collects, uses, and shares information when you use the RoadTrip Royale app and related services (the “Service”). It applies wherever the Service is offered. If you have any questions or requests about your data, contact us at support@roadtriproyale.com.".localized
            ),
            PolicySection(
                title: "2. Information We Collect".localized,
                body: "Account information: a username and avatar, the dates your account was created, last changed, and last used, and — if you register — your email address and the date you signed up. Home place: on the age question we also ask your home country and your state or province (or that you live somewhere else). We save it with your profile, so that we can follow the age rules of the place where you live. If your birth month and year show that you are under 18 but not a child (under 13, or under 14 in Quebec), the app keeps the month and year you turn 18, on your phone and with your account on our servers, where no other player can read it. We use it to follow the rules for players under 18 until that month has passed, and delete it the next time you use the app after that month, or sooner if you delete your account. The month is saved from your answer when your account is made. After that, answering the age question again, on this phone or another, does not change it: only the creator or a captain of a family you are in can set you as a child, as under 18 (with the month you turn 18) or as 18 or older, and each change is recorded in our logs, without the month. The creator and captains of a family you ask to join, and the members of your family, can see whether you are marked as a child or as under 18 (shown as “Teen”), never the month. If you tell the app you are under 13 (under 14 if you live in Quebec), it reaches our servers only after a parent has given consent. On iOS 26.2 or later, if Apple tells the app that an age law applies to you, the app asks Apple, when you answer the age question, for the age range Apple has for you. Apple may ask you to share it. The app uses the answer only on your device, to confirm the age you give and to follow applicable laws. It does not keep the answer or send it to us. If Apple says you are younger than the age for an account of your own, the app asks you to check your birth month and year. If Apple says you are under 18 and younger than you said, the app follows Apple for an account made after that answer: it treats you as under 18 and keeps the month by which you will have turned 18 at the latest. If you play as a guest and tell the app you are that age or older, when you are online we create an account for you without an email address, and your gameplay data is stored on our servers under it. There is one exception: on a device where a child has entered a family share code or a transfer code, the app may create no new guest account, and a guest's play then stays on that device. This is different for a child who tells the app they are under that age: the app creates no account until the child enters a family share code or a transfer code from a parent, and the child's play stays on the device until a parent gives consent (see section 12), unless the child signs in to an account that already exists. If you sign in with Google or Apple, we receive basic profile details from that provider, such as your email address, which we store privately. Gameplay data: your trips, games, license plate discoveries, XP, achievements, ranks, cosmetics, and settings. Social data: the friends and family connections you create and the invitations you send or accept. Device and usage data: device model, operating system, app version, IP address, app identifiers, push notification tokens, analytics events, and crash reports. Purchase data: your subscription and purchase status from the app store and our purchase processor — we never receive your full payment card details. Players under 18: if you are under 18 and your account is not a child's account, we collect no analytics from your play, the location features start switched off, the app shows “Location in use” while it reads your location, and we send you no reminders to come back to the game. If you are under 18 and your home state is New York, the app shows you no ads.".localized
            ),
            PolicySection(
                title: "3. Location Data".localized,
                body: "With your permission, we collect your device’s location to show your position on the map, attribute discoveries during games, and record routes during active trips. A trip’s route is kept only on your device and is not sent to us. During an active trip, route recording can continue in the background while “Track my location during trips” in Privacy & Permissions and “Track my location during trip” in that trip’s Trip settings are both on. We save the time of each plate you find. We also save the approximate place (to about 100 meters), but only when “Save location when marking plates” is on both in Privacy & Permissions and in that trip’s Trip settings, location is allowed, and the phone knows where it is. The other players on that trip can see the time and, if it was saved, the place. When the app is first installed, the three location switches in Privacy & Permissions are on; for a player under 18 they start off and stay off until the player switches them on, and in a child’s session the app turns them off. Each trip’s own switches are in its Trip settings. Finds made in a child’s session never include the place (see section 12). Location is optional: you control it in your device settings, and core gameplay works without it. We do not use your precise location for advertising.".localized
            ),
            PolicySection(
                title: "4. Voice Input".localized,
                body: "If you use voice input to log plates, Apple’s speech recognition turns what you say into text on your device only: the app requires on-device recognition and will not start voice input on a device that cannot do it, so no audio is sent to Apple or to us. We keep the recognized result (for example, the region you named), not recordings of your voice. Voice input is optional and works only while you actively use it.".localized
            ),
            PolicySection(
                title: "5. Camera and Photos".localized,
                body: "The camera is used only to scan QR codes for Friends & Family invitations, and scans are processed on your device. With your permission, we can save shared trip images to your photo library. We do not read or collect your existing photos.".localized
            ),
            PolicySection(
                title: "6. How We Use Information".localized,
                body: "We use information to operate the Service and sync your progress across devices; to run multiplayer trips and Friends & Family features; to send push notifications you enable and service emails such as a welcome message; to understand usage and fix crashes so we can improve the app; to keep the game fair and secure, including preventing cheating and fraud; to show advertising in the free version; and to comply with legal obligations.".localized
            ),
            PolicySection(
                title: "7. How We Share Information".localized,
                body: "Service providers process data on our behalf: Google (Firebase authentication, database, cloud functions, analytics, crash reporting, push notifications, app settings, and checks that the app is genuine, plus Google Maps and AdMob advertising), Apple (sign-in, speech recognition, maps, delivery of push notifications, checks that the app is genuine, and the age range check described in section 2), RevenueCat (purchases), and Resend (service emails). Other players can see your username, avatar, and gameplay activity in trips you share with them, and in your friends and family groups. If you have a registered account, other registered players can also find you by your username, or by its first three or more letters, and then see your username and avatar; this search is always on, and children and guests never appear in it. A registered player can also read the public part of a registered account's profile, such as the badge and license style, lifetime totals, friend count, the home state or province given with the age, app settings such as notification choices and new-trip defaults, membership tags such as Founder, and the dates the account was created, signed up, last changed, and last used. Your email address can be used by other users to find you only if you turn that option on — it is off by default. We may disclose information when required by law, to protect our players or the Service, or as part of a merger, acquisition, or sale of assets. We do not sell your personal information.".localized
            ),
            PolicySection(
                title: "8. Advertising".localized,
                body: "The free version shows banner ads served by Google AdMob. Today all ads are non-personalized. Where the law requires it, we will ask for your consent before showing personalized ads, and you can limit ad personalization through your device settings. Purchasing a subscription removes ads.".localized
            ),
            PolicySection(
                title: "9. Data Retention and Deletion".localized,
                body: "We keep your account and game data until you delete your account, so your progress and shared trips keep working. If an account is not used for 36 months (1,095 days), we delete it, whatever the player's age. This includes guest accounts. For an account with no record of its last use, and for a sign-in record whose profile never reached our servers, we count the 36 months from the last sign-in or sign-in refresh that our sign-in service recorded for it; such a refresh can also happen when the app is only returned to while online. For every other account, an account counts as used when someone signs in to it, or when the app is started (not just returned to) on a device signed in to it and the date of that start reaches us. The app sends that date at once when the device is connected to the internet; otherwise the date can reach us later with a change to the profile. A child's play while it stays on the device does not count (see below). When you delete your account in the app, or a parent deletes their child's, we delete it from our servers right away. On our servers, a trip that only the deleted player played is deleted, with its games, finds, and settings; only an empty record holding a placeholder in place of the account stays, with no deletion date, so that the trip cannot be uploaded again. In every other trip the deleted player played (one that anyone else took part in or was invited to), their account is replaced with a placeholder (shown as “Former player”) and the location saved with their finds is removed. Another player's phone that already saved a finished trip may still show the player's name and the places of their finds on it. Such a trip, with its name and its finds, stays for the other players with no deletion date. A few internal records of such a trip, and of the other players' points from it, keep the deleted account's identifier in their names. We keep records that a child asked for consent (made each time the app sets up an account for a child who enters a family share code or a parent's transfer code), that consent was given, corrected, or withdrawn, that the follow-up notice was sent or that we stopped trying to send it, and that an account was deleted, for as long as we operate RoadTrip Royale, because they are our proof that we followed the law. They hold ID numbers for the accounts and the family, the choices made, dates, which version of our wording was shown, the month and year a child turns 13 (14 in Quebec), and technical details such as the phone model and app version (none in the record that a child asked for consent, or in the record that a child's account was deleted after the child turned down a family's invitation), but no names or contact details. Other records of activity in our systems are deleted after 12 months, and our server logs after 30 days. When a child who has no account yet enters a family share code, we set up a temporary account while we ask a parent for consent. If the request is declined, we delete the account at once; if that step fails, the nightly cleanup deletes it when it is more than 7 days old. If nobody answers in time (7 days for the family's adult, 72 hours for the consent email), our nightly cleanup deletes it, usually within a day after that time ends. The nightly cleanup also deletes any temporary account that is more than 7 days old and has no request waiting for an answer, for example after a wrong code. In each case the account stays while another request by the same child is still waiting for an answer. A child who was in a family before keeps the account they already have: a declined or unanswered request does not delete it, and the other time limits in this section apply to it. A transfer code from a parent also sets up a temporary account. We delete it as soon as the code has moved the child's account to the new device; otherwise the nightly cleanup deletes it once it is more than 7 days old. The consent link we email to the parent works for 72 hours. If nobody answers, our nightly cleanup deletes the request after the link stops working. If the family's adult declines, we delete it at once, and our nightly cleanup catches anything left. If the parent says yes, at least 24 hours later we send a follow-up notice (or stop trying, if it cannot be delivered) and remove every name, email address, and account identifier from the request; we delete what is left once the link would have expired. A child's nickname and avatar are removed from a request to join a family as soon as the request is decided or has waited 7 days with no answer; a request the family's adult has approved waits for the parent's answer to the consent email, or for the nightly cleanup after the 72-hour link stops working. The rest of a decided request (its status, dates, how it was made, and account identifiers) does not have a deletion date yet, but every request a person made is deleted when their account is deleted. Invitations and share codes are deleted 30 days after they expire. A transfer code is deleted when it is used, when a new code replaces it, or shortly after it expires (a transfer code expires 15 minutes after it is made). When an account is deleted, its invitations are deleted with it, and so is any transfer code that names it. If a parent removes a child from the family and chooses to keep the child's data, we delete it completely 12 months after the removal, unless the child rejoins a family or the parent deletes it sooner. If an adult marks a player who is already in the family as a child, and the player leaves the family before that adult confirms by email (for example because the link ran out, because the adult removed the player and chose to keep the data, because the player left the family, or because the family was deleted), the account is kept, but the 12 months do not apply to it. We delete such an account 36 months after the last use we recorded (after the player has left the family, the app records no further use unless a parent gives consent); our nightly job deletes a limited number of accounts each night, so this can come later. It can be deleted sooner: a player who signed up can delete it in the app, and a parent or guardian can ask us. A child's notification token is deleted when the child signs out on that device (unless the phone cannot read the stored token in time; it is then deleted in one of the other cases here) and when the account is deleted, and it is also deleted when a parent removes the child or the child's consent lapses. While there is no parent's consent (before it is given and after it ends), a child's play stays on that device and is not sent to our servers. If a parent later gives consent, the play saved on the device is sent then. Two cases are different: a child who signs in to an account that already exists (section 2), and a player whom an adult marks as a child, who stays in the family while we wait for that adult's email confirmation; that player's play is still sent to us and saved during that time (see section 12.1). Google still receives crash reports and an identifier for the app install from every session, including a child's. We collect them only to keep the app working: to find and fix crashes, to check that the app is genuine, and to deliver the app's settings. They are not used to contact anyone, to show ads, or to build a profile of a player. To make sure of that, the app removes account identifiers and email addresses from a crash report before it leaves the phone and attaches no name or account to it, and analytics and advertising stay off for a child and for any player whose age is not confirmed; analytics also stay off for every player the app treats as under 18. Google keeps crash reports for 90 days and then starts deleting them. It keeps the install identifier with no end date, because the app does not ask Google to delete it. While our account with our email provider, Resend, is open, Resend keeps the emails we send to a parent for 30 days, and its backups for 7 days. Emails sent to our support address, including a parent's request about their child, are deleted 12 months after the request is closed. Information stored only on your device is removed when you delete the app, with two exceptions: iOS keeps the app's sign-in on the device, and an iPhone backup you make may include a copy of a trip's route map. If you install the app again, it may offer a player who is not a child the same account. Deleting the app does not delete your account (see section 11). Our Data Retention Policy at www.roadtriproyale.com/retention lists each kind of information we keep, why we keep it, and when it is deleted.".localized
            ),
            PolicySection(
                title: "10. Your Rights and Choices".localized,
                body: "You can update your profile in the app, control location, microphone, camera, photo, and notification permissions in your device settings, and control whether others can find you by email in your privacy settings. Depending on where you live — including California, the EEA, the United Kingdom, and Canada — you may also have the right to access, correct, delete, or receive a copy of your personal data, to object to or restrict certain processing, to withdraw consent, and not to be discriminated against for exercising your rights. To exercise any of these rights, use the in-app controls or contact us at support@roadtriproyale.com. You may also lodge a complaint with your local data protection authority.".localized
            ),
            PolicySection(
                title: "11. Account Deletion".localized,
                body: "You can delete your account and associated data from within the app in Settings; a deletion in the app happens right away. A guest account has no email address, so a guest deletes it in the app: Settings, then Profile, then Delete Account. A child whose account was made with a family share code, and a guest whom an adult marked as a child, cannot delete the account alone, also while a request is waiting and after leaving a family. While a child is in a family, that family's creator and captains can delete the child's account in the app under Family settings, while the phone is online. After the child has left the family, the adult who gave consent in the app (by approving the child, or by marking a family member as a child) and then confirmed by email may still be able to delete it there, if that adult is still the creator or a captain of that family. In every case, the child's parent or guardian can ask us by email. You can also email support@roadtriproyale.com from the email address on your account. If you ask by email, we delete the account within 30 days of confirming that the request comes from the account's owner or the child's parent. Deleting the app from your device does not by itself delete data already synced to your account.".localized
            ),
            PolicySection(
                title: "12. Children".localized,
                body: childrenIntroBodyKey.localized
            ),
        ] + childrenSubsections.map { subsection in
            PolicySection(
                title: subsection.titleKey.localized,
                body: subsection.bodyKey.localized,
                anchor: subsection.anchor
            )
        } + [
            PolicySection(
                title: "13. Security".localized,
                body: "We protect your information with technical and organizational safeguards, including encryption in transit, authenticated access, and server-side security rules. No system is perfectly secure. If a breach affects your personal data, we will notify you as required by applicable law.".localized
            ),
            PolicySection(
                title: "14. International Transfers".localized,
                body: "We are based in the United States, and your information is processed in the United States and in the locations of our service providers. Where your country’s law requires safeguards for transferring data abroad — such as the European Commission’s Standard Contractual Clauses — we or our providers rely on appropriate transfer mechanisms.".localized
            ),
            PolicySection(
                title: "15. Changes to This Policy".localized,
                body: "We may update this Privacy Policy from time to time. If we make material changes, we will notify you through the app or by other reasonable means before they take effect, and we will update the date at the top of this page. Previous versions are available on request.".localized
            ),
            PolicySection(
                title: "16. Contact Us".localized,
                body: "Questions or requests about privacy? Contact Hammers Tech LLC at support@roadtriproyale.com.".localized
            ),
        ]
    }

    var body: some View {
        AppBackgroundView {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Text("Privacy Policy".localized)
                            .font(.system(.largeTitle, design: .rounded))
                            .fontWeight(.bold)
                            .foregroundStyle(Color.Theme.primaryBlue)
                            .accessibilityAddTraits(.isHeader)

                        Text(publishedText?.lastUpdated ?? Self.lastUpdatedKey.localized)
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Color.Theme.softBrown)

                        ForEach(shownSections) { section in
                            Text(section.title)
                                .font(.system(.headline, design: .rounded))
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.Theme.primaryBlue)
                                .padding(.top)
                                .accessibilityAddTraits(.isHeader)
                                .id(section.id)

                            Text(section.body)
                                .font(.system(.body, design: .rounded))
                                .foregroundStyle(Color.Theme.softBrown)
                        }
                    }
                    .padding()
                }
                .onAppear {
                    if let scrollToAnchor {
                        proxy.scrollTo(scrollToAnchor.rawValue, anchor: .top)
                    } else if let scrollToSectionTitle {
                        // A published text names the section by anchor: its title may differ.
                        let target = publishedText == nil
                            ? scrollToSectionTitle
                            : LegalDocumentAnchor.privacyChildren
                        proxy.scrollTo(target, anchor: .top)
                    }
                }
            }
        }
        .navigationTitle("Privacy Policy".localized)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done".localized) {
                    dismiss()
                }
                .font(.system(.body, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
            }
        }
    }
}

// MARK: - Previews

#Preview("Help & About") {
    NavigationStack {
        HelpAboutView()
    }
}

// F-35(a): the shared coordinator's fail-closed default posture is `.unresolved`,
// which suppresses unmanaged exits — so a plain preview renders the child-gated rows.
#Preview("Help & About — child session") {
    HelpAboutView()
}

#Preview("Acknowledgements") {
    NavigationStack {
        AcknowledgementsView()
    }
}

#Preview("Terms of Service") {
    NavigationStack {
        TermsView()
    }
}

#Preview("Safe Driving Guidelines") {
    NavigationStack {
        SafeDrivingGuidelinesView()
    }
}

#Preview("Privacy Policy") {
    NavigationStack {
        PrivacyView()
    }
}

#Preview("Terms of Service — published text") {
    NavigationStack {
        TermsView(publishedTextOverride: LegalDocumentText(
            lastUpdated: "Last updated: January 15, 2027",
            sections: [
                LegalDocumentSection(id: "1", title: "1. Acceptance of These Terms", body: "A published text replaces the compiled one."),
                LegalDocumentSection(id: "2", anchor: LegalDocumentAnchor.termsEligibility, title: "2. Eligibility and Age Requirements", body: "You must be at least 13 years old.", bullets: ["First point.", "Second point."]),
            ]
        ))
    }
}

#Preview("Safe Driving Guidelines — published text") {
    NavigationStack {
        ScrollView {
            SafeDrivingPolicyBody(
                onShowTerms: {},
                onShowPrivacy: {},
                showsAcknowledgement: false,
                publishedTextOverride: LegalDocumentText(
                    lastUpdated: nil,
                    sections: [
                        LegalDocumentSection(id: "intro", title: "Keep Road Trips Fun — And Safe", body: "A published text replaces the compiled one."),
                        LegalDocumentSection(id: "driver", title: "If you're the driver:", bullets: ["Let a passenger handle the app.", "Pull over safely first."]),
                        LegalDocumentSection(id: "closing", body: "Nothing in the game is worth risking your safety."),
                    ]
                )
            )
            .padding()
        }
    }
}

#Preview("Privacy Policy — opened at 12.3") {
    NavigationStack {
        PrivacyView(scrollToAnchor: .ads)
    }
}
