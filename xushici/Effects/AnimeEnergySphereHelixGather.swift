//
//  AnimeEnergySphereHelixGather.swift
//  xushici
//
//  P3 spiral corkscrew: light shell + white core + path-following trail ribbons.
//  Head and trail share one sampled path: tip vertex == head position every frame.
//  Trail history clears on cycle wrap so respawn never draws a core→outer fake streak.
//

import RealityKit
import UIKit
import simd

extension AnimeEnergySphereEffect {

    // MARK: - Assemble

    func assembleHelixGather(on root: Entity) async throws {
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
        shell.name = "HelixCelShell"
        root.addChild(shell)
        celShell = shell

        var outlineMat = UnlitMaterial(color: uiColor(style.outlineColor))
        outlineMat.faceCulling = .front
        let outline = ModelEntity(mesh: shellMesh, materials: [outlineMat])
        outline.scale = SIMD3(repeating: Self.outlineScale)
        root.addChild(outline)
        outlineShell = outline

        let coreRadius = Self.shellRadius * 0.42
        let core = ModelEntity(
            mesh: .generateSphere(radius: coreRadius),
            materials: [UnlitMaterial(color: uiColor(EnergySphereStyle.whiteCore))]
        )
        core.name = "HelixWhiteCore"
        core.scale = SIMD3(repeating: 1.06)
        root.addChild(core)
        innerCore = core
        attachCoreVolumeGlow(to: core, tint: style.baseColor, coreRadius: coreRadius)

        // Ink rim just outside the ribbon, same dark outline as the blue/red cores.
        let outlineTrail = ModelEntity(
            mesh: .generateBox(size: 0.001),
            materials: [UnlitMaterial(color: uiColor(style.outlineColor))]
        )
        outlineTrail.name = "HelixTrailOutline"
        root.addChild(outlineTrail)
        helixTrailOutlineEntity = outlineTrail

        // Soft outer ribbon + brighter core streak (same path → reads as one comet).
        var softMat = UnlitMaterial(color: UIColor(red: 0.55, green: 0.82, blue: 1.0, alpha: 0.7))
        softMat.blending = .transparent(opacity: .init(floatLiteral: 0.7))
        let softTrail = ModelEntity(mesh: .generateBox(size: 0.001), materials: [softMat])
        softTrail.name = "HelixTrailSoft"
        root.addChild(softTrail)
        helixTrailEntity = softTrail

        var coreMat = UnlitMaterial(color: UIColor(red: 0.95, green: 0.98, blue: 1.0, alpha: 0.95))
        coreMat.blending = .transparent(opacity: .init(floatLiteral: 0.95))
        let coreTrail = ModelEntity(mesh: .generateBox(size: 0.001), materials: [coreMat])
        coreTrail.name = "HelixTrailCore"
        root.addChild(coreTrail)
        helixTrailCoreEntity = coreTrail

        seedHelixParticles(config: helixConfig.clamped(), parent: root)
    }

    func clearHelixState() {
        helixTrailEntity = nil
        helixTrailCoreEntity = nil
        helixTrailOutlineEntity = nil
        for head in helixHeadEntities {
            head.removeFromParent()
        }
        helixHeadEntities.removeAll()
        helixHistories.removeAll()
        helixLastU.removeAll()
        helixPhases.removeAll()
        helixRolls.removeAll()
        helixPlaneSigns.removeAll()
        helixCycleComplete = false
        helixSeededCount = 0
    }

