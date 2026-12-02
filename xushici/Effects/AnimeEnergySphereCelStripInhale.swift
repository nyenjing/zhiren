//
//  AnimeEnergySphereCelStripInhale.swift
//  xushici
//
//  Cel shell + white core + static spiral strip mesh.
//  Airflow motion = GPU UV FlowPhase only (no per-frame mesh rebuild).
//

import RealityKit
import UIKit
import simd

extension AnimeEnergySphereEffect {

    func assembleCelStripInhale(on root: Entity) async throws {
        let cfg = stripConfig.clamped()
        stripConfig = cfg

        // —— Universal cel sphere (same as classic) ——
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
        shell.name = "CelStripShell"
        root.addChild(shell)
        celShell = shell

        // Same ink weight as the blue/red inverted hull, but only the limb is drawn.
        // A solid backface shell showed through these transparent strips as a black blob.
        var outlineMat = try await CelEnergyMaterial.makeInkSilhouette()
        CelEnergyMaterial.applyInkSilhouette(&outlineMat, outlineColor: style.outlineColor)
        outlineMat.faceCulling = .back
        let outline = ModelEntity(mesh: shellMesh, materials: [outlineMat])
        outline.scale = SIMD3(repeating: Self.outlineScale)
        root.addChild(outline)
        outlineShell = outline

        let coreRadius = Self.shellRadius * 0.42
        let core = ModelEntity(
            mesh: .generateSphere(radius: coreRadius),
            materials: [UnlitMaterial(color: uiColor(EnergySphereStyle.whiteCore))]
        )
        core.name = "CelStripWhiteCore"
        core.scale = SIMD3(repeating: 1.06)
        root.addChild(core)
        innerCore = core
        attachCoreVolumeGlow(to: core, tint: style.baseColor, coreRadius: coreRadius)

        // —— Static spiral strips + cel airflow material ——
        var stripMat = try await CelEnergyMaterial.makeCelStripAirflow()
        stripMat.faceCulling = .none
        CelEnergyMaterial.applyCelStripAirflowParameters(
            &stripMat,
            baseColor: style.baseColor,
            edgeColor: SIMD3(1.0, 1.0, 1.0),
            outlineColor: style.outlineColor,
            outlineStrength: 1,
            opacity: cfg.stripOpacity,
            flowPhase: 0,
            uvTile: cfg.uvTile
        )
        stripAirflowMaterial = stripMat

        let mesh = try makeCelStripMesh(config: cfg)
        let strips = ModelEntity(mesh: mesh, materials: [stripMat])
        strips.name = "CelStripAirflowArms"
        // Draw after opaque shell/core so transparent filaments composite cleaner.
        root.addChild(strips)
        stripAirflowEntity = strips
    }

    func clearCelStripState() {
        stripAirflowEntity = nil
        stripAirflowMaterial = nil
    }

    func tickCelStripInhale(dt: Float, t: Float) {
        let cfg = stripConfig.clamped()
        stripConfig = cfg

        if let core = innerCore {
            core.scale = SIMD3(repeating: 1.06 + 0.04 * sin(t * 2.5))
            core.orientation = simd_quatf(
                angle: t * Self.coreSpinSpeed * 0.35,
                axis: normalize(SIMD3<Float>(0.2, 1.0, 0.35))
            )
        }

        // Slow arm spin (entity transform only)
        if let strips = stripAirflowEntity, cfg.armSpinSpeed > 0 {
            strips.orientation = simd_quatf(angle: t * cfg.armSpinSpeed, axis: SIMD3(0, 1, 0))
        }

        // GPU UV scroll — only FlowPhase each frame (no mesh rebuild, no full param rewrite)
        guard var mat = stripAirflowMaterial,
              var model = stripAirflowEntity?.components[ModelComponent.self] else { return }

        let phase = t * cfg.flowSpeed * cfg.coreFlowAccel
        try? mat.setParameter(name: "FlowPhase", value: .float(phase))
        // Keep both-sides look after parameter rewrite.
        mat.faceCulling = .none
        stripAirflowMaterial = mat
        model.materials = [mat]
        stripAirflowEntity?.components.set(model)
    }

    // MARK: - Mesh (built once)

