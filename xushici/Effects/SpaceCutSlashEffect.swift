//
//  SpaceCutSlashEffect.swift
//  xushici
//
//  一斩 3D：严格对齐 HTML 预览。
//  Idle → Drafting（半透明刃光 preview）→ 静止收刀结算一斩 → Idle。
//  无 ParticleEmitter；光晕 mesh 只在结算时生成一次。
//  只消费 HandTrackingModel 指尖，不另开追踪。
//

import RealityKit
import SwiftUI
import UIKit
import simd

enum SpaceCutHand: Hashable {
    case left, right
}

@MainActor
final class SpaceCutSlashEffect {
    var config: SpaceCutConfig

    private var root: Entity?
    private var poolRoot: Entity?
    private var isBuilt = false

    private var leftHand: HandStrokeController?
    private var rightHand: HandStrokeController?
    private var slashes: [SlashInstance] = []
    private var nextID: Int = 1

    init(config: SpaceCutConfig = SpaceCutConfig()) {
        self.config = config
    }

    func build(into content: RealityViewContent) {
        teardown()
        let root = Entity()
        root.name = "SpaceCutRoot"
        let pool = Entity()
        pool.name = "SpaceCutPool"
        root.addChild(pool)

        leftHand = HandStrokeController(hand: .left, parent: root, config: config)
        rightHand = HandStrokeController(hand: .right, parent: root, config: config)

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

        if let pts = leftHand?.tick(tip: leftIndexTip, dt: dt, now: now, config: config) {
            spawnSlash(points: pts, now: now, parent: poolRoot)
        }
        if let pts = rightHand?.tick(tip: rightIndexTip, dt: dt, now: now, config: config) {
            spawnSlash(points: pts, now: now, parent: poolRoot)
        }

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

    private func spawnSlash(points: [SIMD3<Float>], now: TimeInterval, parent: Entity) {
        guard points.count >= 2 else { return }
        let enriched = enrichPath(points)
        guard !enriched.isEmpty else { return }
        let flashOnly = pathLength(points) < config.minStrokeMeters

        while slashes.count >= config.spawnCap {
            guard let oldest = slashes.min(by: { $0.born < $1.born }) else { break }
            oldest.isDead = true
            oldest.destroy()
            slashes.removeAll { $0 === oldest }
        }

        let slash = SlashInstance(
            id: nextID,
            points: enriched,
            born: now,
            flashOnly: flashOnly,
            parent: parent,
            config: config
        )
        nextID &+= 1
        slashes.append(slash)
    }
}

// MARK: - Per-hand FSM + preview ribbon

@MainActor
private final class HandStrokeController {
    enum Phase {
        case idle
        case drafting
    }

    let hand: SpaceCutHand
    private var phase: Phase = .idle
    private var points: [SIMD3<Float>] = []
    private var lastPos: SIMD3<Float>?
    private var lastTime: TimeInterval = 0
    private var idleAccum: Float = 0
    private var lastSpeed: Float = 0

    private let previewRoot: Entity
    private let previewEntity: ModelEntity
    private var previewMat: UnlitMaterial

    init(hand: SpaceCutHand, parent: Entity, config: SpaceCutConfig) {
        self.hand = hand
        previewRoot = Entity()
        previewRoot.name = "DraftPreview_\(hand)"
        previewMat = Self.makeGlow(UIColor(red: 0.85, green: 0.95, blue: 1.0, alpha: 1), opacity: config.draftPreviewFade)
        previewEntity = ModelEntity(mesh: Self.placeholderMesh(), materials: [previewMat])
        previewRoot.addChild(previewEntity)
        previewRoot.isEnabled = false
        parent.addChild(previewRoot)
    }

    func teardown() {
        previewRoot.removeFromParent()
        reset()
    }

