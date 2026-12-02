//
//  StageEncounterTests.swift
//  xushiciTests
//

import Foundation
import Testing
import simd
@testable import xushici

struct StageEncounterTests {
    @Test func openingInvasionStartsInFront() {
        let encounter = StageEncounter(seed: 3)
        #expect(encounter.dolls.count == 3)
        #expect(encounter.dolls.allSatisfy { $0.position.z < -3 })
        #expect(encounter.playerHealth == StageBalance.playerHealth)
    }

    @Test func slashWaitsForContactAndUsesNormalDamageUntilLethal() throws {
        var encounter = StageEncounter(openingInvasion: false)
        let inFront = encounter.spawnDoll(at: SIMD3(0, 0, -2.1))
        let behind = encounter.spawnDoll(at: SIMD3(0, 0, 2.1))
        let cast = diagonalSlash()
        let startup = encounter.tick(dt: 0.05, player: .lookingForward, casts: [cast])
        #expect(cutHits(startup).isEmpty)
        #expect(encounter.slashes.first?.progress == 0)
        #expect(encounter.dolls.first?.health == StageBalance.dollHealth)

        let first = advanceSlash(&encounter)
        #expect(first.count == 1)
        let hit = try #require(first.first)
        #expect(!hit.lethal)
        #expect(hit.contact.progress > 0)
        #expect(encounter.slain == 0)
        #expect(encounter.dolls.first { $0.id == inFront }?.health == StageBalance.dollHealth - StageBalance.slashDamage)
        #expect(encounter.dolls.first { $0.id == behind }?.health == StageBalance.dollHealth)

        _ = encounter.tick(dt: 0.05, player: .lookingForward, casts: [cast])
        let second = advanceSlash(&encounter)
        #expect(second.count == 1)
        #expect(second.first?.lethal == true)
        #expect(encounter.slain == 1)
        #expect(!encounter.dolls.contains { $0.id == inFront })
        #expect(encounter.dolls.first { $0.id == behind }?.health == StageBalance.dollHealth)
    }

    @Test func diagonalSlashContactsTwoDollsInOrderAndCutsTheirOwnLocalPlanes() throws {
        var encounter = StageEncounter(openingInvasion: false)
        encounter.spawnDoll(at: SIMD3(-0.47, 0, -2.10))
        encounter.spawnDoll(at: SIMD3(0.47, 0, -2.40), hurt: true)
        let cast = diagonalSlash()
        _ = encounter.tick(dt: 0.05, player: .lookingForward, casts: [cast, cast])
        let hits = advanceSlash(&encounter).filter(\.lethal)
        #expect(hits.count == 2)
        let left = try #require(hits.first)
        let right = try #require(hits.last)
        #expect(left.contact.progress < right.contact.progress)
        #expect(left.contact.position.y < right.contact.position.y)
        #expect(left.contact.position.x < right.contact.position.x)
        #expect(abs(left.localPoint.y - right.localPoint.y) > 0.15)
        #expect(simd_distance(left.localNormal, right.localNormal) > 0.1)
        #expect(encounter.slain == 2)
        for hit in hits {
            let pieces = PaperCutoutMesh.slice(hurt: hit.hurt, point: hit.localPoint, normal: hit.localNormal)
            #expect(pieces.count >= 2)
        }
    }

