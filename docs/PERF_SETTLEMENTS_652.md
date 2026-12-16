# 644 建筑连续缩放的重排与耗时

三张标准地图从 8 倍连续放大至 13 倍，每条轨迹共 240 步。完整重排由每局 240 次减到 10 至 11 次。**该阶段的 CPU 中位耗时降低约 68% 至 74%**。整条轨迹节省约 0.16 至 0.25 毫秒，折合每步约 0.68 至 1.04 微秒。单靠这里无法解释原先的大幅掉帧，也没有整机提速十倍或降温的实测结果。

## 改动与边界

- `MapRenderer+Settlements.swift` 保留原来的镜头、真实筛选、细节切换、城镇上限、点击列表、文字和 Metal 提交。原来尺寸变化也会重选每栋建筑、重新分组、按正反方向排序。现在每个渲染器在第一次连续增长时记录已排好的行，随后精确更新原有建筑和院落的尺寸。
- `SettlementBatchGrowth.swift` 逐项核对除尺寸外的可见实例字段。码头尺寸采用当前比例，栈道起终点、转角、方向和长度按原公式逐帧重算。栈道段增减、城镇进出、中心重合、岸线或精细等级改变均回到完整重排路径。不会量化尺寸，也没有松手后才补细节的一帧。
- 地标显示变化会清空已布置城市。朝代变化、市场入口生效或退出仍走原完整路径。索引随地图布局、换世界、释放资源、前后台、内存告警、热状态和低电量状态重置。各镜头独立持有索引。未变更帧率、军标和地形。
- `SettlementBatchGrowthProbe.mjs` 从 Git 的 `a17bf938` 提取旧版真实分组逻辑，从工作区提取新版。两者对同一组由 `MapCamera` 和 `SettlementLayout.visible` 生成的实例运行，逐帧检查活动批次顺序、完整城市列表、建筑和院落每行的全部 48 个字节。两者使用相同的城市造型目录。测试只编译 CPU 代码，剥离了 UIKit 与 Metal 依赖。

## 2026-12-16 实测

Windows x86_64，i7-12700H，Swift 6.1.2，探针按 `-O -whole-module-optimization` 编译。Core 取本地 643 构建，工作区图资包含 `5037d011`。各局使用真实开局、19,928 格标准地图，种子为 `real-剧本ID`。取 10.5 倍时可见城市最多的城市为中心，同数取最早索引。画幅 390 × 844，朝北桌面视角，围绕画幅中心等比移动 240 步。每条轨迹交替执行新旧两种实现，预热后各测 61 次。

表中毫秒为**整条轨迹**的建筑分组 CPU 用时。排除开局、镜头和可见性查询、点击、线路生成、文字、军团、编码与 GPU 时间。6 至 22 倍包含远近景过渡，未加载市场入口线路。P95 为 61 条轨迹中由快到慢第 58 条。

| 地图 | 倍率 | 重排次数 旧→新 | 精确更新次数 | 中位毫秒 旧→新 | P95 毫秒 旧→新 |
|---|---|---:|---:|---:|---:|
| 日本战国 1560 | 8→13 | 240→11 | 229 | 0.2699→0.0812 | 0.6987→0.0964 |
| 日本战国 1560 | 13→8 | 239→11 | 228 | 0.3104→0.0936 | 0.3458→0.1064 |
| 日本战国 1560 | 6→22 | 101→22 | 79 | 0.1305→0.0677 | 0.1784→0.0840 |
| 欧洲 1939 | 8→13 | 240→11 | 229 | 0.3388→0.0896 | 0.3812→0.1033 |
| 欧洲 1939 | 13→8 | 239→11 | 228 | 0.3014→0.0809 | 0.3679→0.0960 |
| 欧洲 1939 | 6→22 | 101→22 | 79 | 0.1474→0.0755 | 0.1754→0.0892 |
| 世界 2025 | 8→13 | 240→10 | 230 | 0.2381→0.0756 | 0.2505→0.0934 |
| 世界 2025 | 13→8 | 239→10 | 229 | 0.2378→0.0748 | 0.2640→0.0862 |
| 世界 2025 | 6→22 | 100→20 | 80 | 0.1135→0.0598 | 0.1342→0.0712 |
| 合成 64 城，纯陆地 | 连续增长 | 240→1 | 239 | 1.2314→0.1889 | 1.6870→0.2287 |
| 合成 64 城，含滨水 | 连续增长 | 240→3 | 237 | 4.1203→1.0608 | 4.7477→1.3833 |

三个实际开局的城市总数依次为 216、470、554，中心城市索引为 20、316、161，最多同时可见 18、16、17 城。缩小到 8 倍时最后一步不再显示建筑。6 至 22 倍各有 187 步可见建筑，尺寸停止增长后部分帧直接沿用原批次。

所有对照通过，含三张地图额外强制添加成组地标的合成用例、140 次顺序变动和重合中心等检查、保持末帧、切换时代及清空重建检查。入口开关对照没有接入实景道路，仍需在 iPhone 检查实际城门和路线。实机还要检验前后台切换、热状态通知、手指跟随、松手点选、整帧 P95 与连续游玩功耗。

## 复测

本机仓库根目录可运行 `& ./.autopilot/batch652/settlement-growth/run.ps1`。本机脚本使用已编译的 643 Core，原始输出在同目录 `results.txt`。换机器需有基线提交、Node、Swift、XCTest 与本地资源。下面是使用 SwiftPM 单独构建的 Bash 命令，适用于可直接链接 XCTest 的工具链，尚未在此 Windows 主机验证 Bash 路径。

```bash
set -eu
tmp="$(mktemp -d)"
node ios-native/Tests/SettlementBatchGrowthProbe.mjs "$tmp" a17bf938
swift build --package-path ios-native/Core -c release --target LieguojiCore -Xswiftc -enable-testing
bin="$(swift build --package-path ios-native/Core -c release --show-bin-path)"
swiftc -parse-as-library -O -whole-module-optimization -module-name LieguojiCoreTests \
  -I "$bin/Modules" "$bin"/LieguojiCore.build/*.o \
  "$PWD"/ios-native/Core/Tests/LieguojiCoreTests/NativeCreationTests.swift \
  ios-native/Render/{PassageManifest,HarbourGangway,SettlementGrade,SettlementLayout,SettlementMarch,SettlementRoads,RiverBankIndex,RiverCrossings,SettlementBatchGrowth}.swift \
  "$tmp/BatchFixture.swift" ios-native/Tests/SettlementBatchGrowthProbe.swift -o "$tmp/check"
LGJ_CONTENT_PACKS_DIR="$PWD/ios-native/Resources/ContentPacks" "$tmp/check"
```
