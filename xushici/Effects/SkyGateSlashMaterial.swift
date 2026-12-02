//
//  SkyGateSlashMaterial.swift
//  xushici
//
//  ShaderGraphCoder: far-field slash + rift.
//  UV.x = along arc, UV.y = across ribbon (0.5 = center).
//  Parameters: Progress, SplitOpen, CoreSharpness, EmissiveIntensity, Opacity.
//

import RealityKit
import ShaderGraphCoder
import simd

enum SkyGateSlashMaterial {
    /// Single soft white ribbon with strong bloom; center rift tear on SplitOpen.
    @MainActor
    static func makeSlashRift() async throws -> ShaderGraphMaterial {
        let progress = SGValue.floatParameter(name: "Progress", defaultValue: 0)
        let splitOpen = SGValue.floatParameter(name: "SplitOpen", defaultValue: 0)
        let coreSharpness = SGValue.floatParameter(name: "CoreSharpness", defaultValue: 0.72)
        let emissiveIntensity = SGValue.floatParameter(name: "EmissiveIntensity", defaultValue: 1)
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 1)

        let uv = SGValue.uv0
        let u = uv.x
        let v = uv.y

        // Progress sweep (left → right) with soft head.
        let softHead = SGValue.float(0.05)
        let ahead = (progress - u) / softHead
        let progressMask = max(min(ahead, SGValue.float(1)), SGValue.float(0))

        // Distance from ribbon center in V (0 at center, 1 at edges).
        let vDist = abs(v - SGValue.float(0.5)) * SGValue.float(2)

        // Narrow hot core + wide soft bloom (one continuous envelope, not dual lips).
        let coreWidth = mix(fg: SGValue.float(0.28), bg: SGValue.float(0.1), mix: coreSharpness)
        let midWidth = SGValue.float(0.62)
        let bloomWidth = SGValue.float(1.0)

        let coreRaw = max(
            min((coreWidth - vDist) / max(coreWidth, SGValue.float(0.001)), SGValue.float(1)),
            SGValue.float(0)
        )
        let midRaw = max(
            min((midWidth - vDist) / midWidth, SGValue.float(1)),
            SGValue.float(0)
        )
        let bloomRaw = max(
            min((bloomWidth - vDist) / bloomWidth, SGValue.float(1)),
            SGValue.float(0)
        )

        // Stronger bloom contribution so the far arc reads as glowing, not a thin wire.
        let coreGate = coreRaw * SGValue.float(1.05) + ifGreater(
            coreRaw,
            SGValue.float(0.5),
            trueResult: SGValue.float(0.4),
            falseResult: SGValue.float(0)
        )
        let midGate = midRaw * SGValue.float(0.7)
        let bloomGate = bloomRaw * SGValue.float(0.78)

        // Split: transparent void grows from center; soft single lip on each edge of the void.
        let open = max(min(splitOpen, SGValue.float(1)), SGValue.float(0))
        let voidHalf = open * SGValue.float(0.72)
        let lipSoft = SGValue.float(0.1) + open * SGValue.float(0.08)
        let fromVoid = (vDist - voidHalf) / max(lipSoft, SGValue.float(0.001))
        let outsideVoid = max(min(fromVoid, SGValue.float(1)), SGValue.float(0))
        let lipFall = max(
            min(
                SGValue.float(1) - (vDist - voidHalf) / (lipSoft * SGValue.float(2.6)),
                SGValue.float(1)
            ),
            SGValue.float(0)
        )
        let lipBand = outsideVoid * lipFall

        let lineBody = coreGate + midGate + bloomGate
        let lineLit = mix(fg: lineBody, bg: lipBand * SGValue.float(1.45), mix: open)
        let visibleLine = lineLit * outsideVoid * progressMask

        let white = SGValue.color3f(1.0, 1.0, 1.0)
        let ice = SGValue.color3f(0.82, 0.93, 1.0)
        let tint = mix(fg: white, bg: ice, mix: open * SGValue.float(0.28))
        // Higher emissive scale for HDR-ish bloom readout at distance.
        let color = tint * (emissiveIntensity * SGValue.float(1.85))

        let visibleRaw = opacity * visibleLine
        // Keep soft bloom fringe (lower threshold).
        let visible = ifGreater(visibleRaw, SGValue.float(0.025), trueResult: visibleRaw, falseResult: SGValue.float(0))

        let surface = unlitSurface(
            color: color,
            opacity: visible,
            opacityThreshold: SGValue.float(0.025),
            applyPostProcessToneMap: false,
            hasPremultipliedAlpha: false
        )
        var material = try await ShaderGraphMaterial(surface: surface)
        material.faceCulling = .none
        return material
    }

    @MainActor
    static func apply(
        _ material: inout ShaderGraphMaterial,
        progress: Float,
        splitOpen: Float,
        coreSharpness: Float,
        emissiveIntensity: Float,
        opacity: Float
    ) {
        try? material.setParameter(name: "Progress", value: .float(progress))
        try? material.setParameter(name: "SplitOpen", value: .float(splitOpen))
        try? material.setParameter(name: "CoreSharpness", value: .float(coreSharpness))
        try? material.setParameter(name: "EmissiveIntensity", value: .float(emissiveIntensity))
        try? material.setParameter(name: "Opacity", value: .float(opacity))
        material.faceCulling = .none
    }

    /// Soft portal fill behind the gate.
    @MainActor
    static func makePortalGlow() async throws -> ShaderGraphMaterial {
        let opacity = SGValue.floatParameter(name: "Opacity", defaultValue: 0)
        let intensity = SGValue.floatParameter(name: "Intensity", defaultValue: 1)

        let uv = SGValue.uv0
        let dx = abs(uv.x - SGValue.float(0.5)) * SGValue.float(2)
        let dy = abs(uv.y - SGValue.float(0.5)) * SGValue.float(2)
        let radial = max(SGValue.float(1) - max(dx, dy), SGValue.float(0))
        let soft = radial * SGValue.float(0.65) + ifGreater(
            radial,
            SGValue.float(0.55),
            trueResult: SGValue.float(0.35),
            falseResult: SGValue.float(0)
        )
        let color = SGValue.color3f(0.92, 0.96, 1.0) * (intensity * SGValue.float(1.2))
        let visibleRaw = opacity * soft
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
    static func applyPortal(_ material: inout ShaderGraphMaterial, opacity: Float, intensity: Float) {
        try? material.setParameter(name: "Opacity", value: .float(opacity))
        try? material.setParameter(name: "Intensity", value: .float(intensity))
    }
}