    /// Returns finished stroke points when settling one slash; nil otherwise.
    /// Drafting never spawns mid-stroke.
    func tick(
        tip: SIMD3<Float>?,
        dt: Float,
        now: TimeInterval,
        config: SpaceCutConfig
    ) -> [SIMD3<Float>]? {
        guard let tip else {
            let finished: [SIMD3<Float>]? = (phase == .drafting && points.count >= 2) ? points : nil
            clearPreview()
            reset()
            return finished
        }

        var settled: [SIMD3<Float>]? = nil

        if let last = lastPos, lastTime > 0 {
            let dist = simd_length(tip - last)
            let speed = dist / max(dt, 1e-4)
            lastSpeed = speed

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
                        settled = points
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
        lastSpeed = 0
    }

    private func resetKeepingTip(tip: SIMD3<Float>, now: TimeInterval) {
        phase = .idle
        points.removeAll()
        idleAccum = 0
        lastSpeed = 0
        lastPos = tip
        lastTime = now
    }

    private func clearPreview() {
        previewRoot.isEnabled = false
        setMesh(Self.placeholderMesh(), on: previewEntity)
    }

    private func updatePreview(config: SpaceCutConfig) {
        guard points.count >= 2, let enriched = enrichPathOptional(points) else {
            previewRoot.isEnabled = false
            return
        }
        previewRoot.isEnabled = true
        setOpacity(&previewMat, on: previewEntity, config.draftPreviewFade)
        let previewHalf = config.bladeHalfWidth * 0.7
        guard let mesh = try? SpaceCutMeshBuilder.bladeRibbon(
            points: enriched,
            halfWidth: previewHalf,
            widthAtU: { age in widthProfile(age) * bladeAlongWeight(age) }
        ) else { return }
        setMesh(mesh, on: previewEntity)
    }

    private static func makeGlow(_ color: UIColor, opacity: Float) -> UnlitMaterial {
        var mat = UnlitMaterial(color: color)
        mat.blending = .transparent(opacity: .init(floatLiteral: opacity))
        return mat
    }

    private static func placeholderMesh() -> MeshResource {
        MeshResource.generatePlane(width: 0.0001, depth: 0.0001)
    }
}

// MARK: - Settled slash (meshes built once)

@MainActor
private final class SlashInstance {
    let id: Int
    let points: [PathPoint]
    let born: TimeInterval
    let flashOnly: Bool
    var isDead = false

    private let root: Entity
    private let bladeBloom: ModelEntity
    private let bladeCore: ModelEntity
    private let bladeNeedle: ModelEntity
    private let tipOuter: ModelEntity
    private let tipMid: ModelEntity
    private let tipCore: ModelEntity
    private let riftDark: ModelEntity
    private let riftOuter: ModelEntity
    private let riftMid: ModelEntity
    private let riftCore: ModelEntity

    private var matBloom: UnlitMaterial
    private var matCore: UnlitMaterial
    private var matNeedle: UnlitMaterial
    private var matTipOuter: UnlitMaterial
    private var matTipMid: UnlitMaterial
    private var matTipCore: UnlitMaterial
    private var matRiftDark: UnlitMaterial
    private var matRiftOuter: UnlitMaterial
    private var matRiftMid: UnlitMaterial
    private var matRiftCore: UnlitMaterial

    private let tipBasePosition: SIMD3<Float>
    private let tipOuterScale: Float
    private let tipMidScale: Float
    private let tipCoreScale: Float