    @Test func verticalBladeGrazesTheArmAndMissesTheMissingArm() throws {
        let cast = StageCastRequest(
            skill: .heavenSlash, origin: StagePlayerPose.lookingForward.head,
            aim: StagePlayerPose.lookingForward.forward,
            stroke: StageSlashStroke(start: SIMD2(0.394, -0.52), end: SIMD2(0.394, -0.08))
        )
        let sweep = try #require(StageSlashSweep(cast: cast))
        var doll = PaperDollState(id: 1, health: 100, maxHealth: 100, position: SIMD3(0, 0, -2), hurt: false)
        doll.yaw = .pi
        let contact = try #require(sweep.contact(with: doll, from: 0, to: 1))
        let hit = StageSlashHit(contact: contact, pose: StageDollPose(doll), hurt: false, lethal: true)
        #expect(hit.localPoint.x < -0.32)
        #expect((0.52...0.67).contains(hit.localPoint.y))
        #expect(PaperCutoutMesh.slice(hurt: false, point: hit.localPoint, normal: hit.localNormal).count == 2)
        doll.hurt = true
        #expect(sweep.contact(with: doll, from: 0, to: 1) == nil)
    }

    @Test func turnedDollKeepsItsPoseAndCutPlaneAtContact() throws {
        let sweep = try #require(StageSlashSweep(cast: diagonalSlash()))
        let doll = PaperDollState(
            id: 1, health: 35, maxHealth: 100, position: SIMD3(0, 0.13, -2),
            yaw: 1.1, pitch: -0.34, roll: 0.22, visualOffset: SIMD3(0, 0, 0.08), hurt: false
        )
        let contact = try #require(sweep.contact(with: doll, from: 0, to: 1))
        let hit = StageSlashHit(contact: contact, pose: StageDollPose(doll), hurt: false, lethal: true)
        #expect(simd_distance(hit.pose.worldPoint(hit.localPoint), contact.position) < 0.001)
        let pieces = PaperCutoutMesh.slice(hurt: hit.hurt, point: hit.localPoint, normal: hit.localNormal)
        #expect(pieces.count >= 2)
        let capPoints = pieces.flatMap { piece in
            piece.mesh.materials.enumerated().flatMap { index, material -> [SIMD3<Float>] in
                guard material == PaperCutoutMesh.cutPaper else { return [] }
                return Array(piece.mesh.positions[(index * 3)..<(index * 3 + 3)])
            }
        }
        #expect(!capPoints.isEmpty)
        #expect(capPoints.allSatisfy {
            abs(simd_dot(hit.pose.worldPoint($0) - contact.position, sweep.normal)) < 0.001
        })
    }

    @Test func slashHitsNearAndFarTargetsUnderTheSameProjectedBlade() throws {
        let pose = StagePlayerPose(feet: .zero, forward: SIMD3(0, 0, -1), head: SIMD3(0, 0.8, 0))
        let cast = StageCastRequest.looking(.heavenSlash, pose: pose)
        let sweep = try #require(StageSlashSweep(cast: cast))
        func position(progress: Float, depth: Float) -> SIMD3<Float> {
            sweep.point(progress: progress, depth: depth) - SIMD3(0, 0.8, 0)
        }
        var encounter = StageEncounter(openingInvasion: false)
        let near = encounter.spawnDoll(at: position(progress: 0.71, depth: 2))
        let far = encounter.spawnDoll(at: position(progress: 0.71, depth: 9))
        let offscreen = encounter.spawnDoll(at: position(progress: 1.30, depth: 7))
        _ = encounter.tick(dt: 0.05, player: pose, casts: [cast])
        let hits = advanceSlash(&encounter, player: pose)
        #expect(hits.count == 2)
        #expect(hits.contains { $0.contact.depth > 8 })
        for hit in hits {
            let ray = sweep.point(progress: hit.contact.progress, depth: StageSlashSweep.presentationDepth) - sweep.origin
            let expected = sweep.origin + ray * (hit.contact.depth / StageSlashSweep.presentationDepth)
            #expect(simd_distance(hit.contact.position, expected) < 0.001)
        }
        let struck = StageBalance.dollHealth - StageBalance.slashDamage
        #expect(encounter.dolls.first { $0.id == near }?.health == struck)
        #expect(encounter.dolls.first { $0.id == far }?.health == struck)
        #expect(encounter.dolls.first { $0.id == offscreen }?.health == StageBalance.dollHealth)
    }

    @Test func slashTraversesEightyPercentOfItsViewLine() throws {
        let origin = SIMD3<Float>(0, 0.8, 0)
        let half = StageSlashSweep.viewportHalfTangents
        for (gesture, viewSpan) in [
            (SIMD2<Float>(0.25, 0), 2 * half.x),
            (SIMD2<Float>(0, 0.25), 2 * half.y),
            (SIMD2<Float>(0.25, 0.25), 2 * min(half.x, half.y) * sqrt(2))
        ] {
            let center = SIMD2<Float>(0, -0.30)
            let cast = StageCastRequest(
                skill: .heavenSlash, origin: origin, aim: SIMD3(0, 0, -1),
                stroke: StageSlashStroke(start: center - gesture, end: center + gesture)
            )
            let sweep = try #require(StageSlashSweep(cast: cast))
            let travel = simd_distance(sweep.point(progress: 0, depth: 1), sweep.point(progress: 1, depth: 1))
            #expect(abs(travel / viewSpan - 0.8) < 0.001)
        }
    }

    private func diagonalSlash() -> StageCastRequest {
        let pose = StagePlayerPose.lookingForward
        return StageCastRequest(
            skill: .heavenSlash, origin: pose.head, aim: pose.forward,
            stroke: StageSlashStroke(start: SIMD2(-0.24, -0.44), end: SIMD2(0.24, -0.16))
        )
    }

    private func advanceSlash(
        _ encounter: inout StageEncounter, player: StagePlayerPose = .lookingForward
    ) -> [StageSlashHit] {
        (0..<7).flatMap { _ in
            cutHits(encounter.tick(dt: 0.05, player: player, casts: []))
        }
    }

    private func cutHits(_ events: [StageFXEvent]) -> [StageSlashHit] {
        events.compactMap { event in
            if case .cut(let hit) = event { return hit }
            return nil
        }
    }

    @Test func redOrbRepelsThenKnocksTheDollDown() {
        var encounter = StageEncounter(openingInvasion: false)
        encounter.spawnDoll(at: SIMD3(0, 0, -0.7))
        _ = encounter.tick(dt: 0.05, player: .lookingForward, casts: [.looking(.redOrb, pose: .lookingForward)])
        _ = encounter.tick(dt: 0.05, player: .lookingForward, casts: [])
        #expect(encounter.dolls[0].velocity.z < 0)
        #expect(encounter.dolls[0].hitFlash > 0)
        #expect(encounter.dolls[0].reaction == .knockdown)
        #expect(encounter.dolls[0].health == StageBalance.dollHealth - StageBalance.knockdownDamage)
        for _ in 0..<3 {
            _ = encounter.tick(dt: 0.04, player: .lookingForward, casts: [])
        }
        let leaning = encounter.dolls[0].pitch
        #expect(leaning < -0.55)
        #expect(leaning > -1.05)
        for _ in 0..<6 {
            _ = encounter.tick(dt: 0.04, player: .lookingForward, casts: [])
        }
        #expect(encounter.dolls[0].pitch < -1.15)
        #expect(encounter.dolls[0].reaction == .knockdown)
    }

    @Test func redOrbUsesTheEarliestContactForAllImpactEvents() {
        var encounter = StageEncounter(openingInvasion: false)
        encounter.spawnDoll(at: SIMD3(0, 0, -1.45))
        encounter.spawnDoll(at: SIMD3(0, 0, -1.3))
        _ = encounter.tick(dt: 0.05, player: .lookingForward, casts: [.looking(.redOrb, pose: .lookingForward)])
        let events = encounter.tick(dt: 0.05, player: .lookingForward, casts: [])
        let points = events.compactMap { event -> SIMD3<Float>? in
            guard case .impact(.knockdown, let point) = event else { return nil }
            return point
        }

        #expect(!points.isEmpty)
        #expect(points.allSatisfy { $0 == points[0] })
        #expect(points[0].z > -0.68)
    }

    @Test func purpleOrbLaunchesUpward() {
        var encounter = StageEncounter(openingInvasion: false)
        encounter.spawnDoll(at: SIMD3(0, 0, -0.7))
        _ = encounter.tick(dt: 0.05, player: .lookingForward, casts: [.looking(.purpleOrb, pose: .lookingForward)])
        _ = encounter.tick(dt: 0.05, player: .lookingForward, casts: [])
        #expect(encounter.dolls[0].reaction == .launch)
        #expect(encounter.dolls[0].velocity.y > 3)
        let grounded = encounter.dolls[0].position.y
        _ = encounter.tick(dt: 0.05, player: .lookingForward, casts: [])
        #expect(encounter.dolls[0].position.y > grounded)
    }

    @Test func blueOrbPullsTheDollTowardTheBall() {
        var encounter = StageEncounter(openingInvasion: false)
        encounter.spawnDoll(at: SIMD3(0, 0, -1.5))
        _ = encounter.tick(dt: 0.05, player: .lookingForward, casts: [.looking(.blueOrb, pose: .lookingForward)])
        _ = encounter.tick(dt: 0.05, player: .lookingForward, casts: [])
        #expect(encounter.dolls[0].reaction == .pull)
        #expect(encounter.dolls[0].position.z > -1.35)
        #expect(encounter.dolls[0].pitch > 0.3)
    }

    @Test func blueOrbAnchorsAtItsFirstInfluencePoint() {
        var encounter = StageEncounter(openingInvasion: false)
        encounter.spawnDoll(at: SIMD3(0, 0, -1.5))

        _ = encounter.tick(dt: 0.05, player: .lookingForward, casts: [.looking(.blueOrb, pose: .lookingForward)])
        _ = encounter.tick(dt: 0.05, player: .lookingForward, casts: [])
        let center = encounter.projectiles.first?.pullCenter
        #expect(center != nil)
        guard let center else { return }
        let target = encounter.dolls[0].pullTarget

        _ = encounter.tick(dt: 0.05, player: .lookingForward, casts: [])
        #expect(encounter.projectiles.first?.position == center)
        #expect(encounter.projectiles.first?.velocity == .zero)
        #expect(target == SIMD3(center.x, 0, center.z))
        #expect(encounter.dolls[0].pullTarget == target)
    }

    @Test func comparisonTargetWaitsAndFacesTheWearer() {
        var encounter = StageEncounter(openingInvasion: false)
        let player = SIMD3<Float>(2, 0, 3)
        encounter.spawnComparisonDoll(at: SIMD3(2, 0, 0.65), facing: player)
        let before = encounter.dolls[0]

        _ = encounter.tick(dt: 0.05, player: StagePlayerPose(feet: player, forward: SIMD3(0, 0, -1), head: player + SIMD3(0, 1.5, 0)), casts: [])

        #expect(encounter.dolls[0].position == before.position)
        #expect(encounter.dolls[0].yaw == before.yaw)
    }

    @Test func trainingContactNeverReducesHealth() {
        var encounter = StageEncounter(openingInvasion: false)
        encounter.spawnDoll(at: SIMD3(0, 0, -5))
        for _ in 0..<20 {
            _ = encounter.tick(dt: 0.05, player: .lookingForward, casts: [])
        }
        #expect(encounter.dolls[0].position.z > -4.9)

        encounter.clearDolls()
        encounter.spawnDoll(at: SIMD3(0, 0, -0.3))
        let before = encounter.playerHealth
        for _ in 0..<1000 {
            _ = encounter.tick(dt: 0.05, player: .lookingForward, casts: [])
        }
        #expect(encounter.playerHealth == before)
        #expect(!encounter.defeated)
    }

    @Test func spawnsStayWithin160DegreesOfCurrentHeading() {
        var encounter = StageEncounter(seed: 91)
        for step in 0..<500 {
            let angle = Float(step) * 0.13
            let forward = SIMD3<Float>(sin(angle), 0, -cos(angle))
            let pose = StagePlayerPose(feet: SIMD3(2, 0, 3), forward: forward, head: SIMD3(2, 1.5, 3))
            let previousIDs = Set(encounter.dolls.map(\.id))
            _ = encounter.tick(dt: 0.05, player: pose, casts: [])
            for doll in encounter.dolls where !previousIDs.contains(doll.id) {
                let direction = simd_normalize(doll.position - pose.feet)
                #expect(simd_dot(direction, forward) >= cos(StageBalance.spawnHalfAngle) - 0.001)
            }
            // Keep room for future spawns, including after the wearer turns around.
            if step % 8 == 0 { encounter.clearDolls() }
        }
    }

    @Test func skillMeaningMatchesCatalog() {
        #expect(StageSkill.blueOrb.damageKind == .pull)
        #expect(StageSkill.redOrb.damageKind == .knockdown)
        #expect(StageSkill.blueOrb.baseEffect == .animeEnergyAttract)
        #expect(StageSkill.redOrb.baseEffect == .animeEnergyRepulse)
        #expect(StageSkill.purpleOrb.baseEffect == .animeEnergyBerserkAirwaveShell)
        #expect(StageSkill.heavenSlash.baseEffect == .heavenSplitter)
    }

    @Test func lockChoosesTheNearestDollInsideTheGazeCone() {
        var encounter = StageEncounter(openingInvasion: false)
        encounter.spawnDoll(at: SIMD3(0.9, 0, -1.2))
        encounter.spawnDoll(at: SIMD3(0, 0, -3.0))
        _ = encounter.tick(dt: 0.05, player: .lookingForward, casts: [.looking(.redOrb, pose: .lookingForward)])
        for _ in 0..<6 {
            _ = encounter.tick(dt: 0.05, player: .lookingForward, casts: [])
        }
        #expect(encounter.dolls[0].reaction == .knockdown)
        #expect(encounter.dolls[1].reaction == .none)
    }

    @Test func lockIgnoresDollsOutsideTheGazeCone() {
        var encounter = StageEncounter(openingInvasion: false)
        encounter.spawnDoll(at: SIMD3(0, 0, 1.5))
        _ = encounter.tick(dt: 0.05, player: .lookingForward, casts: [.looking(.redOrb, pose: .lookingForward)])
        for _ in 0..<6 {
            _ = encounter.tick(dt: 0.05, player: .lookingForward, casts: [])
        }
        #expect(encounter.dolls[0].reaction == .none)
        #expect(encounter.dolls[0].health == StageBalance.dollHealth)
    }
}