    func seedHelixParticles(config: HelixTrailGatherConfig, parent: Entity) {
        for head in helixHeadEntities {
            head.removeFromParent()
        }
        helixHeadEntities.removeAll(keepingCapacity: true)
        helixHistories = Array(repeating: [], count: config.particleCount)
        helixLastU = Array(repeating: -1, count: config.particleCount)
        helixPhases.removeAll(keepingCapacity: true)
        helixRolls.removeAll(keepingCapacity: true)
        helixPlaneSigns.removeAll(keepingCapacity: true)
        helixCycleComplete = false
        helixSeededCount = config.particleCount

        // Spread arcs: even azimuth + fanned roll/tilt so paths don't stack.
        let n = max(1, config.particleCount)
        for i in 0..<n {
            let t = Float(i) / Float(n)
            let phase = t * (2 * Float.pi)
            // Fan rolls across ~200° so orbital planes separate in space.
            let roll = t * Float.pi * 1.15 + (i % 2 == 0 ? 0 : 0.35)
            // Alternate hemisphere; vary tilt magnitude so arcs aren't coplanar.
            let tiltScale = (0.55 + 0.45 * abs(sin(t * Float.pi + 0.4))) * (i % 2 == 0 ? 1 : -1)
            helixPhases.append(phase)
            helixRolls.append(roll)
            helixPlaneSigns.append(tiltScale)

            var headMat = UnlitMaterial(color: .white)
            headMat.blending = .transparent(opacity: .init(floatLiteral: 1))
            let head = ModelEntity(
                mesh: .generateSphere(radius: config.headRadius),
                materials: [headMat]
            )
            head.name = "HelixHead_\(i)"
            // Inverted hull: ~1.5mm ink line. 3% (shell outlineScale) is invisible on this radius.
            var headOutlineMat = UnlitMaterial(color: uiColor(style.outlineColor))
            headOutlineMat.faceCulling = .front
            let headOutline = ModelEntity(
                mesh: .generateSphere(radius: config.headRadius),
                materials: [headOutlineMat]
            )
            headOutline.name = "HelixHeadOutline_\(i)"
            let outset = Self.helixInkOutset / max(config.headRadius, 0.001)
            headOutline.scale = SIMD3(repeating: 1 + outset)
            head.addChild(headOutline)
            head.isEnabled = true
            parent.addChild(head)
            helixHeadEntities.append(head)
        }
    }

    // MARK: - Tick

    func tickHelixGather(dt: Float, t: Float) {
        var cfg = helixConfig
        cfg.clamp()
        helixConfig = cfg

        guard let root else { return }

        if helixSeededCount != cfg.particleCount
            || helixHeadEntities.count != cfg.particleCount {
            seedHelixParticles(config: cfg, parent: root)
        }

        if let core = innerCore {
            core.scale = SIMD3(repeating: 1.06 + 0.04 * sin(t * 2.6))
            core.orientation = simd_quatf(
                angle: t * (Self.coreSpinSpeed * 0.55),
                axis: normalize(SIMD3<Float>(0.2, 1.0, 0.35))
            )
        }

        if cfg.autoLoop {
            helixCycleComplete = false
        } else if helixCycleComplete {
            updateHelixTrailMeshes(config: cfg)
            return
        }

        let duration = max(cfg.cycleDuration, 0.001)
        let dtClamped = max(0.0005, min(dt, 1.0 / 30.0))

        for i in 0..<cfg.particleCount {
            // Stagger inhale timing so arcs don't travel as a pack.
            let phaseOffset = Float(i) / Float(max(cfg.particleCount, 1)) * 0.72
            let raw = t / duration + phaseOffset
            let u: Float
            if cfg.autoLoop {
                u = raw - floor(raw)
            } else {
                u = min(1, raw)
                if u >= 1, !helixCycleComplete {
                    helixCycleComplete = true
                }
            }

            let last = helixLastU[i]
            let wrapped = last >= 0 && u + 0.5 < last
            if wrapped {
                helixHistories[i].removeAll(keepingCapacity: true)
            }

            // Dense samples along the SAME parametric path the head rides.
            // One sample/frame makes long chords that read as a separate strip.
            let samples: [Float]
            if wrapped || last < 0 {
                samples = [u]
            } else {
                let du = abs(u - last)
                // ~8 samples per revolution of travel this frame.
                let steps = max(1, min(12, Int(ceil(du * cfg.turnCount * 8 + dtClamped * 40))))
                if steps == 1 {
                    samples = [u]
                } else {
                    var us: [Float] = []
                    us.reserveCapacity(steps)
                    for s in 1...steps {
                        let f = Float(s) / Float(steps)
                        us.append(last + (u - last) * f)
                    }
                    samples = us
                }
            }
            helixLastU[i] = u

            var history = helixHistories[i]
            history.reserveCapacity(cfg.trailLength)
            for sampleU in samples {
                let pos = helixPosition(
                    u: sampleU,
                    phase: helixPhases[i],
                    roll: helixRolls[i],
                    planeSign: helixPlaneSigns[i],
                    config: cfg
                )
                if let prev = history.last, distance_squared(prev, pos) < 1e-10 {
                    continue
                }
                history.append(pos)
            }

            // Tip MUST equal head — overwrite last sample with exact head pose.
            let headPos = helixPosition(
                u: u,
                phase: helixPhases[i],
                roll: helixRolls[i],
                planeSign: helixPlaneSigns[i],
                config: cfg
            )
            if history.isEmpty {
                history.append(headPos)
            } else {
                history[history.count - 1] = headPos
            }
            if history.count > cfg.trailLength {
                history.removeFirst(history.count - cfg.trailLength)
            }
            helixHistories[i] = history

            if i < helixHeadEntities.count {
                let head = helixHeadEntities[i]
                head.position = headPos
                let pulse = 1.0 + 0.1 * sin(t * 9 + Float(i))
                head.scale = SIMD3(repeating: pulse)
            }
        }

        updateHelixTrailMeshes(config: cfg)
    }