    init(
        id: Int,
        points: [PathPoint],
        born: TimeInterval,
        flashOnly: Bool,
        parent: Entity,
        config: SpaceCutConfig
    ) {
        self.id = id
        self.points = points
        self.born = born
        self.flashOnly = flashOnly

        let root = Entity()
        root.name = "Slash_\(id)"
        parent.addChild(root)
        self.root = root

        let edge = UIColor(red: 0.60, green: 0.83, blue: 1.0, alpha: 1)
        let white = UIColor.white

        matBloom = Self.makeGlow(edge, opacity: 0.28)
        matCore = Self.makeGlow(white, opacity: 0.95)
        matNeedle = Self.makeGlow(white, opacity: 1)
        matTipOuter = Self.makeGlow(edge, opacity: 0.45)
        matTipMid = Self.makeGlow(white, opacity: 0.75)
        matTipCore = Self.makeGlow(white, opacity: 0.95)
        matRiftDark = Self.makeUnlit(UIColor(red: 0.012, green: 0.016, blue: 0.04, alpha: 1), opacity: 0.85)
        matRiftOuter = Self.makeGlow(edge, opacity: 0.55)
        matRiftMid = Self.makeGlow(edge, opacity: 0.75)
        matRiftCore = Self.makeGlow(white, opacity: 1)

        let ph = Self.placeholderMesh()
        bladeBloom = ModelEntity(mesh: ph, materials: [matBloom])
        bladeCore = ModelEntity(mesh: ph, materials: [matCore])
        bladeNeedle = ModelEntity(mesh: ph, materials: [matNeedle])
        tipOuter = ModelEntity(mesh: .generateSphere(radius: 1), materials: [matTipOuter])
        tipMid = ModelEntity(mesh: .generateSphere(radius: 1), materials: [matTipMid])
        tipCore = ModelEntity(mesh: .generateSphere(radius: 1), materials: [matTipCore])
        riftDark = ModelEntity(mesh: ph, materials: [matRiftDark])
        riftOuter = ModelEntity(mesh: ph, materials: [matRiftOuter])
        riftMid = ModelEntity(mesh: ph, materials: [matRiftMid])
        riftCore = ModelEntity(mesh: ph, materials: [matRiftCore])

        for e in [riftDark, riftOuter, riftMid, riftCore, bladeBloom, bladeCore, bladeNeedle, tipOuter, tipMid, tipCore] {
            root.addChild(e)
        }

        // —— Build all meshes ONCE at settle ——
        if let m = try? SpaceCutMeshBuilder.bladeRibbon(
            points: points,
            halfWidth: config.bladeHalfWidth * 1.8,
            widthAtU: { u in widthProfile(u) * bladeAlongWeight(u) }
        ) { setMesh(m, on: bladeBloom) }

        if let m = try? SpaceCutMeshBuilder.bladeRibbon(
            points: points,
            halfWidth: config.bladeHalfWidth * 0.55,
            widthAtU: { u in widthProfile(u) * (0.55 + 0.45 * bladeAlongWeight(u)) }
        ) { setMesh(m, on: bladeCore) }

        if let m = try? SpaceCutMeshBuilder.bladeRibbon(
            points: points,
            halfWidth: config.bladeHalfWidth * 0.2,
            widthAtU: { u in widthProfile(u) * (0.35 + 0.65 * bladeAlongWeight(u)) }
        ) { setMesh(m, on: bladeNeedle) }

        let tip = points.last?.position ?? .zero
        tipBasePosition = tip
        let hw = config.bladeHalfWidth
        // Keep tip beads compact — previous 6.5× half-width looked like a giant particle.
        tipOuterScale = hw * 2.2
        tipMidScale = hw * 1.1
        tipCoreScale = hw * 0.45
        tipOuter.position = tip
        tipMid.position = tip
        tipCore.position = tip
        tipOuter.scale = SIMD3(repeating: tipOuterScale)
        tipMid.scale = SIMD3(repeating: tipMidScale)
        tipCore.scale = SIMD3(repeating: tipCoreScale)

        if !flashOnly {
            // 裂隙 1) 暗色连续打底（同路径）
            if let m = try? SpaceCutMeshBuilder.riftDarkRibbon(
                points: points,
                halfWidth: config.riftHalfWidth,
                widthAtU: { u in widthProfile(u) }
            ) { setMesh(m, on: riftDark) }

            // 裂隙 2) 不完全噪波 × 三层软圆盘径向光晕（结算时生成一次）
            let specks = buildRiftGlowSpecks(points: points, id: id, config: config)
            let discSeg = max(6, config.glowDiscSegments)
            if let m = try? SpaceCutMeshBuilder.glowDiscLayer(specks: specks, radius: \.outerR, segments: discSeg) {
                setMesh(m, on: riftOuter)
            }
            if let m = try? SpaceCutMeshBuilder.glowDiscLayer(specks: specks, radius: \.midR, segments: discSeg) {
                setMesh(m, on: riftMid)
            }
            if let m = try? SpaceCutMeshBuilder.glowDiscLayer(specks: specks, radius: \.coreR, segments: discSeg) {
                setMesh(m, on: riftCore)
            }
        } else {
            riftDark.isEnabled = false
            riftOuter.isEnabled = false
            riftMid.isEnabled = false
            riftCore.isEnabled = false
        }
    }

    func destroy() {
        root.removeFromParent()
        isDead = true
    }

