//
//  FieldLengthLimit.swift
//  LicensePlateApp
//

import Foundation

/// The longest names the app takes, in characters: one place for the numbers the name fields
/// stop at (`stopsAtLength`) and the checks behind them (SRS L147).
enum NameLengthLimit {
    /// The Firestore rule `isValidUserNameFormat` says `{3,24}`; `UsernameValidation` checks it.
    static let userName = UsernameValidation.maxLength
    /// The Firestore rule on a family rename says 80; `FamilyRepository.updateFamilyName`
    /// checks it. The `createFamily` callable has no limit of its own.
    static let familyName = 80
    /// Owner 2026-12-31: 40. Only the app's two trip-name fields stop at it. Nothing on the
    /// server checks a trip name, and it cannot refuse one: a trip can be started offline (SRS
    /// L146: the server shortens a longer name, after MVP). The name the app gives a trip when
    /// the field is left empty, a date and a time, is 21 to 24 characters in the app's three
    /// languages.
    static let tripName = 40
}

/// What a text field with a longest length keeps of the text it is given, and whether it shows
/// its red notice (SRS L147, owner 2026-12-31: "stop it at 24 and do a little red helper label
/// that goes away when less"; his choice B: the red shows only after a character was refused).
///
/// The field never holds more than `maxLength` characters. The notice starts when a typed or
/// pasted text was cut, stays while the field is full, and ends as soon as the text is shorter
/// than `maxLength`. A text typed to exactly `maxLength` and left there shows no notice: it is
/// valid. Characters are counted as `UsernameValidation.failure(for:)` counts them.
struct FieldLengthLimit: Equatable {
    let text: String
    let showsNotice: Bool

    static func apply(to raw: String, noticeShown: Bool, maxLength: Int) -> FieldLengthLimit {
        if raw.count > maxLength {
            return FieldLengthLimit(text: String(raw.prefix(maxLength)), showsNotice: true)
        }
        return FieldLengthLimit(text: raw, showsNotice: noticeShown && raw.count == maxLength)
    }

    /// Whether a save button may take `text`: false only when the field has a longest length
    /// and the text is over it. The field stops the typing, so this is true in normal use; it
    /// is false for a stored text that is older than the limit, until it has been shortened.
    static func allowsSave(_ text: String, maxLength: Int?) -> Bool {
        guard let maxLength else { return true }
        return text.count <= maxLength
    }
}
