//
//  HeavenSplitterFullMaterials.swift
//  xushici
//
//  RealityKit GPU custom shaders built via ShaderGraphCoder (native visionOS
//  ShaderGraphMaterial compilation path; CustomMaterial is unavailable on visionOS).
//
//  Shaders implemented:
//    1. CoreLine Shader      — ultra-thin HDR pure-white sword flash + ice-blue rim + UV noise
//    2. InnerGlow Shader     — 5× width ice-blue-white soft halo
//    3. OuterGlow Shader     — 15× width pale purple-white energy mist with flowing noise
//    4. RiftFrontLip Shader  — irregular jagged upper/lower edges (white → ice-blue → violet)
//    5. RiftAbyssVoid Shader — opaque deep purple-black cosmic void (NOT transparent!) + UV warp
//    6. Shockwave Shader     — hollow-center radial wave front with noise distortion
//    7. ResidualMist Shader  — post-closure purple-violet lingering haze
//    8. DebrisShard Shader   — dark void crystal body + Fresnel glowing violet/ice-blue facets
//    9. EnergyParticle Shader— vertex-color × radial UV HDR soft core/halo
//

import CoreGraphics
import RealityKit
import ShaderGraphCoder
import simd

enum HeavenSplitterFullMaterials {

    // MARK: - Core Math Helpers (Pure MaterialX Arithmetic Nodes)

    private static func sgClamp01(_ x: SGScalar) -> SGScalar {
        ShaderGraphCoder.clamp(x, min: 0.0, max: 1.0)
    }

    private static func sgSmoothstep(_ edge0: SGScalar, _ edge1: SGScalar, _ x: SGScalar) -> SGScalar {
        let denom = max(edge1 - edge0, SGValue.float(0.0001))
        let t = sgClamp01((x - edge0) / denom)
        return t * t * (SGValue.float(3.0) - SGValue.float(2.0) * t)
    }

    private static func sgLerp(_ a: SGScalar, _ b: SGScalar, _ t: SGScalar) -> SGScalar {
        a + (b - a) * sgClamp01(t)
    }

    private static func sgLerpColor(_ a: SGColor, _ b: SGColor, _ t: SGScalar) -> SGColor {
        let k = sgClamp01(t)
        return a * (SGValue.float(1.0) - k) + b * k
    }

    /// Longitudinal sword/rift tip envelope: 0 at u=0 and u=1, smooth full span across center.
    private static func sgSpanEnvelope(_ u: SGScalar) -> SGScalar {
        let fromEnds = SGValue.float(1.0) - abs(u - SGValue.float(0.5)) * SGValue.float(2.0)
        return sgSmoothstep(SGValue.float(0.0), SGValue.float(0.24), fromEnds)
    }

    // MARK: - 1. CoreLine Shader

    @MainActor
    static func makeCoreLine() async throws -> ShaderGraphMaterial {
        let slashSweep = SGValue.floatParameter(name: "SlashSweep", defaultValue: 0.0)
        let widthScale = SGValue.floatParameter(name: "WidthScale", defaultValue: 1.0)
        let coreIntensity = SGValue.floatParameter(name: "CoreIntensity", defaultValue: 2.35)
        let timePhase = SGValue.floatParameter(name: "TimePhase", defaultValue: 0.0)
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0.0)

        let uv = SGValue.uv0
        let u = uv.x
        let v = uv.y

        // Fast horizontal sword sweep (left → right in 0.08s) + sharp leading glint.
        let sweepMask = SGValue.float(1.0) - sgSmoothstep(
            slashSweep - SGValue.float(0.06),
            slashSweep + SGValue.float(0.005),
            u
        )
        let tipTaper = sgSpanEnvelope(u)

        // Subtle organic energy perturbation (low-amplitude so line stays razor straight).
        let waveNoise =
            sin(u * SGValue.float(43.0) + timePhase * SGValue.float(16.0)) * SGValue.float(0.55) +
            sin(u * SGValue.float(97.0) - timePhase * SGValue.float(23.0)) * SGValue.float(0.45)
        let vPerturbed = v + waveNoise * SGValue.float(0.022) * tipTaper
        let vDist = abs(vPerturbed - SGValue.float(0.5)) * SGValue.float(2.0)

        let effWidth = max(widthScale * tipTaper, SGValue.float(0.02))
        let coreHalf = effWidth * SGValue.float(0.34)
        let rimHalf = effWidth * SGValue.float(0.94)

        let coreMask = SGValue.float(1.0) - sgSmoothstep(SGValue.float(0.0), coreHalf, vDist)
        let rimMask = SGValue.float(1.0) - sgSmoothstep(SGValue.float(0.0), rimHalf, vDist)

        // Subtle energy shimmer along length (comfort-safe amplitude).
        let shimmer = SGValue.float(0.92) +
            sin(u * SGValue.float(61.0) + timePhase * SGValue.float(14.0)) * SGValue.float(0.08)

