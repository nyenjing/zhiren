//
//  ToleranceSettings.swift
//  xushici
//

import Foundation
import Observation

@Observable
@MainActor
final class ToleranceSettings {
    private let defaults = UserDefaults.standard
    private enum Key {
        static let ratio = "tolerance.ratio"
        static let distance = "tolerance.distance"
        static let dot = "tolerance.dot"
        static let holdSeconds = "tolerance.holdSeconds"
    }

    /// Absolute delta allowed on extension ratios.
    var ratioEpsilon: Float {
        didSet { defaults.set(ratioEpsilon, forKey: Key.ratio) }
    }

    /// Absolute delta allowed on meter distances.
    var distanceEpsilonMeters: Float {
        didSet { defaults.set(distanceEpsilonMeters, forKey: Key.distance) }
    }

    /// Absolute delta allowed on facing dots.
    var dotEpsilon: Float {
        didSet { defaults.set(dotEpsilon, forKey: Key.dot) }
    }

    /// Hold duration required in add mode.
    var addHoldSeconds: Double {
        didSet { defaults.set(addHoldSeconds, forKey: Key.holdSeconds) }
    }

    init() {
        let d = UserDefaults.standard
        ratioEpsilon = d.object(forKey: Key.ratio) != nil ? Float(d.double(forKey: Key.ratio)) : 0.08
        distanceEpsilonMeters = d.object(forKey: Key.distance) != nil ? Float(d.double(forKey: Key.distance)) : 0.03
        dotEpsilon = d.object(forKey: Key.dot) != nil ? Float(d.double(forKey: Key.dot)) : 0.15
        addHoldSeconds = d.object(forKey: Key.holdSeconds) != nil ? d.double(forKey: Key.holdSeconds) : 4.0
    }

    func resetToDefaults() {
        ratioEpsilon = 0.08
        distanceEpsilonMeters = 0.03
        dotEpsilon = 0.15
        addHoldSeconds = 4.0
    }
}
