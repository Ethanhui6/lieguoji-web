# 《列国纪》v17.8.0 (Build 222) 友军行军汇合 × 弱网抗超调零回拉核验台账（#210 ～ #234）

## 一、实证清单

| 模块 | 落点文件与行号 | 实证结果 |
|---|---|---|
| 友军物理接触合兵与行军汇合状态机 | `MotionSmoothingV178.swift:12-196`, `Armies.swift:413-431`, `ArmyCommands.swift:123-155`, `Daily.swift:649-652` | 间距超 `mergeContactRadius` 时不再瞬移吸合，改写 `mergingInto` 真实路网行军靠拢，物理接触后 100% 守恒兵力并编 |
| 弱网抗超调与零回拉路径控制器 | `MotionSmoothingV178.swift:198-276`, `MapRenderer.swift:1229-1255,1588-1610` | 外推硬上限从 `6.0s` 降至 `≤0.35s` 指数减速悬停；`phaseErr < 0` 取消拉回改为 `0.12×–0.85×` 平滑降速等待 |
| 单调帧序守卫与自适应网络抖动缓冲 | `MotionSmoothingV178.swift:278-329`, `NativeHost.swift:155-172,407-416`, `MapRenderer.swift:1354-1378` | 严丢乱序/倒退旧包；抖动缓冲平滑动态微调 `renderDelay` 在 `[0.06s, 0.24s]` |
| 四大一键战争规则预设 | `MotionSmoothingV178.swift:331-390`, `WarRuleSettings.swift:28-60` | 宣纸三色规范，`system_font_hits=0` |
| 自动化弱网与合兵单测 | `ios-native/Core/Tests/LieguojiCoreTests/V178OverhaulTests.swift` | 覆验 3s 断网位移上限、负相位零回拉、乱序拦截、高抖动缓冲与合兵兵力守恒；待 CI `swift test` 实测 |

## 二、未实测项标注
- 真实 4G/弱网丢包实机肉眼帧率与远程云服务器端到端往返延时：`not measured`（核心单测、IPA 与模拟器截图由 GitHub Actions `ios-native-unsigned.yml` 验收）。
