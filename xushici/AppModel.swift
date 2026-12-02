//
//  AppModel.swift
//  xushici
//

import SwiftUI

enum ImmersivePhase: Equatable {
    case closed
    case opening
    case open
    case failed
}

/// Keeps RealityView from replaying portal animation if immersionStyle remounts content.
enum WorldTransitionPhase: Equatable {
    case idle
    case running
    case completed
}

@Observable
@MainActor
final class AppModel {
    let immersiveSpaceID = "MudraSpace"
    let stageSpaceID = "StageSpace"
    var immersivePhase: ImmersivePhase = .closed
    var stagePhase: ImmersivePhase = .closed
    /// Full night courtyard. Kept separate from the effects space's mixed style.
    var stageImmersionStyle: ImmersionStyle = .full
    let stageSession = StageSession()

    /// Bound by ImmersiveSpace; switch at runtime for world-transition demos.
    var immersionStyle: ImmersionStyle = .mixed

    let library = GestureLibraryStore()
    let effectCatalog = EffectCatalogStore()
    let tolerance = ToleranceSettings()
    let handTracking = HandTrackingModel()

    /// Selected catalog entry for immersive FX (nil = mudra / gesture session).
    var activeEffect: EffectID?

    /// Bumped when a world-transition session should (re)start its animation.
    var worldTransitionToken: Int = 0
    var worldTransitionPhase: WorldTransitionPhase = .idle

    /// 0...1 expand progress for effect A — survives RealityView remounts.
    var floorExpandProgress: Float = 0

    /// Speed preset index for ground-erosion D (maps to GroundErosionConfig.speedPresets).
    var groundErosionSpeedPresetIndex: Int = 1

    /// Manual trigger token & auto-loop toggle for `EffectID.heavenSplitterFull`.
    var heavenSplitterFullTriggerToken: Int = 0
    var heavenSplitterFullAutoLoop: Bool = true

    func triggerHeavenSplitterFullSlash() {
        heavenSplitterFullTriggerToken &+= 1
    }

    /// Manual trigger token & auto-loop toggle for `EffectID.heavenSplitterClaude`.
    var heavenSplitterClaudeTriggerToken: Int = 0
    var heavenSplitterClaudeAutoLoop: Bool = true

    func triggerHeavenSplitterClaudeSlash() {
        heavenSplitterClaudeTriggerToken &+= 1
    }

    var groundErosionSpeedMultiplier: Float {
        let presets = GroundErosionConfig.speedPresets
        let i = max(0, min(presets.count - 1, groundErosionSpeedPresetIndex))
        return presets[i].multiplier
    }

    var groundErosionSpeedTitle: String {
        let presets = GroundErosionConfig.speedPresets
        let i = max(0, min(presets.count - 1, groundErosionSpeedPresetIndex))
        return presets[i].title
    }

    func cycleGroundErosionSpeed() {
        let count = GroundErosionConfig.speedPresets.count
        groundErosionSpeedPresetIndex = (groundErosionSpeedPresetIndex + 1) % count
    }

    init() {
        handTracking.library = library
        handTracking.tolerance = tolerance
    }

    func prepareImmersion(for effect: EffectID) {
        switch effect {
        case .orbitSoftRepulsion, .animeEnergyAttract, .animeEnergyRepulse,
             .animeEnergyBerserkAirwaveShell, .animeEnergyHelixGather,
             .animeEnergyCelStripInhale, .animeEnergyCelTroughStripInhale,
             .animeEnergyCelNoiseCore,
             .animeEnergySurgeCharge,
             .spaceCutSlash, .crescentBladeFlash, .arcSlashFlash, .fingerSilkTrail, .forceShockwaveBloom,
             .skyGateSlash, .heavenSplitter, .heavenSplitterFull, .heavenSplitterClaude,
             .sphereBisect, .enemyMeshStudy:
            immersionStyle = .mixed
            worldTransitionPhase = .idle
            floorExpandProgress = 0
        case .worldTransitionFloor, .worldTransitionMaskReveal, .worldTransitionGroundErosion:
            immersionStyle = .mixed
            worldTransitionPhase = .running
            floorExpandProgress = 0
            worldTransitionToken &+= 1
        case .worldTransitionProgressive:
            immersionStyle = .progressive(0.05...1.0, initialAmount: 0.08)
            worldTransitionPhase = .running
            floorExpandProgress = 0
            worldTransitionToken &+= 1
        }
    }

    func completeToFullImmersion() {
        immersionStyle = .full
    }

    func markWorldTransitionCompleted() {
        worldTransitionPhase = .completed
        floorExpandProgress = 1
    }

    func resetImmersionStyle() {
        immersionStyle = .mixed
        worldTransitionPhase = .idle
        floorExpandProgress = 0
    }
}
