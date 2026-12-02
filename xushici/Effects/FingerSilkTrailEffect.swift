//
//  FingerSilkTrailEffect.swift
//  xushici
//
//  Continuous left/right index fingertip silk trails.
//  Only consumes HandTrackingModel.indexFingerTipsWorld — no second provider.
//
//  Spec
//  ----
//  Trigger: EffectID.fingerSilkTrail open + tip tracked
//  Owner: FingerSilkTrailEffect → per-hand SilkHandTrail
//  Duration: continuous while tracked; fadeOutSeconds after tip lost
//  Gameplay meaning: fingertip agency / presence (ambient, not attack)
//  Stages: no telegraph/contact/fail — only lingering motion status
//  Camera silhouette: thin luminous ribbon + soft tip orb
//  Color hierarchy: tip white > ice core > cool soft halo
//  Spawn cap: ≤2 hands; historyLength samples each
//  Cleanup: teardown / lost tip / gap-break / pause (stop tick) idempotent
//  Reduced motion: tip glow + ultra-short ghost ribbon
//

import RealityKit
import SwiftUI
import UIKit
import simd

@MainActor
final class FingerSilkTrailEffect {
    var config: FingerSilkTrailConfig

    private var root: Entity?
    private var left: SilkHandTrail?
    private var right: SilkHandTrail?
    private var isBuilt = false

    init(config: FingerSilkTrailConfig = FingerSilkTrailConfig()) {
        self.config = config
    }

    func build(into content: RealityViewContent) {
        teardown()
        let cfg = config.clamped()
        config = cfg

        let root = Entity()
        root.name = "FingerSilkTrailRoot"

        left = SilkHandTrail(hand: .left, parent: root, config: cfg)
        right = SilkHandTrail(hand: .right, parent: root, config: cfg)

        content.add(root)
        self.root = root
        isBuilt = true
    }

    func teardown() {
        left?.teardown()
        right?.teardown()
        left = nil
        right = nil
        root?.removeFromParent()
        root = nil
        isBuilt = false
    }

    func tick(
        deltaTime: Float,
        leftIndexTip: SIMD3<Float>?,
        rightIndexTip: SIMD3<Float>?
    ) {
        guard isBuilt else { return }
        let dt = max(0, min(deltaTime, 0.05))
        let cfg = config.clamped()
        config = cfg

        left?.tick(tip: leftIndexTip, dt: dt, config: cfg)
        right?.tick(tip: rightIndexTip, dt: dt, config: cfg)
    }
}

// MARK: - Hand

private enum SilkHand {
    case left, right
}

@MainActor
private final class SilkHandTrail {
    let hand: SilkHand

    private let root: Entity
    private let softEntity: ModelEntity
    private let coreEntity: ModelEntity
    private let tipHalo: ModelEntity
    private let tipCore: ModelEntity

    private var softMat: UnlitMaterial
    private var coreMat: UnlitMaterial
    private var tipHaloMat: UnlitMaterial
    private var tipCoreMat: UnlitMaterial

    private var history: [SIMD3<Float>] = []
    private var fade: Float = 1
    private var lastTip: SIMD3<Float>?

