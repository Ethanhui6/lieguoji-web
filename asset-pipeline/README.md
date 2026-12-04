# 《列国纪》模块化 2.35 GB+ 内容资料片管线（`asset-pipeline`）

本目录负责全部热更资产模块的**本地质检（Magic Bytes / 分片上限 / 事件 DAG / 剧本 Schema）**、**SHA-256 增量清单生成**，以及**腾讯云 COS / Cloudflare R2 对象存储 CDN 一键同步**，彻底绕开 GitHub 慢速限流。

## 一、8 大零水分模块化资料包结构

| 模块 ID | 目录 | 内容说明 |
| --- | --- | --- |
| `content` | `Content/` | 热更平衡规则、纯净地名纠偏表、扩展历史剧本（`historical-scenarios-v22.json`）与深度 DAG 事件包（`events-pack-v22.json`） |
| `hd-meshes` | `HDMeshes/` | 60K / 120K 高精 Voronoi 拓扑与多战区锁定 GIS 国界 |
| `relief-tiles` | `ReliefTiles/` | 7 大历史战区 z=0..5 超清 25.6K Metal 流式山川地貌瓦片（每片 < 94 MB） |
| `encyclopedia` | `Encyclopedia/` | 100% 纯正中文全球城市坐标志与 6,000+ 历代名将传记全典 |
| `era-units` | `EraUnits/` | 6 时代 × 14 兵种/舰种 = 84 套 Retina 高清雕漆兵模 |
| `event-scrolls` | `EventScrolls/` | 52+ 幅真实历史大事件古舆战史画卷 |
| `general-portraits` | `GeneralPortraits/` | 48+ 位史实名将与君主高清肖像徽章 |
| `audio-hd` | `AudioHD/` | 工作室物理建模重制时代交响乐章与全套有机拟音 |

## 二、常用命令（零第三方依赖，Node.js 20+ 直跑）

### 1. 全量资产完整性与 DAG 静态质检
```bash
node asset-pipeline/pipeline.mjs audit
```

### 2. 生成 HotPack v15 清单（写入专属对象存储 CDN 优先直链）
```bash
node asset-pipeline/pipeline.mjs build-manifest \
  --pack-version 15 \
  --cdn-base https://assets.your-domain.com/hotpack-v15 \
  --out server-deploy/platform/hotpack-v15-manifest.json
```

### 3. 同步上传至腾讯云 COS 或 Cloudflare R2（AWS SigV4 兼容，增量跳过已上传文件）
先执行 `--dry-run` 预演核对清单：
```bash
node asset-pipeline/pipeline.mjs upload-s3 \
  --bucket lieguoji-assets \
  --endpoint https://cos.ap-guangzhou.myqcloud.com \
  --region ap-guangzhou \
  --prefix hotpack-v15 \
  --dry-run
```
配置密钥环境变量 `LGJ_S3_ACCESS_KEY` 与 `LGJ_S3_SECRET_KEY` 后去掉 `--dry-run` 即可增量并发推送。

### 4. 在平台服开启对象存储 CDN 直连
在 `server-deploy/docker-compose.yml` 中为平台服务配置环境变量：
```yaml
LGJ_ASSET_CDN_BASE: "https://assets.your-domain.com/hotpack-v15"
```
重启平台服后，客户端 `CloudConfig` 会自动同步该前缀并由 `HotPackManager` 以最高优先级直连对象存储 CDN 拉取全部 2GB+ 模块化内容包。
