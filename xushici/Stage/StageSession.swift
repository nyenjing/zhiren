//
//  StageSession.swift
//  xushici
//
//  The helmet and the level window read this. The presenter is the only writer.
//

import SwiftUI

enum StagePhase: Equatable {
    case fighting
    case defeated
}

@Observable
@MainActor
final class StageSession {
    private(set) var health: Float = StageBalance.playerHealth
    private(set) var maxHealth: Float = StageBalance.playerHealth
    private(set) var phase: StagePhase = .fighting
    private(set) var paperCount: Int = 0
    private(set) var slain: Int = 0
    private(set) var cooldownFraction: [StageSkill: Float] = [:]
    private(set) var status: String = "无限生命 · 前方 160° 刷怪"
    private(set) var hurt: Float = 0

    private(set) var isReady = false

    func setReady(_ ready: Bool, status: String) {
        if ready && !isReady { self.status = "无限生命 · 前方 160° 刷怪" }
        isReady = ready
        if !ready { self.status = status }
    }

    private var pendingCast: StageSkill?
    private var wantsRestart = false

    var healthFraction: Float {
        guard maxHealth > 0 else { return 0 }
        return min(1, max(0, health / maxHealth))
    }

    func requestCast(_ skill: StageSkill) {
        guard phase == .fighting, isReady else { return }
        pendingCast = skill
    }

    func consumeCast() -> StageSkill? {
        let skill = pendingCast
        pendingCast = nil
        return skill
    }

    func requestRestart() {
        wantsRestart = true
    }

    func consumeRestart() -> Bool {
        let value = wantsRestart
        wantsRestart = false
        return value
    }

    func restart() {
        isReady = false
        wantsRestart = false
        health = StageBalance.playerHealth
        maxHealth = StageBalance.playerHealth
        phase = .fighting
        paperCount = 0
        slain = 0
        cooldownFraction = [:]
        status = "无限生命 · 前方 160° 刷怪"
        hurt = 0
        pendingCast = nil
    }

    func decayHurt(_ dt: Float) {
        hurt = max(0, hurt - dt * 1.7)
    }

    func publish(
        health: Float,
        paperCount: Int,
        slain: Int,
        defeated: Bool,
        fractions: [StageSkill: Float],
        status: String?,
        playerWasHurt: Bool
    ) {
        self.health = health
        self.paperCount = paperCount
        self.slain = slain
        self.phase = defeated ? .defeated : .fighting
        self.cooldownFraction = fractions
        if let status {
            self.status = status
        }
        if playerWasHurt {
            hurt = 1
        }
        if defeated, status == nil {
            self.status = "阵破了"
        }
    }
}