    init(hand: SilkHand, parent: Entity, config: FingerSilkTrailConfig) {
        self.hand = hand
        root = Entity()
        root.name = "SilkTrail_\(hand)"

        softMat = Self.makeUnlit(
            UIColor(red: 0.55, green: 0.82, blue: 1.0, alpha: 1),
            opacity: 0.42
        )
        softEntity = ModelEntity(mesh: Self.placeholder(), materials: [softMat])
        softEntity.name = "SoftRibbon"

        coreMat = Self.makeUnlit(
            UIColor(red: 0.94, green: 0.98, blue: 1.0, alpha: 1),
            opacity: 0.92
        )
        coreEntity = ModelEntity(mesh: Self.placeholder(), materials: [coreMat])
        coreEntity.name = "CoreRibbon"

        tipHaloMat = Self.makeUnlit(
            UIColor(red: 0.70, green: 0.90, blue: 1.0, alpha: 1),
            opacity: 0.28
        )
        tipHalo = ModelEntity(
            mesh: .generateSphere(radius: config.tipRadius * config.tipHaloScale),
            materials: [tipHaloMat]
        )
        tipHalo.name = "TipHalo"

        tipCoreMat = Self.makeUnlit(
            UIColor(red: 0.98, green: 0.99, blue: 1.0, alpha: 1),
            opacity: 0.95
        )
        tipCore = ModelEntity(
            mesh: .generateSphere(radius: config.tipRadius),
            materials: [tipCoreMat]
        )
        tipCore.name = "TipCore"

        root.addChild(softEntity)
        root.addChild(coreEntity)
        root.addChild(tipHalo)
        root.addChild(tipCore)
        root.isEnabled = false
        parent.addChild(root)

        history.reserveCapacity(config.historyLength)
    }

    func teardown() {
        clearVisuals()
        history.removeAll(keepingCapacity: false)
        lastTip = nil
        fade = 1
        root.removeFromParent()
    }

    func tick(tip: SIMD3<Float>?, dt: Float, config: FingerSilkTrailConfig) {
        if let tip {
            fade = 1
            append(tip: tip, config: config)
            root.isEnabled = true
            placeTip(at: tip, config: config, opacityScale: 1)
            refreshMeshes(config: config, opacityScale: 1)
            return
        }

        // Tip lost — dissolve existing ribbon, then disable.
        guard !history.isEmpty else {
            clearVisuals()
            return
        }

        fade = max(0, fade - dt / max(0.05, config.fadeOutSeconds))
        if fade <= 0.01 {
            clearVisuals()
            return
        }

        // Age the trail inward: drop oldest samples each frame while fading.
        let drop = max(1, history.count / max(8, Int(config.fadeOutSeconds * 60)))
        if history.count > drop {
            history.removeFirst(drop)
        } else {
            history.removeAll(keepingCapacity: true)
        }

        if let last = history.last {
            placeTip(at: last, config: config, opacityScale: fade)
            refreshMeshes(config: config, opacityScale: fade)
            root.isEnabled = true
        } else {
            clearVisuals()
        }
    }

    private func append(tip: SIMD3<Float>, config: FingerSilkTrailConfig) {
        if let last = lastTip {
            let d = simd_length(tip - last)
            if d >= config.gapBreakMeters {
                history.removeAll(keepingCapacity: true)
            } else if d < config.minSegMeters {
                // Keep tip live without flooding history.
                if !history.isEmpty {
                    history[history.count - 1] = tip
                } else {
                    history.append(tip)
                }
                lastTip = tip
                return
            } else if history.count >= 2 {
                // Sharp spatial turn → insert a corner sample so Catmull-Rom has support.
                let prev = history[history.count - 2]
                let a = safeNormalize(last - prev, fallback: .zero)
                let b = safeNormalize(tip - last, fallback: .zero)
                if simd_length_squared(a) > 1e-8, simd_length_squared(b) > 1e-8 {
                    let turn = simd_dot(a, b)
                    if turn < 0.55 {
                        let mid = (last + tip) * 0.5
                        history.append(mid)
                    }
                }
            }
        }

        history.append(tip)
        if history.count > config.historyLength {
            history.removeFirst(history.count - config.historyLength)
        }
        lastTip = tip
    }

    private func placeTip(at tip: SIMD3<Float>, config: FingerSilkTrailConfig, opacityScale: Float) {
        tipCore.position = tip
        tipHalo.position = tip
        tipCore.isEnabled = true
        tipHalo.isEnabled = !config.reducedMotion
        setOpacity(&tipCoreMat, on: tipCore, 0.95 * opacityScale)
        setOpacity(&tipHaloMat, on: tipHalo, 0.28 * opacityScale)
    }

