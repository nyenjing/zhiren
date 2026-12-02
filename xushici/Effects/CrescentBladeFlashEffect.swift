//
//  CrescentBladeFlashEffect.swift
//  xushici
//
//  Geometric crescent blade flash: stroke settle → fitted moon-arc
//  + white needle reveal + ice bloom + silver afterimages + tip sparks.
//  No rift. Only consumes HandTrackingModel index tips.
//
//  Spec
//  ----
//  Trigger: EffectID.crescentBladeFlash + tip slash settle
//  Owner: CrescentBladeFlashEffect
//  Duration: bladeDuration + ghostDuration (≤ ~0.48s)
//  Meaning: melee hit success — readable crescent “slash”
//  Silhouette: single moon-arc + ≤2 ghosts + tip spark
//  Color: white needle > ice bloom > silver ghost > soft edge
//  Cap: slashes≤3, ghosts≤2, sparks≤10, draft×2
//  Cleanup: teardown / destroy / spawnCap eviction idempotent
//  Reduced motion: short white core + tip only
//

import RealityKit
import SwiftUI
import UIKit
import simd

@MainActor
final class CrescentBladeFlashEffect {
    var config: CrescentBladeFlashConfig

    private var root: Entity?
    private var poolRoot: Entity?
    private var isBuilt = false

    private var leftHand: CrescentHandController?
    private var rightHand: CrescentHandController?
    private var slashes: [CrescentSlashInstance] = []
    private var nextID: Int = 1

    init(config: CrescentBladeFlashConfig = .default) {
        self.config = config
    }

    func build(into content: RealityViewContent) {
        teardown()
        let cfg = config.clamped()
        config = cfg

        let root = Entity()
        root.name = "CrescentBladeFlashRoot"
        let pool = Entity()
        pool.name = "CrescentBladePool"
        root.addChild(pool)

        leftHand = CrescentHandController(hand: .left, parent: root, config: cfg)
        rightHand = CrescentHandController(hand: .right, parent: root, config: cfg)

        content.add(root)
        self.root = root
        self.poolRoot = pool
        isBuilt = true
    }

    func teardown() {
        for slash in slashes { slash.destroy() }
        slashes.removeAll()
        leftHand?.teardown()
        rightHand?.teardown()
        leftHand = nil
        rightHand = nil
        root?.removeFromParent()
        root = nil
        poolRoot = nil
        isBuilt = false
    }

    func tick(
        deltaTime: Float,
        leftIndexTip: SIMD3<Float>?,
        rightIndexTip: SIMD3<Float>?
    ) {
        guard isBuilt, let poolRoot else { return }
        let dt = max(0, min(deltaTime, 0.05))
        let now = CACurrentMediaTime()
        let cfg = config.clamped()
        config = cfg

        if let pts = leftHand?.tick(tip: leftIndexTip, dt: dt, now: now, config: cfg) {
            spawnSlash(points: pts, now: now, parent: poolRoot, config: cfg)
        }
        if let pts = rightHand?.tick(tip: rightIndexTip, dt: dt, now: now, config: cfg) {
            spawnSlash(points: pts, now: now, parent: poolRoot, config: cfg)
        }

        for slash in slashes {
            slash.tick(now: now, config: cfg)
        }
        slashes.removeAll { slash in
            if slash.isDead {
                slash.destroy()
                return true
            }
            return false
        }
    }

    private func spawnSlash(
        points: [SIMD3<Float>],
        now: TimeInterval,
        parent: Entity,
        config: CrescentBladeFlashConfig
    ) {
        guard points.count >= 2 else { return }
        let chord = simd_length(points[points.count - 1] - points[0])
        guard chord > 1e-4 else { return }
        let flashOnly = chord < config.minStrokeMeters || config.reducedMotion

        while slashes.count >= config.spawnCap {
            guard let oldest = slashes.min(by: { $0.born < $1.born }) else { break }
            oldest.isDead = true
            oldest.destroy()
            slashes.removeAll { $0 === oldest }
        }

        let slash = CrescentSlashInstance(
            id: nextID,
            stroke: points,
            born: now,
            flashOnly: flashOnly,
            parent: parent,
            config: config
        )
        nextID &+= 1
        slashes.append(slash)
    }
}

// MARK: - Hand draft FSM

private enum CrescentHand: Hashable {
    case left, right
}

