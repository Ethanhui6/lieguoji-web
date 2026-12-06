# syntax=docker/dockerfile:1.6
# 列国纪在线计算服务器 v20（v17.0.0：WorldSoA + FlowField HPA* + ParallelEngine + LGB3 零 JSON 全二进制 + 无锁双缓冲 SnapshotVault + LGJ v3 + 弱网关键帧自愈）
FROM swift:5.10-jammy AS builder
WORKDIR /src
COPY ios-native/Core ./ios-native/Core
# 4C4G 轻量云服启用逐文件 -O 生产优化（-no-whole-module-optimization），避免 5.6MB Swift 源码 WMO 单进程突破 4GB 内存触发 Swap 颠簸
RUN --mount=type=cache,id=lgj-swift-build,target=/src/ios-native/Core/.build \
    swift build -c release --jobs 2 -Xswiftc -no-whole-module-optimization --product LieguojiServer --package-path ios-native/Core && \
    cp ios-native/Core/.build/release/LieguojiServer /src/LieguojiServer

FROM swift:5.10-jammy-slim
WORKDIR /app
COPY --from=builder /src/LieguojiServer /app/LieguojiServer
COPY ios-native/Resources/HistoricalAtlas /app/HistoricalAtlas
COPY ios-native/Resources/Catalog /app/Catalog
COPY ios-native/Resources/ContentPacks /app/ContentPacks
COPY ios-native/Resources/World/cultures.json /app/World/cultures.json
RUN mkdir -p /data/saves
ENV LGJ_PORT=8765 \
    LGJ_EXTRA_PORTS=443,8443 \
    LGJ_ENABLE_UDP=1 \
    LGJ_UDP_PORT=8767 \
    LGJ_MAX_KBPS=2480 \
    LGJ_ATLAS_DIR=/app/HistoricalAtlas \
    LGJ_CATALOG_DIR=/app \
    LGJ_CONTENT_PACKS_DIR=/app/ContentPacks \
    LGJ_DATA_DIR=/data/saves \
    LGJ_DISABLE_RELAY=1 \
    LGJ_NO_STARTUP=1
EXPOSE 8765/tcp 443/tcp 8443/tcp 8767/udp
VOLUME ["/data/saves"]
ENTRYPOINT ["/app/LieguojiServer"]
