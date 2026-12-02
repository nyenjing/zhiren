//
//  GroundErosionGroundDetector.swift
//  xushici
//
//  Locates a feet-origin on the real floor for ground-erosion start.
//  Prefers PlaneDetection (.floor) + device XZ projection; falls back to immersive Y≈0.
//  SceneReconstructionProvider is started when authorized (for later mesh erosion steps)
//  but Step 2 origin uses planes / fallback only — no topology walk yet.
//

import ARKit
import Foundation
import QuartzCore
import simd

struct GroundErosionOrigin: Equatable, Sendable {
    var position: SIMD3<Float>
    var source: Source

    enum Source: String, Sendable {
        case planeFloor
        case fallbackFeetOrigin
    }
}

@MainActor
final class GroundErosionGroundDetector {
    enum Availability: Equatable {
        case unknown
        case unsupported
        case needsAuthorization
        case denied
        case ready
        case running
        case failed(String)
    }

    private(set) var availability: Availability = .unknown
    private(set) var origin: GroundErosionOrigin = .init(
        position: SIMD3(0, 0.02, 0),
        source: .fallbackFeetOrigin
    )
    /// True once SceneReconstructionProvider is running (Step 3+ may consume meshes).
    private(set) var sceneReconstructionActive = false

    private let session = ARKitSession()
    private let worldTracking = WorldTrackingProvider()
    private let planeDetection = PlaneDetectionProvider(alignments: [.horizontal])
    private let sceneReconstruction = SceneReconstructionProvider()

    private var planeTask: Task<Void, Never>?
    private var usingPlanes = false

    private var bestFloorY: Float?

    func start() async {
        availability = .unknown
        sceneReconstructionActive = false
        usingPlanes = false
        bestFloorY = nil

        guard WorldTrackingProvider.isSupported else {
            availability = .unsupported
            origin = Self.fallbackOrigin()
            return
        }

        var providers: [any DataProvider] = [worldTracking]

        if PlaneDetectionProvider.isSupported {
            let required = PlaneDetectionProvider.requiredAuthorizations
            let auth = await session.requestAuthorization(for: required)
            if required.allSatisfy({ auth[$0] == .allowed }) {
                providers.append(planeDetection)
                usingPlanes = true
                if SceneReconstructionProvider.isSupported {
                    providers.append(sceneReconstruction)
                    sceneReconstructionActive = true
                }
            } else {
                let denied = required.contains { auth[$0] == .denied }
                availability = denied ? .denied : .needsAuthorization
            }
        }

        do {
            try await session.run(providers)
            availability = .running
            if usingPlanes {
                planeTask = Task { await consumePlaneUpdates() }
            }
            refreshOrigin()
        } catch {
            availability = .failed(error.localizedDescription)
            origin = Self.fallbackOrigin()
        }
    }

    func stop() {
        planeTask?.cancel()
        planeTask = nil
        session.stop()
        sceneReconstructionActive = false
        usingPlanes = false
        if availability == .running {
            availability = .ready
        }
    }

    /// Recompute feet origin: device XZ projected onto best floor Y (or immersive Y≈0).
    @discardableResult
    func refreshOrigin() -> GroundErosionOrigin {
        let device = queryDevicePosition()
        let x = device?.x ?? 0
        let z = device?.z ?? 0

        if let floorY = bestFloorY {
            origin = GroundErosionOrigin(
                position: SIMD3(x, floorY + 0.02, z),
                source: .planeFloor
            )
            return origin
        }

        // ImmersiveSpace origin is already near the wearer's feet (Y≈0).
        origin = GroundErosionOrigin(
            position: SIMD3(x, 0.02, z),
            source: .fallbackFeetOrigin
        )
        return origin
    }

    private func queryDevicePosition() -> SIMD3<Float>? {
        guard worldTracking.state == .running,
              let anchor = worldTracking.queryDeviceAnchor(atTimestamp: CACurrentMediaTime())
        else { return nil }
        let t = anchor.originFromAnchorTransform
        return SIMD3(t.columns.3.x, t.columns.3.y, t.columns.3.z)
    }

    private func consumePlaneUpdates() async {
        for await update in planeDetection.anchorUpdates {
            guard !Task.isCancelled else { return }
            switch update.event {
            case .added, .updated:
                considerPlane(update.anchor)
                refreshOrigin()
            case .removed:
                break
            @unknown default:
                break
            }
        }
    }

    private func considerPlane(_ plane: PlaneAnchor) {
        let transform = plane.originFromAnchorTransform
        let y = transform.columns.3.y
        let extent = plane.geometry.extent
        let area = extent.width * extent.height
        let isFloorClass = plane.classification == .floor
        let isBigLowPlane = plane.alignment == .horizontal && area > 0.8 && y < 0.45

        guard isFloorClass || isBigLowPlane else { return }

        if let current = bestFloorY {
            if isFloorClass || y <= current + 0.05 {
                bestFloorY = min(current, y)
            }
        } else {
            bestFloorY = y
        }
    }

    private static func fallbackOrigin() -> GroundErosionOrigin {
        GroundErosionOrigin(position: SIMD3(0, 0.02, 0), source: .fallbackFeetOrigin)
    }
}