@MainActor
private final class CrescentHandController {
    enum Phase {
        case idle
        case drafting
    }

    let hand: CrescentHand
    private var phase: Phase = .idle
    private var points: [SIMD3<Float>] = []
    private var lastPos: SIMD3<Float>?
    private var lastTime: TimeInterval = 0
    private var idleAccum: Float = 0

    private let previewRoot: Entity
    private let previewBloom: ModelEntity
    private let previewCore: ModelEntity
    private var matBloom: UnlitMaterial
    private var matCore: UnlitMaterial

    init(hand: CrescentHand, parent: Entity, config: CrescentBladeFlashConfig) {
        self.hand = hand
        previewRoot = Entity()
        previewRoot.name = "CrescentDraft_\(hand)"

        matBloom = Self.makeGlow(
            UIColor(red: 0.55, green: 0.82, blue: 1.0, alpha: 1),
            opacity: config.draftPreviewFade * 0.45
        )
        matCore = Self.makeGlow(
            UIColor(red: 0.95, green: 0.98, blue: 1.0, alpha: 1),
            opacity: config.draftPreviewFade
        )
        let ph = Self.placeholder()
        previewBloom = ModelEntity(mesh: ph, materials: [matBloom])
        previewCore = ModelEntity(mesh: ph, materials: [matCore])
        previewRoot.addChild(previewBloom)
        previewRoot.addChild(previewCore)
        previewRoot.isEnabled = false
        parent.addChild(previewRoot)
    }

    func teardown() {
        previewRoot.removeFromParent()
        reset()
    }

    /// Returns finished stroke points when settling one slash; nil otherwise.
    func tick(
        tip: SIMD3<Float>?,
        dt: Float,
        now: TimeInterval,
        config: CrescentBladeFlashConfig
    ) -> [SIMD3<Float>]? {
        guard let tip else {
            let finished: [SIMD3<Float>]? = (phase == .drafting && points.count >= 2) ? points : nil
            clearPreview()
            reset()
            return finished
        }

        if let last = lastPos, lastTime > 0 {
            let dist = simd_length(tip - last)
            let speed = dist / max(dt, 1e-4)

            switch phase {
            case .idle:
                if speed >= config.startSpeedMetersPerSecond {
                    phase = .drafting
                    points = [last, tip]
                    idleAccum = 0
                    updatePreview(config: config)
                }

            case .drafting:
                if dist >= config.minSegMeters {
                    if points.count >= config.maxPoints {
                        points[points.count - 1] = tip
                    } else {
                        points.append(tip)
                    }
                    idleAccum = 0
                    updatePreview(config: config)
                }

                if speed < config.endSpeedMetersPerSecond {
                    idleAccum += dt
                    if idleAccum >= config.idleEndSeconds, points.count >= 2 {
                        let settled = points
                        clearPreview()
                        resetKeepingTip(tip: tip, now: now)
                        return settled
                    }
                } else {
                    idleAccum = 0
                }
            }
        }

        lastPos = tip
        lastTime = now
        return nil
    }

    private func reset() {
        phase = .idle
        points.removeAll()
        lastPos = nil
        lastTime = 0
        idleAccum = 0
    }

    private func resetKeepingTip(tip: SIMD3<Float>, now: TimeInterval) {
        phase = .idle
        points.removeAll()
        idleAccum = 0
        lastPos = tip
        lastTime = now
    }

    private func clearPreview() {
        previewRoot.isEnabled = false
        setMesh(Self.placeholder(), on: previewBloom)
        setMesh(Self.placeholder(), on: previewCore)
    }

    private func updatePreview(config: CrescentBladeFlashConfig) {
        guard points.count >= 2,
              let crescent = CrescentGeometry.fit(stroke: points, config: config)
        else {
            previewRoot.isEnabled = false
            return
        }
        previewRoot.isEnabled = true
        setOpacity(&matBloom, on: previewBloom, config.draftPreviewFade * 0.4)
        setOpacity(&matCore, on: previewCore, config.draftPreviewFade)

        if let m = try? CrescentMeshBuilder.ribbon(
            points: crescent.points,
            halfWidth: config.bladeHalfWidth * 1.35,
            widthAtU: { u in CrescentProfiles.width(u) * CrescentProfiles.bladeWeight(u) }
        ) {
            setMesh(m, on: previewBloom)
        }
        if let m = try? CrescentMeshBuilder.ribbon(
            points: crescent.points,
            halfWidth: config.bladeHalfWidth * 0.45,
            widthAtU: { u in CrescentProfiles.width(u) * (0.5 + 0.5 * CrescentProfiles.bladeWeight(u)) }
        ) {
            setMesh(m, on: previewCore)
        }
    }