struct StageGestureTests {
    @Test func horizontalIndexSwipeCastsHeavenSlash() {
        var recognizer = StageGestureRecognizer()
        _ = recognizer.consume(frame(time: 0, index: SIMD3(0.02, 1.2, -0.4)))
        let cast = recognizer.consume(frame(time: 0.12, index: SIMD3(0.4, 1.24, -0.42)))
        #expect(cast?.skill == .heavenSlash)
        #expect(cast?.aim.z ?? 0 < -0.5)
        let again = recognizer.consume(frame(time: 0.2, index: SIMD3(0.7, 1.24, -0.42)))
        #expect(again == nil)
    }

    @Test func slashKeepsVerticalAndDiagonalStrokeOrder() throws {
        for (start, end) in [
            (SIMD3<Float>(0, 1.05, -0.4), SIMD3<Float>(0, 1.38, -0.4)),
            (SIMD3<Float>(-0.22, 1.05, -0.4), SIMD3<Float>(0.12, 1.38, -0.4))
        ] {
            var recognizer = StageGestureRecognizer()
            _ = recognizer.consume(frame(time: 0, index: start))
            let cast = recognizer.consume(frame(time: 0.12, index: end))
            let request = try #require(cast)
            let sweep = try #require(StageSlashSweep(cast: request))
            #expect(sweep.end.y > sweep.start.y)
            #expect(sweep.end.x >= sweep.start.x)

            recognizer = StageGestureRecognizer()
            _ = recognizer.consume(frame(time: 0, index: end))
            let reversed = recognizer.consume(frame(time: 0.12, index: start))
            let reverseRequest = try #require(reversed)
            let backward = try #require(StageSlashSweep(cast: reverseRequest))
            #expect(simd_distance(sweep.start, backward.end) < 0.001)
            #expect(simd_distance(sweep.end, backward.start) < 0.001)
        }
    }

