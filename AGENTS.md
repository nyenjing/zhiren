## visionOS · RealityKit

- 最低部署版本为 visionOS 26.5。SwiftUI 视图负责界面和交互，关卡流程与战斗逻辑沿用 `xushici/Stage/`，手势匹配和关节采集分别位于 `xushici/Gesture/` 与 `xushici/HandTracking/`。
- 特效与敌人实现分别位于 `xushici/Effects/`、`xushici/Enemies/`。沿用功能前缀和现有职责划分。Reality Composer Pro 资源在 `Packages/RealityKitContent/`，测试在 `xushiciTests/`。
- 搜索时使用 `rg --ignore-file .codexignore` 跳过生成目录和资产目录。资源任务用明确路径定向检查，优先查看元数据或使用 Reality Composer Pro。

## 关卡特效

- 特效仓库是所有实际关卡特效的唯一来源。仓库预览与关卡共用同一套特效实现、视觉配置和播放时间线。关卡传入触发、位置、朝向等场景参数，有命中判定时跟随特效的实际推进。
- 收到特效修改需求时，定位 `xushici/Effects/EffectCatalog.swift` 中的对应条目，直接修改特效仓库中的共用实现或配置。验收时对照仓库预览与关卡中的表现。

## Agent skills

### Issue tracker

Issues live as local markdown under `.scratch/<feature>/`. See `docs/agents/issue-tracker.md`.

### Triage labels

Default triage vocabulary: needs-triage, needs-info, ready-for-agent, ready-for-human, wontfix. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: root `GLOSSARY.md` + `docs/adr/`. See `docs/agents/domain.md`.