    private static func makeGlow(_ color: UIColor, opacity: Float) -> UnlitMaterial {
        var mat = UnlitMaterial(color: color)
        mat.blending = .transparent(opacity: .init(floatLiteral: opacity))
        return mat
    }

    private static func placeholder() -> MeshResource {
        MeshResource.generatePlane(width: 0.0001, depth: 0.0001)
    }
}

// MARK: - Settled crescent slash

@MainActor
private final class CrescentSlashInstance {
    let id: Int
    let born: TimeInterval
    let flashOnly: Bool
    var isDead = false

    private let root: Entity
    private let bloom: ModelEntity
    private let core: ModelEntity
    private let needle: ModelEntity
    private let tipHalo: ModelEntity
    private let tipCore: ModelEntity
    private var ghosts: [ModelEntity] = []
    private var sparks: [ModelEntity] = []

    private var matBloom: UnlitMaterial
    private var matCore: UnlitMaterial
    private var matNeedle: UnlitMaterial
    private var matTipHalo: UnlitMaterial
    private var matTipCore: UnlitMaterial
    private var matGhosts: [UnlitMaterial] = []
    private var matSparks: [UnlitMaterial] = []

    private let arcPoints: [CrescentPoint]
    private let sideNormal: SIMD3<Float>
    private let tipHaloBase: Float
    private let tipCoreBase: Float
    private let sparkBases: [SIMD3<Float>]

    init(
        id: Int,
        stroke: [SIMD3<Float>],
        born: TimeInterval,
        flashOnly: Bool,
        parent: Entity,
        config: CrescentBladeFlashConfig
    ) {
        self.id = id
        self.born = born
        self.flashOnly = flashOnly

        let root = Entity()
        root.name = "CrescentSlash_\(id)"
        parent.addChild(root)
        self.root = root

        let ice = UIColor(red: 0.55, green: 0.82, blue: 1.0, alpha: 1)
        let white = UIColor.white
        let silver = UIColor(red: 0.78, green: 0.84, blue: 0.92, alpha: 1)

        matBloom = Self.makeGlow(ice, opacity: 0.3)
        matCore = Self.makeGlow(white, opacity: 0.95)
        matNeedle = Self.makeGlow(white, opacity: 1)
        matTipHalo = Self.makeGlow(ice, opacity: 0.4)
        matTipCore = Self.makeGlow(white, opacity: 0.95)

        let ph = Self.placeholder()
        bloom = ModelEntity(mesh: ph, materials: [matBloom])
        core = ModelEntity(mesh: ph, materials: [matCore])
        needle = ModelEntity(mesh: ph, materials: [matNeedle])
        tipHalo = ModelEntity(mesh: .generateSphere(radius: 1), materials: [matTipHalo])
        tipCore = ModelEntity(mesh: .generateSphere(radius: 1), materials: [matTipCore])

        for e in [bloom, core, needle, tipHalo, tipCore] {
            root.addChild(e)
        }

        let crescent = CrescentGeometry.fit(stroke: stroke, config: config)
            ?? CrescentGeometry.fallbackChord(stroke: stroke, config: config)
        arcPoints = crescent.points
        sideNormal = crescent.side

        let hw = config.bladeHalfWidth
        // Tip beads stay small — old 5.5× half-width read as a giant particle.
        tipHaloBase = hw * 2.0
        tipCoreBase = hw * 0.75
        tipHalo.scale = SIMD3(repeating: tipHaloBase)
        tipCore.scale = SIMD3(repeating: tipCoreBase)
        if let tip = arcPoints.last?.position {
            tipHalo.position = tip
            tipCore.position = tip
        }

        // Primary ribbons — built once.
        if let m = try? CrescentMeshBuilder.ribbon(
            points: arcPoints,
            halfWidth: hw * 1.7,
            widthAtU: { u in CrescentProfiles.width(u) * CrescentProfiles.bladeWeight(u) }
        ) {
            setMesh(m, on: bloom)
        }
        if let m = try? CrescentMeshBuilder.ribbon(
            points: arcPoints,
            halfWidth: hw * 0.55,
            widthAtU: { u in CrescentProfiles.width(u) * (0.5 + 0.5 * CrescentProfiles.bladeWeight(u)) }
        ) {
            setMesh(m, on: core)
        }
        if let m = try? CrescentMeshBuilder.ribbon(
            points: arcPoints,
            halfWidth: hw * 0.18,
            widthAtU: { u in CrescentProfiles.width(u) * (0.35 + 0.65 * CrescentProfiles.bladeWeight(u)) }
        ) {
            setMesh(m, on: needle)
        }

        // Afterimage ghosts — same arc, offset opposite side normal.
        let ghostN = flashOnly ? 0 : config.ghostCount
        for i in 0..<ghostN {
            let offset = config.ghostOffsetMeters * (1 + Float(i) * 0.55)
            let ghostPts = arcPoints.map { p in
                CrescentPoint(position: p.position - crescent.side * offset, u: p.u)
            }
            var mat = Self.makeGlow(silver, opacity: 0)
            let ent = ModelEntity(mesh: ph, materials: [mat])
            ent.name = "Ghost_\(i)"
            ent.isEnabled = false
            root.addChild(ent)
            if let m = try? CrescentMeshBuilder.ribbon(
                points: ghostPts,
                halfWidth: hw * (1.1 - Float(i) * 0.15),
                widthAtU: { u in CrescentProfiles.width(u) * (0.7 + 0.3 * CrescentProfiles.bladeWeight(u)) }
            ) {
                setMesh(m, on: ent)
            }
            ghosts.append(ent)
            matGhosts.append(mat)
        }

        // Sparks — pooled spheres along arc samples.
        var bases: [SIMD3<Float>] = []
        let sparkN = flashOnly ? 0 : config.sparkCount
        if sparkN > 0, arcPoints.count >= 2 {
            for i in 0..<sparkN {
                let u = (Float(i) + 0.5) / Float(sparkN)
                let pos = CrescentGeometry.pointAtU(arcPoints, u) ?? arcPoints.last!.position
                let jitter = crescent.side * ((i % 2 == 0) ? 0.004 : -0.003)
                let base = pos + jitter
                bases.append(base)
                var mat = Self.makeGlow(white, opacity: 0)
                let ent = ModelEntity(
                    mesh: .generateSphere(radius: hw * 0.08),
                    materials: [mat]
                )
                ent.name = "Spark_\(i)"
                ent.position = base
                ent.isEnabled = false
                root.addChild(ent)
                sparks.append(ent)
                matSparks.append(mat)
            }
        }
        sparkBases = bases

        if config.reducedMotion {
            bloom.isEnabled = false
        }
    }

