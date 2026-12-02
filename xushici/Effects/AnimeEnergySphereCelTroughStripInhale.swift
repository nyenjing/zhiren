//
//  AnimeEnergySphereCelTroughStripInhale.swift
//  xushici
//
//  Cel shell + white core + static spiral U-trough mesh.
//  Cross-section opens toward the ball center; airflow = GPU UV FlowPhase only.
//

import RealityKit
import UIKit
import simd

extension AnimeEnergySphereEffect {

    func assembleCelTroughStripInhale(on root: Entity) async throws {
        let cfg = troughStripConfig.clamped()
        troughStripConfig = cfg

        var mat = try await CelEnergyMaterial.make()
        CelEnergyMaterial.applyParameters(
            &mat,
            baseColor: style.baseColor,
            opacity: style.shellOpacity,
            rimIntensity: style.rimIntensity
        )
        celMaterial = mat

        let shellMesh = MeshResource.generateSphere(radius: Self.shellRadius)
        let shell = ModelEntity(mesh: shellMesh, materials: [mat])
        shell.name = "CelTroughStripShell"
        root.addChild(shell)
        celShell = shell

        // Same as flat strip: no dark inside-outline (transparent trough would reveal it).
        outlineShell = nil

        let coreRadius = Self.shellRadius * 0.42
        let core = ModelEntity(
            mesh: .generateSphere(radius: coreRadius),
            materials: [UnlitMaterial(color: uiColor(EnergySphereStyle.whiteCore))]
        )
        core.name = "CelTroughStripWhiteCore"
        core.scale = SIMD3(repeating: 1.06)
        root.addChild(core)
        innerCore = core
        attachCoreVolumeGlow(to: core, tint: style.baseColor, coreRadius: coreRadius)

        var stripMat = try await CelEnergyMaterial.makeCelStripAirflow()
        stripMat.faceCulling = .none
        CelEnergyMaterial.applyCelStripAirflowParameters(
            &stripMat,
            baseColor: style.baseColor,
            edgeColor: SIMD3(1.0, 1.0, 1.0),
            opacity: cfg.stripOpacity,
            flowPhase: 0,
            uvTile: cfg.uvTile
        )
        stripAirflowMaterial = stripMat

        let mesh = try makeCelTroughStripMesh(config: cfg)
        let strips = ModelEntity(mesh: mesh, materials: [stripMat])
        strips.name = "CelTroughStripAirflowArms"
        root.addChild(strips)
        stripAirflowEntity = strips
    }

    func clearCelTroughStripState() {
        // Shares stripAirflowEntity / stripAirflowMaterial with flat strip;
        // teardown already clears via clearCelStripState — keep for explicit symmetry.
    }

    func tickCelTroughStripInhale(dt: Float, t: Float) {
        let cfg = troughStripConfig.clamped()
        troughStripConfig = cfg

        if let core = innerCore {
            core.scale = SIMD3(repeating: 1.06 + 0.04 * sin(t * 2.5))
            core.orientation = simd_quatf(
                angle: t * Self.coreSpinSpeed * 0.35,
                axis: normalize(SIMD3<Float>(0.2, 1.0, 0.35))
            )
        }

        if let strips = stripAirflowEntity, cfg.armSpinSpeed > 0 {
            strips.orientation = simd_quatf(angle: t * cfg.armSpinSpeed, axis: SIMD3(0, 1, 0))
        }

        guard var mat = stripAirflowMaterial,
              var model = stripAirflowEntity?.components[ModelComponent.self] else { return }

        let phase = t * cfg.flowSpeed * cfg.coreFlowAccel
        try? mat.setParameter(name: "FlowPhase", value: .float(phase))
        mat.faceCulling = .none
        stripAirflowMaterial = mat
        model.materials = [mat]
        stripAirflowEntity?.components.set(model)
    }

    // MARK: - U-trough mesh (built once)

