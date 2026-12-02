//
//  GestureFeatureVector.swift
//  xushici
//

import Foundation
import simd

/// Pose snapshot in a hands-relative frame (origin = wrist midpoint, axes // world).
struct GestureFeatureVector: Codable, Equatable {
    // Finger extension ratios (nil = untracked)
    var leftThumb: Float?
    var leftIndex: Float?
    var leftMiddle: Float?
    var leftRing: Float?
    var leftLittle: Float?
    var rightThumb: Float?
    var rightIndex: Float?
    var rightMiddle: Float?
    var rightRing: Float?
    var rightLittle: Float?

    // Scalar distances / deltas (meters)
    var wristDistance: Float?
    var palmDistance: Float?
    var indexTipDistance: Float?
    var wristHeightDelta: Float? // left.y - right.y

    // Palm facing dots (toward other hand)
    var leftFacingDot: Float?
    var rightFacingDot: Float?

    // Relative positions to wrist midpoint (meters)
    var leftWristRel: SIMD3Storage?
    var rightWristRel: SIMD3Storage?
    var leftPalmRel: SIMD3Storage?
    var rightPalmRel: SIMD3Storage?
    var leftIndexTipRel: SIMD3Storage?
    var rightIndexTipRel: SIMD3Storage?

    struct SIMD3Storage: Codable, Equatable {
        var x: Float
        var y: Float
        var z: Float

        init(_ v: SIMD3<Float>) {
            x = v.x; y = v.y; z = v.z
        }

        var simd: SIMD3<Float> { SIMD3(x, y, z) }

        var shortText: String {
            String(format: "(%.2f, %.2f, %.2f)", x, y, z)
        }
    }
}

struct SavedGesture: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    /// When false, recognition mode ignores this gesture.
    var isEnabledForRecognition: Bool
    var features: GestureFeatureVector
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        isEnabledForRecognition: Bool = false,
        features: GestureFeatureVector,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.isEnabledForRecognition = isEnabledForRecognition
        self.features = features
        self.createdAt = createdAt
    }
}

enum AppInteractionMode: String, CaseIterable, Identifiable {
    case recognize
    case add

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recognize: "识别模式"
        case .add: "添加模式"
        }
    }
}