    func destroy() {
        root.removeFromParent()
        isDead = true
    }

    func tick(now: TimeInterval, config: CrescentBladeFlashConfig) {
        let age = Float(now - born)
        let life = config.bladeDuration + (flashOnly ? 0.02 : config.ghostDuration)
        if age >= life {
            isDead = true
            return
        }

        let ph = phases(age: age, config: config)

        // Blade reveal via opacity × revealU (mesh is full arc — tip tracks reveal).
        let bloomOn = !config.reducedMotion && ph.bladeFade > 0.02
        setOpacity(&matBloom, on: bloom, ph.bladeFade * 0.32 * ph.revealU)
        setOpacity(&matCore, on: core, ph.bladeFade * 0.95 * ph.revealU)
        setOpacity(&matNeedle, on: needle, ph.bladeFade * ph.revealU)
        bloom.isEnabled = bloomOn
        core.isEnabled = ph.bladeFade > 0.02
        needle.isEnabled = ph.bladeFade > 0.02

        if let tip = CrescentGeometry.pointAtU(arcPoints, ph.revealU) {
            let boost = 0.65 + 0.35 * smoothstep(0.2, 0.85, ph.revealU)
            tipHalo.position = tip
            tipCore.position = tip
            tipHalo.scale = SIMD3(repeating: tipHaloBase * boost * (config.reducedMotion ? 0.7 : 1))
            tipCore.scale = SIMD3(repeating: tipCoreBase * boost)
        }
        setOpacity(&matTipHalo, on: tipHalo, ph.bladeFade * (config.reducedMotion ? 0.25 : 0.42))
        setOpacity(&matTipCore, on: tipCore, ph.bladeFade * 0.95)
        tipHalo.isEnabled = ph.bladeFade > 0.02
        tipCore.isEnabled = ph.bladeFade > 0.02

        for i in ghosts.indices {
            let g = i == 0 ? ph.ghost1 : ph.ghost2
            setOpacity(&matGhosts[i], on: ghosts[i], g * (i == 0 ? 0.4 : 0.28))
            ghosts[i].isEnabled = g > 0.02
        }

        for i in sparks.indices {
            let u = (Float(i) + 0.5) / Float(max(1, sparks.count))
            let visible = u <= ph.revealU
            let a = visible ? ph.bladeFade * (0.35 + 0.55 * CrescentProfiles.bladeWeight(u)) : 0
            setOpacity(&matSparks[i], on: sparks[i], a)
            sparks[i].isEnabled = a > 0.02
            if i < sparkBases.count {
                let drift = sideNormal * (0.002 * sin(age * 40 + Float(i)))
                sparks[i].position = sparkBases[i] + drift
            }
        }
    }

