//
//  WorldTransitionEffect.swift
//  xushici
//

import RealityKit
import SwiftUI

/// Owns skybox / reveal entities for world-transition effects A / B / C.
@MainActor
final class WorldTransitionEffect {
    /// Code-controlled expand duration for feet radial (A) and mask reveal (C).
    static let expandDurationSeconds: TimeInterval = 8
    /// Wait after ImmersiveSpace mounts before first scale tick (kills open remount flash).
    static let settleDelaySeconds: TimeInterval = 0.4

    private static let radiusStart: Float = 0.1
    private static let radiusEnd: Float = 42
    /// Soft shells just outside the core, decreasing opacity (progressive-like rim).
    private static let feather: [(scale: Float, opacity: Float)] = [
        (1.03, 0.55),
        (1.08, 0.32),
        (1.15, 0.16),
        (1.24, 0.07),
    ]
    /// Mask aperture soft rim (default-world Unlit hint around the portal silhouette).
    private static let maskFeather: [(scale: Float, opacity: Float)] = [
        (1.04, 0.40),
        (1.10, 0.22),
        (1.18, 0.10),
    ]
    /// Full-size sky radius inside the portal world (never animated).
    private static let fullWorldSkyRadius: Float = 60

    private var root: Entity?
    private var coreSky: ModelEntity?
    private var featherSkies: [ModelEntity] = []
    private var ground: Entity?
    private var flowerRing: Entity?
    private var portalWorld: Entity?
    private var floorPortal: ModelEntity?
    private var domePortal: ModelEntity?
    private var maskFeatherShells: [ModelEntity] = []
    private var expandTask: Task<Void, Never>?
    private var skyTexture: TextureResource?

    private(set) var isBuilt = false

    /// If RealityView make re-enters with empty content but this session is still live, re-add root.
    func attachIfNeeded(into content: RealityViewContent) {
        guard let root else { return }
        if root.parent == nil {
            content.add(root)
        }
    }

    func teardown() {
        expandTask?.cancel()
        expandTask = nil
        coreSky?.removeFromParent()
        featherSkies.forEach { $0.removeFromParent() }
        maskFeatherShells.forEach { $0.removeFromParent() }
        floorPortal?.removeFromParent()
        domePortal?.removeFromParent()
        flowerRing?.removeFromParent()
        ground?.removeFromParent()
        portalWorld?.removeFromParent()
        root?.removeFromParent()
        coreSky = nil
        featherSkies = []
        maskFeatherShells = []
        floorPortal = nil
        domePortal = nil
        flowerRing = nil
        ground = nil
        portalWorld = nil
        root = nil
        skyTexture = nil
        isBuilt = false
    }

    // MARK: - A: feet soft radial reveal (default world, always mixed)

    /// Skybox lives in the default world. A sphere centered at the immersive feet origin
    /// grows from tiny→huge with soft feather shells. No style switch, no promote.
    func buildFeetRadialReveal(
        into content: RealityViewContent,
        startProgress: Float,
        onProgress: @escaping (Float) -> Void,
        onFinished: @escaping () -> Void
    ) {
        teardown()

        let texture = SkyboxFactory.makeStarfieldTexture()
        skyTexture = texture

        let root = Entity()
        root.name = "WorldTransitionFeetRadialRoot"

        let core = SkyboxFactory.makeSkySphere(texture: texture, opacity: 1)
        core.name = "SkyCore"
        root.addChild(core)

        var feathers: [ModelEntity] = []
        for (i, spec) in Self.feather.enumerated() {
            let shell = SkyboxFactory.makeSkySphere(texture: texture, opacity: spec.opacity)
            shell.name = "SkyFeather\(i)"
            root.addChild(shell)
            feathers.append(shell)
        }

        let ground = SkyboxFactory.makeGroundDisk()
        root.addChild(ground)
        // Fixed world size — not parented to scaling ground.
        let flowers = StylizedFlowerFactory.makeFlowerRing(parentedTo: root)

        content.add(root)

        self.root = root
        self.coreSky = core
        self.featherSkies = feathers
        self.ground = ground
        self.flowerRing = flowers
        self.isBuilt = true

        let clamped = max(0, min(1, startProgress))
        applyRadius(progress: clamped)

        expandTask = Task { @MainActor in
            if clamped < 0.001 {
                try? await Task.sleep(for: .seconds(Self.settleDelaySeconds))
            }
            guard !Task.isCancelled else { return }

            await animateReveal(
                startProgress: clamped,
                onProgress: onProgress
            )
            guard !Task.isCancelled else { return }
            onFinished()
        }
    }

