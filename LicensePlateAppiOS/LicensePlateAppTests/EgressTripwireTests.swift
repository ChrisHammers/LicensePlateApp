//
//  EgressTripwireTests.swift
//  LicensePlateAppTests
//
//  COPPA F-62 slice S2 (v4 FR-102(f), FR-107): nothing may send data off the device without
//  a registered channel.
//
//  1. Every SPM product linked into the app target is covered by a channel, and each
//     product's vendor equals that channel's recipient.
//  2. Every `import` / `canImport` module in the app sources is a channel's module or a
//     reasoned non-egress module.
//  3. Every app source file that opens a share sheet, clipboard, photo library, URL or
//     review prompt is some channel's export source file.
//  4. The scanner flags synthetic offenders (self-test).
//  5. Adversarial declared-class pins: gameplay payload keys, Crashlytics, on-device speech,
//     the Settings-only links, and the declaration-only channels.
//
//  These are tripwires, not proofs: an SDK's own transitive networking is invisible here.
//  Build-machine-only by nature: they read project.pbxproj and the sources via #filePath.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct EgressTripwireTests {

    // MARK: - Paths

    static let iosDir = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    static let appDir = iosDir.appendingPathComponent("LicensePlateApp")
    static let pbxprojURL = iosDir.appendingPathComponent("LicensePlateApp.xcodeproj/project.pbxproj")
    static let payloadKeysURL = iosDir.appendingPathComponent("functions/src/payloadKeys.ts")

    /// Every Swift source of the app target, keyed by its path relative to `LicensePlateApp/`.
    static func appSources() throws -> [String: String] {
        let root = appDir.standardizedFileURL.path + "/"
        guard let walker = FileManager.default.enumerator(at: appDir, includingPropertiesForKeys: nil) else {
            return [:]
        }
        var sources: [String: String] = [:]
        for case let url as URL in walker where url.pathExtension == "swift" {
            let path = url.standardizedFileURL.path
            let relative = path.hasPrefix(root) ? String(path.dropFirst(root.count)) : path
            sources[relative] = try String(contentsOf: url, encoding: .utf8)
        }
        return sources
    }

    // MARK: - The scanner (pure)

    @MainActor
    enum Scanner {
        static let exportPatterns = [
            "ShareLink", "UIActivityViewController", "ShareSheet(", "openURL(", "\\.openURL",
            "UIApplication.shared.open(", "UIPasteboard", "PHPhotoLibrary",
            "PHAssetChangeRequest", "SKStoreReviewController", "requestReview",
            "UIImageWriteToSavedPhotosAlbum", "UISaveVideoAtPathToSavedPhotosAlbum", "fileExporter(",
            "UIDocumentInteractionController", "UIDocumentPickerViewController", ".draggable(", ".onDrag",
        ] + networkAPIs
        /// Network APIs reachable through modules filed as non-egress (Foundation, Network,
        /// CoreLocation). No app source uses one today; `nonEgressModuleReasonsHold` pins that.
        static let networkAPIs = ["URLSession", "URLRequest", "NWConnection", "NWListener", "NWBrowser", "CLGeocoder"]
        /// Regex export shapes: SwiftUI `Link(` in any argument order, and a markdown link in
        /// a `Text` literal (rendered as a tappable link).
        static let exportRegexes = [#"\bLink\s*\("#, #"\]\((?:https?|mailto|tel|sms):"#]
        static let settingsOpen = "UIApplication.shared.open("
        /// The one Settings-open shape: the opened value is the identifier just bound from
        /// the Settings URL string.
        static let settingsOpenShape =
            #"if let (\w+) = URL\(string: UIApplication\.openSettingsURLString\) \{\s*UIApplication\.shared\.open\(\1\)"#

        static func matches(_ pattern: String, in text: String, group: Int = 1) -> [String] {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else {
                return []
            }
            let range = NSRange(text.startIndex..., in: text)
            return regex.matches(in: text, range: range).compactMap {
                Range($0.range(at: group), in: text).map { String(text[$0]) }
            }
        }

        static func importedModules(in source: String) -> Set<String> {
            let imports = matches(
                #"^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|package|internal|fileprivate|private)\s+)?import\s+(?:(?:typealias|struct|class|enum|protocol|let|var|func)\s+)?([A-Za-z_][A-Za-z0-9_]*)"#,
                in: source
            )
            let conditional = matches(#"canImport\(\s*([A-Za-z_][A-Za-z0-9_]*)"#, in: source)
            return Set(imports + conditional)
        }

        static func exportHits(in source: String) -> [String] {
            exportPatterns.filter { source.contains($0) }
                + exportRegexes.filter { !matches($0, in: source, group: 0).isEmpty }
        }

        /// A `UIApplication.shared.open(` that is not the exact Settings-open shape.
        static func hasNonSettingsOpen(in source: String) -> Bool {
            source.components(separatedBy: settingsOpen).count - 1
                != matches(settingsOpenShape, in: source, group: 0).count
        }

        /// Everything wrong with one source file, judged against the registry.
        static func findings(source: String, relativePath: String) -> [String] {
            let allowedModules = EgressRegistry.coveredModules.union(EgressRegistry.nonEgressModules.keys)
            var findings = importedModules(in: source).subtracting(allowedModules).sorted().map {
                "\(relativePath): module \($0) is in no channel and not in nonEgressModules"
            }
            let hits = exportHits(in: source)
            let owners = EgressRegistry.channels.filter { $0.exportSourceFiles.contains(relativePath) }
            if !hits.isEmpty, owners.isEmpty {
                findings.append("\(relativePath): \(hits) but no channel lists the file")
            }
            if owners.contains(where: { $0.channelId == OSSettingsLinkChannel.channelId }) {
                // A Settings-link file may only open the Settings URL.
                let other = hits.filter { $0 != settingsOpen }
                let onlySettings = owners.count == 1
                if onlySettings, !other.isEmpty {
                    findings.append("\(relativePath): \(other) in a Settings-link-only file")
                }
                if hasNonSettingsOpen(in: source) {
                    findings.append("\(relativePath): open( of something other than the Settings URL")
                }
            }
            return findings
        }
    }

    // MARK: - 1. SPM products

    /// Product names linked into every non-test target (the app today; an extension or
    /// widget later), resolved through the XCSwiftPackageProductDependency section (not the
    /// comments).
    static func linkedAppProducts() throws -> [String] {
        let pbx = try String(contentsOf: pbxprojURL, encoding: .utf8)
        var nameById: [String: String] = [:]
        let entry = try NSRegularExpression(
            pattern: #"([0-9A-Z]{24}) /\* [^*]* \*/ = \{\s*isa = XCSwiftPackageProductDependency;[^}]*?productName = "?([^";]+)"?;"#,
            options: [.dotMatchesLineSeparators]
        )
        for match in entry.matches(in: pbx, range: NSRange(pbx.startIndex..., in: pbx)) {
            guard let id = Range(match.range(at: 1), in: pbx), let name = Range(match.range(at: 2), in: pbx) else { continue }
            nameById[String(pbx[id])] = String(pbx[name])
        }
        let targets = pbx.components(separatedBy: "isa = PBXNativeTarget;").dropFirst()
        var products: [String] = []
        var appCount = 0
        for target in targets {
            let productType = try #require(Scanner.matches(#"productType = "([^"]+)";"#, in: target).first)
            // Unit- and UI-test bundles link nothing into the shipped app.
            if productType.contains("test") { continue }
            if productType == "com.apple.product-type.application" { appCount += 1 }
            guard let blockStart = target.range(of: "packageProductDependencies = (") else { continue }
            let rest = target[blockStart.upperBound...]
            let block = rest[..<(rest.range(of: ");")?.lowerBound ?? rest.endIndex)]
            let ids = Scanner.matches(#"([0-9A-Z]{24})"#, in: String(block))
            products += try ids.map { try #require(nameById[$0], "unresolved product id \($0)") }
        }
        #expect(appCount == 1, "expected one application target")
        return products
    }

    @Test func everyLinkedProductIsCoveredAndViceVersa() throws {
        let linked = try Self.linkedAppProducts()
        #expect(!linked.isEmpty, "the pbxproj parser found no products; it is broken, not the registry")
        #expect(Set(linked) == EgressRegistry.coveredSDKProducts)
        #expect(Set(EgressRegistry.productVendor.keys) == EgressRegistry.coveredSDKProducts)
    }

    @Test func everyProductsVendorIsItsChannelsRecipient() {
        for channel in EgressRegistry.channels {
            for product in channel.sdkProducts {
                #expect(EgressRegistry.productVendor[product] == channel.recipient, "\(product) in \(channel.channelId)")
            }
        }
    }

    // MARK: - 2. Modules

    @Test func everyImportedModuleIsRegistered() throws {
        let sources = try Self.appSources()
        #expect(sources.count > 100, "the source walk found too few files; it is broken")
        let allowed = EgressRegistry.coveredModules.union(EgressRegistry.nonEgressModules.keys)
        for (path, source) in sources.sorted(by: { $0.key < $1.key }) {
            let unregistered = Scanner.importedModules(in: source).subtracting(allowed)
            #expect(unregistered.isEmpty, "\(path): \(unregistered.sorted())")
        }
    }

    @Test func nonEgressModulesHaveReasonsAndDoNotOverlapChannels() {
        for (module, reason) in EgressRegistry.nonEgressModules {
            #expect(!reason.trimmingCharacters(in: .whitespaces).isEmpty, "\(module)")
            #expect(!EgressRegistry.coveredModules.contains(module), "\(module) is both a channel module and non-egress")
        }
        // Photos belongs to trip_summary_photo_save.
        #expect(EgressRegistry.nonEgressModules["Photos"] == nil)
        #expect(TripSummaryPhotoSaveChannel.modules.contains("Photos"))
    }

    /// The Foundation, Network and CoreLocation reasons hold: no app source makes a network
    /// request or a geocoding call through them.
    @Test func nonEgressModuleReasonsHold() throws {
        let sources = try Self.appSources()
        for (path, source) in sources.sorted(by: { $0.key < $1.key }) {
            let hits = Scanner.networkAPIs.filter { source.contains($0) }
            #expect(hits.isEmpty, "\(path): \(hits); register a channel and update nonEgressModules")
        }
    }

    // MARK: - 3. Export surfaces

    @Test func everyExportSurfaceFileBelongsToAChannel() throws {
        let sources = try Self.appSources()
        for (path, source) in sources.sorted(by: { $0.key < $1.key }) {
            let findings = Scanner.findings(source: source, relativePath: path)
            #expect(findings.isEmpty, "\(findings)")
        }
    }

    @Test func everyListedExportSourceFileExists() throws {
        let sources = try Self.appSources()
        for channel in EgressRegistry.channels {
            for file in channel.exportSourceFiles {
                #expect(sources[file] != nil, "\(channel.channelId): \(file) does not exist")
            }
        }
    }

    // MARK: - 4. Scanner self-test

    @Test func scannerFlagsSyntheticOffenders() {
        let path = "Synthetic/Offender.swift"
        #expect(!Scanner.findings(source: "import Alamofire\n", relativePath: path).isEmpty)
        #expect(!Scanner.findings(source: "@preconcurrency import Alamofire\n", relativePath: path).isEmpty)
        #expect(!Scanner.findings(source: "#if canImport(Alamofire)\n#endif\n", relativePath: path).isEmpty)
        #expect(!Scanner.findings(source: "internal import Alamofire\n", relativePath: path).isEmpty)
        #expect(!Scanner.findings(source: "@preconcurrency public import Alamofire\n", relativePath: path).isEmpty)
        for offender in [
            "Link(\"Help\", destination: url)", "Link(destination: url) { Text(\"x\") }",
            "Text(\"See [terms](https://x.example)\")", "UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)",
            "UISaveVideoAtPathToSavedPhotosAlbum(path, nil, nil, nil)", ".fileExporter(isPresented: $x, document: d, contentType: .json) { _ in }",
            "UIDocumentInteractionController(url: url)", "UIDocumentPickerViewController(forExporting: [url])",
            ".draggable(uid)", ".onDrag { NSItemProvider(object: uid as NSString) }", "CLGeocoder().reverseGeocodeLocation(loc) { _, _ in }",
            "URLSession.shared.dataTask(with: url)", "var r = URLRequest(url: url)", "NWConnection(host: h, port: p, using: .tcp)",
        ] {
            #expect(!Scanner.findings(source: offender, relativePath: path).isEmpty, "\(offender)")
        }
        #expect(Scanner.exportHits(in: "NavigationLink(destination: v) { }\nShareLinkStyle()").count == 1, "only ShareLink, not Link(")
        #expect(!Scanner.findings(source: "ShareLink(item: url) { Text(\"x\") }", relativePath: path).isEmpty)
        #expect(!Scanner.findings(source: "UIPasteboard.general.string = uid", relativePath: path).isEmpty)
        let rogueOpen = "UIApplication.shared.open(URL(string: \"https://x?uid=\")!)"
        #expect(!Scanner.findings(source: rogueOpen, relativePath: path).isEmpty)
        // Even inside a Settings-link file, an open( of another URL is flagged.
        #expect(!Scanner.findings(source: rogueOpen, relativePath: "Views/Trips/LicensePlateGameView.swift").isEmpty)
        // And the clean shapes pass.
        #expect(Scanner.findings(source: "import SwiftUI\nimport FirebaseFirestore\n", relativePath: path).isEmpty)
        let settings = "if let url = URL(string: UIApplication.openSettingsURLString) {\n    UIApplication.shared.open(url)\n}"
        #expect(Scanner.findings(source: settings, relativePath: "Views/Trips/LicensePlateGameView.swift").isEmpty)
        // A second open( right after a Settings open, or one after a comment naming the
        // Settings URL, is not the Settings shape.
        #expect(Scanner.hasNonSettingsOpen(in: settings + "\nUIApplication.shared.open(other)"))
        #expect(Scanner.hasNonSettingsOpen(in: "// UIApplication.openSettingsURLString\nUIApplication.shared.open(other)"))
        #expect(Scanner.hasNonSettingsOpen(in: "if let url = URL(string: UIApplication.openSettingsURLString) {\n    UIApplication.shared.open(other)\n}"))
    }

    // MARK: - 5. Adversarial declared-class pins

    /// gameplay_sync: the fixture classifies every key `functions/src/payloadKeys.ts` lets a
    /// client send, each class is declared by the channel, and the location keys are exactly
    /// the keys the plan's redaction withholds.
    @Test func gameplayPayloadKeysMatchTheDeclaredClasses() throws {
        let ts = try String(contentsOf: Self.payloadKeysURL, encoding: .utf8)
        func block(from start: String, to end: String) throws -> String {
            let open = try #require(ts.range(of: start), "\(start)")
            let rest = ts[open.upperBound...]
            let close = try #require(rest.range(of: end), "\(end)")
            return String(rest[..<close.lowerBound])
        }
        let pk = try block(from: "export const PK = {", to: "} as const;")
        var valueByName: [String: String] = [:]
        let pairs = try NSRegularExpression(pattern: #"^\s*(\w+):\s*"([^"]+)""#, options: [.anchorsMatchLines])
        for match in pairs.matches(in: pk, range: NSRange(pk.startIndex..., in: pk)) {
            guard let name = Range(match.range(at: 1), in: pk), let value = Range(match.range(at: 2), in: pk) else { continue }
            valueByName[String(pk[name])] = String(pk[value])
        }
        #expect(!valueByName.isEmpty, "the PK parser found nothing; it is broken")

        let coarse = try block(from: "export const COARSE_LOCATION_PAYLOAD_KEYS", to: "];")
        let allowlist = try block(from: "export const PAYLOAD_ALLOWLIST_BY_EVENT_KIND", to: "\n};")
        let coarseNames = Scanner.matches(#"PK\.(\w+)"#, in: coarse)
        var allowedNames = Scanner.matches(#"PK\.(\w+)"#, in: allowlist)
        if allowlist.contains("...COARSE_LOCATION_PAYLOAD_KEYS") { allowedNames += coarseNames }
        let locationKeys = try Set(coarseNames.map { try #require(valueByName[$0], "PK.\($0)") })
        let allowedKeys = try Set(allowedNames.map { try #require(valueByName[$0], "PK.\($0)") })
        #expect(!allowedKeys.isEmpty)

        let fixture = try EgressRegistryParityTests.loadFixture()
        #expect(Set(fixture.gameplayPayloadKeyClasses.keys) == allowedKeys)
        var locationClassified: Set<String> = []
        for (key, raw) in fixture.gameplayPayloadKeyClasses {
            let piClass = try #require(PIClass(rawValue: raw), "\(key): \(raw)")
            #expect(GameplaySyncChannel.declaredClasses.contains(piClass), "\(key): \(raw) not declared")
            if piClass == .preciseLocation { locationClassified.insert(key) }
        }
        #expect(locationClassified == locationKeys)
        #expect(GameplaySyncChannel.plan(for: .childDirected, scopes: .child([.core])) == .redacted([.preciseLocation]))
    }

    /// Crashlytics: the one record call sends the sanitized error and context.
    @Test func crashlyticsSendsOnlyTheSanitizedRecord() throws {
        let sources = try Self.appSources()
        let callers = sources.filter { $0.value.contains("Crashlytics.crashlytics()") }.map(\.key)
        #expect(callers == ["Services/CrashReportingService.swift"])
        let source = try #require(sources["Services/CrashReportingService.swift"])
        #expect(source.contains("Crashlytics.crashlytics().record(error: outgoing.error, userInfo: [\"context\": outgoing.context])"))
        let uid = "Xk3mP9qR2sT7vW1yZ4bC6dF8gH0j"
        let outgoing = CrashReportingService.outgoingRecord(
            error: NSError(domain: "D", code: 1, userInfo: [NSLocalizedDescriptionKey: "users/\(uid)"]),
            context: "member \(uid)"
        )
        #expect(!outgoing.context.contains(uid))
        #expect(!outgoing.error.localizedDescription.contains(uid))
        #expect(CrashlyticsChannel.declaredClasses.contains(.freeText))
    }

    /// on_device_speech: recognition is required to stay on the device.
    @Test func speechRecognitionStaysOnDevice() throws {
        let sources = try Self.appSources()
        let setters = sources.filter { $0.value.contains("requiresOnDeviceRecognition") }
        #expect(!setters.isEmpty)
        for (path, source) in setters {
            #expect(!source.contains("requiresOnDeviceRecognition = false"), "\(path)")
        }
        #expect(sources["Services/SpeechRecognizer.swift"]?.contains("request.requiresOnDeviceRecognition = true") == true)
        // `requiresOnDeviceRecognition` defaults to false, so every request must be built in
        // SpeechRecognizer.swift and go straight through `configureRequest`.
        let construction = #"\bSF\w*RecognitionRequest\s*\("#
        let builders = sources.filter { !Scanner.matches(construction, in: $0.value, group: 0).isEmpty }.map(\.key)
        #expect(builders == ["Services/SpeechRecognizer.swift"])
        let speech = try #require(sources["Services/SpeechRecognizer.swift"])
        #expect(Scanner.matches(construction, in: speech, group: 0).count == 1)
        let built = try #require(speech.range(of: #"\bSF\w*RecognitionRequest\s*\("#, options: .regularExpression))
        let after = speech[built.upperBound...]
        let nextConfigure = after.range(of: "Self.configureRequest(recognitionRequest)")
        let nextTask = after.range(of: "recognitionTask(")
        #expect(nextConfigure != nil && (nextTask == nil || nextConfigure!.lowerBound < nextTask!.lowerBound))
        #expect(OnDeviceSpeechChannel.declaredClasses.isEmpty)
        #expect(OnDeviceSpeechChannel.recipient == EgressRecipient.none)
    }

    /// os_settings_link: every open( in its files targets the Settings URL.
    @Test func settingsLinkFilesOnlyOpenSettings() throws {
        let sources = try Self.appSources()
        for file in OSSettingsLinkChannel.exportSourceFiles {
            let source = try #require(sources[file], "\(file)")
            #expect(source.contains(Scanner.settingsOpen), "\(file) no longer opens Settings; drop it from the channel")
            #expect(!Scanner.hasNonSettingsOpen(in: source), "\(file)")
        }
    }

    /// Declaration-only channels: listed here so nobody mistakes them for gated. Their plan
    /// is `permitted` in every context and no code reads it.
    static let declarationOnly: [String] = [
        "firestore_profile_writes",
        "cloud_functions_callables",
        "firebase_auth_sign_in",
        "family_share_code_export",
        "device_transfer_code_clipboard",
        "consent_policy_links",
    ]

    @Test func declarationOnlyChannelsArePermittedEverywhere() throws {
        for id in Self.declarationOnly {
            let channel = try #require(EgressRegistry.channel(id: id), "\(id)")
            for (key, context) in EgressRegistry.snapshotContexts {
                #expect(channel.plan(for: context) == .permitted, "\(id) at \(key)")
            }
        }
    }
}