    private struct Phases {
        var revealU: Float
        var bladeFade: Float
        var ghost1: Float
        var ghost2: Float
    }

    private func phases(age: Float, config: CrescentBladeFlashConfig) -> Phases {
        let bladeDur = config.bladeDuration
        let ghostDur = config.ghostDuration
        let revealU = min(1, age / max(0.001, bladeDur * 0.72))

        var bladeFade: Float = 0
        if age <= bladeDur {
            let peak = bladeDur * 0.32
            bladeFade = age < peak
                ? smoothstep(0, peak, age)
                : 1 - (age - peak) / max(0.001, bladeDur - peak)
            bladeFade = pow(max(0, bladeFade), 0.7)
        }

        var ghost1: Float = 0
        var ghost2: Float = 0
        if !flashOnly, config.ghostCount > 0 {
            let ghostStart = bladeDur * 0.35
            if age >= ghostStart {
                let gAge = age - ghostStart
                ghost1 = ghostEnvelope(gAge, dur: ghostDur, delay: 0)
                if config.ghostCount > 1 {
                    ghost2 = ghostEnvelope(gAge, dur: ghostDur, delay: config.ghostStaggerSeconds)
                }
            }
        }

        return Phases(
            revealU: revealU,
            bladeFade: max(0, min(1, bladeFade)),
            ghost1: max(0, min(1, ghost1)),
            ghost2: max(0, min(1, ghost2))
        )
    }

    private func ghostEnvelope(_ age: Float, dur: Float, delay: Float) -> Float {
        let a = age - delay
        if a < 0 || a > dur { return 0 }
        let peak = dur * 0.22
        if a < peak { return smoothstep(0, peak, a) }
        return 1 - (a - peak) / max(0.001, dur - peak)
    }

    private static func makeGlow(_ color: UIColor, opacity: Float) -> UnlitMaterial {
        var mat = UnlitMaterial(color: color)
        mat.blending = .transparent(opacity: .init(floatLiteral: opacity))
        return mat
    }

    private static func placeholder() -> MeshResource {
        MeshResource.generatePlane(width: 0.0001, depth: 0.0001)
    }
}

// MARK: - Crescent geometry

private struct CrescentPoint {
    var position: SIMD3<Float>
    var u: Float
}

private struct FittedCrescent {
    var points: [CrescentPoint]
    var side: SIMD3<Float>
}

