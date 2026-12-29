//
//  AvatarCustomizationStore.swift
//  LicensePlateApp
//
//  Whether the player has saved a change to their avatar on this account (achievement
//  `avatar_custom`). The server cannot tell: a new account gets a random avatar, so the app sends
//  this as a hint with the unlock. UserDefaults, one flag per player, moved with the local identity.
//

import Combine
import Foundation

@MainActor
final class AvatarCustomizationStore: ObservableObject {

    static let shared = AvatarCustomizationStore()

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func isCustomized(userId: String) -> Bool {
        !userId.isEmpty && defaults.bool(forKey: key(userId))
    }

    /// Call after a save. Saving the avatar the player already had is no change.
    func noteSaved(userId: String, previousAvatarId: String?, newAvatarId: String?) {
        guard !userId.isEmpty, let newAvatarId, newAvatarId != previousAvatarId,
              !isCustomized(userId: userId) else { return }
        defaults.set(true, forKey: key(userId))
        objectWillChange.send()
    }

    func rebind(from previousUserId: String, to newUserId: String) {
        guard isCustomized(userId: previousUserId), !newUserId.isEmpty, previousUserId != newUserId else { return }
        defaults.set(true, forKey: key(newUserId))
        reset(userId: previousUserId)
    }

    func reset(userId: String) {
        defaults.removeObject(forKey: key(userId))
    }

    private func key(_ userId: String) -> String {
        "avatarCustomized.\(userId)"
    }
}
