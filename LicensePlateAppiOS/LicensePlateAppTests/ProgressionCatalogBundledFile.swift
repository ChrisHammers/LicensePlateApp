//
//  ProgressionCatalogBundledFile.swift
//  LicensePlateAppTests
//
//  The shipped ProgressionCatalog.v1.json, read without the loader's fallback.
//

import Foundation
@testable import LicensePlateApp

extension ProgressionCatalog {
    /// Traps with the loader's reason when the shipped file is broken.
    static let bundledFile: ProgressionCatalog = try! ProgressionCatalogLoader.loadBundledOrThrow()
}
