//
//  EgressContext.swift
//  LicensePlateApp
//
//  COPPA F-62 slice S2 (v4 FR-102(b)): the inputs every egress plan is a pure function of.
//
//  Deviation from FR-102(b)'s two-argument signature: location trust is a third input.
//  `isLocationTrusted` is `!ChildSessionPostureCoordinator.isLocationRestrictedForCurrentFlow`
//  (`ChildLocationTrustPolicy.isLocationRestricted`: the FR-75(c) hold narrowed by OD-8,
//  OD-14 and OD-14b, widened by an under-13 answer for the current epoch). That is the
//  predicate the live gameplay location gate reads (`ChildLocationRestrictionSignal.live`).
//  Design correction for S3: the design names the narrower
//  `isLocationForcedOffForChildSession`, which would trust location at `.confirmedNonChild`
//  with an under-13 flow answer where the live gate withholds it. Posture alone cannot say
//  it. Channels that ignore location can use `plan(for:scopes:)`.
//
//  Nothing reads this at runtime yet: slice S3 adds the gate that builds it from the live
//  sources.
//

import Foundation

struct EgressContext: Equatable, Sendable {
    var posture: ChildSessionPosture
    var scopes: ConsentScopeSet
    var isLocationTrusted: Bool
}
