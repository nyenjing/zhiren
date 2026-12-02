//
//  ArcSlashFlashEffect.swift
//  xushici
//
//  Auto-loop geometric arc blade flash: white needle reveal + ice bloom
//  + silver afterimages + tip sparks. No hand gesture / draft preview.
//
//  Spec
//  ----
//  Trigger: EffectID.arcSlashFlash open (auto cycle)
//  Owner: ArcSlashFlashEffect
//  Duration: bladeDuration + ghostDuration; cycleGap between casts
//  Meaning: readable melee slash hit — crescent silhouette, no rift
//  Stages: Contact = tip reveal; Success = ghosts + sparks; Lingering = fade
//  Silhouette: single moon-arc + ≤2 ghosts + tip spark
//  Color: white needle > ice bloom > silver ghost > soft edge
//  Cap: slashes≤3, ghosts≤2, sparks≤10
//  Cleanup: teardown / destroy / spawnCap eviction idempotent
//  Reduced motion: short white core + tip only
//

import RealityKit
import SwiftUI
import UIKit
import simd

@MainActor
final class ArcSlashFlashEffect {
    /// World-space origin for auto slashes (in front of seated viewer).
    static let slashWorld = SIMD3<Float>(0, 1.28, -0.78)

    var config: ArcSlashFlashConfig

    private var root: Entity?
    private var poolRoot: Entity?
    private var isBuilt = false

    private var slashes: [ArcSlashInstance] = []
    private var nextID: Int = 1
    private var slashIndex: Int = 0

    private var phaseElapsed: Float = 0
    private var inGap = false
    private var gapElapsed: Float = 0
    private var activeLife: Float = 0

    init(config: ArcSlashFlashConfig = .default) {
        self.config = config
    }

    // MARK: - Lifecycle

    func build(into content: RealityViewContent) {
        teardown()
        let cfg = config.clamped()
        config = cfg

        let root = Entity()
        root.name = "ArcSlashFlashRoot"
        let pool = Entity()
        pool.name = "ArcSlashPool"
        root.addChild(pool)

        content.add(root)
        self.root = root
        self.poolRoot = pool
        isBuilt = true
        resetCycle(startInGap: false)
    }

    func teardown() {
        for slash in slashes { slash.destroy() }
        slashes.removeAll()
        root?.removeFromParent()
        root = nil
        poolRoot = nil
        phaseElapsed = 0
        gapElapsed = 0
        inGap = false
        activeLife = 0
        slashIndex = 0
        isBuilt = false
    }

    func tick(deltaTime: Float) {
        guard isBuilt, let poolRoot else { return }
        let dt = max(0, min(deltaTime, 0.05))
        let now = CACurrentMediaTime()
        let cfg = config.clamped()
        config = cfg

        if inGap {
            gapElapsed += dt
            tickSlashes(now: now, config: cfg)
            if gapElapsed >= cfg.cycleGap {
                resetCycle(startInGap: false)
            }
            return
        }

        if phaseElapsed <= 0 {
            spawnAutoSlash(now: now, parent: poolRoot, config: cfg)
            activeLife = cfg.bladeDuration + (cfg.reducedMotion ? 0.02 : cfg.ghostDuration)
        }

        phaseElapsed += dt
        tickSlashes(now: now, config: cfg)

        if phaseElapsed >= activeLife {
            inGap = true
            gapElapsed = 0
        }
    }

    // MARK: - Cycle

    private func resetCycle(startInGap: Bool) {
        phaseElapsed = 0
        gapElapsed = 0
        inGap = startInGap
        activeLife = 0
    }

    private func tickSlashes(now: TimeInterval, config: ArcSlashFlashConfig) {
        for slash in slashes {
            slash.tick(now: now, config: config)
        }
        slashes.removeAll { slash in
            if slash.isDead {
                slash.destroy()
                return true
            }
            return false
        }
    }

    private func spawnAutoSlash(
        now: TimeInterval,
        parent: Entity,
        config: ArcSlashFlashConfig
    ) {
        let stroke = Self.makeStroke(index: slashIndex, config: config)
        slashIndex &+= 1

        while slashes.count >= config.spawnCap {
            guard let oldest = slashes.min(by: { $0.born < $1.born }) else { break }
            oldest.isDead = true
            oldest.destroy()
            slashes.removeAll { $0 === oldest }
        }

        let slash = ArcSlashInstance(
            id: nextID,
            stroke: stroke,
            born: now,
            flashOnly: config.reducedMotion,
            parent: parent,
            config: config
        )
        nextID &+= 1
        slashes.append(slash)
    }