    @Test func translatingTheHeadAndFingerTogetherDoesNotCast() {
        var recognizer = StageGestureRecognizer()
        let start = frame(time: 0, index: SIMD3(0, 1.2, -0.4))
        _ = recognizer.consume(start)
        var moved = frame(time: 0.12, index: SIMD3(0.32, 1.44, -0.4))
        moved.head += SIMD3(0.32, 0.24, 0)
        let cast = recognizer.consume(moved)
        #expect(cast == nil)
    }

    @Test func pinchesCastBlueAndRed() {
        var recognizer = StageGestureRecognizer()
        _ = recognizer.consume(frame(time: 0, leftPinch: 0.07, rightPinch: 0.07))
        let blue = recognizer.consume(frame(time: 0.1, leftPinch: 0.01, rightPinch: 0.07))
        #expect(blue?.skill == .blueOrb)
        let held = recognizer.consume(frame(time: 0.2, leftPinch: 0.01, rightPinch: 0.07))
        #expect(held == nil)
        let red = recognizer.consume(frame(time: 0.7, leftPinch: 0.06, rightPinch: 0.012))
        #expect(red?.skill == .redOrb)
    }

    @Test func bothPalmsThrustCastsPurple() {
        var recognizer = StageGestureRecognizer()
        _ = recognizer.consume(frame(
            time: 0,
            leftWrist: SIMD3(-0.18, 1.2, -0.25),
            rightWrist: SIMD3(0.18, 1.2, -0.25),
            leftExtended: 4,
            rightExtended: 4
        ))
        let cast = recognizer.consume(frame(
            time: 0.08,
            leftWrist: SIMD3(-0.18, 1.2, -0.46),
            rightWrist: SIMD3(0.18, 1.2, -0.46),
            leftExtended: 4,
            rightExtended: 4
        ))
        #expect(cast?.skill == .purpleOrb)
    }

