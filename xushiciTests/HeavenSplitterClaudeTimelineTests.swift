//
//  HeavenSplitterClaudeTimelineTests.swift
//  xushiciTests
//
//  一剑开天 · Claude 制作 — timeline contract.
//

import Testing
@testable import xushici

@MainActor
struct HeavenSplitterClaudeTimelineTests {

    private func frame(_ t: Float, duration: Float = 2.5) -> HSCFrame {
        HSCTimeline.sample(elapsed: t, duration: duration, shockwaveDuration: 0.5)
    }

    @Test func slashCompletesSweepWithinFlashWindow() {
        #expect(frame(0.04).sweep > 0.5)
        #expect(frame(0.08).sweep >= 1.0)
        #expect(frame(0.05).coreOpacity > 0.9)
    }

    @Test func riftOpensAfterSlashAndIsClosedAtEnd() {
        #expect(!frame(0.05).riftVisible)
        #expect(frame(0.2).riftVisible)
        #expect(frame(1.0).riftSpread == 1)
        #expect(!frame(2.49).riftVisible)
    }

    @Test func modulesDoNotFadeInLockstep() {
        let f = frame(0.6)
        #expect(f.outerOpacity > f.innerOpacity)
        #expect(f.innerOpacity > f.coreOpacity)
    }

    @Test func shockwaveOnlyDuringBurst() {
        #expect(frame(0.3).waveOpacity == 0)
        #expect(frame(0.45).waveOpacity > 0)
        #expect(frame(0.9).waveOpacity == 0)
    }

    @Test func everythingIsDarkAfterDuration() {
        #expect(frame(2.6) == HSCFrame())
    }

    @Test func timelineScalesWithDuration() {
        #expect(frame(0.4, duration: 5.0).riftVisible)
        #expect(!frame(0.1, duration: 5.0).riftVisible)
    }

    @Test func eventsFireOnceAcrossFrames() {
        var fired: [HSCEvent] = []
        var t: Float = 0
        while t < 2.5 {
            let next = t + 1.0 / 90.0
            fired += HSCTimeline.events(from: t, to: next, duration: 2.5)
            t = next
        }
        #expect(fired.filter { $0 == .sparkBurst }.count == 1)
        #expect(fired.filter { $0 == .debrisBurst }.count == 1)
        #expect(fired.firstIndex(of: .riftMotesOn)! < fired.firstIndex(of: .riftMotesOff)!)
        #expect(fired.firstIndex(of: .residualOn)! < fired.firstIndex(of: .residualOff)!)
    }
}