    private func helixPosition(
        u: Float,
        phase: Float,
        roll: Float,
        planeSign: Float,
        config: HelixTrailGatherConfig
    ) -> SIMD3<Float> {
        let ease = Self.smoothstep(0, 1, u)
        let r = config.outerRadius + (config.innerRadius - config.outerRadius) * ease
        let ang = phase + u * (2 * Float.pi) * config.turnCount
        let x = cos(ang) * r
        let y = sin(ang) * r
        let xr = x * cos(roll) - y * sin(roll)
        let yr = x * sin(roll) + y * cos(roll)
        let tilt = config.orbitTiltRadians * planeSign
        return SIMD3(xr, yr * cos(tilt), yr * sin(tilt))
    }

    private func updateHelixTrailMeshes(config: HelixTrailGatherConfig) {
        // Soft halo ribbon — tip width ≈ head so it visually merges into the particle.
        let tipHalf = max(config.trailHalfWidth, config.headRadius * 0.9)
        if let outline = helixTrailOutlineEntity,
           let mesh = try? makeHelixTrailMesh(
            tipHalfWidth: tipHalf,
            coreScale: 1.0,
            crossSection: true,
            outlineOutset: Self.helixInkOutset
           ) {
            if var model = outline.components[ModelComponent.self] {
                model.mesh = mesh
                outline.components.set(model)
            }
        }
        if let soft = helixTrailEntity,
           let mesh = try? makeHelixTrailMesh(
            tipHalfWidth: tipHalf,
            coreScale: 1.0,
            crossSection: true
           ) {
            if var model = soft.components[ModelComponent.self] {
                model.mesh = mesh
                soft.components.set(model)
            }
        }
        // Bright core streak — thinner, sits on the same path under the head.
        if let core = helixTrailCoreEntity,
           let mesh = try? makeHelixTrailMesh(
            tipHalfWidth: tipHalf * 0.38,
            coreScale: 1.0,
            crossSection: false
           ) {
            if var model = core.components[ModelComponent.self] {
                model.mesh = mesh
                core.components.set(model)
            }
        }
    }

    /// Meters of dark rim outside the comet ribbon and head. Matches the shell ink weight (~shellRadius × (outlineScale−1)).
    static var helixInkOutset: Float { 0.0016 }

