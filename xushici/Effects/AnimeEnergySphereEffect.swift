//
//  AnimeEnergySphereEffect.swift
//  xushici
//
//  Cel energy sphere: blue attract / red repulse / berserk triple + cel airwave bursts.
//

import Metal
import RealityKit
import SwiftUI
import UIKit
import simd

enum EnergySpherePersona: String, CaseIterable, Sendable {
    case attractBlue
    case repulseRed
    case berserkAirwaveShell
    case helixGather
    case celStripInhale
    case celTroughStripInhale
    case celNoiseCore
    case surgeCharge

    var catalogEffect: EffectID {
        switch self {
        case .attractBlue: .animeEnergyAttract
        case .repulseRed: .animeEnergyRepulse
        case .berserkAirwaveShell: .animeEnergyBerserkAirwaveShell
        case .helixGather: .animeEnergyHelixGather
        case .celStripInhale: .animeEnergyCelStripInhale
        case .celTroughStripInhale: .animeEnergyCelTroughStripInhale
        case .celNoiseCore: .animeEnergyCelNoiseCore
        case .surgeCharge: .animeEnergySurgeCharge
        }
    }

    static func from(effect: EffectID) -> EnergySpherePersona? {
        switch effect {
        case .animeEnergyAttract: .attractBlue
        case .animeEnergyRepulse: .repulseRed
        case .animeEnergyBerserkAirwaveShell: .berserkAirwaveShell
        case .animeEnergyHelixGather: .helixGather
        case .animeEnergyCelStripInhale: .celStripInhale
        case .animeEnergyCelTroughStripInhale: .celTroughStripInhale
        case .animeEnergyCelNoiseCore: .celNoiseCore
        case .animeEnergySurgeCharge: .surgeCharge
        default: nil
        }
    }

    var isBerserkFamily: Bool {
        self == .berserkAirwaveShell
    }

    var isHelixGather: Bool {
        self == .helixGather
    }

    var isCelStripInhale: Bool {
        self == .celStripInhale
    }

    var isCelTroughStripInhale: Bool {
        self == .celTroughStripInhale
    }

    var isCelNoiseCore: Bool {
        self == .celNoiseCore
    }

    var isSurgeCharge: Bool {
        self == .surgeCharge
    }
}

struct EnergySphereStyle: Sendable {
    var baseColor: SIMD3<Float>
    var outlineColor: SIMD3<Float>
    var shellOpacity: Float
    var rimIntensity: Float
    var particleColorBGRA: UInt32
    var sparkColor: UIColor
    var centerForce: Float
    /// 0 = classic spring+force (red), 1 = inhale outer→inner (blue).
    var particleMode: UInt32
    var hasForceField: Bool
    var sparkBirthRate: Float
    var coreJitterAmp: Float

    /// Hot white core.
    static let whiteCore = SIMD3<Float>(1.0, 1.0, 1.0)
    /// Brighter violet outer / membrane (still below core highlight).
    static let purpleOuter = SIMD3<Float>(0.72, 0.28, 1.0)
    static let magentaMembrane = SIMD3<Float>(0.92, 0.42, 1.0)
    /// Cel airwave fill — cooler purple-gray so bursts don't wash out the purple shell.
    static let airwaveFill = SIMD3<Float>(0.62, 0.55, 0.78)
    static let airwaveEdge = SIMD3<Float>(1.0, 0.96, 1.0)
    /// Surge charge rings — warm amber, kept below white core.
    static let surgeRingFill = SIMD3<Float>(0.95, 0.55, 0.18)
    static let surgeRingEdge = SIMD3<Float>(1.0, 0.94, 0.72)

    static func style(for persona: EnergySpherePersona) -> EnergySphereStyle {
        switch persona {
        case .attractBlue:
            EnergySphereStyle(
                baseColor: [0.28, 0.62, 1.0],
                outlineColor: [0.05, 0.12, 0.35],
                shellOpacity: 0.85,
                rimIntensity: 0,
                particleColorBGRA: 0xFF_50_B4_FF,
                sparkColor: UIColor(red: 0.45, green: 0.75, blue: 1.0, alpha: 0.9),
                centerForce: 0,
                particleMode: 0,
                hasForceField: false,
                sparkBirthRate: 0,
                coreJitterAmp: 0
            )
        case .repulseRed:
            EnergySphereStyle(
                baseColor: [1.0, 0.28, 0.22],
                outlineColor: [0.35, 0.05, 0.05],
                shellOpacity: 0.85,
                rimIntensity: 0,
                particleColorBGRA: 0xFF_FF_32_28,
                sparkColor: UIColor(red: 1.0, green: 0.4, blue: 0.3, alpha: 0.9),
                centerForce: 7.2,
                particleMode: 0,
                hasForceField: false, // Red expansion point cloud temporarily disabled.
                sparkBirthRate: 22,
                coreJitterAmp: 0
            )
        case .berserkAirwaveShell:
            EnergySphereStyle(
                baseColor: Self.purpleOuter,
                outlineColor: [0.18, 0.04, 0.32],
                shellOpacity: 0.78,
                rimIntensity: 0,
                particleColorBGRA: 0xFF_E0_C8_FF,
                sparkColor: .clear,
                centerForce: 0,
                particleMode: 0,
                hasForceField: false,
                sparkBirthRate: 0,
                coreJitterAmp: 0.10
            )
        case .helixGather:
            // Light classic shell + white core; cyan family (distinct from berserk purple).
            EnergySphereStyle(
                baseColor: [0.30, 0.66, 1.0],
                outlineColor: [0.05, 0.14, 0.32],
                shellOpacity: 0.72,
                rimIntensity: 0,
                particleColorBGRA: 0xFF_C8_EC_FF,
                sparkColor: .clear,
                centerForce: 0,
                particleMode: 0,
                hasForceField: false,
                sparkBirthRate: 0,
                coreJitterAmp: 0
            )
        case .celStripInhale:
            // Same cel-sphere language as classic blue; strips carry airflow.
            EnergySphereStyle(
                baseColor: [0.30, 0.66, 1.0],
                outlineColor: [0.05, 0.14, 0.32],
                shellOpacity: 0.74,
                rimIntensity: 0,
                particleColorBGRA: 0xFF_C8_EC_FF,
                sparkColor: .clear,
                centerForce: 0,
                particleMode: 0,
                hasForceField: false,
                sparkBirthRate: 0,
                coreJitterAmp: 0
            )
        case .celTroughStripInhale:
            // Same language as flat strip; trough mesh shows more UV face area.
            EnergySphereStyle(
                baseColor: [0.30, 0.66, 1.0],
                outlineColor: [0.05, 0.14, 0.32],
                shellOpacity: 0.74,
                rimIntensity: 0,
                particleColorBGRA: 0xFF_C8_EC_FF,
                sparkColor: .clear,
                centerForce: 0,
                particleMode: 0,
                hasForceField: false,
                sparkBirthRate: 0,
                coreJitterAmp: 0
            )
        case .celNoiseCore:
            // Face-clear shell (see-through material); rim kept in shader.
            EnergySphereStyle(
                baseColor: [0.30, 0.66, 1.0],
                outlineColor: [0.05, 0.14, 0.32],
                shellOpacity: 0.12,
                rimIntensity: 1.1,
                particleColorBGRA: 0xFF_C8_EC_FF,
                sparkColor: .clear,
                centerForce: 0,
                particleMode: 0,
                hasForceField: false,
                sparkBirthRate: 0,
                coreJitterAmp: 0
            )
        case .surgeCharge:
            // Amber shell — distinct from blue/cyan/purple families.
            EnergySphereStyle(
                baseColor: [1.0, 0.58, 0.18],
                outlineColor: [0.28, 0.10, 0.02],
                shellOpacity: 0.76,
                rimIntensity: 0,
                particleColorBGRA: 0xFF_FF_C8_50,
                sparkColor: .clear,
                centerForce: 0,
                particleMode: 0,
                hasForceField: false,
                sparkBirthRate: 0,
                coreJitterAmp: 0
            )
        }
    }
}