    private func refreshMeshes(config: FingerSilkTrailConfig, opacityScale: Float) {
        let pts: [SIMD3<Float>]
        if config.reducedMotion {
            // Ultra-short ghost — last few samples only.
            let keep = min(6, history.count)
            pts = Array(history.suffix(keep))
            softEntity.isEnabled = false
        } else {
            pts = history
            softEntity.isEnabled = true
        }

        guard pts.count >= 2 else {
            softEntity.isEnabled = false
            coreEntity.isEnabled = false
            return
        }

        do {
            let softHalf = config.softHalfWidth * (config.reducedMotion ? 0.55 : 1)
            let coreHalf = config.coreHalfWidth

            if softEntity.isEnabled {
                let soft = try makeSilkRibbonMesh(
                    points: pts,
                    tipHalfWidth: softHalf,
                    crossSection: true,
                    samplesPerSegment: 4,
                    widthCurve: softWidthCurve
                )
                setMesh(soft, on: softEntity)
                setOpacity(&softMat, on: softEntity, 0.42 * opacityScale)
            }

            let core = try makeSilkRibbonMesh(
                points: pts,
                tipHalfWidth: coreHalf,
                crossSection: false,
                samplesPerSegment: 4,
                widthCurve: coreWidthCurve
            )
            coreEntity.isEnabled = true
            setMesh(core, on: coreEntity)
            setOpacity(&coreMat, on: coreEntity, 0.92 * opacityScale)
        } catch {
            softEntity.isEnabled = false
            coreEntity.isEnabled = false
        }
    }

    private func clearVisuals() {
        history.removeAll(keepingCapacity: true)
        lastTip = nil
        fade = 1
        softEntity.isEnabled = false
        coreEntity.isEnabled = false
        tipHalo.isEnabled = false
        tipCore.isEnabled = false
        setMesh(Self.placeholder(), on: softEntity)
        setMesh(Self.placeholder(), on: coreEntity)
        root.isEnabled = false
    }

    /// Soft bloom: wider near tip, gentle taper; slight belly mid-trail for glass read.
    private func softWidthCurve(_ age: Float) -> Float {
        let t = age * age
        let belly = 0.85 + 0.15 * sin(Float.pi * age)
        return (0.10 + 0.90 * t) * belly
    }

    /// Core needle: thinner, more tip-weighted.
    private func coreWidthCurve(_ age: Float) -> Float {
        let t = age * age * age
        return 0.08 + 0.92 * t
    }

    private static func makeUnlit(_ color: UIColor, opacity: Float) -> UnlitMaterial {
        var mat = UnlitMaterial(color: color)
        mat.blending = .transparent(opacity: .init(floatLiteral: opacity))
        return mat
    }

    private static func placeholder() -> MeshResource {
        MeshResource.generatePlane(width: 0.0001, depth: 0.0001)
    }
}

// MARK: - Ribbon mesh

