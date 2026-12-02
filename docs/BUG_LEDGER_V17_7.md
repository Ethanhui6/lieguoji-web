# 《列国纪》v17.7.0 (Build 221) 舆图美学复兴 × 4 级 LOD × 矢量城标核验台账（#177 ～ #209）

## 一、实证清单

| 模块 | 落点文件与行号 | 实证结果 |
|---|---|---|
| 宋韵暖海默认 + 3 套古图新海色 | `MapPalette.swift:26-44`, `MapView.swift:342-360`, `MenuSheets.swift:366-391` | 默认 `ocean = "warm"`（平滑迁移旧 v3 `"original"`），支持 5 档海色 + 3 档图例密度 |
| 陆海与国界美学着色器 | `MapRenderer.swift:2537-2565,2753-2765`, `MapLayers.swift:731-740` | 政区过饱和暖纸钳位 + NW 斜照浮雕强化 + L3/L4 6% 经纬细网 + 5 道等深线 + 浅水玉带 + 无人区双层羽化 |
| 屏幕自适应高清 SDF 矢量城标 | `MetalLabelRenderer.swift:76-170,1046-1195`, `MapRenderer.swift:2261-2268` | 单 Draw Call 解析矢量城标（古代城阙/方城/墨环 vs 近现代金星/双环），半径钳位 `3pt–9.2pt`，淘汰固定世界大圆盘 |
| 4 级缩放 LOD × O(1) 八方位零重叠城名 | `MapLODLayout.swift`, `MetalLabelRenderer.swift:1046-1195` | 滞回防抖 L1/L2/L3/L4 + 8 方位 4pt 城标间距避让 + L3/L4 国名柔化退居 18%–28% 底纹 |
| 自动化测试套件 | `ios-native/Core/Tests/LieguojiCoreTests/V177OverhaulTests.swift` | 覆验 5 海色、4 级 LOD 滞回、微章半径上限、120 城 8 方位零重叠与三档图例；待 CI `swift test` 实测 |

## 二、未实测项标注
- 120Hz 实机帧率、Metal GPU 渲染耗时（ms）与 iPad/iPhone 实机视觉主观对比：`not measured`（Shader 静态校验、核心单测、IPA 与模拟器截图由 GitHub Actions `ios-native-unsigned.yml` 验收）。