private enum CrescentGeometry {
    static func fit(stroke: [SIMD3<Float>], config: CrescentBladeFlashConfig) -> FittedCrescent? {
        guard stroke.count >= 2 else { return nil }
        let p0 = stroke[0]
        let p1 = stroke[stroke.count - 1]
        let chord = p1 - p0
        let chordLen = simd_length(chord)
        guard chordLen > 1e-4 else { return nil }
        let dir = chord / chordLen

        // Prefer plane from stroke deviation; fallback world-up.
        var side = preferredSide(stroke: stroke, dir: dir)
        let mid = (p0 + p1) * 0.5
        let bulge = chordLen * config.camber
        let apex = mid + side * bulge

        let samples = max(CrescentBladeFlashConfig.minArcSamples, config.arcSamples)
        if let circle = circumcenter(p0, apex, p1) {
            let a0 = atan2Axis(p0 - circle.center, dir: dir, side: side)
            let aA = atan2Axis(apex - circle.center, dir: dir, side: side)
            let a1 = atan2Axis(p1 - circle.center, dir: dir, side: side)
            var sweep = deltaAngle(a0, a1)
            let viaApex = deltaAngle(a0, aA) + deltaAngle(aA, a1)
            if sign(sweep) != sign(viaApex) || abs(viaApex) < abs(sweep) * 0.5 {
                sweep = viaApex
            }
            var points: [CrescentPoint] = []
            points.reserveCapacity(samples + 1)
            for i in 0...samples {
                let t = Float(i) / Float(samples)
                let ang = a0 + sweep * t
                let radial = dir * cos(ang) + side * sin(ang)
                let pos = circle.center + radial * circle.radius
                points.append(CrescentPoint(position: pos, u: t))
            }
            return FittedCrescent(points: points, side: side)
        }

        // Collinear fallback: sine camber ribbon.
        var points: [CrescentPoint] = []
        points.reserveCapacity(samples + 1)
        for i in 0...samples {
            let t = Float(i) / Float(samples)
            let pos = p0 + chord * t + side * (sin(Float.pi * t) * bulge)
            points.append(CrescentPoint(position: pos, u: t))
        }
        return FittedCrescent(points: points, side: side)
    }

    static func fallbackChord(stroke: [SIMD3<Float>], config: CrescentBladeFlashConfig) -> FittedCrescent {
        fit(stroke: stroke, config: config)
            ?? FittedCrescent(
                points: [
                    CrescentPoint(position: stroke[0], u: 0),
                    CrescentPoint(position: stroke[stroke.count - 1], u: 1)
                ],
                side: SIMD3(0, 1, 0)
            )
    }

    static func pointAtU(_ points: [CrescentPoint], _ uTarget: Float) -> SIMD3<Float>? {
        guard !points.isEmpty else { return nil }
        if uTarget <= 0 { return points[0].position }
        if uTarget >= 1 { return points[points.count - 1].position }
        for i in 0..<(points.count - 1) {
            let u0 = points[i].u, u1 = points[i + 1].u
            if uTarget >= u0 && uTarget <= u1 {
                let t = (uTarget - u0) / max(1e-6, u1 - u0)
                return mix(points[i].position, points[i + 1].position, t: t)
            }
        }
        return points.last?.position
    }

    private static func preferredSide(stroke: [SIMD3<Float>], dir: SIMD3<Float>) -> SIMD3<Float> {
        let up = SIMD3<Float>(0, 1, 0)
        var side = simd_cross(dir, up)
        if simd_length_squared(side) < 1e-8 {
            side = simd_cross(dir, SIMD3<Float>(1, 0, 0))
        }
        side = simd_normalize(side)

        // Flip toward the farthest stroke sample from the chord (natural camber).
        let p0 = stroke[0]
        let p1 = stroke[stroke.count - 1]
        let chord = p1 - p0
        var best: Float = 0
        for p in stroke {
            let t = simd_dot(p - p0, chord) / max(1e-6, simd_length_squared(chord))
            let closest = p0 + chord * max(0, min(1, t))
            let off = simd_dot(p - closest, side)
            if abs(off) > abs(best) { best = off }
        }
        if best < 0 { side = -side }
        return side
    }

    private struct Circle {
        var center: SIMD3<Float>
        var radius: Float
    }

    private static func circumcenter(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) -> Circle? {
        let ab = b - a
        let ac = c - a
        let abxac = simd_cross(ab, ac)
        let denom = 2 * simd_length_squared(abxac)
        guard denom > 1e-10 else { return nil }
        let center = a + (
            simd_cross(abxac, ab) * simd_length_squared(ac)
            + simd_cross(ac, abxac) * simd_length_squared(ab)
        ) / denom
        let radius = simd_length(a - center)
        guard radius.isFinite, radius > 1e-5 else { return nil }
        return Circle(center: center, radius: radius)
    }

    /// Angle in the (dir, side) basis around circle center.
    private static func atan2Axis(_ v: SIMD3<Float>, dir: SIMD3<Float>, side: SIMD3<Float>) -> Float {
        atan2(simd_dot(v, side), simd_dot(v, dir))
    }

    private static func deltaAngle(_ a: Float, _ b: Float) -> Float {
        var d = b - a
        while d > Float.pi { d -= 2 * Float.pi }
        while d < -Float.pi { d += 2 * Float.pi }
        return d
    }