@MainActor
final class AnimeEnergySphereEffect {
    static let shellRadius: Float = 0.125
    static let worldCenter = SIMD3<Float>(0, 1.3, -0.7)
    static let outlineScale: Float = 1.03
    static let forceParticleCount = 2800
    static let coreMeshSegments = 24

    private(set) var persona: EnergySpherePersona
    var style: EnergySphereStyle
    /// Tunable P3 helix trails — edit anytime; clamps apply on tick / reseed.
    var helixConfig: HelixTrailGatherConfig
    /// Code-only tunables for cel strip inhale (no UI).
    var stripConfig: CelStripInhaleConfig
    /// Code-only tunables for cel U-trough strip inhale (no UI).
    var troughStripConfig: CelTroughStripInhaleConfig
    /// Code-only tunables for cel noise-flow white core (no UI).
    var noiseCoreConfig: CelNoiseCoreConfig
    /// Tunables for amber surge charge.
    var surgeConfig: SurgeChargeConfig

    var root: Entity?
    var celShell: ModelEntity?
    var outlineShell: ModelEntity?
    var innerCore: ModelEntity?
    private var membrane: ModelEntity?
    private var airwaveBursts: [ModelEntity] = []
    private var airwaveMaterials: [ShaderGraphMaterial] = []
    private var lightningEntity: ModelEntity?
    private var sparkEntity: Entity?
    private var inhaleDriftEntity: Entity?
    private var forceFieldRoot: Entity?
    var coreGlowRoot: Entity?
    private var lowLevelMesh: LowLevelMesh?
    var celMaterial: ShaderGraphMaterial?

    // Helix gather (P3) — internal so AnimeEnergySphereHelixGather.swift can drive them.
    var helixTrailEntity: ModelEntity?
    var helixTrailCoreEntity: ModelEntity?
    var helixTrailOutlineEntity: ModelEntity?
    var helixHeadEntities: [ModelEntity] = []
    var helixHistories: [[SIMD3<Float>]] = []
    var helixLastU: [Float] = []
    var helixPhases: [Float] = []
    var helixRolls: [Float] = []
    var helixPlaneSigns: [Float] = []
    var helixCycleComplete = false
    var helixSeededCount = 0

    // Cel strip inhale — static mesh + GPU FlowPhase.
    var stripAirflowEntity: ModelEntity?
    var stripAirflowMaterial: ShaderGraphMaterial?

    // Cel noise-flow core — ShaderGraph material on innerCore (+ optional rim shell).
    var noiseCoreMaterial: ShaderGraphMaterial?
    var noiseCoreRimMaterial: ShaderGraphMaterial?
    var noiseCoreRimEntity: ModelEntity?

    // Surge charge — collapsing rings + orbit beads + peak flash.
    var surgeRingEntities: [ModelEntity] = []
    var surgeRingMaterials: [ShaderGraphMaterial] = []
    var surgeBeadEntities: [ModelEntity] = []
    var surgeBeadPhases: [Float] = []
    var surgeBeadTilts: [Float] = []
    var surgeFlashEntity: ModelEntity?
    var surgeCycleElapsed: Float = 0

    private var coreBaseDirections: [SIMD3<Float>] = []
    private var activeParticleCount = 0

    private var device: MTLDevice?
    private var commandQueue: MTLCommandQueue?
    private var pipeline: MTLComputePipelineState?
    private var particleBuffer: MTLBuffer?
    private var uniformBuffer: MTLBuffer?
    private var metalReady = false

    private var elapsed: TimeInterval = 0
    private var lightningCooldown: TimeInterval = 0
    private var isBuilt = false

