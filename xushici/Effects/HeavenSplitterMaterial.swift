//
//  HeavenSplitterMaterial.swift
//  xushici
//
//  Progressive slash materials (ShaderGraphCoder).
//  Step 1: SlashFront only — local band at UV.x ≈ SlashProgress.
//

import RealityKit
import ShaderGraphCoder
import simd

enum HeavenSplitterMaterial {

    // MARK: - SlashFront (moving tip)

    /// Bright gray-white tip localized around SlashProgress on UV.x.
    @MainActor
    static func makeSlashFront() async throws -> ShaderGraphMaterial {
        let slashProgress = SGValue.floatParameter(name: "SlashProgress", defaultValue: 0)
        let frontWidth = SGValue.floatParameter(name: "SlashFrontWidth", defaultValue: 0.028)
        let frontIntensity = SGValue.floatParameter(name: "SlashFrontIntensity", defaultValue: 1.55)
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 1)

        let uv = SGValue.uv0
        let u = uv.x
        let v = uv.y

        // Distance from moving tip along the slash.
        let dist = abs(u - slashProgress)
        let width = max(frontWidth, SGValue.float(0.008))
        let alongRaw = (width - dist) / width
        let along = max(min(alongRaw, SGValue.float(1)), SGValue.float(0))
        // Sharper core inside the band.
        let coreAlong = max(
            min((width * SGValue.float(0.45) - dist) / max(width * SGValue.float(0.45), SGValue.float(0.001)), SGValue.float(1)),
            SGValue.float(0)
        )

        // Thin vertical needle.
        let vDist = abs(v - SGValue.float(0.5)) * SGValue.float(2)
        let vCore = max(
            min((SGValue.float(0.22) - vDist) / SGValue.float(0.22), SGValue.float(1)),
            SGValue.float(0)
        )
        let vBloom = max(
            min((SGValue.float(0.85) - vDist) / SGValue.float(0.85), SGValue.float(1)),
            SGValue.float(0)
        ) * SGValue.float(0.35)

        // Leading-edge bias: slightly brighter just ahead of center of band.
        let lead = max(
            min((slashProgress + width * SGValue.float(0.35) - u) / max(width, SGValue.float(0.001)), SGValue.float(1)),
            SGValue.float(0)
        )
        let flicker = SGValue.float(0.94) + sin(u * SGValue.float(41) + slashProgress * SGValue.float(17)) * SGValue.float(0.06)

        let gate = (along * vBloom + coreAlong * vCore * SGValue.float(1.35) + lead * coreAlong * SGValue.float(0.25))
            * flicker

        let white = SGValue.color3f(1.0, 1.0, 1.0)
        let ash = SGValue.color3f(0.72, 0.72, 0.74)
        let tint = mix(fg: white, bg: ash, mix: vDist * SGValue.float(0.55) + SGValue.float(0.15))
        let color = tint * (frontIntensity * SGValue.float(1.5))

        let visibleRaw = opacity * gate
        let visible = ifGreater(visibleRaw, SGValue.float(0.04), trueResult: visibleRaw, falseResult: SGValue.float(0))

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
    static func applySlashFront(
        _ material: inout ShaderGraphMaterial,
        slashProgress: Float,
        frontWidth: Float,
        frontIntensity: Float,
        opacity: Float
    ) {
        try? material.setParameter(name: "SlashProgress", value: .float(slashProgress))
        try? material.setParameter(name: "SlashFrontWidth", value: .float(frontWidth))
        try? material.setParameter(name: "SlashFrontIntensity", value: .float(frontIntensity))
        try? material.setParameter(name: "Opacity", value: .float(opacity))
    }

    // MARK: - SlashTrail (step 2+: decaying wake behind tip)