    /// Finished / remount after complete: full-radius sky, no animation.
    func buildCompletedFeetSkybox(into content: RealityViewContent) {
        teardown()

        let texture = SkyboxFactory.makeStarfieldTexture()
        skyTexture = texture

        let root = Entity()
        root.name = "WorldTransitionFeetRadialRoot"
        let core = SkyboxFactory.makeSkySphere(texture: texture, opacity: 1)
        core.name = "SkyCore"
        root.addChild(core)
        let ground = SkyboxFactory.makeGroundDisk()
        root.addChild(ground)
        let flowers = StylizedFlowerFactory.makeFlowerRing(parentedTo: root)
        content.add(root)

        self.root = root
        self.coreSky = core
        self.ground = ground
        self.flowerRing = flowers
        self.isBuilt = true
        applyRadius(progress: 1)
    }

    // MARK: - C: portal mask reveal (full world preloaded, aperture opens from feet)

    /// World is built at final size inside `WorldComponent` (loaded but not “entered”).
    /// Expanding portal meshes are the mask aperture — closing the mask from the feet outward.
    func buildPortalMaskReveal(
        into content: RealityViewContent,
        startProgress: Float,
        onProgress: @escaping (Float) -> Void,
        onFinished: @escaping () -> Void
    ) {
        teardown()

        let texture = SkyboxFactory.makeStarfieldTexture()
        skyTexture = texture

        let root = Entity()
        root.name = "WorldTransitionMaskRevealRoot"

        // --- Full world behind the mask (never scaled during the reveal) ---
        let world = Entity()
        world.name = "MaskedPortalWorld"
        world.components.set(WorldComponent())
        let virtual = makeFullSizedVirtualWorld(texture: texture)
        world.addChild(virtual)
        root.addChild(world)

        // --- Aperture: floor disk + dome sphere (true portal mask) ---
        let disk = ModelEntity(
            mesh: .generatePlane(width: 1, height: 1, cornerRadius: 0.5),
            materials: [PortalMaterial()]
        )
        disk.name = "MaskFloorPortal"
        disk.orientation = simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0))
        disk.position = SIMD3(0, 0.015, 0)
        disk.components.set(
            PortalComponent(target: world, clippingMode: .disabled, crossingMode: .disabled)
        )
        root.addChild(disk)

        let dome = ModelEntity(
            mesh: .generateSphere(radius: 0.5),
            materials: [PortalMaterial()]
        )
        dome.name = "MaskDomePortal"
        dome.components.set(
            PortalComponent(target: world, clippingMode: .disabled, crossingMode: .disabled)
        )
        root.addChild(dome)

        // Soft rim hint in the default world (not the portal world).
        var feathers: [ModelEntity] = []
        for (i, spec) in Self.maskFeather.enumerated() {
            let shell = SkyboxFactory.makeSkySphere(texture: texture, opacity: spec.opacity)
            shell.name = "MaskFeather\(i)"
            root.addChild(shell)
            feathers.append(shell)
        }

        content.add(root)

        self.root = root
        self.portalWorld = world
        self.floorPortal = disk
        self.domePortal = dome
        self.maskFeatherShells = feathers
        self.isBuilt = true

        let clamped = max(0, min(1, startProgress))
        applyMaskAperture(progress: clamped)

        expandTask = Task { @MainActor in
            if clamped < 0.001 {
                try? await Task.sleep(for: .seconds(Self.settleDelaySeconds))
            }
            guard !Task.isCancelled else { return }
            await animateMaskReveal(startProgress: clamped, onProgress: onProgress)
            guard !Task.isCancelled else { return }
            // Stay mixed with aperture fully open — world was always full-size behind the mask.
            onFinished()
        }
    }

    func buildCompletedMaskReveal(into content: RealityViewContent) {
        teardown()

        let texture = SkyboxFactory.makeStarfieldTexture()
        skyTexture = texture

        let root = Entity()
        root.name = "WorldTransitionMaskRevealRoot"

        let world = Entity()
        world.name = "MaskedPortalWorld"
        world.components.set(WorldComponent())
        world.addChild(makeFullSizedVirtualWorld(texture: texture))
        root.addChild(world)

        let disk = ModelEntity(
            mesh: .generatePlane(width: 1, height: 1, cornerRadius: 0.5),
            materials: [PortalMaterial()]
        )
        disk.orientation = simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0))
        disk.position = SIMD3(0, 0.015, 0)
        disk.components.set(
            PortalComponent(target: world, clippingMode: .disabled, crossingMode: .disabled)
        )
        root.addChild(disk)

        let dome = ModelEntity(
            mesh: .generateSphere(radius: 0.5),
            materials: [PortalMaterial()]
        )
        dome.components.set(
            PortalComponent(target: world, clippingMode: .disabled, crossingMode: .disabled)
        )
        root.addChild(dome)

        content.add(root)

        self.root = root
        self.portalWorld = world
        self.floorPortal = disk
        self.domePortal = dome
        self.isBuilt = true
        applyMaskAperture(progress: 1)
    }

    // MARK: - B: progressive radial → full (unchanged role)

    func buildFullSkybox(into content: RealityViewContent) {
        buildCompletedFeetSkybox(into: content)
        root?.name = "WorldTransitionFullRoot"
    }

    func buildProgressiveSkybox(into content: RealityViewContent) {
        buildFullSkybox(into: content)
        root?.name = "WorldTransitionProgressiveRoot"
    }

    func runProgressiveRamp(applyStyle: @escaping (ImmersionStyle) -> Void) {
        expandTask?.cancel()
        expandTask = Task { @MainActor in
            let steps: [Double] = [0.08, 0.22, 0.4, 0.58, 0.75, 0.92]
            for amount in steps {
                guard !Task.isCancelled else { return }
                applyStyle(.progressive(0.05...1.0, initialAmount: amount))
                try? await Task.sleep(for: .milliseconds(450))
            }
            guard !Task.isCancelled else { return }
            applyStyle(.full)
        }
    }

    // MARK: - Internals

    private func makeFullSizedVirtualWorld(texture: TextureResource) -> Entity {
        let virtual = Entity()
        virtual.name = "FullSizedVirtualWorld"

        let sky = SkyboxFactory.makeSkySphere(texture: texture, opacity: 1)
        sky.name = "SkyCore"
        let r = Self.fullWorldSkyRadius
        sky.scale = SIMD3(-r, r, r)
        virtual.addChild(sky)

        let ground = SkyboxFactory.makeGroundDisk()
        ground.scale = .one
        virtual.addChild(ground)

        _ = StylizedFlowerFactory.makeFlowerRing(parentedTo: virtual)
        return virtual
    }

    private func animateReveal(
        startProgress: Float,
        onProgress: @escaping (Float) -> Void
    ) async {
        let duration = Self.expandDurationSeconds
        let frames = 180
        let startFrame = Int((startProgress * Float(frames)).rounded(.down))

        for i in startFrame...frames {
            guard !Task.isCancelled else { return }
            let linear = Float(i) / Float(frames)
            applyRadius(progress: linear)
            onProgress(linear)
            if i < frames {
                try? await Task.sleep(for: .seconds(duration / Double(frames)))
            }
        }
        onProgress(1)
    }

    private func animateMaskReveal(
        startProgress: Float,
        onProgress: @escaping (Float) -> Void
    ) async {
        let duration = Self.expandDurationSeconds
        let frames = 180
        let startFrame = Int((startProgress * Float(frames)).rounded(.down))

        for i in startFrame...frames {
            guard !Task.isCancelled else { return }
            let linear = Float(i) / Float(frames)
            applyMaskAperture(progress: linear)
            onProgress(linear)
            if i < frames {
                try? await Task.sleep(for: .seconds(duration / Double(frames)))
            }
        }
        onProgress(1)
    }

    private func applyRadius(progress linear: Float) {
        let eased = pow(max(0, min(1, linear)), 1.45)
        let radius = Self.radiusStart + (Self.radiusEnd - Self.radiusStart) * eased

        coreSky?.scale = SIMD3(-radius, radius, radius)

        for (shell, spec) in zip(featherSkies, Self.feather) {
            let r = radius * spec.scale
            shell.scale = SIMD3(-r, r, r)
        }

        let groundR = min(8, max(0.15, radius * 0.35))
        ground?.scale = SIMD3(groundR / 8, 1, groundR / 8)
    }

    /// Only the portal aperture scales — the masked world stays at final size.
    private func applyMaskAperture(progress linear: Float) {
        let eased = pow(max(0, min(1, linear)), 1.45)
        let radius = Self.radiusStart + (Self.radiusEnd - Self.radiusStart) * eased

        // Disk mesh is 1×1; scale ≈ world diameter of the floor aperture.
        floorPortal?.scale = SIMD3(repeating: radius * 2)
        // Dome mesh radius 0.5 → world radius = 0.5 * scale.
        domePortal?.scale = SIMD3(repeating: radius * 2)

        for (shell, spec) in zip(maskFeatherShells, Self.maskFeather) {
            let r = radius * spec.scale
            shell.scale = SIMD3(-r, r, r)
        }
    }
}