    /// Staggered cel airwave bursts (expand + soft-arc dissolve).
    private static let airwaveBurstCount = 3
    private static let airwaveBurstPeriod: Float = 1.5
    private static let airwaveScaleStart: Float = 0.95
    private static let airwaveScaleEnd: Float = 1.95
    private static let airwaveEllipses: [SIMD3<Float>] = [
        SIMD3(1.04, 0.93, 1.00),
        SIMD3(0.95, 1.05, 1.00),
        SIMD3(1.07, 0.90, 1.00)
    ]
    private static let airwavePhaseOffsets: [Float] = [0.0, 0.33, 0.66]
    /// Smaller arcs = larger hidden sector (less wave volume per pulse).
    private static let airwaveArcCoverages: [Float] = [0.20, 0.16, 0.22]
    private static let airwaveSoftLip: Float = 0.08
    private static let airwavePeakOpacity: Float = 0.50
    private static let airwaveYawSpeeds: [Float] = [0.35, -0.28, 0.22]
    /// Fast spin on the white core (rad/s-ish via angle = t * speed).
    static let coreSpinSpeed: Float = 14.0
    private static let blueParticleOuterRadius: Float = shellRadius * 1.08
    private static let blueParticleInnerRadius: Float = shellRadius * 0.20

    init(
        persona: EnergySpherePersona,
        helixConfig: HelixTrailGatherConfig = .default,
        stripConfig: CelStripInhaleConfig = .default,
        troughStripConfig: CelTroughStripInhaleConfig = .default,
        noiseCoreConfig: CelNoiseCoreConfig = .default,
        surgeConfig: SurgeChargeConfig = .default
    ) {
        self.persona = persona
        self.style = EnergySphereStyle.style(for: persona)
        self.helixConfig = helixConfig.clamped()
        self.stripConfig = stripConfig.clamped()
        self.troughStripConfig = troughStripConfig.clamped()
        self.noiseCoreConfig = noiseCoreConfig.clamped()
        self.surgeConfig = surgeConfig.clamped()
    }

    func build(into content: RealityViewContent) {
        teardown()
        let root = Entity()
        root.name = "AnimeEnergySphereRoot"
        root.position = Self.worldCenter
        content.add(root)
        self.root = root
        Task { @MainActor in
            await assemble(on: root)
        }
    }

    /// Preload a reusable gameplay instance under the combat effects root.
    func prepare(in parent: Entity) async -> Bool {
        teardown()
        let node = Entity()
        node.name = "TrainingEnergyCore"
        node.isEnabled = false
        parent.addChild(node)
        root = node
        await assemble(on: node)
        guard !Task.isCancelled, root === node else {
            teardown()
            return false
        }
        return isBuilt
    }

    func setReducedMotion(_ reduced: Bool) {
        sparkEntity?.isEnabled = !reduced
        inhaleDriftEntity?.isEnabled = !reduced
        forceFieldRoot?.isEnabled = !reduced
        lightningEntity?.isEnabled = !reduced
        airwaveBursts.forEach { $0.isEnabled = !reduced }
    }

    func setActive(_ active: Bool, at position: SIMD3<Float> = .zero) {
        if active, root?.isEnabled == false { elapsed = 0 }
        root?.position = position
        root?.isEnabled = active
    }

    private func assemble(on root: Entity) async {
        guard self.root === root else { return }
        do {
            if persona.isSurgeCharge {
                try await assembleSurgeCharge(on: root)
            } else if persona.isCelNoiseCore {
                try await assembleCelNoiseCore(on: root)
            } else if persona.isCelTroughStripInhale {
                try await assembleCelTroughStripInhale(on: root)
            } else if persona.isCelStripInhale {
                try await assembleCelStripInhale(on: root)
            } else if persona.isHelixGather {
                try await assembleHelixGather(on: root)
            } else if persona.isBerserkFamily {
                try await assembleBerserk(on: root)
            } else {
                try await assembleClassic(on: root)
            }
            isBuilt = true
        } catch {
            print("AnimeEnergySphereEffect: assemble failed — \(error)")
            isBuilt = false
        }
    }

    // MARK: - Classic blue / red

    private func assembleClassic(on root: Entity) async throws {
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
        shell.name = "CelShell"
        root.addChild(shell)
        celShell = shell

        var outlineMat = UnlitMaterial(color: uiColor(style.outlineColor))
        outlineMat.faceCulling = .front
        let outline = ModelEntity(mesh: shellMesh, materials: [outlineMat])
        outline.scale = SIMD3(repeating: Self.outlineScale)
        root.addChild(outline)
        outlineShell = outline

        let core = ModelEntity(
            mesh: .generateSphere(radius: Self.shellRadius * 0.42),
            materials: [UnlitMaterial(color: uiColor(EnergySphereStyle.whiteCore))]
        )
        core.name = "ClassicWhiteCore"
        core.scale = SIMD3(repeating: 1.06)
        root.addChild(core)
        innerCore = core

        if style.sparkBirthRate > 0 {
            let sparks = Entity()
            sparks.components.set(makeSparkEmitter())
            root.addChild(sparks)
            sparkEntity = sparks
        }

        if persona == .attractBlue {
            let drift = Entity()
            drift.name = "BlueInhaleDrift"
            drift.components.set(makeInhaleDriftEmitter())
            root.addChild(drift)
            inhaleDriftEntity = drift
        }

        if style.hasForceField {
            try buildParticleCloud(into: root, count: Self.forceParticleCount, cloudRadius: 0.22)
        }
    }

    // MARK: - Berserk triple + airwave bursts (cel or soft)

    private func assembleBerserk(on root: Entity) async throws {
        try await assembleTripleCore(on: root)

        let shellMesh = MeshResource.generateSphere(radius: Self.shellRadius)
        airwaveBursts.removeAll(keepingCapacity: true)
        airwaveMaterials.removeAll(keepingCapacity: true)

        for i in 0..<Self.airwaveBurstCount {
            var waveMat = try await CelEnergyMaterial.makeCelAirwaveBurst()
            CelEnergyMaterial.applyAirwaveBurstParameters(
                &waveMat,
                baseColor: EnergySphereStyle.airwaveFill,
                edgeColor: EnergySphereStyle.airwaveEdge,
                opacity: 0,
                arcCoverage: Self.airwaveArcCoverages[i],
                softLip: Self.airwaveSoftLip,
                dissolvePhase: 0
            )
            waveMat.faceCulling = .back
            airwaveMaterials.append(waveMat)

            let wave = ModelEntity(mesh: shellMesh, materials: [waveMat])
            wave.name = "CelAirwaveBurst_\(i)"
            wave.scale = Self.airwaveEllipses[i] * Self.airwaveScaleStart
            root.addChild(wave)
            airwaveBursts.append(wave)
        }

        let bolt = ModelEntity(
            mesh: try makeLightningMesh(seed: 1),
            materials: [UnlitMaterial(color: UIColor(red: 0.95, green: 0.88, blue: 1.0, alpha: 0.98))]
        )
        bolt.name = "LightningArcs"
        bolt.isEnabled = false
        root.addChild(bolt)
        lightningEntity = bolt
    }

