//
//  HeavenSplitterClaudeMaterials.swift
//  xushici
//
//  一剑开天 · Claude 制作 — GPU shaders.
//  Made by Claude.
//
//  visionOS has no RealityKit `CustomMaterial`, so every shader is authored with ShaderGraphCoder,
//  which emits a MaterialX graph compiled by RealityKit into a native `ShaderGraphMaterial`.
//  All surfaces are unlit; there is no bloom pass on visionOS, so glow is faked with stacked
//  soft-falloff layers whose colour exceeds 1.0 (tone mapping disabled).
//
//  Parameters (set from Swift through `HSCShaded.set`):
//  Palette: black and red. Hot pale-red core, scarlet mid bands, near-black crimson haze and void.
//
//    CoreLine   Sweep, Width, Intensity, Opacity, Phase
//    InnerGlow  Sweep, Intensity, Opacity, Phase
//    OuterGlow  Sweep, Intensity, Opacity, Phase
//    RiftWall   Edge, Phase                  (opaque — the void never shows passthrough)
//    RiftLip    Edge, Opacity, Phase
//    Shockwave  Progress, Opacity
//    Mist       Opacity, Dissolve, Phase
//    Shard      (none — opaque Fresnel obsidian; fades by scale)
//

import RealityKit
import ShaderGraphCoder

/// A model entity bound to one shader-graph material whose parameters change per frame.
@MainActor
final class HSCShaded {
    let entity: ModelEntity
    private var material: ShaderGraphMaterial

    init(mesh: MeshResource, material: ShaderGraphMaterial, name: String) {
        self.material = material
        entity = ModelEntity(mesh: mesh, materials: [material])
        entity.name = name
        entity.isEnabled = false
    }

    func set(_ values: KeyValuePairs<String, Float>) {
        for (key, value) in values {
            try? material.setParameter(name: key, value: .float(value))
        }
        entity.model?.materials = [material]
    }
}

enum HSCMaterials {

    // MARK: - Graph helpers

    private static func k(_ v: Float) -> SGScalar { SGValue.float(v) }

    private static func sat(_ x: SGScalar) -> SGScalar {
        ShaderGraphCoder.clamp(x, min: 0.0, max: 1.0)
    }

    private static func smoothstep(_ e0: SGScalar, _ e1: SGScalar, _ x: SGScalar) -> SGScalar {
        let t = sat((x - e0) / max(e1 - e0, k(0.0001)))
        return t * t * (3.0 - 2.0 * t)
    }

    private static func lerp(_ a: SGColor, _ b: SGColor, _ t: SGScalar) -> SGColor {
        let w = sat(t)
        return a * (1.0 - w) + b * w
    }

    /// Cheap sum-of-sines noise in roughly [-1, 1].
    private static func wobble(_ x: SGScalar, _ y: SGScalar) -> SGScalar {
        let a = sin(x * 1.0 + y * 1.7)
        let b = sin(x * 2.3 - y * 1.3 + 1.7) * 0.5
        let c = sin(x * 4.1 + y * 3.1 + 4.2) * 0.25
        return (a + b + c) * 0.57
    }

    /// 1 across the middle of the span, smooth 0 at both tips.
    private static func tipTaper(_ u: SGScalar, reach: Float) -> SGScalar {
        smoothstep(k(0), k(reach), 1.0 - abs(u * 2.0 - 1.0))
    }

    /// Visible behind the sweep head, plus a hot glint right at the head.
    private static func sweepMasks(_ u: SGScalar, _ sweep: SGScalar, softness: Float) -> (body: SGScalar, head: SGScalar) {
        let body = 1.0 - smoothstep(sweep - softness, sweep, u)
        let head = 1.0 - smoothstep(k(0), k(softness * 1.6), abs(u - sweep))
        return (body, head)
    }

