//
//  HeavenSplitterClaudeTimeline.swift
//  xushici
//
//  一剑开天 · Claude 制作 — single source of truth for every module's animation curve.
//  Made by Claude.
//
//  Reference timeline (scaled to `totalDuration`, authored at 2.5 s):
//    0.00–0.08  CoreLine sweeps across the view
//    0.08–0.35  Rift tears open from the centre outward
//    0.35–0.80  Shockwave, sparks and debris
//    0.80–1.80  Rift holds, lips crackle, motes drift
//    1.80–2.50  Rift squeezes shut, residual mist and motes dissolve
//

import Foundation

struct HSCFrame: Equatable {
    var sweep: Float = 0
    var coreOpacity: Float = 0
    var coreWidth: Float = 0
    var innerOpacity: Float = 0
    var outerOpacity: Float = 0

    /// Centre-outward reach of the tear along the slash (0…1).
    var riftSpread: Float = 0
    /// Vertical opening relative to `riftMaxHeight`; overshoots slightly on open.
    var riftHeight: Float = 0
    var riftEdge: Float = 0

    var waveProgress: Float = 0
    var waveOpacity: Float = 0
    var echoProgress: Float = 0
    var echoOpacity: Float = 0

    var mistOpacity: Float = 0
    var mistDissolve: Float = 0

    var riftVisible: Bool { riftSpread > 0.001 && riftHeight > 0.001 }
}

enum HSCEvent: Equatable {
    case sparkBurst
    case debrisBurst
    case riftMotesOn
    case riftMotesOff
    case residualOn
    case residualOff
}

enum HSCTimeline {

    static let referenceDuration: Float = 2.5

    private static let eventTimes: [(Float, HSCEvent)] = [
        (0.35, .sparkBurst),
        (0.35, .riftMotesOn),
        (0.38, .debrisBurst),
        (1.80, .riftMotesOff),
        (1.80, .residualOn),
        (2.25, .residualOff),
    ]

    /// Events whose reference time falls in `(previous, current]`.
    static func events(from previous: Float, to current: Float, duration: Float) -> [HSCEvent] {
        let scale = duration / referenceDuration
        return eventTimes.compactMap { time, event in
            let t = time * scale
            return (t > previous && t <= current) ? event : nil
        }
    }

    static func sample(elapsed: Float, duration: Float, shockwaveDuration: Float) -> HSCFrame {
        let scale = max(0.01, duration / referenceDuration)
        let t = elapsed / scale
        var f = HSCFrame()
        guard t >= 0, t <= referenceDuration else { return f }

        // Slash: instant razor sweep, then the core thins and the halos trail off at different rates.
        f.sweep = 1.15 * easeOutQuad(ramp(t, 0, 0.08))
        f.coreOpacity = ramp(t, 0, 0.015) * (1 - easeInQuad(ramp(t, 0.22, 0.62)))
        f.coreWidth = (0.4 + 0.6 * easeOutCubic(ramp(t, 0, 0.06))) * (1 - 0.6 * ramp(t, 0.12, 0.6))
        // Halos clear out early so the dark void reads as soon as the rift is fully open.
        f.innerOpacity = ramp(t, 0, 0.03) * (1 - smooth(ramp(t, 0.25, 0.75)))
        f.outerOpacity = ramp(t, 0.02, 0.10) * (1 - smooth(ramp(t, 0.30, 0.95)))

        // Rift: elastic open → breathing hold → height squeezes before the tips seal.
        if t < 0.08 {
            f.riftSpread = 0
            f.riftHeight = 0
        } else if t < 0.35 {
            let u = ramp(t, 0.08, 0.35)
            f.riftSpread = easeOutCubic(u)
            f.riftHeight = easeOutBack(u)
        } else if t < 1.80 {
            f.riftSpread = 1
            f.riftHeight = 1 + 0.035 * sin((t - 0.35) * 5.2)
        } else {
            f.riftHeight = 1 - easeInCubic(ramp(t, 1.80, 2.40))
            f.riftSpread = 1 - easeInOutCubic(ramp(t, 1.90, 2.45))
        }
        f.riftEdge = (1.0 + 0.7 * (1 - ramp(t, 0.10, 0.80)))
            * (1 + 0.25 * bump(t, 1.80, 1.95, 2.20))
            * (1 - ramp(t, 2.20, 2.45))

        // Shockwave + delayed echo, both anchored at the burst moment.
        let waveDur = shockwaveDuration / scale
        let w = ramp(t, 0.35, 0.35 + waveDur)
        f.waveProgress = easeOutCubic(w)
        f.waveOpacity = (t >= 0.35 && w < 1) ? ramp(t, 0.35, 0.38) * pow(1 - w, 1.5) : 0
        let e = ramp(t, 0.47, 0.47 + waveDur * 1.2)
        f.echoProgress = easeOutCubic(e)
        f.echoOpacity = (t >= 0.47 && e < 1) ? 0.55 * ramp(t, 0.47, 0.50) * pow(1 - e, 1.5) : 0

        // Residual mist blooms as the rift seals, then erodes away.
        f.mistOpacity = ramp(t, 1.75, 2.0) * (1 - smooth(ramp(t, 2.05, 2.5)))
        f.mistDissolve = ramp(t, 1.8, 2.5)
        return f
    }

    // MARK: - Curves

    static func ramp(_ t: Float, _ a: Float, _ b: Float) -> Float {
        max(0, min(1, (t - a) / max(0.0001, b - a)))
    }

    static func smooth(_ x: Float) -> Float { x * x * (3 - 2 * x) }
    static func easeOutQuad(_ x: Float) -> Float { 1 - (1 - x) * (1 - x) }
    static func easeInQuad(_ x: Float) -> Float { x * x }
    static func easeOutCubic(_ x: Float) -> Float { 1 - pow(1 - x, 3) }
    static func easeInCubic(_ x: Float) -> Float { x * x * x }

    static func easeInOutCubic(_ x: Float) -> Float {
        x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
    }

    static func easeOutBack(_ x: Float) -> Float {
        let c1: Float = 1.2
        let c3 = c1 + 1
        return 1 + c3 * pow(x - 1, 3) + c1 * pow(x - 1, 2)
    }

    /// 0 → 1 over `[a, peak]`, 1 → 0 over `[peak, b]`.
    static func bump(_ t: Float, _ a: Float, _ peak: Float, _ b: Float) -> Float {
        t < peak ? ramp(t, a, peak) : 1 - ramp(t, peak, b)
    }
}