    private func assembleTripleCore(on root: Entity) async throws {
        var shellMat = try await CelEnergyMaterial.make()
        CelEnergyMaterial.applyParameters(
            &shellMat,
            baseColor: EnergySphereStyle.purpleOuter,
            opacity: style.shellOpacity,
            rimIntensity: style.rimIntensity
        )
        celMaterial = shellMat

        let shellMesh = MeshResource.generateSphere(radius: Self.shellRadius)
        let shell = ModelEntity(mesh: shellMesh, materials: [shellMat])
        shell.name = "CelShell"
        root.addChild(shell)
        celShell = shell

        var outlineMat = UnlitMaterial(color: uiColor(style.outlineColor))
        outlineMat.faceCulling = .front
        let outline = ModelEntity(mesh: shellMesh, materials: [outlineMat])
        outline.scale = SIMD3(repeating: Self.outlineScale)
        root.addChild(outline)
        outlineShell = outline

        var memMat = UnlitMaterial(color: uiColor(EnergySphereStyle.magentaMembrane, alpha: 0.52))
        memMat.blending = .transparent(opacity: .init(floatLiteral: 0.52))
        let mem = ModelEntity(
            mesh: .generateSphere(radius: Self.shellRadius * 0.94),
            materials: [memMat]
        )
        mem.name = "MagentaMembrane"
        root.addChild(mem)
        membrane = mem

        let coreRadius = Self.shellRadius * 0.48
        let (mesh, dirs) = try Self.makeJitterSphere(radius: coreRadius, segments: Self.coreMeshSegments)
        coreBaseDirections = dirs
        // Slightly oversized unlit highlight core for punch against deep purple shell.
        let core = ModelEntity(
            mesh: mesh,
            materials: [UnlitMaterial(color: uiColor(EnergySphereStyle.whiteCore))]
        )
        core.name = "WhiteCoreGeo"
        core.scale = SIMD3(repeating: 1.06)
        root.addChild(core)
        innerCore = core
    }

    /// Soft volume glow shells + point light around the white core (helix / strip variants).
    /// Two layers only; outer radius kept inside the cel shell so breathing cannot poke out.
    func attachCoreVolumeGlow(to core: ModelEntity, tint: SIMD3<Float>, coreRadius: Float) {
        let glowRoot = Entity()
        glowRoot.name = "CoreVolumeGlow"
        // coreRadius≈0.0525, core scale≈1.1, shell=0.125 → keep scale ≲ 1.9 under breath.
        let layers: [(Float, CGFloat)] = [
            (1.32, 0.30),
            (1.72, 0.12)
        ]
        for (scale, alpha) in layers {
            let color = UIColor(
                red: CGFloat(min(1, tint.x * 0.35 + 0.85)),
                green: CGFloat(min(1, tint.y * 0.35 + 0.85)),
                blue: CGFloat(min(1, tint.z * 0.35 + 0.85)),
                alpha: alpha
            )
            var mat = UnlitMaterial(color: color)
            mat.blending = .transparent(opacity: .init(floatLiteral: Float(alpha)))
            let shell = ModelEntity(
                mesh: .generateSphere(radius: coreRadius * scale),
                materials: [mat]
            )
            glowRoot.addChild(shell)
        }
        var light = PointLightComponent()
        light.color = UIColor(
            red: CGFloat(min(1, tint.x * 0.25 + 0.9)),
            green: CGFloat(min(1, tint.y * 0.25 + 0.9)),
            blue: CGFloat(min(1, tint.z * 0.25 + 0.9)),
            alpha: 1
        )
        light.intensity = 5200
        light.attenuationRadius = 0.55
        glowRoot.components.set(light)
        core.addChild(glowRoot)
        coreGlowRoot = glowRoot
    }

    // MARK: - Lifecycle

    func teardown() {
        forceFieldRoot?.removeFromParent()
        root?.removeFromParent()
        root = nil
        celShell = nil
        outlineShell = nil
        innerCore = nil
        membrane = nil
        coreGlowRoot = nil
        airwaveBursts.removeAll()
        airwaveMaterials.removeAll()
        lightningEntity = nil
        sparkEntity = nil
        inhaleDriftEntity = nil
        forceFieldRoot = nil
        lowLevelMesh = nil
        celMaterial = nil
        coreBaseDirections.removeAll()
        clearHelixState()
        clearCelStripState()
        clearCelNoiseCoreState()
        clearSurgeState()
        particleBuffer = nil
        uniformBuffer = nil
        pipeline = nil
        commandQueue = nil
        device = nil
        metalReady = false
        activeParticleCount = 0
        elapsed = 0
        lightningCooldown = 0
        isBuilt = false
    }

    func setWorldPosition(_ position: SIMD3<Float>) {
        root?.position = position
    }