    /// Preset chords around `slashWorld` — alternate angle / flip for readable variety.
    private static func makeStroke(index: Int, config: ArcSlashFlashConfig) -> [SIMD3<Float>] {
        let origin = slashWorld
        let pattern = index % 4
        let half = config.slashSpanMeters * 0.5
        // Angles in the viewer-facing X/Y plane (Z fixed).
        let angles: [Float] = [-0.62, 0.48, -0.28, 0.72]
        let ang = angles[pattern]
        let c = cos(ang), s = sin(ang)
        let flip: Float = (index % 2 == 0) ? 1 : -1
        let p0 = origin + SIMD3(-c * half * flip, -s * half * 0.72, 0.02 * Float(pattern % 2))
        let p1 = origin + SIMD3(c * half * flip, s * half * 0.72, -0.02 * Float(pattern % 2))
        // Mid sample nudges camber plane so fit prefers a clean crescent.
        let mid = (p0 + p1) * 0.5
        let dir = simd_normalize(p1 - p0)
        var side = simd_cross(dir, SIMD3<Float>(0, 0, 1))
        if simd_length_squared(side) < 1e-8 {
            side = simd_cross(dir, SIMD3(0, 1, 0))
        }
        side = simd_normalize(side) * (flip > 0 ? 1 : -1)
        let apex = mid + side * (config.slashSpanMeters * config.camber * 0.55)
        return [p0, apex, p1]
    }
}

// MARK: - Settled arc slash

@MainActor
private final class ArcSlashInstance {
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

