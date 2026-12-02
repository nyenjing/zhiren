//
//  StageSkillComparison.swift
//  xushici
//
//  A text-free, repeatable visual drill for comparing crowd-control skills.
//

import Foundation
import simd

struct StageSkillComparison {
    static let isEnabled = ProcessInfo.processInfo.arguments.contains("-StageSkillComparison")

    private enum Phase {
        case showingTarget(Float)
        case recovering(Float)
    }

    private var phase: Phase = .showingTarget(0)
    private var skillIndex = 0

    mutating func reset(encounter: inout StageEncounter, player: StagePlayerPose) {
        skillIndex = 0
        phase = .showingTarget(0)
        replaceTarget(in: &encounter, player: player)
    }

    mutating func nextCast(
        dt: Float,
        player: StagePlayerPose,
        encounter: inout StageEncounter
    ) -> StageCastRequest? {
        switch phase {
        case .showingTarget(let elapsed):
            guard elapsed + dt >= 0.8 else {
                phase = .showingTarget(elapsed + dt)
                return nil
            }
            let skill = [StageSkill.blueOrb, .redOrb, .purpleOrb][skillIndex]
            phase = .recovering(0)
            return .looking(skill, pose: player)

        case .recovering(let elapsed):
            guard elapsed + dt >= 2.1 else {
                phase = .recovering(elapsed + dt)
                return nil
            }
            skillIndex = (skillIndex + 1) % 3
            replaceTarget(in: &encounter, player: player)
            phase = .showingTarget(0)
            return nil
        }
    }

    private func replaceTarget(in encounter: inout StageEncounter, player: StagePlayerPose) {
        let forward = StageMath.horizontalOr(player.forward, fallback: SIMD3(0, 0, -1))
        encounter.clearDolls()
        encounter.spawnComparisonDoll(at: player.feet + forward * 2.35, facing: player.feet)
    }
}