    private static func finish(color: SGColor, opacity: SGScalar, cutoff: Float) async throws -> ShaderGraphMaterial {
        let gated = ifGreater(opacity, k(cutoff), trueResult: opacity, falseResult: k(0))
        // Omit `opacityThreshold` so RealityKit compiles alpha-blended translucency instead of cutout.
        let surface = unlitSurface(
            color: color,
            opacity: gated,
            applyPostProcessToneMap: false,
            hasPremultipliedAlpha: false
        )
        var mat = try await ShaderGraphMaterial(surface: surface)
        mat.faceCulling = .none
        return mat
    }

    private static func finishOpaque(color: SGColor) async throws -> ShaderGraphMaterial {
        let surface = unlitSurface(color: color, applyPostProcessToneMap: false)
        var mat = try await ShaderGraphMaterial(surface: surface)
        mat.faceCulling = .none
        return mat
    }

    // MARK: - 1. CoreLine

    static func coreLine() async throws -> ShaderGraphMaterial {
        let sweep = SGValue.floatParameter(name: "Sweep", defaultValue: 0)
        let width = SGValue.floatParameter(name: "Width", defaultValue: 1)
        let intensity = SGValue.floatParameter(name: "Intensity", defaultValue: 2.2)
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0)
        let phase = SGValue.floatParameter(name: "Phase", defaultValue: 0)

        let uv = SGValue.uv0
        let u = uv.x
        let taper = tipTaper(u, reach: 0.28)
        let masks = sweepMasks(u, sweep, softness: 0.05)

        let jitter: SGScalar = wobble(u * 60.0, phase * 9.0) * 0.03 * taper
        let vDist: SGScalar = abs(uv.y + jitter - 0.5) * 2.0
        let coreHalf: SGScalar = max(width * taper * 0.33, k(0.01))
        let core: SGScalar = 1.0 - smoothstep(k(0), coreHalf, vDist)
        let rim: SGScalar = 1.0 - smoothstep(k(0), coreHalf * 2.6, vDist)

