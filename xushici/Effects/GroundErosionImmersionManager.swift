//
//  GroundErosionImmersionManager.swift
//  xushici
//
//  Owns mixed → full style requests. Does not assume success until FullImmersionStyle is observed.
//

import SwiftUI

enum GroundErosionImmersionState: Equatable {
    case mixed
    case requestingFull
    case full
    case failed
}

@MainActor
final class GroundErosionImmersionManager {
    private(set) var state: GroundErosionImmersionState = .mixed
    private var requestAttempts = 0
    private let maxAttempts = 3

    /// Apply the desired style through the app binding. Caller must observe confirmation separately.
    func requestFull(applyStyle: (ImmersionStyle) -> Void) {
        guard state != .full else { return }
        requestAttempts += 1
        state = .requestingFull
        applyStyle(.full)
    }

    /// Call each frame / after style change. Uses type checks because ImmersionStyle is not Equatable.
    func observeCurrentStyle(_ style: ImmersionStyle) {
        if style is FullImmersionStyle {
            state = .full
        } else if style is MixedImmersionStyle {
            if state == .full || state == .requestingFull {
                // System bounced back — keep requesting state so caller can retry / fallback.
                if state == .full {
                    state = .mixed
                }
            } else {
                state = .mixed
            }
        } else if style is ProgressiveImmersionStyle {
            // Progressive is allowed as an intermediate; treat as still transitioning.
            if state != .full {
                state = .requestingFull
            }
        }
    }

    func markFailed() {
        state = .failed
    }

    var canRetry: Bool {
        state == .failed || (state == .requestingFull && requestAttempts < maxAttempts)
    }

    func retryFull(applyStyle: (ImmersionStyle) -> Void) {
        guard canRetry, requestAttempts < maxAttempts else {
            markFailed()
            return
        }
        requestFull(applyStyle: applyStyle)
    }

    func resetState() {
        requestAttempts = 0
        state = .mixed
    }

    func resetToMixed(applyStyle: (ImmersionStyle) -> Void) {
        resetState()
        applyStyle(.mixed)
    }
}