    func tick(now: TimeInterval, config: SpaceCutConfig) {
        let age = Float(now - born)
        let life = flashOnly ? config.bladeDuration + 0.03 : config.bladeDuration + config.riftDuration
        if age >= life {
            isDead = true
            return
        }

        let ph = phases(age: age, config: config)

        // Blade reveal: scale opacity along time; mesh already full path — emulate reveal via opacity + tip
        // HTML reveals along U during blade; we approximate with whole-blade fade + tip at revealU
        setOpacity(&matBloom, on: bladeBloom, ph.bladeFade * 0.28 * ph.revealU)
        setOpacity(&matCore, on: bladeCore, ph.bladeFade * 0.95 * ph.revealU)
        setOpacity(&matNeedle, on: bladeNeedle, ph.bladeFade * ph.revealU)

        let bladeOn = ph.bladeFade > 0.02
        bladeBloom.isEnabled = bladeOn
        bladeCore.isEnabled = bladeOn
        bladeNeedle.isEnabled = bladeOn

        if let tip = pointAtU(points, ph.revealU) {
            let boost = 0.65 + 0.35 * smoothstep(0.2, 0.85, ph.revealU)
            tipOuter.position = tip
            tipMid.position = tip
            tipCore.position = tip
            tipOuter.scale = SIMD3(repeating: tipOuterScale * boost)
            tipMid.scale = SIMD3(repeating: tipMidScale * boost)
            tipCore.scale = SIMD3(repeating: tipCoreScale * boost)
        }
        setOpacity(&matTipOuter, on: tipOuter, ph.bladeFade * 0.45)
        setOpacity(&matTipMid, on: tipMid, ph.bladeFade * 0.75)
        setOpacity(&matTipCore, on: tipCore, ph.bladeFade * 0.95)
        tipOuter.isEnabled = bladeOn
        tipMid.isEnabled = bladeOn
        tipCore.isEnabled = bladeOn

        if !flashOnly {
            setOpacity(&matRiftDark, on: riftDark, ph.riftFade * config.riftDark)
            setOpacity(&matRiftOuter, on: riftOuter, ph.riftFade * 0.55)
            setOpacity(&matRiftMid, on: riftMid, ph.riftFade * 0.75)
            setOpacity(&matRiftCore, on: riftCore, ph.riftFade)
            let riftOn = ph.riftFade > 0.02
            riftDark.isEnabled = riftOn
            riftOuter.isEnabled = riftOn
            riftMid.isEnabled = riftOn
            riftCore.isEnabled = riftOn
        }
    }

    private struct Phases {
        var revealU: Float
        var bladeFade: Float
        var riftFade: Float
    }

    private func phases(age: Float, config: SpaceCutConfig) -> Phases {
        let bladeDur = config.bladeDuration
        let riftDur = config.riftDuration
        let overlap = config.riftOverlap
        let revealU = min(1, age / max(0.001, bladeDur * 0.7))

        var bladeFade: Float = 0
        if age <= bladeDur {
            let peak = bladeDur * 0.35
            bladeFade = age < peak
                ? smoothstep(0, peak, age)
                : 1 - (age - peak) / max(0.001, bladeDur - peak)
            bladeFade = pow(max(0, bladeFade), 0.65)
        }

        var riftFade: Float = 0
        if !flashOnly {
            let riftStart = max(0, bladeDur - overlap)
            if age >= riftStart {
                let riftAge = age - riftStart
                let appear = min(1, riftAge / max(0.001, 0.04 + overlap))
                let out: Float = riftAge > riftDur * 0.12
                    ? 1 - (riftAge - riftDur * 0.12) / max(0.001, riftDur * 0.88)
                    : 1
                riftFade = max(0, min(1, appear * out))
            }
        }

        return Phases(
            revealU: revealU,
            bladeFade: max(0, min(1, bladeFade)),
            riftFade: max(0, min(1, riftFade))
        )
    }

    private static func makeUnlit(_ color: UIColor, opacity: Float) -> UnlitMaterial {
        var mat = UnlitMaterial(color: color)
        mat.blending = .transparent(opacity: .init(floatLiteral: opacity))
        return mat
    }

    private static func makeGlow(_ color: UIColor, opacity: Float) -> UnlitMaterial {
        var mat = UnlitMaterial(color: color)
        mat.blending = .transparent(opacity: .init(floatLiteral: opacity))
        return mat
    }