    /// Gray-white wake: only where UV.x < SlashProgress, fades with distance behind tip.
    @MainActor
    static func makeSlashTrail() async throws -> ShaderGraphMaterial {
        let slashProgress = SGValue.floatParameter(name: "SlashProgress", defaultValue: 0)
        let trailLength = SGValue.floatParameter(name: "TrailLength", defaultValue: 0.28)
        let trailFade = SGValue.floatParameter(name: "TrailFade", defaultValue: 0.9)
        let intensity = SGValue.floatParameter(name: "Intensity", defaultValue: 1)
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0)

        let uv = SGValue.uv0
        let u = uv.x
        let v = uv.y

        // Only behind the tip (never ahead).
        let behind = max(min(slashProgress - u, SGValue.float(1)), SGValue.float(0))
        let len = max(trailLength, SGValue.float(0.04))
        let inTrail = max(min((len - behind) / len, SGValue.float(1)), SGValue.float(0))
        // Near tip hotter; far end dies by TrailFade.
        let alongFade = max(
            min(SGValue.float(1) - (behind / len) * trailFade, SGValue.float(1)),
            SGValue.float(0)
        )
        // Soft cut at tip so SlashFront owns the leading edge.
        let tipGap = SGValue.float(0.012)
        let afterTip = max(
            min((behind - tipGap) / max(tipGap, SGValue.float(0.001)), SGValue.float(1)),
            SGValue.float(0)
        )

        let vDist = abs(v - SGValue.float(0.5)) * SGValue.float(2)
        let vCore = max(
            min((SGValue.float(0.28) - vDist) / SGValue.float(0.28), SGValue.float(1)),
            SGValue.float(0)
        )
        let vBloom = max(
            min((SGValue.float(0.95) - vDist) / SGValue.float(0.95), SGValue.float(1)),
            SGValue.float(0)
        ) * SGValue.float(0.4)
        let vMask = vCore + vBloom

        let gate = inTrail * alongFade * afterTip * vMask
        let white = SGValue.color3f(0.96, 0.96, 0.97)
        let ash = SGValue.color3f(0.58, 0.58, 0.60)
        let tint = mix(fg: white, bg: ash, mix: alongFade * SGValue.float(0.35) + vDist * SGValue.float(0.4))
        let color = tint * (intensity * SGValue.float(1.15))