/// Continuous ribbon: Catmull-Rom densify + per-vertex RMF sides + shared strip edges.
/// Avoids per-segment side mismatch that opens visible gaps at spatial turns.
private func makeSilkRibbonMesh(
    points: [SIMD3<Float>],
    tipHalfWidth: Float,
    crossSection: Bool,
    samplesPerSegment: Int,
    widthCurve: (Float) -> Float
) throws -> MeshResource {
    let raw = dedupeSilkPoints(points, minSeg: 0.0008)
    guard raw.count >= 2 else {
        return MeshResource.generatePlane(width: 0.0001, depth: 0.0001)
    }

    let path = catmullRomResample(raw, samplesPerSegment: max(2, samplesPerSegment))
    let count = path.count
    guard count >= 2 else {
        return MeshResource.generatePlane(width: 0.0001, depth: 0.0001)
    }

    var tangents = [SIMD3<Float>](repeating: .zero, count: count)
    for i in 0..<count {
        if i == 0 {
            tangents[i] = safeNormalize(path[1] - path[0], fallback: SIMD3(0, 0, 1))
        } else if i == count - 1 {
            tangents[i] = safeNormalize(path[i] - path[i - 1], fallback: tangents[i - 1])
        } else {
            let a = safeNormalize(path[i] - path[i - 1], fallback: .zero)
            let b = safeNormalize(path[i + 1] - path[i], fallback: .zero)
            let blended = a + b
            tangents[i] = simd_length_squared(blended) > 1e-10
                ? simd_normalize(blended)
                : (simd_length_squared(a) > 1e-10 ? a : b)
        }
    }

    // Rotation-minimizing frame (reflection form) — stable across sharp bends.
    var sides = [SIMD3<Float>](repeating: .zero, count: count)
    sides[0] = initialSide(for: tangents[0])
    for i in 1..<count {
        sides[i] = transportSide(sides[i - 1], from: tangents[i - 1], to: tangents[i])
    }

    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var indices: [UInt32] = []
    positions.reserveCapacity(count * (crossSection ? 8 : 4))
    indices.reserveCapacity((count - 1) * (crossSection ? 24 : 12))

    appendSharedRibbonStrip(
        path: path,
        sides: sides,
        tipHalfWidth: tipHalfWidth,
        widthScale: 1,
        widthCurve: widthCurve,
        positions: &positions,
        normals: &normals,
        indices: &indices
    )

    if crossSection {
        let bitangents = zip(tangents, sides).map { t, s -> SIMD3<Float> in
            let b = simd_cross(t, s)
            return simd_length_squared(b) > 1e-10 ? simd_normalize(b) : initialSide(for: t)
        }
        appendSharedRibbonStrip(
            path: path,
            sides: bitangents,
            tipHalfWidth: tipHalfWidth,
            widthScale: 0.82,
            widthCurve: widthCurve,
            positions: &positions,
            normals: &normals,
            indices: &indices
        )
    }

    if positions.isEmpty {
        return MeshResource.generatePlane(width: 0.0001, depth: 0.0001)
    }

    var desc = MeshDescriptor(name: "fingerSilkRibbon")
    desc.positions = MeshBuffers.Positions(positions)
    desc.normals = MeshBuffers.Normals(normals)
    desc.primitives = .triangles(indices)
    return try MeshResource.generate(from: [desc])
}

/// Shared-edge strip: consecutive quads reuse the same left/right vertices at joints.
private func appendSharedRibbonStrip(
    path: [SIMD3<Float>],
    sides: [SIMD3<Float>],
    tipHalfWidth: Float,
    widthScale: Float,
    widthCurve: (Float) -> Float,
    positions: inout [SIMD3<Float>],
    normals: inout [SIMD3<Float>],
    indices: inout [UInt32]
) {
    let count = path.count
    guard count >= 2, sides.count == count else { return }

    let base = UInt32(positions.count)
    for i in 0..<count {
        let age = Float(i) / Float(count - 1)
        let half = tipHalfWidth * widthScale * widthCurve(age)
        let s = sides[i] * half
        let p = path[i]
        positions.append(p - s)
        positions.append(p + s)
        // Approximate facing from side × along; refined per-quad below via flat normals.
        let along: SIMD3<Float>
        if i < count - 1 {
            along = path[i + 1] - path[i]
        } else {
            along = path[i] - path[i - 1]
        }
        var n = simd_cross(s, along)
        if simd_length_squared(n) < 1e-12 {
            n = SIMD3(0, 1, 0)
        } else {
            n = simd_normalize(n)
        }
        normals.append(n)
        normals.append(n)
    }

    for i in 0..<(count - 1) {
        let i0 = base + UInt32(i * 2)
        let i1 = i0 + 1
        let i2 = i0 + 2
        let i3 = i0 + 3
        // Double-sided.
        indices.append(contentsOf: [
            i0, i1, i3, i0, i3, i2,
            i0, i3, i1, i0, i2, i3
        ])
    }
}

