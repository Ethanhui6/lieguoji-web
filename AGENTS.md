# 列国纪执行规则

列国纪是用户自有作品 Fantasy Map Simulator（安装目录 `D:\steam\steamapps\common\FantasyMapSimulator`）的 iOS 原生复刻。以原作为参照，但画面与玩法可以按用户要求优化，不必逐像素照搬。用户消息优先于本文件。报告用中文。

## 原作素材
- 用户已授权只读分析该安装目录，并在本项目中适配其中的代码、数据和资源（见 docs/FMS_PACKAGE_REUSE_2026-10-03.md）。
- 安装目录只读；不读取认证、SDK 配置（如 gameConfigDyV2.json、envs.log）或个人存档。
- 反汇编、dump 和分析中间产物只放在 `.autopilot/fms-audit`（已忽略），不提交。

## 版本流程

- 每轮先在 [开发主计划](docs/IOS_39_8_3_PLAN.md) 顶部列出连续 10 版，按「版本、玩家能看到的功能、分工、进度」汇报。优先完成用户点名的功能，沿用未完成的批次。由一个 Codex 会话负责主树和发布，反重力 CLI 在已有界面分支做明确的功能。双方分到具体文件，交付后由主会话合入。
- 每个版本都要有实际功能或修复，完成一版就更新表格并本地提交。开发中只复测受影响的场景，详细记录放表后。检查、写文档和改版本号不单占一个版本。
- 默认做完十版再一起推送一次。区分本地提交、已推送、可下载安装，汇报当前完成几版、下一项和实际阻塞。用户另有安排时按用户要求执行。

1. **十进制逐级版本号铁律**：以 `38.0.0` 为基准，后续只能从小数点最后一位逐级递增（`38.0.1` → `38.0.2` → … → `38.0.9`），逢 9 进一格（`38.0.9` → `38.1.0` → … → `38.9.9` → `39.0.0`），严禁跳号刷大版本。每个版本提升 `ios-native/project.yml` 的 `MARKETING_VERSION` 与 `CURRENT_PROJECT_VERSION`，并在 `ios-native/App/ReleaseNotesSheet.swift` 与 `CHANGELOG.md` 顶部写面向正常玩家易懂的中文更新说明（按「流畅与不卡顿 / 新玩法与大改动 / 操作更顺手 / 问题修复」说人话，严禁堆砌内部类名、函数名、缓存词或编译器术语）。
2. 推送 `main`。pre-push 检查仓库地址、工作区干净、新增内容的密钥扫描、引擎源码 lint 与类型。不得跳过 hook。
3. 推送后 GitHub Actions（ios-native-unsigned.yml）跑 Swift 测试、打包未签名 IPA 和模拟器截图；看截图确认后把运行链接告诉用户。
4. 不改写已推送的历史，不删除用户数据。

## 代码约定
- UI/UX 与美术：凡新增或修改任何页面、弹窗、控件、图标或地图图层，动工前必须先读取 `docs/UI_DESIGN_SPEC.md` 并严格遵守其中的 7 张权威速查总表与 10 条铁律，严禁换模型自创风格。新架构里程碑见 `docs/NEXT_GEN_SMOOTH_ARCHITECTURE_V24_PLUS.md`。
- Swift：SwiftUI + Metal；推演引擎 `ios-native/Core/LieguojiCore`，对照测试数据在 `Core/Tests/LieguojiCoreTests/Golden`（由 `src/native-export` 生成）。
- TypeScript：`src` 只保留推演引擎（culture47），`npm run engine` 打包成 `ios-native/Resources/Engine/engine.js`。
- 模拟必须确定性可重放；改动规则后新建世界即用新规则。
- 不提交秘密；不改动其他项目。