    private let arcPoints: [ArcSlashPoint]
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
        config: ArcSlashFlashConfig
    ) {
        self.id = id
        self.born = born
        self.flashOnly = flashOnly

        let root = Entity()
        root.name = "ArcSlash_\(id)"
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

        let crescent = ArcSlashGeometry.fit(stroke: stroke, config: config)
            ?? ArcSlashGeometry.fallbackChord(stroke: stroke, config: config)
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

        if let m = try? ArcSlashMeshBuilder.ribbon(
            points: arcPoints,
            halfWidth: hw * 1.7,
            widthAtU: { u in ArcSlashProfiles.width(u) * ArcSlashProfiles.bladeWeight(u) }
        ) {
            setMesh(m, on: bloom)
        }
        if let m = try? ArcSlashMeshBuilder.ribbon(
            points: arcPoints,
            halfWidth: hw * 0.55,
            widthAtU: { u in ArcSlashProfiles.width(u) * (0.5 + 0.5 * ArcSlashProfiles.bladeWeight(u)) }
        ) {
            setMesh(m, on: core)
        }
        if let m = try? ArcSlashMeshBuilder.ribbon(
            points: arcPoints,
            halfWidth: hw * 0.18,
            widthAtU: { u in ArcSlashProfiles.width(u) * (0.35 + 0.65 * ArcSlashProfiles.bladeWeight(u)) }
        ) {
            setMesh(m, on: needle)
        }

        let ghostN = flashOnly ? 0 : config.ghostCount
        for i in 0..<ghostN {
            let offset = config.ghostOffsetMeters * (1 + Float(i) * 0.55)
            let ghostPts = arcPoints.map { p in
                ArcSlashPoint(position: p.position - crescent.side * offset, u: p.u)
            }
            var mat = Self.makeGlow(silver, opacity: 0)
            let ent = ModelEntity(mesh: ph, materials: [mat])
            ent.name = "Ghost_\(i)"
            ent.isEnabled = false
            root.addChild(ent)
            if let m = try? ArcSlashMeshBuilder.ribbon(
                points: ghostPts,
                halfWidth: hw * (1.1 - Float(i) * 0.15),
                widthAtU: { u in ArcSlashProfiles.width(u) * (0.7 + 0.3 * ArcSlashProfiles.bladeWeight(u)) }
            ) {
                setMesh(m, on: ent)
            }
            ghosts.append(ent)
            matGhosts.append(mat)
        }

        var bases: [SIMD3<Float>] = []
        let sparkN = flashOnly ? 0 : config.sparkCount
        if sparkN > 0, arcPoints.count >= 2 {
            for i in 0..<sparkN {
                let u = (Float(i) + 0.5) / Float(sparkN)
                let pos = ArcSlashGeometry.pointAtU(arcPoints, u) ?? arcPoints.last!.position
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

    func tick(now: TimeInterval, config: ArcSlashFlashConfig) {
        let age = Float(now - born)
        let life = config.bladeDuration + (flashOnly ? 0.02 : config.ghostDuration)
        if age >= life {
            isDead = true
            return
        }

        let ph = phases(age: age, config: config)

        let bloomOn = !config.reducedMotion && ph.bladeFade > 0.02
        setOpacity(&matBloom, on: bloom, ph.bladeFade * 0.32 * ph.revealU)
        setOpacity(&matCore, on: core, ph.bladeFade * 0.95 * ph.revealU)
        setOpacity(&matNeedle, on: needle, ph.bladeFade * ph.revealU)
        bloom.isEnabled = bloomOn
        core.isEnabled = ph.bladeFade > 0.02
        needle.isEnabled = ph.bladeFade > 0.02

        if let tip = ArcSlashGeometry.pointAtU(arcPoints, ph.revealU) {
            let boost = 0.65 + 0.35 * arcSmoothstep(0.2, 0.85, ph.revealU)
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
            let a = visible ? ph.bladeFade * (0.35 + 0.55 * ArcSlashProfiles.bladeWeight(u)) : 0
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

    private func phases(age: Float, config: ArcSlashFlashConfig) -> Phases {
        let bladeDur = config.bladeDuration
        let ghostDur = config.ghostDuration
        let revealU = min(1, age / max(0.001, bladeDur * 0.72))

        var bladeFade: Float = 0
        if age <= bladeDur {
            let peak = bladeDur * 0.32
            bladeFade = age < peak
                ? arcSmoothstep(0, peak, age)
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
        if a < peak { return arcSmoothstep(0, peak, a) }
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

// MARK: - Geometry

private struct ArcSlashPoint {
    var position: SIMD3<Float>
    var u: Float
}

private struct FittedArcSlash {
    var points: [ArcSlashPoint]
    var side: SIMD3<Float>
}

private enum ArcSlashGeometry {
    static func fit(stroke: [SIMD3<Float>], config: ArcSlashFlashConfig) -> FittedArcSlash? {
        guard stroke.count >= 2 else { return nil }
        let p0 = stroke[0]
        let p1 = stroke[stroke.count - 1]
        let chord = p1 - p0
        let chordLen = simd_length(chord)
        guard chordLen > 1e-4 else { return nil }
        let dir = chord / chordLen

        var side = preferredSide(stroke: stroke, dir: dir)
        let mid = (p0 + p1) * 0.5
        let bulge = chordLen * config.camber
        let apex = mid + side * bulge

        let samples = max(ArcSlashFlashConfig.minArcSamples, config.arcSamples)
        if let circle = circumcenter(p0, apex, p1) {
            let a0 = atan2Axis(p0 - circle.center, dir: dir, side: side)
            let aA = atan2Axis(apex - circle.center, dir: dir, side: side)
            let a1 = atan2Axis(p1 - circle.center, dir: dir, side: side)
            var sweep = deltaAngle(a0, a1)
            let viaApex = deltaAngle(a0, aA) + deltaAngle(aA, a1)
            if sign(sweep) != sign(viaApex) || abs(viaApex) < abs(sweep) * 0.5 {
                sweep = viaApex
            }
            var points: [ArcSlashPoint] = []
            points.reserveCapacity(samples + 1)
            for i in 0...samples {
                let t = Float(i) / Float(samples)
                let ang = a0 + sweep * t
                let radial = dir * cos(ang) + side * sin(ang)
                let pos = circle.center + radial * circle.radius
                points.append(ArcSlashPoint(position: pos, u: t))
            }
            return FittedArcSlash(points: points, side: side)
        }

        var points: [ArcSlashPoint] = []
        points.reserveCapacity(samples + 1)
        for i in 0...samples {
            let t = Float(i) / Float(samples)
            let pos = p0 + chord * t + side * (sin(Float.pi * t) * bulge)
            points.append(ArcSlashPoint(position: pos, u: t))
        }
        return FittedArcSlash(points: points, side: side)
    }

    static func fallbackChord(stroke: [SIMD3<Float>], config: ArcSlashFlashConfig) -> FittedArcSlash {
        fit(stroke: stroke, config: config)
            ?? FittedArcSlash(
                points: [
                    ArcSlashPoint(position: stroke[0], u: 0),
                    ArcSlashPoint(position: stroke[stroke.count - 1], u: 1)
                ],
                side: SIMD3(0, 1, 0)
            )
    }

    static func pointAtU(_ points: [ArcSlashPoint], _ uTarget: Float) -> SIMD3<Float>? {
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

private enum ArcSlashProfiles {
    static func width(_ u: Float) -> Float {
        let uu = max(0, min(1, u))
        return 0.35 + 0.65 * sin(Float.pi * uu)
    }

    static func bladeWeight(_ u: Float) -> Float {
        let tail = arcSmoothstep(0.02, 0.38, u)
        let head = 0.3 + 0.7 * arcSmoothstep(0.4, 0.95, u)
        return max(0, tail * head)
    }
}

private enum ArcSlashMeshBuilder {
    /// Continuous strip with per-vertex averaged sides — avoids hard kinks at segment joins.
    static func ribbon(
        points: [ArcSlashPoint],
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
            indices.append(contentsOf: [
                base, base + 1, base + 3, base, base + 3, base + 2,
                base, base + 3, base + 1, base, base + 2, base + 3
            ])
        }

        var desc = MeshDescriptor(name: "arcSlashRibbon")
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.primitives = .triangles(indices)
        return try MeshResource.generate(from: [desc])
    }
}

// MARK: - Shared helpers

private func arcSmoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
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