        let visibleRaw = opacity * gate
        let visible = ifGreater(visibleRaw, SGValue.float(0.03), trueResult: visibleRaw, falseResult: SGValue.float(0))
        let surface = unlitSurface(
            color: color,
            opacity: visible,
            opacityThreshold: SGValue.float(0.03),
            applyPostProcessToneMap: false,
            hasPremultipliedAlpha: false
        )
        return try await ShaderGraphMaterial(surface: surface)
    }

    @MainActor
    static func applySlashTrail(
        _ material: inout ShaderGraphMaterial,
        slashProgress: Float,
        trailLength: Float,
        trailFade: Float,
        intensity: Float,
        opacity: Float
    ) {
        try? material.setParameter(name: "SlashProgress", value: .float(slashProgress))
        try? material.setParameter(name: "TrailLength", value: .float(trailLength))
        try? material.setParameter(name: "TrailFade", value: .float(trailFade))
        try? material.setParameter(name: "Intensity", value: .float(intensity))
        try? material.setParameter(name: "Opacity", value: .float(opacity))
    }

    // MARK: - Progressive Rift (step 3+: scan-masked behind SlashProgress)

    /// Rift appears strictly behind SlashProgress (UV.x < SlashProgress), opens smoothly
    /// in the wake of the moving tip, and closes via RiftOpenProgress (1 → 0).
    @MainActor
    static func makeProgressiveRift(interiorTexture: TextureResource?) async throws -> ShaderGraphMaterial {
        let slashProgress = SGValue.floatParameter(name: "SlashProgress", defaultValue: 0)
        let riftOpenProgress = SGValue.floatParameter(name: "RiftOpenProgress", defaultValue: 1)
        let riftEdgeGlow = SGValue.floatParameter(name: "RiftEdgeGlow", defaultValue: 1.15)
        let riftNoiseStrength = SGValue.floatParameter(name: "RiftNoiseStrength", defaultValue: 0.65)
        let flowPhase = SGValue.floatParameter(name: "FlowPhase", defaultValue: 0)
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0)

        let uv = SGValue.uv0
        let u = uv.x
        let v = uv.y

        // Scan mask: never ahead of SlashProgress; ramps open right behind the tip.
        let behind = slashProgress - u
        let scanSoft = SGValue.float(0.015)
        let scanMask = max(min(behind / scanSoft, SGValue.float(1)), SGValue.float(0))
        let openLag = SGValue.float(0.085)
        let wakeOpen = max(min(behind / openLag, SGValue.float(1)), SGValue.float(0))
        let globalOpen = max(min(riftOpenProgress, SGValue.float(1)), SGValue.float(0))
        let localOpen = wakeOpen * globalOpen

        // Soft taper at extreme ends of the 70m ribbon.
        let endEdge = min(u, SGValue.float(1) - u) * SGValue.float(2)
        let endMask = max(min(endEdge / SGValue.float(0.08), SGValue.float(1)), SGValue.float(0))

        // Irregular lip via sin-hash scaled by RiftNoiseStrength.
        let noiseSrc = u * SGValue.float(24.3) + flowPhase * SGValue.float(0.85)
        let noise = sin(noiseSrc) * SGValue.float(0.5)
            + sin(noiseSrc * SGValue.float(2.41) + SGValue.float(1.1)) * SGValue.float(0.28)
        let edgeJitter = noise * SGValue.float(0.07) * riftNoiseStrength * localOpen

        let vDist = abs(v - SGValue.float(0.5)) * SGValue.float(2)
        let voidHalf = localOpen * SGValue.float(0.68) + edgeJitter
        let lipSoft = SGValue.float(0.055) + localOpen * SGValue.float(0.045)

        let fromVoid = (vDist - voidHalf) / max(lipSoft, SGValue.float(0.001))
        let outsideVoid = max(min(fromVoid, SGValue.float(1)), SGValue.float(0))
        let lipFall = max(
            min(
                SGValue.float(1) - (vDist - voidHalf) / (lipSoft * SGValue.float(2.3)),
                SGValue.float(1)
            ),
            SGValue.float(0)
        )
        let lipBand = outsideVoid * lipFall
        let insideVoid = max(SGValue.float(1) - outsideVoid, SGValue.float(0))

        let lipWhite = SGValue.color3f(0.94, 0.94, 0.95)
        let lipAsh = SGValue.color3f(0.42, 0.42, 0.44)
        // Intermittent gray bloom: slow rhythmic pulse + traveling wave along U.
        let pulseWave = sin(flowPhase * SGValue.float(4.2) + u * SGValue.float(7.5)) * SGValue.float(0.5) + SGValue.float(0.5)
        let globalPulse = sin(flowPhase * SGValue.float(2.6)) * SGValue.float(0.5) + SGValue.float(0.5)
        let ashPulse = max(pulseWave * globalPulse - SGValue.float(0.18), SGValue.float(0)) * SGValue.float(1.45)

        let lipColor = mix(fg: lipWhite, bg: lipAsh, mix: SGValue.float(0.52) + abs(noise) * SGValue.float(0.3))
            * (riftEdgeGlow * (SGValue.float(1.2) + ashPulse * SGValue.float(0.95)))
        // Outer gray bloom halo outside the lip during intermittent pulses.
        let haloFall = max(
            min(SGValue.float(1) - (vDist - voidHalf) / max(lipSoft * SGValue.float(4.2), SGValue.float(0.001)), SGValue.float(1)),
            SGValue.float(0)
        )
        let ashHalo = outsideVoid * haloFall * ashPulse * SGValue.float(0.55)
        let ashBloomColor = SGValue.color3f(0.62, 0.62, 0.64) * (riftEdgeGlow * SGValue.float(1.6))

        let blackAsh = SGValue.color3f(0.012, 0.012, 0.014)

        let bodyAlpha = (insideVoid * SGValue.float(0.96) + lipBand + ashHalo) * scanMask * endMask * globalOpen
        let visibleRaw = opacity * bodyAlpha
        let visibleAlpha = ifGreater(
            visibleRaw,
            SGValue.float(0.03),
            trueResult: visibleRaw,
            falseResult: SGValue.float(0)
        )

        if let tex = interiorTexture {
            let noiseTex = SGValue.texture(tex)
            let scrolled = SGValue.vector2f(
                u * SGValue.float(6.0) - flowPhase * SGValue.float(0.35),
                v * SGValue.float(1.8) + flowPhase * SGValue.float(0.08)
            )
            let warpSrc = scrolled.x * SGValue.float(5.3) + scrolled.y * SGValue.float(3.7) + flowPhase
            let warped = SGValue.vector2f(
                scrolled.x + sin(warpSrc) * SGValue.float(0.04) * riftNoiseStrength,
                scrolled.y + sin(warpSrc * SGValue.float(1.41) + SGValue.float(0.9)) * SGValue.float(0.06) * riftNoiseStrength
            )
            let sample = noiseTex.sampleColor3f(
                texcoord: warped,
                uWrapMode: .repeated,
                vWrapMode: .repeated
            )
            let pulseAsh = SGValue.color3f(0.55, 0.55, 0.57)
            let filament = mix(fg: blackAsh, bg: sample, mix: SGValue.float(0.28) + riftNoiseStrength * SGValue.float(0.38))
            let interior = mix(fg: filament, bg: pulseAsh, mix: ashPulse * SGValue.float(0.28))
            let bodyColor = interior * insideVoid + lipColor * lipBand + ashBloomColor * ashHalo
            let surface = unlitSurface(
                color: bodyColor,
                opacity: visibleAlpha,
                opacityThreshold: SGValue.float(0.03),
                applyPostProcessToneMap: false,
                hasPremultipliedAlpha: false
            )
            return try await ShaderGraphMaterial(surface: surface)
        }

        let band = abs(sin(u * SGValue.float(28) - flowPhase * SGValue.float(2.2)))
        let fine = abs(sin(u * SGValue.float(61) + v * SGValue.float(9) + flowPhase))
        let darkAsh = SGValue.color3f(0.38, 0.38, 0.40)
        let interior = mix(
            fg: blackAsh,
            bg: darkAsh,
            mix: (band * SGValue.float(0.35) + fine * SGValue.float(0.18)) * riftNoiseStrength + ashPulse * SGValue.float(0.22)
        )
        let bodyColor = interior * insideVoid + lipColor * lipBand + ashBloomColor * ashHalo
        let surface = unlitSurface(
            color: bodyColor,
            opacity: visibleAlpha,
            opacityThreshold: SGValue.float(0.03),
            applyPostProcessToneMap: false,
            hasPremultipliedAlpha: false
        )
        return try await ShaderGraphMaterial(surface: surface)
    }

    @MainActor
    static func applyProgressiveRift(
        _ material: inout ShaderGraphMaterial,
        slashProgress: Float,
        riftOpenProgress: Float,
        riftEdgeGlow: Float,
        riftNoiseStrength: Float,
        flowPhase: Float,
        opacity: Float
    ) {
        try? material.setParameter(name: "SlashProgress", value: .float(slashProgress))
        try? material.setParameter(name: "RiftOpenProgress", value: .float(riftOpenProgress))
        try? material.setParameter(name: "RiftEdgeGlow", value: .float(riftEdgeGlow))
        try? material.setParameter(name: "RiftNoiseStrength", value: .float(riftNoiseStrength))
        try? material.setParameter(name: "FlowPhase", value: .float(flowPhase))
        try? material.setParameter(name: "Opacity", value: .float(opacity))
    }
}