    func tick(deltaTime: Float) {
        guard isBuilt else { return }
        let dt = max(0.0005, min(deltaTime, 1.0 / 30.0))
        elapsed += TimeInterval(dt)
        let t = Float(elapsed)

        if persona.isSurgeCharge {
            tickSurgeCharge(dt: dt, t: t)
        } else if persona.isCelNoiseCore {
            tickCelNoiseCore(dt: dt, t: t)
        } else if persona.isCelTroughStripInhale {
            tickCelTroughStripInhale(dt: dt, t: t)
        } else if persona.isCelStripInhale {
            tickCelStripInhale(dt: dt, t: t)
        } else if persona.isHelixGather {
            tickHelixGather(dt: dt, t: t)
        } else if persona.isBerserkFamily {
            tickBerserk(dt: dt, t: t)
        } else {
            if let core = innerCore {
                core.scale = SIMD3(repeating: 1.06 + 0.05 * sin(t * 2.4))
                core.orientation = simd_quatf(
                    angle: t * Self.coreSpinSpeed,
                    axis: normalize(SIMD3<Float>(0.25, 1.0, 0.4))
                )
            }
        }
        tickCoreVolumeGlow(t: t)

        // Noise-core shell uses FaceOpacity/EdgeOpacity — refreshed inside tickCelNoiseCore.
        if !persona.isCelNoiseCore,
           var mat = celMaterial,
           var model = celShell?.components[ModelComponent.self] {
            CelEnergyMaterial.applyParameters(
                &mat,
                baseColor: style.baseColor,
                opacity: style.shellOpacity,
                rimIntensity: style.rimIntensity
            )
            celMaterial = mat
            model.materials = [mat]
            celShell?.components.set(model)
        }

        if style.hasForceField, metalReady, let mesh = lowLevelMesh {
            tickParticleCloud(deltaTime: dt, mesh: mesh)
            if persona == .attractBlue {
                tickBlueParticleCloudSpin(t: t)
            }
        }
    }

    /// High-speed irregular tumble of the blue particle field.
    private func tickBlueParticleCloudSpin(t: Float) {
        guard let field = forceFieldRoot else { return }
        let yaw = t * 11.5
        let pitch = sin(t * 4.3) * 0.55 + sin(t * 9.1) * 0.28 + cos(t * 2.2) * 0.18
        let roll = cos(t * 3.6) * 0.48 + sin(t * 7.7) * 0.32
        field.orientation =
            simd_quatf(angle: yaw, axis: [0, 1, 0]) *
            simd_quatf(angle: pitch, axis: [1, 0, 0]) *
            simd_quatf(angle: roll, axis: [0, 0, 1])
    }

    private func tickCelAirwaveBursts(t: Float) {
        guard airwaveBursts.count == airwaveMaterials.count,
              !airwaveBursts.isEmpty else { return }

        let period = Self.airwaveBurstPeriod
        let peak = Self.airwavePeakOpacity
        for i in 0..<airwaveBursts.count {
            let life = Self.frac(t / period + Self.airwavePhaseOffsets[i])
            // Gentler ease-out expand.
            let expandT = 1 - pow(1 - life, 1.55)
            let scale = Self.airwaveScaleStart + (Self.airwaveScaleEnd - Self.airwaveScaleStart) * expandT
            // Longer smoothstep fade-in / fade-out (no hard hold).
            let fadeIn = Self.smoothstep(0.0, 0.32, life)
            let fadeOut = 1 - Self.smoothstep(0.40, 1.0, life)
            let opacity = peak * fadeIn * fadeOut

            var mat = airwaveMaterials[i]
            CelEnergyMaterial.applyAirwaveBurstParameters(
                &mat,
                baseColor: EnergySphereStyle.airwaveFill,
                edgeColor: EnergySphereStyle.airwaveEdge,
                opacity: max(0, opacity),
                arcCoverage: Self.airwaveArcCoverages[i],
                softLip: Self.airwaveSoftLip,
                dissolvePhase: Self.frac(life * 0.55 + Self.airwavePhaseOffsets[i])
            )
            airwaveMaterials[i] = mat

            let burst = airwaveBursts[i]
            if var model = burst.components[ModelComponent.self] {
                model.materials = [mat]
                burst.components.set(model)
            }
            burst.scale = Self.airwaveEllipses[i] * scale
            burst.orientation = simd_quatf(
                angle: t * Self.airwaveYawSpeeds[i],
                axis: normalize(SIMD3<Float>(0.15, 1, 0.08))
            )
        }
    }

    static func frac(_ x: Float) -> Float {
        x - floor(x)
    }

    static func smoothstep(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
        let t = max(0, min(1, (x - edge0) / max(edge1 - edge0, 0.0001)))
        return t * t * (3 - 2 * t)
    }

    private func tickCoreVolumeGlow(t: Float) {
        guard let glow = coreGlowRoot else { return }
        // Milder breath so outer glow stays inside cel shell.
        glow.scale = SIMD3(repeating: 1.0 + 0.025 * sin(t * 3.1))
        if var light = glow.components[PointLightComponent.self] {
            light.intensity = 4800 + 1400 * (0.5 + 0.5 * sin(t * 3.1))
            glow.components.set(light)
        }
    }

