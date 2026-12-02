//
//  EffectCatalog.swift
//  xushici
//

import Foundation

enum EffectID: String, CaseIterable, Identifiable, Hashable {
    case orbitSoftRepulsion
    case worldTransitionFloor
    case worldTransitionProgressive
    /// Full world preloaded in WorldComponent; portal aperture opens from feet (true mask reveal).
    case worldTransitionMaskReveal
    /// Feet energy erosion → veil → request mixed→full → preloaded virtual world.
    case worldTransitionGroundErosion
    case animeEnergyAttract
    case animeEnergyRepulse
    /// Triple core + cel airwave bursts (expanding soft-arc dissolve).
    case animeEnergyBerserkAirwaveShell
    /// P3 helix inhale: light shell + white core + path-following trail ribbons.
    case animeEnergyHelixGather
    /// Cel shell + static spiral strips with GPU UV-scroll cel airflow (no trail particles).
    case animeEnergyCelStripInhale
    /// Cel shell + static spiral U-trough strips (opening toward center) + UV airflow.
    case animeEnergyCelTroughStripInhale
    /// Cel shell + noise-overlay white core (distort / flow / hotter white bands).
    case animeEnergyCelNoiseCore
    /// Amber surge charge: collapsing ring arcs + accelerating orbit beads + peak flash.
    case animeEnergySurgeCharge
    /// 一斩：双手食指划切 · 刃光+拖尾+裂隙（复用 HandTrackingModel）。
    case spaceCutSlash
    /// 斩月：双手食指划切 · 几何月牙刃+残影叠层+刃尖火花（无裂隙）。
    case crescentBladeFlash
    /// 弧斩：自动循环几何月牙刀光（无手势 · 白芯+冰青bloom+残影）。
    case arcSlashFlash
    /// 左右食指连续丝光拖尾（软晕+芯线+指尖微光）。
    case fingerSilkTrail
    /// 力量冲击波：头瞄全屏黑白闪 + 外扩环 + 软晕/点光泛光。
    case forceShockwaveBloom
    /// 一剑开天门：远景白线瞬斩 → 裂隙撕开 → 天门升起（外部 triggerSlash）。
    case skyGateSlash
    /// 斩击：横向白刃闪切 → 深紫黑裂缝 → 冲击波/火花/碎片 → 残留（外部 triggerSlash）。
    case heavenSplitter
    /// 一剑开天（完整空间计算版）：白刃瞬斩 → 立体深紫黑空间裂缝 → 三层光晕/冲击波/火花/碎片/残韵。
    case heavenSplitterFull
    /// 一剑开天（Claude 制作）：黑红配色 · 赤刃瞬斩 → 可形变 3D 凹槽裂缝 → 椭圆冲击波/原生粒子火花/碎片 → 赤雾残韵。
    case heavenSplitterClaude
    /// 实心球按切面截成两块：水平 / 左右 / 前后 / 斜向 / 偏心，断面分开再合拢。
    case sphereBisect
    /// 厚剪影纸人（完好 / 缺左臂）和三只箭簇，站在身前供看模型。
    case enemyMeshStudy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .orbitSoftRepulsion:
            "绕心慢转 · 软斥力"
        case .worldTransitionFloor:
            "转换世界 · 脚底径向 A"
        case .worldTransitionProgressive:
            "转换世界 · 系统径向 B"
        case .worldTransitionMaskReveal:
            "转换世界 · 遮罩揭开 C"
        case .worldTransitionGroundErosion:
            "转换世界 · 空间侵蚀 D"
        case .animeEnergyAttract:
            "蓝引力核 · 牵引"
        case .animeEnergyRepulse:
            "红斥力核 · 斥退"
        case .animeEnergyBerserkAirwaveShell:
            "紫球 · 三层赛璐璐气浪"
        case .animeEnergyHelixGather:
            "二次元 · 螺旋拧入拖尾"
        case .animeEnergyCelStripInhale:
            "二次元 · 赛璐璐条带气浪"
        case .animeEnergyCelTroughStripInhale:
            "二次元 · 赛璐璐凹槽气浪"
        case .animeEnergyCelNoiseCore:
            "二次元 · 赛璐璐噪波球心"
        case .animeEnergySurgeCharge:
            "二次元 · 琥珀涌压蓄力"
        case .spaceCutSlash:
            "一斩 · 刃光裂隙"
        case .crescentBladeFlash:
            "斩月 · 弧刃刀光"
        case .arcSlashFlash:
            "弧斩 · 刀光"
        case .fingerSilkTrail:
            "指尖 · 丝光拖尾"
        case .forceShockwaveBloom:
            "冲击波 · 力量闪泛"
        case .skyGateSlash:
            "远景 · 一剑开天门"
        case .heavenSplitter:
            "斩击"
        case .heavenSplitterFull:
            "一剑开天 · 破界裂空"
        case .heavenSplitterClaude:
            "一剑开天 · Claude 制作"
        case .sphereBisect:
            "截断 · 球体对切"
        case .enemyMeshStudy:
            "敌人 · 厚剪影与箭簇"
        }
    }

    var subtitle: String {
        switch self {
        case .orbitSoftRepulsion:
            "Metal 点云 6k · 整手强斥力（可切回 CPU）"
        case .worldTransitionFloor:
            "脚底软边球形扩散（mixed，\(Int(WorldTransitionEffect.expandDurationSeconds))s，无 style 切换）"
        case .worldTransitionProgressive:
            "系统 progressive 径向门户步进 → 完全替换天空盒"
        case .worldTransitionMaskReveal:
            "世界先满载于 portal world · 脚底孔径扩大揭开（真遮罩，非球体放大）"
        case .worldTransitionGroundErosion:
            "脚底蓝白圆环 → 地面/墙面侵蚀 → 遮蔽后 mixed→full → 星空世界（\(Int(GroundErosionConfig.default.duration))s · 三档速度）"
        case .animeEnergyAttract:
            "赛璐璐壳 + Metal 自循环吸力点云 · 青蓝"
        case .animeEnergyRepulse:
            "赛璐璐壳 + 白核 · 赤红斥退（扩散点云已停用）"
        case .animeEnergyBerserkAirwaveShell:
            "高亮自旋白核 / 深紫外壳 · 赛璐璐气浪外扩残弧（1.5s）"
        case .animeEnergyHelixGather:
            "轻量壳+白核 · 轨迹弧线拖尾 · 可调粒子/尾长/倾角/面宽/圈数/循环"
        case .animeEnergyCelStripInhale:
            "通用赛璐璐球 + 静态螺旋条带 · GPU UV 流动气浪（参数在代码）"
        case .animeEnergyCelTroughStripInhale:
            "通用赛璐璐球 + 凹口朝球心的 U 槽螺旋 · GPU UV 气浪（参数在代码）"
        case .animeEnergyCelNoiseCore:
            "通用赛璐璐球 + 噪波叠图球心 · UV 扭曲流动 + 白色高亮（参数在代码）"
        case .animeEnergySurgeCharge:
            "琥珀壳+白核 · 环压塌缩+加速绕轨珠 · 蓄满峰值闪（2s 循环）"
        case .spaceCutSlash:
            "食指划切 · HTML对齐：划中刃光预览 · 静止收刀一斩 · 裂隙暗底+三层光晕 · 共用一手追踪"
        case .crescentBladeFlash:
            "食指划切 · 端点拟合月牙 · 白针芯疾扫+冰青bloom+银灰残影 · 无裂隙 · 共用一手追踪"
        case .arcSlashFlash:
            "无手势 · 预设月牙弧疾扫 · 白针芯+冰青bloom+银灰残影 · 自动循环（~1.8s）"
        case .fingerSilkTrail:
            "左右食指跟随 · 软晕+冰芯丝带 · 丢失渐隐 · 共用一手追踪"
        case .forceShockwaveBloom:
            "头瞄黑白全屏闪 · 外扩力环 · 软晕+点光泛光 · 自动循环（2.6s）"
        case .skyGateSlash:
            "远景长弧斩(~20m/168°) · 裂隙撕开 · 天门从前往后(~25m) · triggerSlash / mock"
        case .heavenSplitter:
            "单向推进斩击 · 灰白光锋+尾迹+灰白泛光裂缝 · 终点冲击波关闭"
        case .heavenSplitterFull:
            "极细白刃瞬斩 · 深紫黑立体裂缝 · 三层光晕 · 冲击波/火花/3D碎片/残韵（2.5s · 支持手动挥剑）"
        case .heavenSplitterClaude:
            "由 Claude 制作 · 黑红配色 · 赤刃左右交替瞬斩 · 逐帧形变 3D 凹槽裂缝（每刀新锯齿）· 椭圆冲击波 · 原生粒子火花 · 碎片 · 赤雾（2.5s · 手动/自动）"
        case .sphereBisect:
            "实心釉面球 · 白缝标出切面后分成两块 · 石膏色断面 · 水平/左右/前后/斜向/偏心自动轮换"
        case .enemyMeshStudy:
            "厚剪影 1.2 米挤出 4 厘米 · 完好与缺左臂并排 · 箭簇正面与侧面"
        }
    }

    var isWorldTransition: Bool {
        switch self {
        case .worldTransitionFloor, .worldTransitionProgressive, .worldTransitionMaskReveal,
             .worldTransitionGroundErosion:
            true
        default:
            false
        }
    }

    var isAnimeEnergySphere: Bool {
        EnergySpherePersona.from(effect: self) != nil
    }
}