    /// Builds ribbons whose newest point is the particle tip.
    /// `crossSection`: add a second perpendicular ribbon so the streak stays visible off-axis.
    /// `outlineOutset` > 0 emits only the band outside the colored ribbon (no center fill, no z-fight).
    private func makeHelixTrailMesh(
        tipHalfWidth: Float,
        coreScale: Float,
        crossSection: Bool,
        outlineOutset: Float = 0
    ) throws -> MeshResource {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []

        let upHint = SIMD3<Float>(0, 1, 0)
        for history in helixHistories {
            guard history.count >= 2 else { continue }
            let count = history.count

            // Parallel-transport a side vector so the ribbon doesn't flip / detach.
            var side = SIMD3<Float>(0, 0, 0)
            for s in 0..<(count - 1) {
                let a = history[s]
                let b = history[s + 1]
                let along = b - a
                let lenSq = length_squared(along)
                guard lenSq > 1e-12 else { continue }
                let dir = along / sqrt(lenSq)

                if length_squared(side) < 1e-8 {
                    side = cross(dir, upHint)
                    if length_squared(side) < 1e-8 {
                        side = cross(dir, SIMD3<Float>(1, 0, 0))
                    }
                    side = normalize(side)
                } else {
                    // Project previous side onto plane ⊥ dir (rotation-minimizing frame).
                    side = side - dir * dot(side, dir)
                    if length_squared(side) < 1e-8 {
                        side = cross(dir, upHint)
                        if length_squared(side) < 1e-8 {
                            side = cross(dir, SIMD3<Float>(1, 0, 0))
                        }
                    }
                    side = normalize(side)
                }

                // age: 0 at oldest, 1 at tip (attached to head)
                let ageA = Float(s) / Float(count - 1)
                let ageB = Float(s + 1) / Float(count - 1)
                // Tip as wide as head; tail tapers — reads as one comet, not a free strip.
                let widthCurve: (Float) -> Float = { age in
                    let t = age * age
                    return tipHalfWidth * coreScale * (0.12 + 0.88 * t)
                }
                let ha = widthCurve(ageA)
                let hb = widthCurve(ageB)

                appendDoubleSidedQuad(
                    a: a, b: b, side: side, ha: ha, hb: hb,
                    innerHa: outlineOutset > 0 ? ha : 0,
                    innerHb: outlineOutset > 0 ? hb : 0,
                    outset: outlineOutset,
                    positions: &positions, normals: &normals, indices: &indices
                )

                if crossSection {
                    let bitangent = normalize(cross(dir, side))
                    appendDoubleSidedQuad(
                        a: a, b: b, side: bitangent, ha: ha * 0.85, hb: hb * 0.85,
                        innerHa: outlineOutset > 0 ? ha * 0.85 : 0,
                        innerHb: outlineOutset > 0 ? hb * 0.85 : 0,
                        outset: outlineOutset,
                        positions: &positions, normals: &normals, indices: &indices
                    )
                }
            }
        }

        if positions.isEmpty {
            return MeshResource.generateBox(size: 0.0002)
        }

        var desc = MeshDescriptor(name: "helixTrails")
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.primitives = .triangles(indices)
        return try MeshResource.generate(from: [desc])
    }

    private func appendDoubleSidedQuad(
        a: SIMD3<Float>,
        b: SIMD3<Float>,
        side: SIMD3<Float>,
        ha: Float,
        hb: Float,
        innerHa: Float = 0,
        innerHb: Float = 0,
        outset: Float = 0,
        positions: inout [SIMD3<Float>],
        normals: inout [SIMD3<Float>],
        indices: inout [UInt32]
    ) {
        if outset > 0 {
            appendOutlineBand(
                a: a, b: b, side: side,
                innerA: innerHa, outerA: innerHa + outset,
                innerB: innerHb, outerB: innerHb + outset,
                positions: &positions, normals: &normals, indices: &indices
            )
            appendOutlineBand(
                a: a, b: b, side: -side,
                innerA: innerHa, outerA: innerHa + outset,
                innerB: innerHb, outerB: innerHb + outset,
                positions: &positions, normals: &normals, indices: &indices
            )
            return
        }
        let sa = side * ha
        let sb = side * hb
        let base = UInt32(positions.count)
        let a0 = a - sa
        let a1 = a + sa
        let b1 = b + sb
        let b0 = b - sb
        positions.append(contentsOf: [a0, a1, b1, b0])
        let along = b - a
        let n = normalize(cross(sa + sb, along) + SIMD3(0.0001, 0, 0))
        normals.append(contentsOf: [n, n, n, n])
        indices.append(contentsOf: [
            base, base + 1, base + 2, base, base + 2, base + 3,
            base, base + 2, base + 1, base, base + 3, base + 2
        ])
    }

    /// One side of the ink rim: the band between `inner` and `outer` along `side`.
    private func appendOutlineBand(
        a: SIMD3<Float>,
        b: SIMD3<Float>,
        side: SIMD3<Float>,
        innerA: Float,
        outerA: Float,
        innerB: Float,
        outerB: Float,
        positions: inout [SIMD3<Float>],
        normals: inout [SIMD3<Float>],
        indices: inout [UInt32]
    ) {
        let base = UInt32(positions.count)
        let a0 = a + side * innerA
        let a1 = a + side * outerA
        let b1 = b + side * outerB
        let b0 = b + side * innerB
        positions.append(contentsOf: [a0, a1, b1, b0])
        let along = b - a
        let span = (a1 - a0) + (b1 - b0)
        let n = normalize(cross(span, along) + SIMD3(0.0001, 0, 0))
        normals.append(contentsOf: [n, n, n, n])
        indices.append(contentsOf: [
            base, base + 1, base + 2, base, base + 2, base + 3,
            base, base + 2, base + 1, base, base + 3, base + 2
        ])
    }
}
