//
//  GroundErosionTransitionController.swift
//  xushici
//
//  Single progress (0...1) clock for the ground-erosion transition.
//

import Foundation

enum GroundErosionPlayback: Equatable {
    case idle
    case playing
    case paused
    case completed
    case reversing
}

@MainActor
final class GroundErosionTransitionController {
    private(set) var progress: Float = 0
    private(set) var playback: GroundErosionPlayback = .idle

    var config: GroundErosionConfig

    private var lastTickTime: TimeInterval?
    private var direction: Float = 1

    init(config: GroundErosionConfig = .default) {
        self.config = config
    }

    func start(from startProgress: Float = 0) {
        progress = max(0, min(1, startProgress))
        direction = 1
        playback = .playing
        lastTickTime = nil
    }

    func pause() {
        guard playback == .playing || playback == .reversing else { return }
        playback = .paused
        lastTickTime = nil
    }

    func resume() {
        guard playback == .paused else { return }
        playback = direction < 0 ? .reversing : .playing
        lastTickTime = nil
    }

    func reset() {
        progress = 0
        direction = 1
        playback = .idle
        lastTickTime = nil
    }

    func markCompleted() {
        progress = 1
        direction = 1
        playback = .completed
        lastTickTime = nil
    }

    /// Animate progress back toward 0 (plan: reverse exit).
    func reverse() {
        direction = -1
        playback = .reversing
        lastTickTime = nil
    }

    func setSpeedMultiplier(_ multiplier: Float) {
        config.speedMultiplier = max(0.2, min(3, multiplier))
    }

    /// Advance progress from wall-clock `now`. Returns current progress.
    @discardableResult
    func tick(now: TimeInterval) -> Float {
        switch playback {
        case .playing, .reversing:
            break
        case .idle, .paused, .completed:
            return progress
        }

        defer { lastTickTime = now }

        guard let last = lastTickTime else { return progress }

        let dt = max(0, now - last)
        let duration = max(0.1, config.duration)
        let delta = Float(dt / duration) * config.speedMultiplier * direction
        progress = max(0, min(1, progress + delta))

        if direction > 0, progress >= 1 {
            progress = 1
            playback = .completed
        } else if direction < 0, progress <= 0 {
            progress = 0
            playback = .idle
        }

        return progress
    }
}
