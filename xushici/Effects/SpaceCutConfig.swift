//
//  SpaceCutConfig.swift
//  xushici
//
//  一斩 · 严格对齐 HTML 预览参数（米 / 秒）。
//

import Foundation
import simd

struct SpaceCutConfig: Sendable {
    /// 刃光时长（HTML「刃长」= 90ms）。
    var bladeDuration: Float = 0.090
    /// 刃光全宽 4.5 cm。
    var bladeWidth: Float = 0.045
    /// 刃光 ribbon 每段细分数（更高 = 更平滑，转折更软）。
    var bladeSegmentSubdivisions: Int = 4

    /// 裂隙残留 900ms。
    var riftDuration: Float = 0.900
    /// 裂隙叠入重叠（0）。
    var riftOverlap: Float = 0
    /// 裂隙全宽 6 cm。
    var riftWidth: Float = 0.060
    /// 暗底浓度。
    var riftDark: Float = 0.70
    /// 噪波覆盖（不完全铺满）。
    var noiseCoverage: Float = 0.65
    /// 噪波尺度。
    var noiseScale: Float = 1.2
    /// 对齐预览 revealSharp。
    var revealSharp: Float = 0.85
    /// 裂隙光晕斑点硬上限（防爆 mesh）。
    var maxGlowSpecks: Int = 48
    /// 每个光晕层软圆盘分段（径向读感）。
    var glowDiscSegments: Int = 8
    /// 裂隙暗底每段细分。
    var riftDarkSubdivisions: Int = 2

    /// 最短划距；更短只闪刃光。
    var minStrokeMeters: Float = 0.08
    var minSegMeters: Float = 0.010
    var maxPoints: Int = 24
    var spawnCap: Int = 4

    /// 灵敏起步（HTML 几乎无速度门）。
    var startSpeedMetersPerSecond: Float = 0.10
    /// 低于此视为静止（2.A 收刀）。
    var endSpeedMetersPerSecond: Float = 0.12
    /// 静止持续此时长 → 结算一斩。
    var idleEndSeconds: Float = 0.14

    /// 划中预览刃光透明度（HTML drawBlade fade 0.55）。
    var draftPreviewFade: Float = 0.55

    static let `default` = SpaceCutConfig()

    var bladeHalfWidth: Float { bladeWidth * 0.5 }
    var riftHalfWidth: Float { riftWidth * 0.5 }
}