    @Test func loadoutSharesACooldownBetweenGestureAndSeal() {
        var loadout = StageLoadout()
        #expect(loadout.isReady(.heavenSlash))
        loadout.commit(.heavenSlash)
        #expect(!loadout.isReady(.heavenSlash))
        #expect(loadout.fraction(.heavenSlash) > 0.9)
        loadout.tick(StageBalance.cooldown(.heavenSlash))
        #expect(loadout.isReady(.heavenSlash))
        #expect(loadout.isReady(.blueOrb))
    }

    private func frame(
        time: TimeInterval,
        index: SIMD3<Float>? = nil,
        leftPinch: Float? = nil,
        rightPinch: Float? = nil,
        leftWrist: SIMD3<Float>? = nil,
        rightWrist: SIMD3<Float>? = nil,
        leftExtended: Int = 0,
        rightExtended: Int = 0
    ) -> StageHandFrame {
        StageHandFrame(
            time: time,
            head: SIMD3(0, 1.5, 0),
            feet: .zero,
            forward: SIMD3(0, 0, -1),
            rightIndex: index,
            leftPinch: leftPinch,
            rightPinch: rightPinch,
            leftWrist: leftWrist,
            rightWrist: rightWrist,
            leftExtended: leftExtended,
            rightExtended: rightExtended
        )
    }
}