        let pureWhite = SGValue.color3f(1.0, 1.0, 1.0)
        let iceBlue = SGValue.color3f(0.54, 0.86, 1.0)
        let edgeBlend = sgSmoothstep(coreHalf * SGValue.float(0.5), rimHalf, vDist)
        let baseTint = sgLerpColor(pureWhite, iceBlue, edgeBlend)

        let brightness = (coreMask * SGValue.float(1.45) + rimMask * SGValue.float(0.55)) * coreIntensity * shimmer
        let color = baseTint * brightness

        let alphaRaw = opacity * sweepMask * sgClamp01(coreMask + rimMask * SGValue.float(0.75)) * tipTaper
        let visible = ifGreater(alphaRaw, SGValue.float(0.015), trueResult: alphaRaw, falseResult: SGValue.float(0.0))

        let surface = unlitSurface(
            color: color,
            opacity: visible,
            opacityThreshold: SGValue.float(0.015),
            applyPostProcessToneMap: false,
            hasPremultipliedAlpha: false
        )
        var mat = try await ShaderGraphMaterial(surface: surface)
        mat.faceCulling = .none
        return mat
    }

    @MainActor
    static func applyCoreLine(
        _ material: inout ShaderGraphMaterial,
        slashSweep: Float,
        widthScale: Float,
        coreIntensity: Float,
        timePhase: Float,
        opacity: Float
    ) {
        try? material.setParameter(name: "SlashSweep", value: .float(slashSweep))
        try? material.setParameter(name: "WidthScale", value: .float(widthScale))
        try? material.setParameter(name: "CoreIntensity", value: .float(coreIntensity))
        try? material.setParameter(name: "TimePhase", value: .float(timePhase))
        try? material.setParameter(name: "Opacity", value: .float(opacity))
        material.faceCulling = .none
    }

    // MARK: - 2. InnerGlow Shader (5× CoreLine Width, Ice-Blue-White)

    @MainActor
    static func makeInnerGlow() async throws -> ShaderGraphMaterial {
        let slashSweep = SGValue.floatParameter(name: "SlashSweep", defaultValue: 0.0)
        let glowIntensity = SGValue.floatParameter(name: "GlowIntensity", defaultValue: 1.05)
        let timePhase = SGValue.floatParameter(name: "TimePhase", defaultValue: 0.0)
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0.0)

        let uv = SGValue.uv0
        let u = uv.x
        let v = uv.y

        let sweepMask = SGValue.float(1.0) - sgSmoothstep(
            slashSweep - SGValue.float(0.09),
            slashSweep + SGValue.float(0.01),
            u
        )
        let tipTaper = sgSpanEnvelope(u)

        let vDist = abs(v - SGValue.float(0.5)) * SGValue.float(2.0)
        let radial = SGValue.float(1.0) - sgSmoothstep(SGValue.float(0.0), max(tipTaper, SGValue.float(0.05)), vDist)
        let softFalloff = radial * radial

        let breath = SGValue.float(0.94) + sin(u * SGValue.float(29.0) - timePhase * SGValue.float(9.0)) * SGValue.float(0.06)

        let centerIceWhite = SGValue.color3f(0.92, 0.98, 1.0)
        let outerIceBlue = SGValue.color3f(0.45, 0.78, 1.0)
        let tint = sgLerpColor(outerIceBlue, centerIceWhite, radial)
        let color = tint * (glowIntensity * SGValue.float(1.20) * breath)

        let alphaRaw = opacity * sweepMask * softFalloff * tipTaper * SGValue.float(0.68)
        let visible = ifGreater(alphaRaw, SGValue.float(0.012), trueResult: alphaRaw, falseResult: SGValue.float(0.0))

        let surface = unlitSurface(
            color: color,
            opacity: visible,
            opacityThreshold: SGValue.float(0.012),
            applyPostProcessToneMap: false,
            hasPremultipliedAlpha: false
        )
        var mat = try await ShaderGraphMaterial(surface: surface)
        mat.faceCulling = .none
        return mat
    }

    @MainActor
    static func applyInnerGlow(
        _ material: inout ShaderGraphMaterial,
        slashSweep: Float,
        glowIntensity: Float,
        timePhase: Float,
        opacity: Float
    ) {
        try? material.setParameter(name: "SlashSweep", value: .float(slashSweep))
        try? material.setParameter(name: "GlowIntensity", value: .float(glowIntensity))
        try? material.setParameter(name: "TimePhase", value: .float(timePhase))
        try? material.setParameter(name: "Opacity", value: .float(opacity))
        material.faceCulling = .none
    }

    // MARK: - 3. OuterGlow Shader (15× CoreLine Width, Pale Purple-White Mist)

    @MainActor
    static func makeOuterGlow(noiseTexture: TextureResource?) async throws -> ShaderGraphMaterial {
        let slashSweep = SGValue.floatParameter(name: "SlashSweep", defaultValue: 0.0)
        let glowIntensity = SGValue.floatParameter(name: "GlowIntensity", defaultValue: 1.0)
        let flowPhase = SGValue.floatParameter(name: "FlowPhase", defaultValue: 0.0)
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0.0)

        let uv = SGValue.uv0
        let u = uv.x
        let v = uv.y

        let sweepMask = SGValue.float(1.0) - sgSmoothstep(
            slashSweep - SGValue.float(0.14),
            slashSweep + SGValue.float(0.02),
            u
        )
        let tipTaper = sgSpanEnvelope(u)
        let vDist = abs(v - SGValue.float(0.5)) * SGValue.float(2.0)
        let mistEnvelope = SGValue.float(1.0) - sgSmoothstep(SGValue.float(0.0), SGValue.float(1.0), vDist)

        let noiseMask: SGScalar
        if let noiseTexture {
            let tex = SGValue.texture(noiseTexture)
            let sampleUV = SGValue.vector2f(
                u * SGValue.float(3.2) + flowPhase * SGValue.float(0.08),
                v * SGValue.float(1.4) - flowPhase * SGValue.float(0.04)
            )
            let n = tex.sampleColor3f(texcoord: sampleUV, uWrapMode: .repeated, vWrapMode: .repeated)
            noiseMask = SGValue.float(0.55) + n.g * SGValue.float(0.30) + n.b * SGValue.float(0.25)
        } else {
            noiseMask = SGValue.float(0.80) + sin(u * SGValue.float(19.0) + flowPhase * SGValue.float(3.0)) * SGValue.float(0.20)
        }

        let paleViolet = SGValue.color3f(0.72, 0.56, 1.0)
        let paleIceWhite = SGValue.color3f(0.88, 0.90, 1.0)
        let tint = sgLerpColor(paleViolet, paleIceWhite, mistEnvelope * SGValue.float(0.65))
        let color = tint * (glowIntensity * SGValue.float(0.82))

        // Low alpha ceiling (~0.32) to minimize overdraw while preserving wide energy aura.
        let alphaRaw = opacity * sweepMask * mistEnvelope * mistEnvelope * tipTaper * noiseMask * SGValue.float(0.34)
        let visible = ifGreater(alphaRaw, SGValue.float(0.01), trueResult: alphaRaw, falseResult: SGValue.float(0.0))

        let surface = unlitSurface(
            color: color,
            opacity: visible,
            opacityThreshold: SGValue.float(0.01),
            applyPostProcessToneMap: false,
            hasPremultipliedAlpha: false
        )
        var mat = try await ShaderGraphMaterial(surface: surface)
        mat.faceCulling = .none
        return mat
    }

    @MainActor
    static func applyOuterGlow(
        _ material: inout ShaderGraphMaterial,
        slashSweep: Float,
        glowIntensity: Float,
        flowPhase: Float,
        opacity: Float
    ) {
        try? material.setParameter(name: "SlashSweep", value: .float(slashSweep))
        try? material.setParameter(name: "GlowIntensity", value: .float(glowIntensity))
        try? material.setParameter(name: "FlowPhase", value: .float(flowPhase))
        try? material.setParameter(name: "Opacity", value: .float(opacity))
        material.faceCulling = .none
    }

    // MARK: - 4 & 5. Shared Spatial Rift Tear Geometry Math (Front Lip + 3D Abyss Cavity)

    /// Computes asymmetric irregular `upperEdge` and `lowerEdge` in UV.y ∈ [0, 1] around 0.5,
    /// opening from center (`u = 0.5`) outward toward both tips (`u = 0, 1`).
    private static func computeRiftEdges(
        u: SGScalar,
        v: SGScalar,
        riftOpen: SGScalar,
        heightScale: SGScalar,
        flowPhase: SGScalar,
        noiseTex: SGTexture?
    ) -> (upperEdge: SGScalar, lowerEdge: SGScalar, localOpen: SGScalar) {
        let distFromCenter = abs(u - SGValue.float(0.5)) * SGValue.float(2.0)
        // Center-outward spread: center opens immediately, tips follow smoothly.
        let spreadFront = riftOpen * SGValue.float(1.24)
        let horizontalReach = SGValue.float(1.0) - sgSmoothstep(
            max(spreadFront - SGValue.float(0.24), SGValue.float(0.0)),
            spreadFront + SGValue.float(0.02),
            distFromCenter
        )

        // Natural lenticular silhouette: widest in middle, sharp needle points at ends.
        let endFactor = SGValue.float(1.0) - distFromCenter
        let archShape = sgSmoothstep(SGValue.float(0.0), SGValue.float(0.42), endFactor)
            * (SGValue.float(0.65) + SGValue.float(0.35) * endFactor)

        let localOpen = sgClamp01(riftOpen) * horizontalReach * archShape * heightScale

        let upperJagged: SGScalar
        let lowerJagged: SGScalar
        if let noiseTex {
            let upUV = SGValue.vector2f(
                u * SGValue.float(4.5) + flowPhase * SGValue.float(0.05),
                SGValue.float(0.23) + sin(u * SGValue.float(13.0)) * SGValue.float(0.05)
            )
            let loUV = SGValue.vector2f(
                u * SGValue.float(4.5) - flowPhase * SGValue.float(0.045) + SGValue.float(0.41),
                SGValue.float(0.77) + cos(u * SGValue.float(17.0)) * SGValue.float(0.05)
            )
            let sUp = noiseTex.sampleColor3f(texcoord: upUV, uWrapMode: .repeated, vWrapMode: .repeated)
            let sLo = noiseTex.sampleColor3f(texcoord: loUV, uWrapMode: .repeated, vWrapMode: .repeated)

            let microUp = sin(u * SGValue.float(79.0) + flowPhase * SGValue.float(2.4)) * SGValue.float(0.14)
            let microLo = cos(u * SGValue.float(83.0) - flowPhase * SGValue.float(2.1)) * SGValue.float(0.14)
            upperJagged = (sUp.r - SGValue.float(0.42)) * SGValue.float(0.85) + microUp
            lowerJagged = (sLo.r - SGValue.float(0.42)) * SGValue.float(0.85) + microLo
        } else {
            upperJagged = sin(u * SGValue.float(31.0)) * SGValue.float(0.25)
                + sin(u * SGValue.float(73.0) + flowPhase * SGValue.float(2.0)) * SGValue.float(0.15)
            lowerJagged = cos(u * SGValue.float(29.0) + SGValue.float(1.3)) * SGValue.float(0.25)
                + cos(u * SGValue.float(67.0) - flowPhase * SGValue.float(2.0)) * SGValue.float(0.15)
        }

        let baseHalfSpan = localOpen * SGValue.float(0.28)
        let upperOffset = max(baseHalfSpan * (SGValue.float(1.0) + upperJagged * SGValue.float(0.55)), SGValue.float(0.0))
        let lowerOffset = max(baseHalfSpan * (SGValue.float(1.0) + lowerJagged * SGValue.float(0.55)), SGValue.float(0.0))

        let _ = v // kept in signature for symmetry
        return (
            upperEdge: SGValue.float(0.5) + upperOffset,
            lowerEdge: SGValue.float(0.5) - lowerOffset,
            localOpen: localOpen
        )
    }

    // MARK: - 4. RiftAbyssVoid Shader (3D Recessed Opaque Deep Purple-Black Interior)

    /// Renders the 3D concave abyssal pocket behind the torn lips.
    /// Interior is **opaque deep purple-black** (never transparent passthrough!) with slow-flowing
    /// UV-distorted cosmic violet/indigo energy filaments and stereo Fresnel depth shading.
    @MainActor
    static func makeRiftAbyssVoid(noiseTexture: TextureResource?) async throws -> ShaderGraphMaterial {
        let riftOpen = SGValue.floatParameter(name: "RiftOpen", defaultValue: 0.0)
        let heightScale = SGValue.floatParameter(name: "HeightScale", defaultValue: 1.0)
        let edgeIntensity = SGValue.floatParameter(name: "EdgeIntensity", defaultValue: 1.85)
        let flowPhase = SGValue.floatParameter(name: "FlowPhase", defaultValue: 0.0)
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0.0)

        let uv = SGValue.uv0
        let u = uv.x
        let v = uv.y
        let tex = noiseTexture.map { SGValue.texture($0) }

        let edges = computeRiftEdges(
            u: u,
            v: v,
            riftOpen: riftOpen,
            heightScale: heightScale,
            flowPhase: flowPhase,
            noiseTex: tex
        )

        // Slight outer margin so the recessed cavity completely seals behind the front glowing lips.
        let sealMargin = edges.localOpen * SGValue.float(0.06)
        let insideUpper = SGValue.float(1.0) - sgSmoothstep(
            edges.upperEdge,
            edges.upperEdge + SGValue.float(0.018) + sealMargin,
            v
        )
        let insideLower = sgSmoothstep(
            edges.lowerEdge - SGValue.float(0.018) - sealMargin,
            edges.lowerEdge,
            v
        )
        let activeSpan = sgSmoothstep(SGValue.float(0.002), SGValue.float(0.018), edges.localOpen)
        let insideMask = insideUpper * insideLower * activeSpan

        // UV distortion + dual counter-flowing nebula layers inside the abyss.
        let warpX = sin(u * SGValue.float(19.0) + v * SGValue.float(11.0) + flowPhase * SGValue.float(0.9)) * SGValue.float(0.045)
        let warpY = cos(u * SGValue.float(14.0) - v * SGValue.float(17.0) + flowPhase * SGValue.float(0.7)) * SGValue.float(0.065)

        let filamentVal: SGScalar
        let nebulaVal: SGScalar
        if let tex {
            let uvA = SGValue.vector2f(
                u * SGValue.float(3.8) + warpX + flowPhase * SGValue.float(0.06),
                v * SGValue.float(2.4) + warpY - flowPhase * SGValue.float(0.03)
            )
            let uvB = SGValue.vector2f(
                u * SGValue.float(6.2) - warpX - flowPhase * SGValue.float(0.045),
                v * SGValue.float(3.6) + warpY + flowPhase * SGValue.float(0.05)
            )
            let sA = tex.sampleColor3f(texcoord: uvA, uWrapMode: .repeated, vWrapMode: .repeated)
            let sB = tex.sampleColor3f(texcoord: uvB, uWrapMode: .repeated, vWrapMode: .repeated)
            filamentVal = sgClamp01(sA.g * SGValue.float(0.6) + sB.r * SGValue.float(0.5) - SGValue.float(0.25))
            nebulaVal = sgClamp01(sA.b * SGValue.float(0.65) + sB.b * SGValue.float(0.45))
        } else {
            filamentVal = sgClamp01(sin((u + warpX) * SGValue.float(32.0) + flowPhase) * SGValue.float(0.5) + SGValue.float(0.5))
            nebulaVal = sgClamp01(cos((v + warpY) * SGValue.float(16.0) - flowPhase) * SGValue.float(0.5) + SGValue.float(0.5))
        }

        // View-dependent stereo depth cue inside the concave vault.
        let nWorld = normalize(SGValue.worldNormal)
        let vWorld = normalize(SGValue.worldViewDirection)
        let ndotv = max(dot(nWorld, vWorld), SGValue.float(0.0))
        let grazing = pow(SGValue.float(1.0) - ndotv, SGValue.float(2.2))

        // Deep purple-black core (NOT transparent!), enriched with dark indigo/violet cosmic veins.
        let abyssBlackPurple = SGValue.color3f(0.022, 0.005, 0.052)
        let deepIndigoNebula = SGValue.color3f(0.085, 0.022, 0.195)
        let arcaneVioletVein = SGValue.color3f(0.28, 0.09, 0.56)
        let deepIceGlint = SGValue.color3f(0.22, 0.48, 0.85)

        let baseVoid = sgLerpColor(abyssBlackPurple, deepIndigoNebula, nebulaVal * SGValue.float(0.75))
        let withVeins = baseVoid
            + arcaneVioletVein * (filamentVal * filamentVal * SGValue.float(0.55) + grazing * SGValue.float(0.28))
            + deepIceGlint * (pow(filamentVal, SGValue.float(3.5)) * SGValue.float(0.22) * edgeIntensity * SGValue.float(0.5))

        // Near-opaque (0.98) inside the rift so real-world passthrough NEVER bleeds through the void!
        let alphaRaw = insideMask * sgClamp01(opacity * SGValue.float(1.08)) * SGValue.float(0.985)
        let visible = ifGreater(alphaRaw, SGValue.float(0.04), trueResult: alphaRaw, falseResult: SGValue.float(0.0))

        let surface = unlitSurface(
            color: withVeins,
            opacity: visible,
            opacityThreshold: SGValue.float(0.04),
            applyPostProcessToneMap: false,
            hasPremultipliedAlpha: false
        )
        var mat = try await ShaderGraphMaterial(surface: surface)
        mat.faceCulling = .none
        return mat
    }

    // MARK: - 5. RiftFrontLip Shader (Foreground Jagged White / Ice-Blue / Violet Energy Rim)

    /// Renders the foreground torn-space energy lips (`z = +0.02m`), leaving the inner aperture
    /// open so both eyes look past the razor lips into the recessed `-1.85m` 3D purple-black abyss!
    @MainActor
    static func makeRiftFrontLip(noiseTexture: TextureResource?) async throws -> ShaderGraphMaterial {
        let riftOpen = SGValue.floatParameter(name: "RiftOpen", defaultValue: 0.0)
        let heightScale = SGValue.floatParameter(name: "HeightScale", defaultValue: 1.0)
        let edgeIntensity = SGValue.floatParameter(name: "EdgeIntensity", defaultValue: 1.85)
        let flowPhase = SGValue.floatParameter(name: "FlowPhase", defaultValue: 0.0)
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0.0)

        let uv = SGValue.uv0
        let u = uv.x
        let v = uv.y
        let tex = noiseTexture.map { SGValue.texture($0) }

        let edges = computeRiftEdges(
            u: u,
            v: v,
            riftOpen: riftOpen,
            heightScale: heightScale,
            flowPhase: flowPhase,
            noiseTex: tex
        )

        let activeSpan = sgSmoothstep(SGValue.float(0.002), SGValue.float(0.02), edges.localOpen)

        // Distance to nearest upper or lower irregular torn lip.
        let distUpper = abs(v - edges.upperEdge)
        let distLower = abs(v - edges.lowerEdge)
        let lipDist = min(distUpper, distLower)

        // 3-tier energy rim along the irregular upper & lower edges:
        //   Tier 1 (tightest): pure HDR white razor edge
        //   Tier 2 (mid):      intense ice-blue plasma
        //   Tier 3 (widest):   arcane violet corona
        let lipScale = SGValue.float(0.55) + edges.localOpen * SGValue.float(0.65)
        let whiteBand = SGValue.float(1.0) - sgSmoothstep(
            SGValue.float(0.0),
            SGValue.float(0.016) * lipScale,
            lipDist
        )
        let iceBand = SGValue.float(1.0) - sgSmoothstep(
            SGValue.float(0.0),
            SGValue.float(0.052) * lipScale,
            lipDist
        )
        let violetBand = SGValue.float(1.0) - sgSmoothstep(
            SGValue.float(0.0),
            SGValue.float(0.135) * lipScale,
            lipDist
        )

        // Subtle crackling energy modulation along the torn boundary.
        let crackle = SGValue.float(0.86) +
            sin(u * SGValue.float(71.0) + flowPhase * SGValue.float(11.0)) * SGValue.float(0.09) +
            cos(u * SGValue.float(113.0) - flowPhase * SGValue.float(15.0)) * SGValue.float(0.05)

        // Subtle dark purple-black inner bevel just inside the lip for extra stereo depth framing.
        let insideTear = sgSmoothstep(edges.lowerEdge, edges.lowerEdge + SGValue.float(0.02), v)
            * (SGValue.float(1.0) - sgSmoothstep(edges.upperEdge - SGValue.float(0.02), edges.upperEdge, v))
        let innerBevel = insideTear * violetBand * SGValue.float(0.32)

        let whiteColor = SGValue.color3f(1.0, 1.0, 1.0)
        let iceBlueColor = SGValue.color3f(0.46, 0.86, 1.0)
        let violetColor = SGValue.color3f(0.62, 0.20, 1.0)
        let bevelDark = SGValue.color3f(0.03, 0.008, 0.07)

        let rimGlow =
            whiteColor * (whiteBand * SGValue.float(2.05)) +
            iceBlueColor * (iceBand * SGValue.float(1.15)) +
            violetColor * (violetBand * SGValue.float(0.85))
        let finalColor = rimGlow * (edgeIntensity * crackle) + bevelDark * innerBevel

        let rimAlpha = sgClamp01(
            whiteBand * SGValue.float(1.0) +
            iceBand * SGValue.float(0.72) +
            violetBand * SGValue.float(0.42) +
            innerBevel
        )
        let alphaRaw = opacity * activeSpan * rimAlpha
        let visible = ifGreater(alphaRaw, SGValue.float(0.015), trueResult: alphaRaw, falseResult: SGValue.float(0.0))

        let surface = unlitSurface(
            color: finalColor,
            opacity: visible,
            opacityThreshold: SGValue.float(0.015),
            applyPostProcessToneMap: false,
            hasPremultipliedAlpha: false
        )
        var mat = try await ShaderGraphMaterial(surface: surface)
        mat.faceCulling = .none
        return mat
    }

    @MainActor
    static func applyRift(
        _ material: inout ShaderGraphMaterial,
        riftOpen: Float,
        heightScale: Float,
        edgeIntensity: Float,
        flowPhase: Float,
        opacity: Float
    ) {
        try? material.setParameter(name: "RiftOpen", value: .float(riftOpen))
        try? material.setParameter(name: "HeightScale", value: .float(heightScale))
        try? material.setParameter(name: "EdgeIntensity", value: .float(edgeIntensity))
        try? material.setParameter(name: "FlowPhase", value: .float(flowPhase))
        try? material.setParameter(name: "Opacity", value: .float(opacity))
        material.faceCulling = .none
    }

    // MARK: - 6. Shockwave Shader (Hollow-Center Radial Wave + Noise Ripple)

    @MainActor
    static func makeShockwave(noiseTexture: TextureResource?) async throws -> ShaderGraphMaterial {
        let waveProgress = SGValue.floatParameter(name: "WaveProgress", defaultValue: 0.0)
        let intensity = SGValue.floatParameter(name: "Intensity", defaultValue: 1.5)
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0.0)

        let uv = SGValue.uv0
        let dx = (uv.x - SGValue.float(0.5)) * SGValue.float(2.0)
        let dy = (uv.y - SGValue.float(0.5)) * SGValue.float(2.0)
        let radius = sqrt(max(dx * dx + dy * dy, SGValue.float(0.0001)))

        let ripple: SGScalar
        if let noiseTexture {
            let tex = SGValue.texture(noiseTexture)
            let nUV = SGValue.vector2f(
                uv.x * SGValue.float(2.5) + waveProgress * SGValue.float(0.25),
                uv.y * SGValue.float(2.5) - waveProgress * SGValue.float(0.20)
            )
            let s = tex.sampleColor3f(texcoord: nUV, uWrapMode: .repeated, vWrapMode: .repeated)
            ripple = (s.r - SGValue.float(0.5)) * SGValue.float(0.08)
        } else {
            ripple = sin(dx * SGValue.float(14.0) + dy * SGValue.float(14.0)) * SGValue.float(0.04)
        }

        let rPerturbed = radius + ripple
        let frontRadius = SGValue.float(0.24) + sgClamp01(waveProgress) * SGValue.float(0.70)
        let bandWidth = SGValue.float(0.16) * (SGValue.float(1.15) - sgClamp01(waveProgress) * SGValue.float(0.45))

        let distToFront = abs(rPerturbed - frontRadius)
        let crest = SGValue.float(1.0) - sgSmoothstep(SGValue.float(0.0), bandWidth, distToFront)
        // Hollow center guard so shockwave never obscures CoreLine or Rift center.
        let centerHole = sgSmoothstep(SGValue.float(0.16), SGValue.float(0.30), radius)
        let outerClip = SGValue.float(1.0) - sgSmoothstep(SGValue.float(0.88), SGValue.float(1.0), radius)

        let whiteCrest = SGValue.color3f(1.0, 1.0, 1.0)
        let iceWave = SGValue.color3f(0.52, 0.86, 1.0)
        let violetTail = SGValue.color3f(0.64, 0.32, 1.0)

        let midMix = sgLerpColor(violetTail, iceWave, crest)
        let finalTint = sgLerpColor(midMix, whiteCrest, pow(crest, SGValue.float(2.4)))
        let color = finalTint * (intensity * SGValue.float(1.35))

        let alphaRaw = opacity * crest * centerHole * outerClip * SGValue.float(0.78)
        let visible = ifGreater(alphaRaw, SGValue.float(0.012), trueResult: alphaRaw, falseResult: SGValue.float(0.0))

        let surface = unlitSurface(
            color: color,
            opacity: visible,
            opacityThreshold: SGValue.float(0.012),
            applyPostProcessToneMap: false,
            hasPremultipliedAlpha: false
        )
        var mat = try await ShaderGraphMaterial(surface: surface)
        mat.faceCulling = .none
        return mat
    }

    @MainActor
    static func applyShockwave(
        _ material: inout ShaderGraphMaterial,
        waveProgress: Float,
        intensity: Float,
        opacity: Float
    ) {
        try? material.setParameter(name: "WaveProgress", value: .float(waveProgress))
        try? material.setParameter(name: "Intensity", value: .float(intensity))
        try? material.setParameter(name: "Opacity", value: .float(opacity))
        material.faceCulling = .none
    }

    // MARK: - 7. ResidualMist Shader (Lingering Purple-Violet Scar After Closure)

    @MainActor
    static func makeResidualMist(noiseTexture: TextureResource?) async throws -> ShaderGraphMaterial {
        let flowPhase = SGValue.floatParameter(name: "FlowPhase", defaultValue: 0.0)
        let dissolve = SGValue.floatParameter(name: "Dissolve", defaultValue: 0.0)
        let intensity = SGValue.floatParameter(name: "Intensity", defaultValue: 1.0)
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0.0)

        let uv = SGValue.uv0
        let u = uv.x
        let v = uv.y

        let tipTaper = sgSpanEnvelope(u)
        let vDist = abs(v - SGValue.float(0.5)) * SGValue.float(2.0)
        let vSoft = SGValue.float(1.0) - sgSmoothstep(SGValue.float(0.0), SGValue.float(1.0), vDist)

        let wisp: SGScalar
        if let noiseTexture {
            let tex = SGValue.texture(noiseTexture)
            let uv1 = SGValue.vector2f(
                u * SGValue.float(4.2) + flowPhase * SGValue.float(0.07),
                v * SGValue.float(2.0) - flowPhase * SGValue.float(0.09)
            )
            let s = tex.sampleColor3f(texcoord: uv1, uWrapMode: .repeated, vWrapMode: .repeated)
            let rawWisp = s.g * SGValue.float(0.55) + s.b * SGValue.float(0.45)
            // Erode wisps progressively as Dissolve rises 0 → 1.
            wisp = sgSmoothstep(dissolve * SGValue.float(0.75), SGValue.float(0.95), rawWisp)
        } else {
            wisp = SGValue.float(0.6)
        }

        let deepViolet = SGValue.color3f(0.52, 0.18, 0.92)
        let paleLavender = SGValue.color3f(0.78, 0.72, 1.0)
        let color = sgLerpColor(deepViolet, paleLavender, vSoft * SGValue.float(0.6)) * (intensity * SGValue.float(1.1))

        let alphaRaw = opacity * tipTaper * vSoft * vSoft * wisp * SGValue.float(0.48)
        let visible = ifGreater(alphaRaw, SGValue.float(0.01), trueResult: alphaRaw, falseResult: SGValue.float(0.0))

        let surface = unlitSurface(
            color: color,
            opacity: visible,
            opacityThreshold: SGValue.float(0.01),
            applyPostProcessToneMap: false,
            hasPremultipliedAlpha: false
        )
        var mat = try await ShaderGraphMaterial(surface: surface)
        mat.faceCulling = .none
        return mat
    }

    @MainActor
    static func applyResidualMist(
        _ material: inout ShaderGraphMaterial,
        flowPhase: Float,
        dissolve: Float,
        intensity: Float,
        opacity: Float
    ) {
        try? material.setParameter(name: "FlowPhase", value: .float(flowPhase))
        try? material.setParameter(name: "Dissolve", value: .float(dissolve))
        try? material.setParameter(name: "Intensity", value: .float(intensity))
        try? material.setParameter(name: "Opacity", value: .float(opacity))
        material.faceCulling = .none
    }

    // MARK: - 8. DebrisShard Shader (3D Fractured Void Crystal)

    @MainActor
    static func makeDebrisShard() async throws -> ShaderGraphMaterial {
        let rimIntensity = SGValue.floatParameter(name: "RimIntensity", defaultValue: 1.6)
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0.0)

        let nWorld = normalize(SGValue.worldNormal)
        let vWorld = normalize(SGValue.worldViewDirection)
        let ndotv = max(dot(nWorld, vWorld), SGValue.float(0.0))
        let fresnel = pow(SGValue.float(1.0) - ndotv, SGValue.float(2.1))

        let obsidianCore = SGValue.color3f(0.045, 0.012, 0.095)
        let violetFacet = SGValue.color3f(0.64, 0.24, 1.0)
        let iceRim = SGValue.color3f(0.65, 0.90, 1.0)

        let rimTint = sgLerpColor(violetFacet, iceRim, pow(fresnel, SGValue.float(1.6)))
        let color = obsidianCore + rimTint * (fresnel * rimIntensity * SGValue.float(1.4) + SGValue.float(0.18))

        let visible = ifGreater(opacity, SGValue.float(0.02), trueResult: opacity, falseResult: SGValue.float(0.0))
        let surface = unlitSurface(
            color: color,
            opacity: visible,
            opacityThreshold: SGValue.float(0.02),
            applyPostProcessToneMap: false,
            hasPremultipliedAlpha: false
        )
        return try await ShaderGraphMaterial(surface: surface)
    }

    @MainActor
    static func applyDebrisShard(
        _ material: inout ShaderGraphMaterial,
        rimIntensity: Float,
        opacity: Float
    ) {
        try? material.setParameter(name: "RimIntensity", value: .float(rimIntensity))
        try? material.setParameter(name: "Opacity", value: .float(opacity))
    }

    // MARK: - 9. EnergyParticle Shader (LowLevelMesh Vertex Color × Radial UV Glow)

    @MainActor
    static func makeEnergyParticle() async throws -> ShaderGraphMaterial {
        let intensity = SGValue.floatParameter(name: "ParticleIntensity", defaultValue: 1.85)
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 1.0)

        let uv = SGValue.uv0
        let dx = (uv.x - SGValue.float(0.5)) * SGValue.float(2.0)
        let dy = (uv.y - SGValue.float(0.5)) * SGValue.float(2.0)
        let r2 = dx * dx + dy * dy

        let softHalo = max(SGValue.float(1.0) - r2, SGValue.float(0.0))
        let hotCore = max(SGValue.float(1.0) - r2 * SGValue.float(4.2), SGValue.float(0.0))
        let radialShape = softHalo * softHalo * SGValue.float(0.65) + hotCore * SGValue.float(0.85)

        let vtx = SGValue.geomcolorColor4(index: 0)
        let pureWhite = SGValue.color3f(1.0, 1.0, 1.0)
        let boostedRGB = sgLerpColor(vtx.rgb, pureWhite, hotCore * SGValue.float(0.55)) * intensity

        let alphaRaw = opacity * vtx.a * sgClamp01(radialShape)
        let visible = ifGreater(alphaRaw, SGValue.float(0.015), trueResult: alphaRaw, falseResult: SGValue.float(0.0))

        let surface = unlitSurface(
            color: boostedRGB,
            opacity: visible,
            opacityThreshold: SGValue.float(0.015),
            applyPostProcessToneMap: false,
            hasPremultipliedAlpha: false
        )
        var mat = try await ShaderGraphMaterial(surface: surface)
        mat.faceCulling = .none
        return mat
    }

    @MainActor
    static func applyEnergyParticle(
        _ material: inout ShaderGraphMaterial,
        intensity: Float,
        opacity: Float
    ) {
        try? material.setParameter(name: "ParticleIntensity", value: .float(intensity))
        try? material.setParameter(name: "Opacity", value: .float(opacity))
        material.faceCulling = .none
    }
}
