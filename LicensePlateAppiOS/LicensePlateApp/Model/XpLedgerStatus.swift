//
//  XpLedgerStatus.swift
//  LicensePlateApp
//

import Foundation

enum XpLedgerStatus: String, Codable, CaseIterable, Sendable {
    case provisional = "provisional"
    case final = "final"
    case voided = "voided"
}

extension XpLedgerStatus {
    /// Player-facing label for the game progression panel's ledger list.
    var localizedLabel: String {
        switch self {
        case .provisional: return "tripSummary.xp_recap.state.provisional".localized
        case .final: return "tripSummary.xp_recap.state.final".localized
        case .voided: return "xp_ledger.status.voided".localized
        }
    }
}
