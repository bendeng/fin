#!/usr/bin/env bash
# 部署到 Cloudflare Pages / Vercel / Netlify 等纯静态托管（国内访问更快）
#
#   ./deploy_static.sh cloudflare myrepo
#   ./deploy_static.sh vercel myrepo
#   ./deploy_static.sh netlify myrepo
#
# 这三家都支持「拖目录上传」或 CLI 部署，产物目录结构完全一致。
# 对 GitHub Pages 的唯一区别：没有 /api/proxy 后端 —— 页面已适配，
# 会自动探测并切到纯直连模式（实测可正常取数）。

set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

TARGET="${1:-cloudflare}"
REPO="${2:-custom-index}"

case "${TARGET}" in
  cloudflare|vercel|netlify) ;;
  *) echo "用法: $0 {cloudflare|vercel|netlify} [目录名]"; exit 1 ;;
esac

OUT="${HOME}/static_deploy/${REPO}"
mkdir -p "${OUT}"

echo "[1/3] 收集静态文件 → ${OUT}"
cp "${DIR}/index.html"   "${OUT}/"
cp "${DIR}/presets.json" "${OUT}/"
rm -rf "${OUT}/vendor" && mkdir -p "${OUT}/vendor"
cp "${DIR}/vendor/lightweight-charts.standalone.production.js" "${OUT}/vendor/"
touch "${OUT}/.nojekyll"

echo
echo "[2/3] 本地自检（纯静态，无代理）..."
TMP_PORT=8793
( cd "${OUT}" && python3 -m http.server ${TMP_PORT} >/dev/null 2>&1 & echo $! > /tmp/_static_check.pid )
sleep 1.5
CODE=$(curl -s --noproxy '*' -m 8 -o /dev/null -w "%{http_code}" "http://127.0.0.1:${TMP_PORT}/index.html" || echo 000)
kill "$(cat /tmp/_static_check.pid)" 2>/dev/null || true; rm -f /tmp/_static_check.pid
[ "${CODE}" = "200" ] || { echo "      ✗ 自检失败 (HTTP ${CODE})"; exit 1; }
echo "      ✓ OK"

echo
echo "[3/3] 部署指引"
echo
case "${TARGET}" in
  cloudflare)
    cat <<EOF
  Cloudflare Pages（国内实测连接 0.2s，推荐）
  ─────────────────────────────────────────
  1. 打开 https://dash.cloudflare.com → Workers & Pages → Create → Pages
  2. 选择 "Direct Upload"（无需连 GitHub）
  3. 项目名填 ${REPO}，拖入目录：
       ${OUT}
  4. 部署完成，地址形如：
       https://${REPO}.pages.dev

  ⚠ 首次部署可能需要先在 Workers & Pages 激活一次（免费）。
EOF
    ;;
  vercel)
    cat <<EOF
  Vercel（国内实测连接 0.08s）
  ─────────────────────────────────────────
  1. 打开 https://vercel.com/new
  2. 选 "Other" → 拖入目录：
       ${OUT}
  3. Framework Preset 选 "Other"，Build Command 留空，Output Directory 填 .
  4. 部署完成

  CLI 方式： npx vercel --prod ${OUT}
EOF
    ;;
  netlify)
    cat <<EOF
  Netlify（国内实测连接 0.1s）
  ─────────────────────────────────────────
  1. 打开 https://app.netlify.com/drop
  2. 直接拖入目录：
       ${OUT}
  3. 部署完成

  CLI 方式： npx netlify deploy --prod --dir ${OUT}
EOF
    ;;
esac

echo
echo "  产物目录： ${OUT}"
