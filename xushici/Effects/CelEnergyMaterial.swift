//
//  CelEnergyMaterial.swift
//  xushici
//
//  ShaderGraphCoder: 3-band N·L cel shell + cel airwave burst (expanding arc).
//

import CoreGraphics
import RealityKit
import ShaderGraphCoder
import simd

enum CelEnergyMaterial {
    /// World-space key light — fixed.
    static let lightDirection = simd_normalize(SIMD3<Float>(-0.4, 0.85, 0.35))

    @MainActor
    static func make() async throws -> ShaderGraphMaterial {
        let baseColor = SGValue.color3fParameter(name: "BaseColor", defaultValue: [0.35, 0.70, 1.0])
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0.85)
        let rimIntensity = SGValue.floatParameter(name: "RimIntensity", defaultValue: 0)

        let n = normalize(SGValue.worldNormal)
        let light = normalize(SGValue.vector3f(Self.lightDirection))
        let ndotl = max(dot(n, light), SGValue.float(0))

        let bands = SGValue.float(3)
        let band = floor(ndotl * bands) / bands

        let shadow = baseColor * SGValue.float(0.28)
        let mid = baseColor * SGValue.float(0.62)
        let highlight = baseColor * SGValue.float(1.05)

        let afterShadow = ifGreater(band, SGValue.float(0.16), trueResult: mid, falseResult: shadow)
        let celBody = ifGreater(band, SGValue.float(0.49), trueResult: highlight, falseResult: afterShadow)

        let view = normalize(SGValue.worldViewDirection)
        let fresnel = pow(max(SGValue.float(1) - max(dot(n, view), SGValue.float(0)), SGValue.float(0)), 3)
        let rim = baseColor * (fresnel * rimIntensity)
        let color = celBody + rim

