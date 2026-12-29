//
//  AppBackgroundStore.swift
//  LicensePlateApp
//
//  The app background each player picked. It belongs to the player, not the phone: one UserDefaults
//  value per player id, never sent to the server. With nobody active, or a stored background the
//  player does not have, the default shows.
//

import Combine
import Foundation

@MainActor
final class AppBackgroundStore: ObservableObject {

    static let shared = AppBackgroundStore()

    @Published private(set) var selected: AppBackgroundStyle = .fallback
    private(set) var activeUserId: String?

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Call when the player on this phone changes; nil after a sign-out.
    func setActiveUser(_ userId: String?) {
        activeUserId = userId.flatMap { $0.isEmpty ? nil : $0 }
        reload()
    }

    /// Keeps the active player's choice; refused when they do not have the background.
    @discardableResult
    func select(_ style: AppBackgroundStyle, grants: ProgressionItemGrants) -> Bool {
        guard let activeUserId, style.isOwned(grants: grants) else { return false }
        defaults.set(style.rawValue, forKey: key(activeUserId))
        reload()
        return true
    }

    /// Drops a stored background the player does not have, once their progression is known.
    func reconcile(userId: String, grants: ProgressionItemGrants) {
        guard userId == activeUserId, grants.isProgressionKnown, !selected.isOwned(grants: grants) else { return }
        reset(userId: userId)
    }

    /// The local player got a new id (a guest who signs up): the choice moves with them.
    func rebind(from previousUserId: String, to newUserId: String) {
        guard !previousUserId.isEmpty, !newUserId.isEmpty, previousUserId != newUserId,
              let stored = defaults.string(forKey: key(previousUserId)) else { return }
        if defaults.string(forKey: key(newUserId)) == nil {
            defaults.set(stored, forKey: key(newUserId))
        }
        defaults.removeObject(forKey: key(previousUserId))
        reload()
    }

    func reset(userId: String) {
        defaults.removeObject(forKey: key(userId))
        reload()
    }

    private func reload() {
        let stored = activeUserId
            .flatMap { defaults.string(forKey: key($0)) }
            .flatMap(AppBackgroundStyle.init(rawValue:)) ?? .fallback
        // Every screen draws the background: publish real changes only.
        if stored != selected { selected = stored }
    }

    private func key(_ userId: String) -> String { "appBackground.\(userId)" }
}