    private static func sign(_ v: Float) -> Float {
        if v > 0 { return 1 }
        if v < 0 { return -1 }
        return 0
    }
}

private enum CrescentProfiles {
    static func width(_ u: Float) -> Float {
        let uu = max(0, min(1, u))
        return 0.35 + 0.65 * sin(Float.pi * uu)
    }

    static func bladeWeight(_ u: Float) -> Float {
        let tail = smoothstep(0.02, 0.38, u)
        let head = 0.3 + 0.7 * smoothstep(0.4, 0.95, u)
        return max(0, tail * head)
    }
}

private enum CrescentMeshBuilder {
    /// Continuous strip with per-vertex averaged sides — avoids hard kinks at segment joins.
    static func ribbon(
        points: [CrescentPoint],
        halfWidth: Float,
        widthAtU: (Float) -> Float
    ) throws -> MeshResource {
        guard points.count >= 2 else {
            return MeshResource.generatePlane(width: 0.0001, depth: 0.0001)
        }

        let up = SIMD3<Float>(0, 1, 0)
        let n = points.count
        var tangents = [SIMD3<Float>](repeating: .zero, count: n)
        for i in 0..<n {
            let prev = points[max(0, i - 1)].position
            let next = points[min(n - 1, i + 1)].position
            var t = next - prev
            if simd_length_squared(t) < 1e-12 {
                t = i + 1 < n
                    ? points[i + 1].position - points[i].position
                    : points[i].position - points[max(0, i - 1)].position
            }
            let len = simd_length(t)
            tangents[i] = len > 1e-8 ? t / len : SIMD3(1, 0, 0)
        }

        var sides = [SIMD3<Float>](repeating: .zero, count: n)
        var prevSide: SIMD3<Float>?
        for i in 0..<n {
            var side = simd_cross(tangents[i], up)
            if simd_length_squared(side) < 1e-8 {
                side = simd_cross(tangents[i], SIMD3(1, 0, 0))
            }
            if simd_length_squared(side) < 1e-8 {
                side = SIMD3(0, 0, 1)
            }
            side = simd_normalize(side)
            if let prev = prevSide, simd_dot(side, prev) < 0 {
                side = -side
            }
            sides[i] = side
            prevSide = side
        }

        // One extra soften pass so neighboring sides ease into each other.
        var smoothed = sides
        if n >= 3 {
            for i in 1..<(n - 1) {
                var s = sides[i - 1] + sides[i] * 2 + sides[i + 1]
                if simd_dot(s, sides[i]) < 0 { s = -s }
                let len = simd_length(s)
                if len > 1e-8 { smoothed[i] = s / len }
            }
        }
        sides = smoothed

        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        positions.reserveCapacity(n * 2)
        normals.reserveCapacity(n * 2)
        for i in 0..<n {
            let hw = halfWidth * widthAtU(points[i].u)
            let p = points[i].position
            let side = sides[i]
            let faceN = simd_normalize(simd_cross(side, tangents[i]))
            positions.append(p - side * hw)
            positions.append(p + side * hw)
            normals.append(faceN)
            normals.append(faceN)
        }

        var indices: [UInt32] = []
        indices.reserveCapacity((n - 1) * 12)
        for i in 0..<(n - 1) {
            let base = UInt32(i * 2)
            // Double-sided quads.
            indices.append(contentsOf: [
                base, base + 1, base + 3, base, base + 3, base + 2,
                base, base + 3, base + 1, base, base + 2, base + 3
            ])
        }

        var desc = MeshDescriptor(name: "crescentRibbon")
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.primitives = .triangles(indices)
        return try MeshResource.generate(from: [desc])
    }
}

// MARK: - Shared helpers

private func smoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
    let t = max(0, min(1, (x - e0) / max(1e-6, e1 - e0)))
    return t * t * (3 - 2 * t)
}

private func setMesh(_ mesh: MeshResource, on entity: ModelEntity) {
    if var model = entity.components[ModelComponent.self] {
        model.mesh = mesh
        entity.components.set(model)
    }
}

private func setOpacity(_ mat: inout UnlitMaterial, on entity: ModelEntity, _ opacity: Float) {
    let a = max(0, min(1, opacity))
    mat.blending = .transparent(opacity: .init(floatLiteral: a))
    if var model = entity.components[ModelComponent.self] {
        model.materials = [mat]
        entity.components.set(model)
    }
}