        let surface = unlitSurface(
            color: color,
            opacity: opacity,
            applyPostProcessToneMap: false,
            hasPremultipliedAlpha: false
        )
        return try await ShaderGraphMaterial(surface: surface)
    }

    @MainActor
    static func applyParameters(
        _ material: inout ShaderGraphMaterial,
        baseColor: SIMD3<Float>,
        opacity: Float,
        rimIntensity: Float
    ) {
        setColor(&material, name: "BaseColor", color: baseColor)
        try? material.setParameter(name: "Opacity", value: .float(opacity))
        try? material.setParameter(name: "RimIntensity", value: .float(rimIntensity))
    }

    /// See-through cel membrane: face nearly clear, fresnel edge keeps silhouette.
    /// Lets an inner noise core read from outside (no solid depth wall).
    @MainActor
    static func makeSeeThroughShell() async throws -> ShaderGraphMaterial {
        let baseColor = SGValue.color3fParameter(name: "BaseColor", defaultValue: [0.35, 0.70, 1.0])
        let faceOpacity = SGValue.floatParameter(name: "FaceOpacity", defaultValue: 0.08)
        let edgeOpacity = SGValue.floatParameter(name: "EdgeOpacity", defaultValue: 0.55)
        let rimIntensity = SGValue.floatParameter(name: "RimIntensity", defaultValue: 1.1)

        let n = normalize(SGValue.worldNormal)
        let light = normalize(SGValue.vector3f(Self.lightDirection))
        let ndotl = max(dot(n, light), SGValue.float(0))
        let band = floor(ndotl * SGValue.float(3)) / SGValue.float(3)
        let shadow = baseColor * SGValue.float(0.35)
        let mid = baseColor * SGValue.float(0.7)
        let highlight = baseColor * SGValue.float(1.05)
        let afterShadow = ifGreater(band, SGValue.float(0.16), trueResult: mid, falseResult: shadow)
        let celBody = ifGreater(band, SGValue.float(0.49), trueResult: highlight, falseResult: afterShadow)

        let view = normalize(SGValue.worldViewDirection)
        let fresnel = pow(
            max(SGValue.float(1) - max(dot(n, view), SGValue.float(0)), SGValue.float(0)),
            SGValue.float(2.2)
        )
        let rim = baseColor * (fresnel * rimIntensity)
        let color = celBody + rim

        // Front face stays clear; edge carries the shell read.
        let opacity = faceOpacity + fresnel * edgeOpacity

        let surface = unlitSurface(
            color: color,
            opacity: opacity,
            opacityThreshold: SGValue.float(0.03),
            applyPostProcessToneMap: false,
            hasPremultipliedAlpha: false
        )
        return try await ShaderGraphMaterial(surface: surface)
    }

    @MainActor
    static func applySeeThroughShellParameters(
        _ material: inout ShaderGraphMaterial,
        baseColor: SIMD3<Float>,
        faceOpacity: Float,
        edgeOpacity: Float,
        rimIntensity: Float
    ) {
        setColor(&material, name: "BaseColor", color: baseColor)
        try? material.setParameter(name: "FaceOpacity", value: .float(faceOpacity))
        try? material.setParameter(name: "EdgeOpacity", value: .float(edgeOpacity))
        try? material.setParameter(name: "RimIntensity", value: .float(rimIntensity))
    }

    /// Cel airwave burst: 3-band lighting, hard shell lip, one continuous longitude arc
    /// with soft dissolve lips. Expansion is driven by entity scale in the effect.
    @MainActor
    static func makeCelAirwaveBurst() async throws -> ShaderGraphMaterial {
        let baseColor = SGValue.color3fParameter(name: "BaseColor", defaultValue: [0.62, 0.55, 0.78])
        let edgeColor = SGValue.color3fParameter(name: "EdgeColor", defaultValue: [1.0, 0.96, 1.0])
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0.55)
        let arcCoverage = SGValue.floatParameter(name: "ArcCoverage", defaultValue: 0.42)
        let softLip = SGValue.floatParameter(name: "SoftLip", defaultValue: 0.10)
        let dissolvePhase = SGValue.floatParameter(name: "DissolvePhase", defaultValue: 0)

        let nWorld = normalize(SGValue.worldNormal)
        let nObj = normalize(SGValue.objectNormal)
        let view = normalize(SGValue.worldViewDirection)
        let light = normalize(SGValue.vector3f(Self.lightDirection))

        // --- Cel color (same 3-band language as the energy shell) ---
        let ndotl = max(dot(nWorld, light), SGValue.float(0))
        let band = floor(ndotl * SGValue.float(3)) / SGValue.float(3)
        let shadow = baseColor * SGValue.float(0.32)
        let mid = baseColor * SGValue.float(0.68)
        let highlight = baseColor * SGValue.float(1.08)
        let afterShadow = ifGreater(band, SGValue.float(0.16), trueResult: mid, falseResult: shadow)
        let celBody = ifGreater(band, SGValue.float(0.49), trueResult: highlight, falseResult: afterShadow)

        // Hard fresnel bands → thick “volume” lip without soft bloom.
        let ndotv = max(dot(nWorld, view), SGValue.float(0))
        let fresnel = max(SGValue.float(1) - ndotv, SGValue.float(0))
        let fBand = floor(fresnel * SGValue.float(3)) / SGValue.float(3)
        let shellWeight = ifGreater(
            fBand,
            SGValue.float(0.49),
            trueResult: SGValue.float(1),
            falseResult: ifGreater(
                fBand,
                SGValue.float(0.16),
                trueResult: SGValue.float(0.55),
                falseResult: SGValue.float(0.08)
            )
        )
        let onLip = ifGreater(fBand, SGValue.float(0.49), trueResult: SGValue.float(1), falseResult: SGValue.float(0))
        let color = mix(fg: edgeColor, bg: celBody, mix: onLip)

        // --- One continuous arc + soft lips (no mid-arc cuts) ---
        let angle = atan2(iny: nObj.z, inx: nObj.x)
        let u = angle / SGValue.float(2 * Float.pi) + SGValue.float(0.5)
        let arcPos = fract(u - dissolvePhase)

        let lip = max(softLip, SGValue.float(0.02))
        let fadeInRaw = arcPos / lip
        let fadeIn = max(
            ifGreater(fadeInRaw, SGValue.float(1), trueResult: SGValue.float(1), falseResult: fadeInRaw),
            SGValue.float(0)
        )
        let fadeOutRaw = (arcCoverage - arcPos) / lip
        let fadeOut = max(
            ifGreater(fadeOutRaw, SGValue.float(1), trueResult: SGValue.float(1), falseResult: fadeOutRaw),
            SGValue.float(0)
        )
        let inside = ifGreater(
            arcCoverage,
            arcPos,
            trueResult: SGValue.float(1),
            falseResult: SGValue.float(0)
        )
        let arcMask = fadeIn * fadeOut * inside

        let visible = opacity * shellWeight * arcMask

        let surface = unlitSurface(
            color: color,
            opacity: visible,
            applyPostProcessToneMap: false,
            hasPremultipliedAlpha: false
        )
        return try await ShaderGraphMaterial(surface: surface)
    }

    @MainActor
    static func applyAirwaveBurstParameters(
        _ material: inout ShaderGraphMaterial,
        baseColor: SIMD3<Float>,
        edgeColor: SIMD3<Float>,
        opacity: Float,
        arcCoverage: Float,
        softLip: Float,
        dissolvePhase: Float
    ) {
        setColor(&material, name: "BaseColor", color: baseColor)
        setColor(&material, name: "EdgeColor", color: edgeColor)
        try? material.setParameter(name: "Opacity", value: .float(opacity))
        try? material.setParameter(name: "ArcCoverage", value: .float(arcCoverage))
        try? material.setParameter(name: "SoftLip", value: .float(softLip))
        try? material.setParameter(name: "DissolvePhase", value: .float(dissolvePhase))
    }

    /// Limb-only ink rim. Face pixels are discarded so a transparent effect in front
    /// does not reveal a solid black shell (the old cel-strip 穿帮).
    @MainActor
    static func makeInkSilhouette() async throws -> ShaderGraphMaterial {
        let outlineColor = SGValue.color3fParameter(name: "OutlineColor", defaultValue: [0.05, 0.14, 0.32])
        let n = normalize(SGValue.worldNormal)
        let view = normalize(SGValue.worldViewDirection)
        let ndotv = max(dot(n, view), SGValue.float(0))
        let fresnel = pow(max(SGValue.float(1) - ndotv, SGValue.float(0)), SGValue.float(3.2))
        let visible = ifGreater(fresnel, SGValue.float(0.42), trueResult: SGValue.float(1), falseResult: SGValue.float(0))
        let surface = unlitSurface(
            color: outlineColor,
            opacity: visible,
            opacityThreshold: SGValue.float(0.42),
            applyPostProcessToneMap: false,
            hasPremultipliedAlpha: false
        )
        return try await ShaderGraphMaterial(surface: surface)
    }

    @MainActor
    static func applyInkSilhouette(_ material: inout ShaderGraphMaterial, outlineColor: SIMD3<Float>) {
        setColor(&material, name: "OutlineColor", color: outlineColor)
    }

    /// Cel strip airflow: UV-scroll bright filaments only (dark/base fully invisible).
    /// Premultiplied white — zero alpha cannot leave a black mesh silhouette.
    /// Animate only `FlowPhase` each frame — mesh stays static.
    @MainActor
    static func makeCelStripAirflow() async throws -> ShaderGraphMaterial {
        let baseColor = SGValue.color3fParameter(name: "BaseColor", defaultValue: [0.85, 0.94, 1.0])
        let edgeColor = SGValue.color3fParameter(name: "EdgeColor", defaultValue: [1.0, 1.0, 1.0])
        let outlineColor = SGValue.color3fParameter(name: "OutlineColor", defaultValue: [0.05, 0.14, 0.32])
        let outlineStrength = SGValue.floatParameter(name: "OutlineStrength", defaultValue: 0)
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0.95)
        let flowPhase = SGValue.floatParameter(name: "FlowPhase", defaultValue: 0)
        let uvTile = SGValue.floatParameter(name: "UVTile", defaultValue: 2.2)

        // Front/back identical: UV-only white filaments (no normal/view terms).
        let color = mix(fg: edgeColor, bg: baseColor, mix: SGValue.float(0.15))

        let uv = SGValue.uv0
        let v = uv.y
        let edgeDist = abs(v - SGValue.float(0.5)) * SGValue.float(2)
        let vFade = max(SGValue.float(1) - edgeDist, SGValue.float(0))
        let vMask = floor(vFade * SGValue.float(4) + SGValue.float(0.05)) / SGValue.float(4)
        let vGate = ifGreater(vMask, SGValue.float(0.25), trueResult: vMask, falseResult: SGValue.float(0))

        let uFil = fract(uv.x * uvTile - flowPhase)
        let uSpark = fract(uv.x * uvTile * SGValue.float(1.7) - flowPhase * SGValue.float(1.8))

        let filWave = abs(uFil - SGValue.float(0.5)) * SGValue.float(2)
        let densFilRaw = max(SGValue.float(1) - filWave * SGValue.float(2.35), SGValue.float(0))
        let densFil = floor(densFilRaw * SGValue.float(3) + SGValue.float(0.05)) / SGValue.float(3)
        let brightFil = ifGreater(densFil, SGValue.float(0.55), trueResult: densFil, falseResult: SGValue.float(0))
        let sparkGate = ifGreater(
            brightFil,
            SGValue.float(0.6),
            trueResult: ifGreater(uSpark, SGValue.float(0.88), trueResult: SGValue.float(1), falseResult: SGValue.float(0)),
            falseResult: SGValue.float(0)
        )

        let density = brightFil * SGValue.float(0.92) + sparkGate * SGValue.float(0.4)
        let coreBoost = SGValue.float(0.72) + uv.x * SGValue.float(0.4)
        let visibleRaw = opacity * vGate * density * coreBoost
        // Bright filament body. Shoulder just outside it is the ink rim (same role as the
        // inverted-hull edge on the blue/red cores) — empty ribbon stays discarded.
        let coreOn = ifGreater(visibleRaw, SGValue.float(0.14), trueResult: SGValue.float(1), falseResult: SGValue.float(0))
        let wideFil = ifGreater(densFilRaw, SGValue.float(0.28), trueResult: SGValue.float(1), falseResult: SGValue.float(0))
        let wideV = ifGreater(vFade, SGValue.float(0.05), trueResult: SGValue.float(1), falseResult: SGValue.float(0))
        let edgeOn = ifGreater(
            wideFil * wideV - coreOn,
            SGValue.float(0.5),
            trueResult: outlineStrength,
            falseResult: SGValue.float(0)
        )
        let inked = mix(fg: color, bg: outlineColor, mix: coreOn)
        let visible = coreOn * visibleRaw + edgeOn * SGValue.float(0.95)

        // opacityThreshold discards low-alpha texels so they do not write depth / flash black.
        let surface = unlitSurface(
            color: inked,
            opacity: visible,
            opacityThreshold: SGValue.float(0.14),
            applyPostProcessToneMap: false,
            hasPremultipliedAlpha: false
        )
        return try await ShaderGraphMaterial(surface: surface)
    }

    @MainActor
    static func applyCelStripAirflowParameters(
        _ material: inout ShaderGraphMaterial,
        baseColor: SIMD3<Float>,
        edgeColor: SIMD3<Float>,
        outlineColor: SIMD3<Float> = SIMD3(0.05, 0.14, 0.32),
        outlineStrength: Float = 0,
        opacity: Float,
        flowPhase: Float,
        uvTile: Float
    ) {
        setColor(&material, name: "BaseColor", color: baseColor)
        setColor(&material, name: "EdgeColor", color: edgeColor)
        setColor(&material, name: "OutlineColor", color: outlineColor)
        try? material.setParameter(name: "OutlineStrength", value: .float(outlineStrength))
        try? material.setParameter(name: "Opacity", value: .float(opacity))
        try? material.setParameter(name: "FlowPhase", value: .float(flowPhase))
        try? material.setParameter(name: "UVTile", value: .float(uvTile))
    }

    /// B&W noise texture → UV scroll + sin warp → fresnel rim.
    /// Uses only ops already proven in this project (no cellNoise / noise2D).
    /// `noiseTexture` is CPU-baked irregular black/white.
    @MainActor
    static func makeCelNoiseFlowCore(noiseTexture: TextureResource) async throws -> ShaderGraphMaterial {
        let rimColor = SGValue.color3fParameter(name: "RimColor", defaultValue: [0.85, 0.95, 1.0])
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 1.0)
        let flowPhase = SGValue.floatParameter(name: "FlowPhase", defaultValue: 0)
        let noiseScale = SGValue.floatParameter(name: "NoiseScale", defaultValue: 2.4)
        let distortAmp = SGValue.floatParameter(name: "DistortAmp", defaultValue: 0.12)
        let swirlSpeed = SGValue.floatParameter(name: "SwirlSpeed", defaultValue: 0.68)
        let rimIntensity = SGValue.floatParameter(name: "RimIntensity", defaultValue: 0.35)
        let rimPower = SGValue.floatParameter(name: "RimPower", defaultValue: 2.8)
        let brightness = SGValue.floatParameter(name: "Brightness", defaultValue: 0.42)

        let noiseTex = SGValue.texture(noiseTexture)

        // Prefer mesh UV0 (custom UV sphere). Fallback math stays available via tiling.
        let uv = SGValue.uv0
        let flowU = flowPhase
        let flowV = flowPhase * swirlSpeed
        let scrolled = SGValue.vector2f(
            uv.x * noiseScale + flowU,
            uv.y * noiseScale + flowV
        )

        // UV 扰动：sin-hash 推偏（流动扭曲）
        let warpSrc = scrolled.x * SGValue.float(6.11) + scrolled.y * SGValue.float(4.73)
        let wU = sin(warpSrc) * distortAmp
        let wV = sin(warpSrc * SGValue.float(1.37) + SGValue.float(1.7)) * distortAmp
        let warpedUV = SGValue.vector2f(scrolled.x + wU, scrolled.y + wV)

        let sample = noiseTex.sampleColor3f(
            texcoord: warpedUV,
            uWrapMode: .repeated,
            vWrapMode: .repeated
        )

        // 边缘光（吸光轮廓）
        let nWorld = normalize(SGValue.worldNormal)
        let view = normalize(SGValue.worldViewDirection)
        let ndotv = max(dot(nWorld, view), SGValue.float(0))
        let fresnel = pow(max(SGValue.float(1) - ndotv, SGValue.float(0)), rimPower)
        let rim = rimColor * (fresnel * rimIntensity)
        let bodyDim = sample * (SGValue.float(1) - fresnel * SGValue.float(0.4))
        let color = (bodyDim + rim) * brightness

        let surface = unlitSurface(
            color: color,
            opacity: opacity,
            applyPostProcessToneMap: false,
            hasPremultipliedAlpha: false
        )
        return try await ShaderGraphMaterial(surface: surface)
    }

    /// Fresnel-only rim shell (proven node set from cel shell).
    @MainActor
    static func makeCelNoiseRimShell() async throws -> ShaderGraphMaterial {
        let rimColor = SGValue.color3fParameter(name: "RimColor", defaultValue: [0.85, 0.95, 1.0])
        let rimIntensity = SGValue.floatParameter(name: "RimIntensity", defaultValue: 1.6)
        let rimPower = SGValue.floatParameter(name: "RimPower", defaultValue: 2.6)
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0.85)

        let nWorld = normalize(SGValue.worldNormal)
        let view = normalize(SGValue.worldViewDirection)
        let ndotv = max(dot(nWorld, view), SGValue.float(0))
        let fresnel = pow(max(SGValue.float(1) - ndotv, SGValue.float(0)), rimPower)
        let color = rimColor
        let visible = opacity * fresnel * rimIntensity

        let surface = unlitSurface(
            color: color,
            opacity: visible,
            opacityThreshold: SGValue.float(0.04),
            applyPostProcessToneMap: false,
            hasPremultipliedAlpha: false
        )
        return try await ShaderGraphMaterial(surface: surface)
    }

    @MainActor
    static func applyCelNoiseFlowCoreParameters(
        _ material: inout ShaderGraphMaterial,
        rimColor: SIMD3<Float>,
        opacity: Float,
        flowPhase: Float,
        noiseScale: Float,
        distortAmp: Float,
        swirlSpeed: Float,
        rimIntensity: Float,
        rimPower: Float,
        brightness: Float
    ) {
        setColor(&material, name: "RimColor", color: rimColor)
        try? material.setParameter(name: "Opacity", value: .float(opacity))
        try? material.setParameter(name: "FlowPhase", value: .float(flowPhase))
        try? material.setParameter(name: "NoiseScale", value: .float(noiseScale))
        try? material.setParameter(name: "DistortAmp", value: .float(distortAmp))
        try? material.setParameter(name: "SwirlSpeed", value: .float(swirlSpeed))
        try? material.setParameter(name: "RimIntensity", value: .float(rimIntensity))
        try? material.setParameter(name: "RimPower", value: .float(rimPower))
        try? material.setParameter(name: "Brightness", value: .float(brightness))
    }

    @MainActor
    static func applyCelNoiseRimShellParameters(
        _ material: inout ShaderGraphMaterial,
        rimColor: SIMD3<Float>,
        rimIntensity: Float,
        rimPower: Float,
        opacity: Float
    ) {
        setColor(&material, name: "RimColor", color: rimColor)
        try? material.setParameter(name: "RimIntensity", value: .float(rimIntensity))
        try? material.setParameter(name: "RimPower", value: .float(rimPower))
        try? material.setParameter(name: "Opacity", value: .float(opacity))
    }

    @MainActor
    private static func setColor(_ material: inout ShaderGraphMaterial, name: String, color: SIMD3<Float>) {
        let cg = CGColor(
            srgbRed: CGFloat(color.x),
            green: CGFloat(color.y),
            blue: CGFloat(color.z),
            alpha: 1
        )
        try? material.setParameter(name: name, value: .color(cg))
    }
}
