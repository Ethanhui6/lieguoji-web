# 列国纪（iOS 原生版）

> **项目状态**：已完成全部开发与架构收官，当前定版归档于 **v38.0.0（Build 252）**；线上服务器与 `hotpack-v7` 资源包持续正常服务。

《列国纪》是 Fantasy Map Simulator 的 iOS 原生复刻与深度演进版：基于 **SwiftUI + Metal + 原生 Swift 推演引擎（`LieguojiCore`）**，支持真实 1:10m 地理高程底图、16+ 历史剧本（含标准 / 精细 / 钢铁雄心级三档州郡粒度）、战区海陆联动 AI、HoI4 级军团微操编组与确定性离线推演。

## 最新发行与资源

- **最新版客户端**：前往 [Releases · v38.0.0](https://github.com/Ethanhui6/lieguoji-web/releases/tag/v38.0.0) 下载未签名 `.ipa`（`lieguoji-38.0.0-build252-unsigned.ipa`），使用自签工具换签安装（Bundle ID：`com.lieguoji.native`）。
- **在线高清热更包**：[`hotpack-v7`](https://github.com/Ethanhui6/lieguoji-web/releases/tag/hotpack-v7)（2.1 GB+ 模块化高清地图网格、地形瓦片、时代兵模、史实画卷、名将肖像与交响音轨，由现网服务器与应用自动按需拉取）。
- **核心架构演进（Stage A–E 全部落地）**：
  - **Stage A（v33.0.0）**：零 JSON 原生状态通道、读写分离无锁面板缓存（`EngineReadCache`）、离 Actor 异步 LZ4 存盘（`LGC2`）。
  - **Stage B（v35.0.0–v36.3.0）**：持久化零分配 `WorldSoA`、全整型热循环、`O(1)` `travelRecordEpoch` 与 Xcode 26 ARM64 LTO 安全迭代。
  - **Stage C（v33.0.0 & v37.0.0）**：ProMotion 120Hz 自适应温控节拍、脏州局部染色（`<0.1 ms`）、动静分离 GPU SDF 解析抗锯齿国界/海岸线、五大建筑地标单 DrawCall Instanced SDF。
  - **Stage D（v34.0.0 & v38.0.0）**：三档可选州郡粒度（`ProvinceGranularity`）、离线多分辨率 GIS 编译器（`asset-pipeline/gis-compiler.mjs` · `LGG2` 格式含尾部 SHA-256 校验与 11 条战略狭海峡通道）及跨平台纯 Swift `GISPackLoader`。
  - **Stage E（v34.0.0）**：快捷编组（一/二/三）、多段途经链行军与一键前线展开。

## 仓库目录

| 路径 | 说明 |
|---|---|
| `ios-native/App` | SwiftUI 宋画宣纸界面、剧本浏览、状态管理、热更与自动巡览 |
| `ios-native/Render` | Metal 单 Pass 地图渲染管线、GPU SDF 国界/河流/地标、战争墨场与四季大气 |
| `ios-native/Core` | 原生 Swift 推演引擎 `LieguojiCore`、远程计算端 `LieguojiServer`、基准工具 `LieguojiBench` 与 411 项单元/Golden 测试 |
| `ios-native/Resources` | 内置地图网格、1:10m 历史底图、正楷字体（`TW-Kai`）、画卷、音乐与引擎资源 |
| `ios-native/Cloud` | 在线动态配置（`config.json`） |
| `ios-native/project.yml` | XcodeGen 工程描述（版本号 `38.0.0` / Build `252`） |
| `src` | 推演引擎 TypeScript 参考源码（culture47）与 Golden 导出测试 |
| `server-deploy` | 线上后端平台服务（`platform/server.py`、`hotpack-v7-manifest.json`、热更内容与 Docker 部署脚本） |
| `asset-pipeline` | 独立零依赖资产质检、清单、COS/R2 同步与离线 `LGG2` GIS 编译器 |
| `functions` / `relay` | Cloudflare Pages 边缘 CDN 代理与远程计算中转 |
| `docs` | 权威架构蓝图、宋画 UI 规范、地图导入指南与版权/复用授权说明 |

## 本地检验

```bash
npm ci
npm run check
```

- `npm run check`：运行 ESLint、TypeScript 类型检查、资产与 GIS 编译器测试、巡览校验测试与 Vitest 全套单测。
- Swift 引擎测试、未签名 IPA 归档与模拟器巡览见 `.github/workflows/ios-native-unsigned.yml`。