    private func tickBerserk(dt: Float, t: Float) {
        // Geometric white core jitter
        if let core = innerCore, !coreBaseDirections.isEmpty,
           let mesh = try? Self.makeJitterSphereAnimating(
            directions: coreBaseDirections,
            radius: Self.shellRadius * 0.48,
            amp: style.coreJitterAmp,
            time: t
           ) {
            if var model = core.components[ModelComponent.self] {
                model.mesh = mesh
                core.components.set(model)
            }
            core.scale = SIMD3(repeating: 1.06 + 0.035 * sin(t * 6.5))
            core.orientation = simd_quatf(
                angle: t * Self.coreSpinSpeed,
                axis: normalize(SIMD3<Float>(0.25, 1.0, 0.4))
            )
        }
        membrane?.scale = SIMD3(repeating: 1.0 + 0.03 * sin(t * 4.2))

        tickCelAirwaveBursts(t: t)

        // Lightning: rare, sharp; 70% ring-belt random, 30% slight radial
        lightningCooldown -= TimeInterval(dt)
        if lightningCooldown <= 0 {
            lightningCooldown = TimeInterval.random(in: 0.5...1.0)
            if let bolt = lightningEntity {
                if let mesh = try? makeLightningMesh(seed: t + Float.random(in: 0...10)) {
                    if var model = bolt.components[ModelComponent.self] {
                        model.mesh = mesh
                        bolt.components.set(model)
                    }
                }
                bolt.isEnabled = true
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(Int.random(in: 60...100)))
                    bolt.isEnabled = false
                }
            }
        }
    }

    // MARK: - Metal particle cloud (blue / red only)

    private struct GPUParticle {
        var position: SIMD4<Float>
        var velocity: SIMD4<Float>
        var rest: SIMD4<Float>
    }

    private struct FieldUniforms {
        var dt: Float
        var spring: Float
        var damping: Float
        var centerForce: Float
        var halfExtent: Float
        var outerRadius: Float
        var innerRadius: Float
        var particleCount: UInt32
        var colorBGRA: UInt32
        var mode: UInt32
    }

    private struct ParticleVertex {
        var x: Float = 0
        var y: Float = 0
        var z: Float = 0
        var color: UInt32 = 0

        init(position: SIMD3<Float>, color: UInt32) {
            x = position.x; y = position.y; z = position.z; self.color = color
        }

        static var vertexAttributes: [LowLevelMesh.Attribute] = [
            .init(semantic: .position, format: .float3, layoutIndex: 0, offset: 0),
            .init(semantic: .color, format: .uchar4Normalized_bgra, layoutIndex: 0,
                  offset: MemoryLayout<Self>.offset(of: \.color)!)
        ]
        static var vertexLayouts: [LowLevelMesh.Layout] = [
            .init(bufferIndex: 0, bufferStride: MemoryLayout<Self>.stride)
        ]
    }

    private func buildParticleCloud(into parent: Entity, count: Int, cloudRadius: Float) throws {
        activeParticleCount = count
        metalReady = setupMetal(capacity: count)
        guard metalReady else {
            throw NSError(domain: "AnimeEnergySphere", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Metal particle pipeline unavailable"
            ])
        }
        var desc = LowLevelMesh.Descriptor()
        desc.vertexCapacity = count * 4
        desc.indexCapacity = count * 6
        desc.vertexAttributes = ParticleVertex.vertexAttributes
        desc.vertexLayouts = ParticleVertex.vertexLayouts
        desc.indexType = .uint32
        let mesh = try LowLevelMesh(descriptor: desc)
        seedParticles(count: count, cloudRadius: cloudRadius)
        writeIndices(to: mesh, count: count)
        writeInitialVertices(to: mesh, count: count)
        updateBounds(on: mesh, count: count)

        let resource = try MeshResource(from: mesh)
        var material = UnlitMaterial(color: .white)
        material.blending = .transparent(opacity: .init(scale: 1.0))
        let field = Entity()
        field.name = "ForceFieldCloud"
        field.components.set(ModelComponent(mesh: resource, materials: [material]))
        parent.addChild(field)
        forceFieldRoot = field
        lowLevelMesh = mesh
    }

    private func setupMetal(capacity: Int) -> Bool {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary(),
              let function = library.makeFunction(name: "simulateEnergyFieldParticles")
        else { return false }
        do { pipeline = try device.makeComputePipelineState(function: function) }
        catch { return false }
        guard let pBuf = device.makeBuffer(length: MemoryLayout<GPUParticle>.stride * capacity, options: .storageModeShared),
              let uBuf = device.makeBuffer(length: max(MemoryLayout<FieldUniforms>.stride, 256), options: .storageModeShared)
        else { return false }
        self.device = device
        commandQueue = queue
        particleBuffer = pBuf
        uniformBuffer = uBuf
        return true
    }

    private func seedParticles(count: Int, cloudRadius: Float) {
        guard let particleBuffer else { return }
        let ptr = particleBuffer.contents().bindMemory(to: GPUParticle.self, capacity: count)
        let inhale = style.particleMode == 1
        let outer = inhale ? Self.blueParticleOuterRadius : cloudRadius
        let pull = abs(style.centerForce)
        for i in 0..<count {
            let u = Float.random(in: 0...1)
            let v = Float.random(in: 0...1)
            let theta = u * 2 * Float.pi
            let phi = acos(2 * v - 1)
            let sinPhi = sin(phi)
            let dir = SIMD3(sinPhi * cos(theta), cos(phi), sinPhi * sin(theta))
            if inhale {
                // Start on / just outside the shell, moving inward.
                let rad = outer * Float.random(in: 0.88...1.0)
                let pos = dir * rad
                let vel = -dir * (pull * 0.06)
                ptr[i] = GPUParticle(
                    position: SIMD4(pos.x, pos.y, pos.z, 0),
                    velocity: SIMD4(vel.x, vel.y, vel.z, 0),
                    rest: SIMD4(dir.x, dir.y, dir.z, 0)
                )
            } else {
                let shell = Float.random(in: 0.35...1.0)
                let rest = dir * shell * cloudRadius
                ptr[i] = GPUParticle(
                    position: SIMD4(rest.x, rest.y, rest.z, 0),
                    velocity: .zero,
                    rest: SIMD4(rest.x, rest.y, rest.z, 0)
                )
            }
        }
    }

    private func tickParticleCloud(deltaTime: Float, mesh: LowLevelMesh) {
        guard let commandQueue, let pipeline, let particleBuffer, let uniformBuffer else { return }
        let count = activeParticleCount
        let inhale = style.particleMode == 1
        var uniforms = FieldUniforms(
            dt: deltaTime,
            spring: inhale ? 0 : 2.8,
            damping: inhale ? 2.2 : 3.2,
            centerForce: style.centerForce,
            halfExtent: 0.0007,
            outerRadius: inhale ? Self.blueParticleOuterRadius : 0.22,
            innerRadius: inhale ? Self.blueParticleInnerRadius : 0.03,
            particleCount: UInt32(count),
            colorBGRA: style.particleColorBGRA,
            mode: style.particleMode
        )
        uniformBuffer.contents().copyMemory(from: &uniforms, byteCount: MemoryLayout<FieldUniforms>.size)
        guard let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeComputeCommandEncoder()
        else { return }
        let vertexBuffer = mesh.replace(bufferIndex: 0, using: commandBuffer)
        encoder.setComputePipelineState(pipeline)
        encoder.setBuffer(particleBuffer, offset: 0, index: 0)
        encoder.setBuffer(uniformBuffer, offset: 0, index: 1)
        encoder.setBuffer(vertexBuffer, offset: 0, index: 2)
        let tpg = 256
        encoder.dispatchThreadgroups(
            MTLSize(width: (count + tpg - 1) / tpg, height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: tpg, height: 1, depth: 1)
        )
        encoder.endEncoding()
        commandBuffer.commit()
        updateBounds(on: mesh, count: count)
    }

    private func writeIndices(to mesh: LowLevelMesh, count: Int) {
        mesh.withUnsafeMutableIndices { raw in
            let indices = raw.bindMemory(to: UInt32.self)
            for i in 0..<count {
                let v = UInt32(i * 4)
                let base = i * 6
                indices[base] = v; indices[base + 1] = v + 1; indices[base + 2] = v + 2
                indices[base + 3] = v; indices[base + 4] = v + 2; indices[base + 5] = v + 3
            }
        }
    }

    private func writeInitialVertices(to mesh: LowLevelMesh, count: Int) {
        guard let particleBuffer else { return }
        let ptr = particleBuffer.contents().bindMemory(to: GPUParticle.self, capacity: count)
        let half: Float = 0.0007
        let color = style.particleColorBGRA
        mesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            let vertices = raw.bindMemory(to: ParticleVertex.self)
            for i in 0..<count {
                let p = SIMD3(ptr[i].position.x, ptr[i].position.y, ptr[i].position.z)
                let base = i * 4
                vertices[base] = ParticleVertex(position: p + SIMD3(-half, -half, 0), color: color)
                vertices[base + 1] = ParticleVertex(position: p + SIMD3(half, -half, 0), color: color)
                vertices[base + 2] = ParticleVertex(position: p + SIMD3(half, half, 0), color: color)
                vertices[base + 3] = ParticleVertex(position: p + SIMD3(-half, half, 0), color: color)
            }
        }
        updateBounds(on: mesh, count: count)
    }

    private func updateBounds(on mesh: LowLevelMesh, count: Int) {
        let pad: Float = 0.45
        mesh.parts.replaceAll([
            LowLevelMesh.Part(
                indexCount: count * 6,
                topology: .triangle,
                bounds: BoundingBox(min: [-pad, -pad, -pad], max: [pad, pad, pad])
            )
        ])
    }

    // MARK: - Meshes

    private func makeSparkEmitter() -> ParticleEmitterComponent {
        var emitter = ParticleEmitterComponent()
        emitter.emitterShape = .sphere
        emitter.emitterShapeSize = SIMD3(repeating: Self.shellRadius * 0.95)
        emitter.birthLocation = .surface
        emitter.speed = 0.12
        emitter.speedVariation = 0.08
        emitter.mainEmitter.birthRate = style.sparkBirthRate
        emitter.mainEmitter.lifeSpan = 0.85
        emitter.mainEmitter.size = 0.008
        emitter.mainEmitter.color = .constant(.single(style.sparkColor))
        emitter.isEmitting = style.sparkBirthRate > 0
        return emitter
    }

    /// Ordinary blue particles born outside the shell and drifting toward the center.
    private func makeInhaleDriftEmitter() -> ParticleEmitterComponent {
        var emitter = ParticleEmitterComponent()
        emitter.emitterShape = .sphere
        emitter.emitterShapeSize = SIMD3(repeating: Self.shellRadius * 1.2)
        emitter.birthLocation = .surface
        // Negative speed → along −surface normal → outside → center.
        emitter.speed = -0.08
        emitter.speedVariation = 0.025
        emitter.mainEmitter.birthRate = 22
        // Shorter life so particles fade before the inward second half.
        emitter.mainEmitter.lifeSpan = 0.55
        emitter.mainEmitter.lifeSpanVariation = 0.12
        emitter.mainEmitter.size = 0.012
        emitter.mainEmitter.sizeVariation = 0.004
        emitter.mainEmitter.spreadingAngle = 0.18
        emitter.mainEmitter.color = .constant(.single(
            UIColor(red: 0.45, green: 0.78, blue: 1.0, alpha: 0.95)
        ))
        emitter.isEmitting = true
        return emitter
    }

    /// Lightning: 2–4 arcs. ~70% start on shell-belt with free-ish direction; ~30% slight radial.
    private func makeLightningMesh(seed: Float) throws -> MeshResource {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        var rng = SeededRNG(seed: UInt64(seed * 1000) &+ 42)
        let arcCount = Int.random(in: 2...4)
        let halfWidth: Float = 0.0022
        let beltMin = Self.shellRadius * 0.95
        let beltMax = Self.shellRadius * 1.55

        for _ in 0..<arcCount {
            let useBelt = rng.nextFloat() < 0.70
            let lengthScale = 0.35 + rng.nextFloat() * 0.95 // random length

            let start: SIMD3<Float>
            let dir: SIMD3<Float>
            if useBelt {
                let theta = rng.nextFloat() * 2 * Float.pi
                let phi = (0.25 + rng.nextFloat() * 0.5) * Float.pi
                let sinPhi = sin(phi)
                let radial = SIMD3(sinPhi * cos(theta), cos(phi), sinPhi * sin(theta))
                let radius = beltMin + rng.nextFloat() * (beltMax - beltMin)
                start = radial * radius
                // Mostly tangential / arbitrary, not pure outward.
                let tangent = normalize(cross(radial, [0, 1, 0] as SIMD3<Float>) + SIMD3(0.02, 0, 0))
                let bitangent = normalize(cross(radial, tangent))
                dir = normalize(
                    tangent * (rng.nextFloat() * 2 - 1)
                        + bitangent * (rng.nextFloat() * 2 - 1)
                        + radial * (rng.nextFloat() * 0.45)
                )
            } else {
                let theta = rng.nextFloat() * 2 * Float.pi
                let phi = rng.nextFloat() * Float.pi
                let sinPhi = sin(phi)
                let radial = SIMD3(sinPhi * cos(theta), cos(phi), sinPhi * sin(theta))
                start = radial * (Self.shellRadius * (0.55 + rng.nextFloat() * 0.25))
                dir = normalize(radial + SIMD3(rng.nextFloat() - 0.5, rng.nextFloat() - 0.5, rng.nextFloat() - 0.5) * 0.35)
            }

            let end = start + dir * (Self.shellRadius * (0.55 + lengthScale))
            let segments = 7
            var points: [SIMD3<Float>] = []
            for s in 0...segments {
                let u = Float(s) / Float(segments)
                var p = start + (end - start) * u
                let side = normalize(cross(dir, [0, 1, 0] as SIMD3<Float>) + SIMD3(0.01, 0, 0))
                let up = normalize(cross(side, dir))
                p += side * ((rng.nextFloat() - 0.5) * 0.04)
                p += up * ((rng.nextFloat() - 0.5) * 0.035)
                points.append(p)
            }
            // Optional short fork
            if rng.nextFloat() < 0.55, points.count > 3 {
                let forkAt = Int.random(in: 2...(points.count - 2))
                let forkStart = points[forkAt]
                let forkDir = normalize(dir + SIMD3(rng.nextFloat() - 0.5, rng.nextFloat() - 0.5, rng.nextFloat() - 0.5))
                let forkEnd = forkStart + forkDir * (Self.shellRadius * (0.25 + rng.nextFloat() * 0.35))
                appendRibbon(
                    from: forkStart, to: forkEnd, segments: 4, halfWidth: halfWidth * 0.7, dirHint: forkDir,
                    positions: &positions, normals: &normals, indices: &indices, rng: &rng
                )
            }
            for s in 0..<segments {
                appendQuad(
                    a: points[s], b: points[s + 1], halfWidth: halfWidth, dirHint: dir,
                    positions: &positions, normals: &normals, indices: &indices
                )
            }
        }

        var desc = MeshDescriptor(name: "lightning")
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.primitives = .triangles(indices)
        return try MeshResource.generate(from: [desc])
    }

    private func appendRibbon(
        from start: SIMD3<Float>,
        to end: SIMD3<Float>,
        segments: Int,
        halfWidth: Float,
        dirHint: SIMD3<Float>,
        positions: inout [SIMD3<Float>],
        normals: inout [SIMD3<Float>],
        indices: inout [UInt32],
        rng: inout SeededRNG
    ) {
        for s in 0..<segments {
            let u0 = Float(s) / Float(segments)
            let u1 = Float(s + 1) / Float(segments)
            var a = start + (end - start) * u0
            var b = start + (end - start) * u1
            let side = normalize(cross(dirHint, [0, 1, 0] as SIMD3<Float>) + SIMD3(0.01, 0, 0))
            a += side * ((rng.nextFloat() - 0.5) * 0.02)
            b += side * ((rng.nextFloat() - 0.5) * 0.02)
            appendQuad(a: a, b: b, halfWidth: halfWidth, dirHint: dirHint, positions: &positions, normals: &normals, indices: &indices)
        }
    }

    private func appendQuad(
        a: SIMD3<Float>,
        b: SIMD3<Float>,
        halfWidth: Float,
        dirHint: SIMD3<Float>,
        positions: inout [SIMD3<Float>],
        normals: inout [SIMD3<Float>],
        indices: inout [UInt32]
    ) {
        let along = normalize(b - a)
        let side = normalize(cross(along, dirHint) + SIMD3(0.001, 0, 0)) * halfWidth
        let base = UInt32(positions.count)
        positions.append(contentsOf: [a - side, a + side, b + side, b - side])
        let n = normalize(cross(side, along))
        normals.append(contentsOf: [n, n, n, n])
        indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
    }

    private static func makeJitterSphere(radius: Float, segments: Int) throws -> (MeshResource, [SIMD3<Float>]) {
        var dirs: [SIMD3<Float>] = []
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        for i in 0...segments {
            let phi = Float(i) / Float(segments) * Float.pi
            for j in 0...segments {
                let theta = Float(j) / Float(segments) * 2 * Float.pi
                let sinPhi = sin(phi)
                let dir = SIMD3(sinPhi * cos(theta), cos(phi), sinPhi * sin(theta))
                dirs.append(dir)
                positions.append(dir * radius)
                normals.append(dir)
            }
        }
        let stride = segments + 1
        for i in 0..<segments {
            for j in 0..<segments {
                let a = UInt32(i * stride + j)
                let b = UInt32(i * stride + j + 1)
                let c = UInt32((i + 1) * stride + j + 1)
                let d = UInt32((i + 1) * stride + j)
                indices.append(contentsOf: [a, b, c, a, c, d])
            }
        }
        var desc = MeshDescriptor(name: "jitterSphere")
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.primitives = .triangles(indices)
        return (try MeshResource.generate(from: [desc]), dirs)
    }

    private static func makeJitterSphereAnimating(
        directions: [SIMD3<Float>],
        radius: Float,
        amp: Float,
        time: Float
    ) throws -> MeshResource {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        for (idx, dir) in directions.enumerated() {
            let n1 = sin(dir.x * 17 + time * 5.1 + Float(idx) * 0.01)
            let n2 = cos(dir.y * 19 - time * 4.3)
            let n3 = sin(dir.z * 13 + time * 6.2)
            let wobble = 1 + amp * (0.45 * n1 + 0.35 * n2 + 0.20 * n3)
            let p = dir * (radius * wobble)
            positions.append(p)
            normals.append(normalize(p))
        }
        let stride = Int(sqrt(Double(directions.count)))
        let segments = stride - 1
        var indices: [UInt32] = []
        for i in 0..<segments {
            for j in 0..<segments {
                let a = UInt32(i * stride + j)
                let b = UInt32(i * stride + j + 1)
                let c = UInt32((i + 1) * stride + j + 1)
                let d = UInt32((i + 1) * stride + j)
                indices.append(contentsOf: [a, b, c, a, c, d])
            }
        }
        var desc = MeshDescriptor(name: "jitterSphereAnim")
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.primitives = .triangles(indices)
        return try MeshResource.generate(from: [desc])
    }

    func uiColor(_ c: SIMD3<Float>, alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: alpha)
    }
}

private struct SeededRNG {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func nextFloat() -> Float { Float(next() % 10_000) / 10_000 }
}
