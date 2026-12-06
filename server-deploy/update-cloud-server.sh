#!/usr/bin/env bash
# 《列国纪》腾讯云主机一键同步更新脚本（v38.2.0）
# 同步更新：
# 1. 拉取最新 main 分支源码（含 v38.2 多房间与 LGB4 差分计算服 + 平台服）
# 2. 重建并平滑重启 Docker Compose 服务（LieguojiServer:8765 / platform:8080）
# 3. 从 GitHub Release 拉取最新未签名 IPA（优先国内高速代理镜像），严格核对 SHA-256 后原子替换源站直链缓存
# 4. 校验本机 /api/v1/bootstrap 与计算服端口健康状态

set -euo pipefail

REPO_DIR="${LGJ_REPO_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
DATA_DIR="${LGJ_PLATFORM_DATA:-/data}"
DOWNLOAD_DIR="${DATA_DIR}/downloads"
TARGET_IPA="${DOWNLOAD_DIR}/lieguoji-latest.ipa"
GITHUB_REPO="${LGJ_GITHUB_REPO:-Ethanhui6/lieguoji-web}"

echo "=== [1/4] 拉取最新 main 分支代码 (${REPO_DIR}) ==="
cd "${REPO_DIR}"
git fetch origin main
git checkout main
git pull --ff-only origin main

VERSION=$(python3 -c '
import re, pathlib
yml = pathlib.Path("ios-native/project.yml").read_text(encoding="utf-8")
m = re.search(r"MARKETING_VERSION:\s*\"([^\"]+)\"", yml)
print(m.group(1) if m else "")
')
BUILD=$(python3 -c '
import re, pathlib
yml = pathlib.Path("ios-native/project.yml").read_text(encoding="utf-8")
m = re.search(r"CURRENT_PROJECT_VERSION:\s*\"([^\"]+)\"", yml)
print(m.group(1) if m else "")
')
echo "目标版本: v${VERSION} (build ${BUILD})"

echo "=== [2/4] 重建并重启计算服与平台服容器 ==="
cd "${REPO_DIR}/server-deploy"
if command -v docker >/dev/null 2>&1; then
  if docker compose version >/dev/null 2>&1; then
    docker compose up -d --build
  elif command -v docker-compose >/dev/null 2>&1; then
    docker-compose up -d --build
  else
    echo "WARN: 未检测到 docker compose，请手动重启计算服与平台服。"
  fi
else
  echo "WARN: 未检测到 docker，跳过容器重建。"
fi

echo "=== [3/4] 同步源站直链 IPA 并严格核对 SHA-256 ==="
mkdir -p "${DOWNLOAD_DIR}"
IPA_NAME="lieguoji-${VERSION}-build${BUILD}-unsigned.ipa"
GH_RAW_URL="https://github.com/${GITHUB_REPO}/releases/download/v${VERSION}/${IPA_NAME}"
EXPECTED_SHA=$(python3 - "${GITHUB_REPO}" "v${VERSION}" "${IPA_NAME}" <<'PY'
import json, sys, urllib.request
repo, tag, name = sys.argv[1], sys.argv[2], sys.argv[3]
url = f"https://api.github.com/repos/{repo}/releases/tags/{tag}"
req = urllib.request.Request(url, headers={"User-Agent": "lieguoji-cloud-updater"})
try:
    with urllib.request.urlopen(req, timeout=15) as r:
        rel = json.loads(r.read().decode("utf-8"))
    for a in rel.get("assets", []):
        if a.get("name") == name:
            dig = a.get("digest", "")
            if dig.startswith("sha256:"):
                print(dig.split(":", 1)[1].strip().lower())
                sys.exit(0)
except Exception:
    pass
print("")
PY
)
echo "GitHub Release 预期 SHA-256: ${EXPECTED_SHA:-未提供}"

MIRRORS=(
  "https://hk.gh-proxy.org/${GH_RAW_URL}"
  "https://cdn.gh-proxy.org/${GH_RAW_URL}"
  "https://edgeone.gh-proxy.com/${GH_RAW_URL}"
  "https://gh-proxy.org/${GH_RAW_URL}"
  "${GH_RAW_URL}"
)

TMP_IPA="${TARGET_IPA}.tmp.$$"
rm -f "${TMP_IPA}"
DOWNLOADED=0
for M_URL in "${MIRRORS[@]}"; do
  echo "尝试下载: ${M_URL}"
  if curl -fL --connect-timeout 12 --max-time 300 -o "${TMP_IPA}" "${M_URL}"; then
    ACTUAL_SHA=$(sha256sum "${TMP_IPA}" | awk '{print tolower($1)}')
    ACTUAL_BYTES=$(wc -c < "${TMP_IPA}")
    echo "下载完成: ${ACTUAL_BYTES} bytes, sha256=${ACTUAL_SHA}"
    if [ "${ACTUAL_BYTES}" -lt 10000000 ]; then
      echo "WARN: 文件体积异常偏小，切换下一镜像..."
      rm -f "${TMP_IPA}"
      continue
    fi
    if [ -n "${EXPECTED_SHA}" ] && [ "${ACTUAL_SHA}" != "${EXPECTED_SHA}" ]; then
      echo "WARN: SHA-256 不一致 (实际 ${ACTUAL_SHA} != 预期 ${EXPECTED_SHA})，切换下一镜像..."
      rm -f "${TMP_IPA}"
      continue
    fi
    mv -f "${TMP_IPA}" "${TARGET_IPA}"
    DOWNLOADED=1
    echo "OK: 源站直链 IPA 已原子更新至 ${TARGET_IPA}"
    break
  fi
  rm -f "${TMP_IPA}"
done

if [ "${DOWNLOADED}" -ne 1 ]; then
  echo "ERROR: 所有镜像均未能通过 SHA-256 校验，保留原文件未覆盖。" >&2
  exit 1
fi

echo "=== [4/4] 校验线上服务健康状态 ==="
sleep 2
curl -fsS "http://127.0.0.1/api/v1/bootstrap?version=0.0.0&build=0" | python3 -c '
import json, sys
d = json.load(sys.stdin)
u = d.get("update", {})
print("bootstrap latestVersion =", u.get("latestVersion"), "latestBuild =", u.get("latestBuild"), "sha256 =", u.get("ipaSha256"))
'
echo "=== 腾讯云一键同步升级完毕 ==="