private func dedupeSilkPoints(_ points: [SIMD3<Float>], minSeg: Float) -> [SIMD3<Float>] {
    guard let first = points.first else { return [] }
    var out: [SIMD3<Float>] = [first]
    out.reserveCapacity(points.count)
    let minSq = minSeg * minSeg
    for p in points.dropFirst() {
        if let last = out.last, simd_length_squared(p - last) >= minSq {
            out.append(p)
        } else if !out.isEmpty {
            out[out.count - 1] = p
        }
    }
    return out
}

/// Centripetal-ish Catmull-Rom densify so spatial corners read as continuous arcs.
private func catmullRomResample(_ points: [SIMD3<Float>], samplesPerSegment: Int) -> [SIMD3<Float>] {
    let n = points.count
    guard n >= 2 else { return points }
    if n == 2 || samplesPerSegment <= 1 { return points }

    var out: [SIMD3<Float>] = []
    out.reserveCapacity((n - 1) * samplesPerSegment + 1)

    for i in 0..<(n - 1) {
        let p0 = points[max(0, i - 1)]
        let p1 = points[i]
        let p2 = points[i + 1]
        let p3 = points[min(n - 1, i + 2)]

        out.append(p1)
        for s in 1..<samplesPerSegment {
            let t = Float(s) / Float(samplesPerSegment)
            out.append(catmullRom(p0, p1, p2, p3, t))
        }
    }
    out.append(points[n - 1])
    return dedupeSilkPoints(out, minSeg: 0.0004)
}

private func catmullRom(
    _ p0: SIMD3<Float>,
    _ p1: SIMD3<Float>,
    _ p2: SIMD3<Float>,
    _ p3: SIMD3<Float>,
    _ t: Float
) -> SIMD3<Float> {
    let t2 = t * t
    let t3 = t2 * t
    // Component-wise to keep the type-checker fast under SIMD overloads.
    func axis(_ a: Float, _ b: Float, _ c: Float, _ d: Float) -> Float {
        let term0 = 2 * b
        let term1 = (-a + c) * t
        let term2 = (2 * a - 5 * b + 4 * c - d) * t2
        let term3 = (-a + 3 * b - 3 * c + d) * t3
        return 0.5 * (term0 + term1 + term2 + term3)
    }
    return SIMD3(
        axis(p0.x, p1.x, p2.x, p3.x),
        axis(p0.y, p1.y, p2.y, p3.y),
        axis(p0.z, p1.z, p2.z, p3.z)
    )
}

private func initialSide(for tangent: SIMD3<Float>) -> SIMD3<Float> {
    let t = safeNormalize(tangent, fallback: SIMD3(0, 0, 1))
    var side = simd_cross(t, SIMD3<Float>(0, 1, 0))
    if simd_length_squared(side) < 1e-8 {
        side = simd_cross(t, SIMD3<Float>(1, 0, 0))
    }
    return simd_normalize(side)
}

/// Reflection-based parallel transport (Bishop / RMF). Survives acute turns without side flip gaps.
private func transportSide(
    _ side: SIMD3<Float>,
    from t0: SIMD3<Float>,
    to t1: SIMD3<Float>
) -> SIMD3<Float> {
    let a = safeNormalize(t0, fallback: SIMD3(0, 0, 1))
    let b = safeNormalize(t1, fallback: a)
    let v = a + b
    let c = simd_dot(v, v)
    let transported: SIMD3<Float>
    if c > 1e-6 {
        transported = side - (2 / c) * simd_dot(side, b) * v
    } else {
        // Near 180° — fall back to plane projection.
        transported = side - b * simd_dot(side, b)
    }
    if simd_length_squared(transported) < 1e-8 {
        return initialSide(for: b)
    }
    // Re-orthonormalize against new tangent.
    var s = transported - b * simd_dot(transported, b)
    if simd_length_squared(s) < 1e-8 {
        s = initialSide(for: b)
    }
    return simd_normalize(s)
}

private func safeNormalize(_ v: SIMD3<Float>, fallback: SIMD3<Float>) -> SIMD3<Float> {
    let lenSq = simd_length_squared(v)
    guard lenSq > 1e-12 else { return fallback }
    return v / sqrt(lenSq)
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