    /// Semicircle U: lips near the centerline plane, bottom pushed outward;
    /// hollow opens toward the ball center.
    private func makeCelTroughStripMesh(config: CelTroughStripInhaleConfig) throws -> MeshResource {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []

        let arms = config.armCount
        let segs = config.segmentsPerArm
        let crossN = config.crossSectionCount
        let vertsPerRing = crossN
        let expectedVerts = arms * (segs + 1) * vertsPerRing
        positions.reserveCapacity(expectedVerts)
        normals.reserveCapacity(expectedVerts)
        uvs.reserveCapacity(expectedVerts)
        indices.reserveCapacity(arms * segs * (crossN - 1) * 6)

        for a in 0..<arms {
            let baseAng = Float(a) / Float(arms) * (2 * Float.pi)
            let planeSign: Float = (a % 2 == 0) ? 1 : -1
            let roll = Float(a) * 0.35

            var centers: [SIMD3<Float>] = []
            centers.reserveCapacity(segs + 1)
            for i in 0...segs {
                let u = Float(i) / Float(segs)
                var p = troughHelixPoint(
                    u: u,
                    baseAng: baseAng,
                    roll: roll,
                    planeSign: planeSign,
                    config: config
                )
                if i == segs {
                    p = .zero
                } else if u > 0.82 {
                    let tipBlend = Self.smoothstep(0.82, 1.0, u)
                    p *= (1 - tipBlend)
                }

                if config.bakedDisplaceAmp > 0, u < 0.75, length_squared(p) > 1e-6 {
                    let phase = u * 2.4 * (2 * Float.pi)
                    let taper = 1 - u * 0.9
                    let amp = config.bakedDisplaceAmp * taper
                    let nAng = atan2(p.y, p.x) + Float.pi / 2
                    p.x += cos(nAng) * sin(phase) * amp
                    p.y += sin(nAng) * cos(phase * 1.13) * amp
                }
                centers.append(p)
            }

            // Build rings: each ring is a U cross-section opening toward origin.
            let baseIdx = UInt32(positions.count)
            var prevInward = SIMD3<Float>(0, 0, 1)

            for i in 0...segs {
                let prev = centers[max(0, i - 1)]
                let next = centers[min(segs, i + 1)]
                var tang = next - prev
                if length_squared(tang) < 1e-12 {
                    tang = SIMD3(0, 1, 0)
                } else {
                    tang = normalize(tang)
                }

                let c = centers[i]
                let (side, inward) = troughFrame(
                    center: c,
                    tangent: tang,
                    prevInward: &prevInward
                )

                let u = Float(i) / Float(segs)
                // Collapse width/depth into the tip.
                let taper = pow(max(0, 1 - u), 1.35) * 1.15
                let half = config.troughHalfWidth * taper
                let depth = config.troughDepth * taper

                for j in 0..<crossN {
                    let v = Float(j) / Float(max(crossN - 1, 1))
                    // θ ∈ [-π/2, +π/2]: lips at ±π/2, bottom at 0 (pushed outward).
                    let theta = -Float.pi / 2 + Float.pi * v
                    let sinT = sin(theta)
                    let cosT = cos(theta)
                    // p = c + side·(h sinθ) − inward·(d cosθ)
                    // → bottom (θ=0) is outward; hollow faces +inward (ball center).
                    let localSide = half * sinT
                    let localOut = depth * cosT
                    let p = c + side * localSide - inward * localOut

                    // Exterior normal: ∂p/∂θ × along → at bottom equals outward (−inward).
                    // ∂p/∂θ = side·(h cosθ) + inward·(d sinθ)
                    let dTheta = side * (half * cosT) + inward * (depth * sinT)
                    var n = cross(tang, dTheta)
                    if length_squared(n) < 1e-12 {
                        n = -inward
                    } else {
                        n = normalize(n)
                    }

                    positions.append(p)
                    normals.append(n)
                    uvs.append(SIMD2(u, v))
                }
            }

            for i in 0..<segs {
                for j in 0..<(crossN - 1) {
                    let i0 = baseIdx + UInt32(i * crossN + j)
                    let i1 = i0 + 1
                    let i2 = i0 + UInt32(crossN)
                    let i3 = i2 + 1
                    // Winding matches exterior normal (cross(tang, dTheta)).
                    indices.append(contentsOf: [i0, i2, i3, i0, i3, i1])
                }
            }
        }

        var desc = MeshDescriptor(name: "celTroughStripAirflow")
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        desc.primitives = .triangles(indices)
        return try MeshResource.generate(from: [desc])
    }

    /// Orthonormal side + inward (toward origin) in the plane ⊥ tangent.
    private func troughFrame(
        center: SIMD3<Float>,
        tangent: SIMD3<Float>,
        prevInward: inout SIMD3<Float>
    ) -> (side: SIMD3<Float>, inward: SIMD3<Float>) {
        let tang = tangent
        var inwardDesired: SIMD3<Float>
        if length_squared(center) > 1e-8 {
            inwardDesired = -normalize(center)
        } else {
            inwardDesired = prevInward
        }

        var inward = inwardDesired - tang * dot(inwardDesired, tang)
        if length_squared(inward) < 1e-8 {
            inward = prevInward - tang * dot(prevInward, tang)
            if length_squared(inward) < 1e-8 {
                var seed = cross(tang, SIMD3(0, 1, 0))
                if length_squared(seed) < 1e-8 {
                    seed = cross(tang, SIMD3(1, 0, 0))
                }
                inward = normalize(seed)
            } else {
                inward = normalize(inward)
            }
        } else {
            inward = normalize(inward)
            // Keep hemisphere continuity vs previous ring when projection is stable.
            if dot(inward, prevInward) < 0, length_squared(center) < 1e-4 {
                inward = -inward
            }
        }
        prevInward = inward

        var side = cross(tang, inward)
        if length_squared(side) < 1e-8 {
            side = cross(tang, SIMD3(0, 1, 0))
            if length_squared(side) < 1e-8 {
                side = cross(tang, SIMD3(1, 0, 0))
            }
        }
        side = normalize(side)
        return (side, inward)
    }

    private func troughHelixPoint(
        u: Float,
        baseAng: Float,
        roll: Float,
        planeSign: Float,
        config: CelTroughStripInhaleConfig
    ) -> SIMD3<Float> {
        let ease = u * u * (3 - 2 * u)
        let r = config.outerRadius + (config.innerRadius - config.outerRadius) * ease
        let ang = baseAng + u * (2 * Float.pi) * config.turnCount
        let x = cos(ang) * r
        let y = sin(ang) * r
        let xr = x * cos(roll) - y * sin(roll)
        let yr = x * sin(roll) + y * cos(roll)
        let tilt = config.orbitTiltRadians * planeSign
        return SIMD3(xr, yr * cos(tilt), yr * sin(tilt))
    }
}