    private static func placeholderMesh() -> MeshResource {
        MeshResource.generatePlane(width: 0.0001, depth: 0.0001)
    }
}

// MARK: - Shared mesh / path helpers

private struct PathPoint {
    var position: SIMD3<Float>
    var u: Float
    var s: Float
}

private struct GlowSpeck {
    var position: SIMD3<Float>
    var outerR: Float
    var midR: Float
    var coreR: Float
}

private func pathLength(_ pts: [SIMD3<Float>]) -> Float {
    var L: Float = 0
    for i in 1..<pts.count { L += simd_length(pts[i] - pts[i - 1]) }
    return L
}

private func enrichPath(_ pts: [SIMD3<Float>]) -> [PathPoint] {
    enrichPathOptional(pts) ?? []
}

private func enrichPathOptional(_ pts: [SIMD3<Float>]) -> [PathPoint]? {
    guard pts.count >= 2 else { return nil }
    var seg: [Float] = [0]
    var total: Float = 0
    for i in 1..<pts.count {
        total += simd_length(pts[i] - pts[i - 1])
        seg.append(total)
    }
    guard total > 1e-5 else { return nil }
    return zip(pts, seg).map { PathPoint(position: $0.0, u: $0.1 / total, s: $0.1) }
}

private func widthProfile(_ u: Float) -> Float {
    let uu = max(0, min(1, u))
    return 0.35 + 0.65 * sin(Float.pi * uu)
}

private func bladeAlongWeight(_ u: Float) -> Float {
    let tail = smoothstep(0.02, 0.42, u)
    let head = 0.35 + 0.65 * smoothstep(0.45, 0.95, u)
    return max(0, tail * head)
}

private func smoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
    let t = max(0, min(1, (x - e0) / max(1e-6, e1 - e0)))
    return t * t * (3 - 2 * t)
}

private func hashNoise(_ x: Float, _ y: Float, _ seed: Float) -> Float {
    let n = sin(x * 127.1 + y * 311.7 + seed * 74.7) * 43758.5453
    return n - floor(n)
}

private func pointAtU(_ points: [PathPoint], _ uTarget: Float) -> SIMD3<Float>? {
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

/// 裂隙噪波点：coverage 剔除 + 外/中/芯半径（对齐 HTML drawRift）。
private func buildRiftGlowSpecks(points: [PathPoint], id: Int, config: SpaceCutConfig) -> [GlowSpeck] {
    var out: [GlowSpeck] = []
    out.reserveCapacity(config.maxGlowSpecks)
    let coverage = config.noiseCoverage
    let scale = config.noiseScale
    let cell = max(0.008, 0.018 / scale)
    let halfW = config.riftHalfWidth
    let seed = Float(id) * 17.13
    let up = SIMD3<Float>(0, 1, 0)
    // 预览 px→m：以缝半宽为基准
    let pxToM = halfW / 3.0

    outer: for i in 0..<(points.count - 1) {
        let p0 = points[i]
        let p1 = points[i + 1]
        let um = (p0.u + p1.u) * 0.5
        let seg = simd_length(p1.position - p0.position)
        let steps = max(1, Int(ceil(seg / cell)))
        let along = p1.position - p0.position
        let dir = seg > 1e-6 ? along / seg : SIMD3<Float>(0, 0, 1)
        var side = simd_cross(dir, up)
        if simd_length_squared(side) < 1e-8 {
            side = simd_cross(dir, SIMD3<Float>(1, 0, 0))
        }
        side = simd_normalize(side)
        let hw = halfW * widthProfile(um)

        for s in 0..<steps {
            let t = (Float(s) + 0.5) / Float(steps)
            let pos = p0.position + along * t
            for k in 0..<3 {
                if out.count >= config.maxGlowSpecks { break outer }
                let n0 = hashNoise(pos.x * scale + Float(k) * 17, pos.y * scale, seed + Float(i))
                if n0 > coverage { continue }
                let n1 = hashNoise(pos.y * scale, pos.z * scale + Float(k) * 31, seed * 1.7)
                let vOff = (n1 * 2 - 1) * hw * 0.85
                let center = pos + side * vOff
                let bright = 1 - n0 / max(0.01, coverage)
                // HTML: outer 4+bright*10*scale · mid 2+bright*4 · core 0.7+bright*1.4
                out.append(GlowSpeck(
                    position: center,
                    outerR: max(0.002, (4 + bright * 10 * scale) * pxToM),
                    midR: max(0.0012, (2 + bright * 4) * pxToM),
                    coreR: max(0.0006, (0.7 + bright * 1.4) * pxToM)
                ))
            }
        }
    }
    return out
}

private enum SpaceCutMeshBuilder {
    static func glowDiscLayer(
        specks: [GlowSpeck],
        radius: KeyPath<GlowSpeck, Float>,
        segments: Int
    ) throws -> MeshResource {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        let right = SIMD3<Float>(1, 0, 0)
        let up = SIMD3<Float>(0, 1, 0)
        let seg = max(6, segments)

        for speck in specks {
            let r = speck[keyPath: radius]
            guard r > 1e-5 else { continue }
            appendSoftDisc(
                center: speck.position,
                right: right,
                up: up,
                radius: r,
                segments: seg,
                positions: &positions,
                normals: &normals,
                indices: &indices
            )
        }
        if positions.isEmpty {
            return MeshResource.generatePlane(width: 0.0001, depth: 0.0001)
        }
        var desc = MeshDescriptor(name: "riftGlowDisc")
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.primitives = .triangles(indices)
        return try MeshResource.generate(from: [desc])
    }

    /// 刃光：每段细分 + 连续侧向平滑（转折更软）。
    static func bladeRibbon(
        points: [PathPoint],
        halfWidth: Float,
        widthAtU: (Float) -> Float
    ) throws -> MeshResource {
        try buildRibbon(points: points, halfWidth: halfWidth, subdiv: 4, widthAtU: widthAtU)
    }

    /// 裂隙暗底：每段细分 2。
    static func riftDarkRibbon(
        points: [PathPoint],
        halfWidth: Float,
        widthAtU: (Float) -> Float
    ) throws -> MeshResource {
        try buildRibbon(points: points, halfWidth: halfWidth, subdiv: 2, widthAtU: widthAtU)
    }

    private static func buildRibbon(
        points: [PathPoint],
        halfWidth: Float,
        subdiv: Int,
        widthAtU: (Float) -> Float
    ) throws -> MeshResource {
        let parts = max(1, subdiv)
        guard points.count >= 2 else {
            return MeshResource.generatePlane(width: 0.0001, depth: 0.0001)
        }

        // Densify polyline, then build one continuous strip with averaged sides.
        var dense: [(pos: SIMD3<Float>, u: Float)] = []
        dense.reserveCapacity((points.count - 1) * parts + 1)
        for i in 0..<(points.count - 1) {
            let a = points[i]
            let b = points[i + 1]
            for s in 0..<parts {
                let t = Float(s) / Float(parts)
                dense.append((
                    pos: mix(a.position, b.position, t: t),
                    u: a.u + (b.u - a.u) * t
                ))
            }
        }
        dense.append((pos: points[points.count - 1].position, u: points[points.count - 1].u))

        let n = dense.count
        guard n >= 2 else {
            return MeshResource.generatePlane(width: 0.0001, depth: 0.0001)
        }

        let up = SIMD3<Float>(0, 1, 0)
        var tangents = [SIMD3<Float>](repeating: .zero, count: n)
        for i in 0..<n {
            let prev = dense[max(0, i - 1)].pos
            let next = dense[min(n - 1, i + 1)].pos
            var t = next - prev
            if simd_length_squared(t) < 1e-12 {
                t = i + 1 < n ? dense[i + 1].pos - dense[i].pos : dense[i].pos - dense[max(0, i - 1)].pos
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

        if n >= 3 {
            var smoothed = sides
            for i in 1..<(n - 1) {
                var s = sides[i - 1] + sides[i] * 2 + sides[i + 1]
                if simd_dot(s, sides[i]) < 0 { s = -s }
                let len = simd_length(s)
                if len > 1e-8 { smoothed[i] = s / len }
            }
            sides = smoothed
        }

        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        positions.reserveCapacity(n * 2)
        normals.reserveCapacity(n * 2)
        for i in 0..<n {
            let hw = halfWidth * widthAtU(dense[i].u)
            let p = dense[i].pos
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

        var desc = MeshDescriptor(name: "spaceCutRibbon")
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.primitives = .triangles(indices)
        return try MeshResource.generate(from: [desc])
    }
}

/// 径向软圆盘（双面扇形），近似 HTML radialGradient 光晕。
private func appendSoftDisc(
    center: SIMD3<Float>,
    right: SIMD3<Float>,
    up: SIMD3<Float>,
    radius: Float,
    segments: Int,
    positions: inout [SIMD3<Float>],
    normals: inout [SIMD3<Float>],
    indices: inout [UInt32]
) {
    let rAxis = simd_normalize(right)
    var uAxis = up - simd_dot(up, rAxis) * rAxis
    if simd_length_squared(uAxis) < 1e-8 { uAxis = SIMD3(0, 0, 1) }
    uAxis = simd_normalize(uAxis)
    let n = simd_normalize(simd_cross(rAxis, uAxis))
    let centerIndex = UInt32(positions.count)
    positions.append(center)
    normals.append(n)

    let ringStart = UInt32(positions.count)
    for i in 0..<segments {
        let ang = Float(i) / Float(segments) * (2 * Float.pi)
        let offset = (rAxis * cos(ang) + uAxis * sin(ang)) * radius
        positions.append(center + offset)
        normals.append(n)
    }
    for i in 0..<segments {
        let i0 = ringStart + UInt32(i)
        let i1 = ringStart + UInt32((i + 1) % segments)
        indices.append(contentsOf: [centerIndex, i0, i1, centerIndex, i1, i0])
    }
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