    private func makeCelStripMesh(config: CelStripInhaleConfig) throws -> MeshResource {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []

        let arms = config.armCount
        let segs = config.segmentsPerArm
        let expectedVerts = arms * (segs + 1) * 2
        positions.reserveCapacity(expectedVerts)
        normals.reserveCapacity(expectedVerts)
        uvs.reserveCapacity(expectedVerts)
        indices.reserveCapacity(arms * segs * 12)

        for a in 0..<arms {
            let baseAng = Float(a) / Float(arms) * (2 * Float.pi)
            let planeSign: Float = (a % 2 == 0) ? 1 : -1
            let roll = Float(a) * 0.35

            var centers: [SIMD3<Float>] = []
            centers.reserveCapacity(segs + 1)
            for i in 0...segs {
                let u = Float(i) / Float(segs)
                var p = helixPoint(
                    u: u,
                    baseAng: baseAng,
                    roll: roll,
                    planeSign: planeSign,
                    config: config
                )
                // Force tip onto the origin so the arc visually ends at the ball center.
                if i == segs {
                    p = .zero
                } else if u > 0.82 {
                    let tipBlend = Self.smoothstep(0.82, 1.0, u)
                    p *= (1 - tipBlend)
                }

                // Displace only on outer/mid arc — unstable near origin.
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

            // Parallel-transport side frame (more stable than XY-only side at steep tilts).
            var left: [SIMD3<Float>] = []
            var right: [SIMD3<Float>] = []
            left.reserveCapacity(segs + 1)
            right.reserveCapacity(segs + 1)

            var side = SIMD3<Float>(0, 0, 1)
            for i in 0...segs {
                let prev = centers[max(0, i - 1)]
                let next = centers[min(segs, i + 1)]
                var tang = next - prev
                if length_squared(tang) < 1e-12 {
                    tang = SIMD3(0, 1, 0)
                } else {
                    tang = normalize(tang)
                }

                if i == 0 {
                    // Seed a side orthogonal to the first tangent.
                    var seed = cross(tang, SIMD3(0, 1, 0))
                    if length_squared(seed) < 1e-8 {
                        seed = cross(tang, SIMD3(1, 0, 0))
                    }
                    side = normalize(seed)
                } else {
                    // Rotate previous side onto the new tangent plane.
                    var projected = side - tang * dot(side, tang)
                    if length_squared(projected) < 1e-8 {
                        projected = cross(tang, SIMD3(0, 1, 0))
                        if length_squared(projected) < 1e-8 {
                            projected = cross(tang, SIMD3(1, 0, 0))
                        }
                    }
                    side = normalize(projected)
                }

                let u = Float(i) / Float(segs)
                // Strong taper into the center so the tip collapses to a point.
                let half = config.stripHalfWidth * pow(max(0, 1 - u), 1.35) * 1.15
                let c = centers[i]
                left.append(c + side * half)
                right.append(c - side * half)
            }

            // Single ribbon; material faceCulling=.none makes both sides share the same UV look.
            let baseIdx = UInt32(positions.count)
            for i in 0...segs {
                let u = Float(i) / Float(segs)
                let l = left[i]
                let r = right[i]
                let along: SIMD3<Float>
                if i == 0 {
                    along = centers[min(1, segs)] - centers[0]
                } else if i == segs {
                    along = centers[segs] - centers[segs - 1]
                } else {
                    along = centers[i + 1] - centers[i - 1]
                }
                var n = cross(r - l, along)
                if length_squared(n) < 1e-12 {
                    n = SIMD3(0, 0, 1)
                } else {
                    n = normalize(n)
                }
                if i > 0 {
                    let prevN = normals[normals.count - 1]
                    if dot(n, prevN) < 0 { n = -n }
                }
                positions.append(l)
                positions.append(r)
                normals.append(n)
                normals.append(n)
                uvs.append(SIMD2(u, 0))
                uvs.append(SIMD2(u, 1))
            }

            for i in 0..<segs {
                let i0 = baseIdx + UInt32(i * 2)
                indices.append(contentsOf: [i0, i0 + 1, i0 + 3, i0, i0 + 3, i0 + 2])
            }
        }

        var desc = MeshDescriptor(name: "celStripAirflow")
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        desc.primitives = .triangles(indices)
        return try MeshResource.generate(from: [desc])
    }

    private func helixPoint(
        u: Float,
        baseAng: Float,
        roll: Float,
        planeSign: Float,
        config: CelStripInhaleConfig
    ) -> SIMD3<Float> {
        // Ease in radius collapse; keep angular motion for spiral silhouette.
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