        let flicker: SGScalar = 0.93 + wobble(u * 35.0, phase * 6.0) * 0.07
        let tint = lerp(SGValue.color3f(1, 0.82, 0.7), SGValue.color3f(0.92, 0.06, 0.02), smoothstep(coreHalf * 0.4, coreHalf * 2.4, vDist))
        let energy: SGScalar = (core * 1.4 + rim * 0.5 + masks.head * 1.2) * intensity * flicker
        let alpha: SGScalar = opacity * sat(masks.body + masks.head) * sat(core + rim * 0.7) * taper
        return try await finish(color: tint * energy, opacity: alpha, cutoff: 0.015)
    }

    // MARK: - 2. InnerGlow (≈5× core)

    static func innerGlow() async throws -> ShaderGraphMaterial {
        let sweep = SGValue.floatParameter(name: "Sweep", defaultValue: 0)
        let intensity = SGValue.floatParameter(name: "Intensity", defaultValue: 1)
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0)
        let phase = SGValue.floatParameter(name: "Phase", defaultValue: 0)

        let uv = SGValue.uv0
        let u = uv.x
        let taper = tipTaper(u, reach: 0.24)
        let masks = sweepMasks(u, sweep, softness: 0.08)

        let vDist: SGScalar = abs(uv.y - 0.5) * 2.0
        let falloff: SGScalar = 1.0 - smoothstep(k(0), max(taper, k(0.05)), vDist)
        let soft: SGScalar = falloff * falloff
        let breath: SGScalar = 0.94 + wobble(u * 22.0, phase * 4.0) * 0.06

        let tint = lerp(SGValue.color3f(0.55, 0.03, 0.015), SGValue.color3f(1, 0.32, 0.1), falloff)
        let alpha: SGScalar = opacity * sat(masks.body + masks.head * 0.6) * soft * taper * 0.65
        return try await finish(color: tint * (intensity * 1.2 * breath), opacity: alpha, cutoff: 0.01)
    }

    // MARK: - 3. OuterGlow (≈15× core)

    static func outerGlow() async throws -> ShaderGraphMaterial {
        let sweep = SGValue.floatParameter(name: "Sweep", defaultValue: 0)
        let intensity = SGValue.floatParameter(name: "Intensity", defaultValue: 1)
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0)
        let phase = SGValue.floatParameter(name: "Phase", defaultValue: 0)

        let uv = SGValue.uv0
        let u = uv.x
        let taper = tipTaper(u, reach: 0.2)
        let masks = sweepMasks(u, sweep, softness: 0.14)

        let vDist: SGScalar = abs(uv.y - 0.5) * 2.0
        let envelope: SGScalar = 1.0 - smoothstep(k(0), k(1), vDist)
        let haze: SGScalar = 0.72 + wobble(u * 14.0 + phase * 0.8, uv.y * 4.0 - phase * 0.5) * 0.28

        let tint = lerp(SGValue.color3f(0.16, 0.008, 0.006), SGValue.color3f(0.72, 0.06, 0.02), envelope * 0.6)
        let alpha: SGScalar = opacity * masks.body * envelope * envelope * taper * haze * 0.22
        return try await finish(color: tint * (intensity * 0.8), opacity: alpha, cutoff: 0.008)
    }

    // MARK: - 4. RiftWall (opaque deep purple-black trough)

    /// `uv.y` runs 0 (upper lip) → 0.5 (deepest point) → 1 (lower lip) across the trough.
    static func riftWall() async throws -> ShaderGraphMaterial {
        let edge = SGValue.floatParameter(name: "Edge", defaultValue: 1.8)
        let phase = SGValue.floatParameter(name: "Phase", defaultValue: 0)

        let uv = SGValue.uv0
        let u = uv.x
        let depthT: SGScalar = 1.0 - abs(uv.y * 2.0 - 1.0)

        let warp: SGScalar = wobble(u * 18.0 + phase * 0.6, depthT * 5.0) * 0.6
        let nebula: SGScalar = sat(wobble(u * 9.0 - phase * 0.35 + warp, depthT * 3.0 + phase * 0.2) * 0.5 + 0.5)
        let filament: SGScalar = sat(wobble(u * 40.0 + warp * 2.0, depthT * 9.0 - phase * 0.9) * 0.5 + 0.5)
        let veins: SGScalar = pow(filament, k(6.0))

        let n = normalize(SGValue.worldNormal)
        let view = normalize(SGValue.worldViewDirection)
        let facing: SGScalar = abs(dot(n, view))

        let abyss = SGValue.color3f(0.012, 0.001, 0.001)
        let blood = SGValue.color3f(0.14, 0.008, 0.006)
        let ember = SGValue.color3f(0.85, 0.1, 0.02)
        let hot = SGValue.color3f(1, 0.38, 0.08)

        let body = lerp(abyss, blood, nebula * 0.8 * (0.5 + 0.5 * facing))
        let lipGlow: SGScalar = pow(1.0 - sat(depthT * 3.2), k(2.0)) * edge
        let color = body
            + ember * (veins * 0.5 + lipGlow * 0.55)
            + hot * (lipGlow * lipGlow * 0.25)
        return try await finishOpaque(color: color)
    }

    // MARK: - 5. RiftLip (torn edge energy: hot pale red → scarlet → near-black crimson)

    static func riftLip() async throws -> ShaderGraphMaterial {
        let edge = SGValue.floatParameter(name: "Edge", defaultValue: 1.8)
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0)
        let phase = SGValue.floatParameter(name: "Phase", defaultValue: 0)

        let uv = SGValue.uv0
        let u = uv.x
        let dist: SGScalar = abs(uv.y - 0.5) * 2.0
        let white: SGScalar = 1.0 - smoothstep(k(0), k(0.18), dist)
        let iceBand: SGScalar = 1.0 - smoothstep(k(0), k(0.5), dist)
        let violetBand: SGScalar = 1.0 - smoothstep(k(0.1), k(1.0), dist)
        let crackle: SGScalar = 0.82 + wobble(u * 90.0 + phase * 7.0, phase * 3.0) * 0.18

        let color = SGValue.color3f(1, 0.86, 0.74) * (white * 2.0)
            + SGValue.color3f(1, 0.16, 0.03) * (iceBand * 1.1)
            + SGValue.color3f(0.38, 0.015, 0.01) * (violetBand * 0.8)
        let alpha: SGScalar = opacity * sat(white + iceBand * 0.7 + violetBand * 0.4)
        return try await finish(color: color * (edge * crackle), opacity: alpha, cutoff: 0.012)
    }

    // MARK: - 6. Shockwave (hollow elliptical energy ring)

    static func shockwave() async throws -> ShaderGraphMaterial {
        let progress = SGValue.floatParameter(name: "Progress", defaultValue: 0)
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0)

        let uv = SGValue.uv0
        let dx: SGScalar = (uv.x - 0.5) * 2.0
        let dy: SGScalar = (uv.y - 0.5) * 2.0
        let angle: SGScalar = dy * 7.0 + dx * 5.0
        let r: SGScalar = sqrt(max(dx * dx + dy * dy, k(0.0001))) + wobble(angle, progress * 6.0) * 0.025

        let front: SGScalar = 0.2 + progress * 0.72
        let band: SGScalar = 0.06 * (1.2 - progress * 0.5)
        let crest: SGScalar = 1.0 - smoothstep(k(0), band, abs(r - front))
        let trail: SGScalar = (1.0 - smoothstep(k(0), band * 4.0, front - r)) * smoothstep(front - band * 4.0, front, r)
        let outer: SGScalar = 1.0 - smoothstep(k(0.9), k(1.0), r)

        let mid = lerp(SGValue.color3f(0.32, 0.015, 0.01), SGValue.color3f(1, 0.14, 0.03), crest)
        let tint = lerp(mid, SGValue.color3f(1, 0.72, 0.55), pow(crest, k(3.0)))
        let alpha: SGScalar = opacity * sat(crest * 0.55 + trail * 0.1) * outer
        return try await finish(color: tint * 1.2, opacity: alpha, cutoff: 0.01)
    }

    // MARK: - 7. Residual mist

    static func mist() async throws -> ShaderGraphMaterial {
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0)
        let dissolve = SGValue.floatParameter(name: "Dissolve", defaultValue: 0)
        let phase = SGValue.floatParameter(name: "Phase", defaultValue: 0)

        let uv = SGValue.uv0
        let u = uv.x
        let taper = tipTaper(u, reach: 0.35)
        let vDist: SGScalar = abs(uv.y - 0.5) * 2.0
        let soft: SGScalar = 1.0 - smoothstep(k(0), k(1), vDist)

        let wisp: SGScalar = sat(wobble(u * 16.0 + phase * 0.5, uv.y * 5.0 - phase * 0.7) * 0.5 + 0.5)
        let eroded: SGScalar = smoothstep(dissolve * 0.7 - 0.2, dissolve * 0.7 + 0.4, wisp)

        let tint = lerp(SGValue.color3f(0.22, 0.012, 0.008), SGValue.color3f(0.85, 0.16, 0.05), soft * 0.6)
        let alpha: SGScalar = opacity * taper * soft * soft * eroded * wisp * 0.3
        return try await finish(color: tint * 1.1, opacity: alpha, cutoff: 0.008)
    }

    // MARK: - 8. Space shard

    static func shard() async throws -> ShaderGraphMaterial {
        let n = normalize(SGValue.worldNormal)
        let view = normalize(SGValue.worldViewDirection)
        let fresnel: SGScalar = pow(1.0 - abs(dot(n, view)), k(2.0))
        let rim = lerp(SGValue.color3f(0.5, 0.03, 0.015), SGValue.color3f(1, 0.28, 0.06), fresnel)
        let color = SGValue.color3f(0.025, 0.003, 0.002) + rim * (fresnel * 1.8 + 0.15)
        return try await finishOpaque(color: color)
    }
}
