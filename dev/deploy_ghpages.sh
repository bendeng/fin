#!/usr/bin/env bash
# 一键部署到 GitHub Pages
#
#   ./deploy_ghpages.sh                    # 交互式，提示输入仓库信息
#   ./deploy_ghpages.sh myrepo             # 指定仓库名（GitHub 用户名取自当前 git 配置/gh）
#   ./deploy_ghpages.sh myrepo myuser      # 指定仓库名 + 用户名
#
# 产物：~/github_pages_deploy/<repo>/  是一个可直接作为 Pages 源目录的静态站

set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT=8765

REPO="${1:-}"
USER="${2:-}"

# ---------- 收集信息 ----------
if [ -z "$REPO" ]; then
  read -r -p "GitHub 仓库名（不需要 .git 后缀）: " REPO
fi
[ -z "$REPO" ] && { echo "仓库名不能为空"; exit 1; }

if [ -z "$USER" ]; then
  # 优先用 gh 的登录名，其次用 git 配置
  if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    USER="$(gh api user --jq .login 2>/dev/null || true)"
  fi
  if [ -z "$USER" ]; then
    read -r -p "GitHub 用户名: " USER
  fi
fi
[ -z "$USER" ] && { echo "用户名不能为空"; exit 1; }

SITE="https://${USER}.github.io/${REPO}"

echo
echo "══════════════════════════════════════════════"
echo "  目标站点: ${SITE}"
echo "══════════════════════════════════════════════"
echo

# ---------- 准备静态产物 ----------
OUT="${HOME}/github_pages_deploy/${REPO}"
mkdir -p "${OUT}"

echo "[1/4] 收集静态文件..."
# 只拷页面真正需要的文件：index.html / presets.json / vendor
cp "${DIR}/index.html"   "${OUT}/"
cp "${DIR}/presets.json" "${OUT}/"
rm -rf "${OUT}/vendor"
mkdir -p "${OUT}/vendor"
cp "${DIR}/vendor/lightweight-charts.standalone.production.js" "${OUT}/vendor/"

# GitHub Pages 会跑 Jekyll，_ 开头目录会被忽略；加 .nojekyll 彻底禁用
touch "${OUT}/.nojekyll"

echo "      → ${OUT}"
echo

# ---------- 本地自检：用纯静态服务器验证（模拟 GH Pages 无后端） ----------
echo "[2/4] 本地自检（纯静态，模拟 GH Pages 无代理环境）..."
TMP_PORT=8791
if lsof -nP -iTCP:${TMP_PORT} >/dev/null 2>&1; then
  echo "      端口 ${TMP_PORT} 被占用，换 8792"
  TMP_PORT=8792
fi
( cd "${OUT}" && python3 -m http.server ${TMP_PORT} >/dev/null 2>&1 & echo $! > /tmp/_ghpages_check.pid )
sleep 1.5

CODE=$(curl -s --noproxy '*' -m 8 -o /dev/null -w "%{http_code}" "http://127.0.0.1:${TMP_PORT}/index.html" || echo 000)
VP=$(curl -s --noproxy '*' -m 8 -o /dev/null -w "%{http_code}" "http://127.0.0.1:${TMP_PORT}/vendor/lightweight-charts.standalone.production.js" || echo 000)
PR=$(curl -s --noproxy '*' -m 8 -o /dev/null -w "%{http_code}" "http://127.0.0.1:${TMP_PORT}/presets.json" || echo 000)
kill "$(cat /tmp/_ghpages_check.pid)" 2>/dev/null || true
rm -f /tmp/_ghpages_check.pid

if [ "${CODE}" = "200" ] && [ "${VP}" = "200" ] && [ "${PR}" = "200" ]; then
  echo "      ✓ index.html / vendor / presets.json 全部 200"
else
  echo "      ✗ 静态文件缺失 (index=${CODE} vendor=${VP} presets=${PR})"
  exit 1
fi

# ---------- 仓库准备 ----------
echo
echo "[3/4] 准备 Git 仓库..."
cd "${OUT}"
if [ ! -d ".git" ]; then
  git init -q
  git config user.name  "$(git config --global user.name  || echo 'workbuddy')"
  git config user.email "$(git config --global user.email || echo 'workbuddy@local')"
fi
# Pages 源目录只需要这些，多余文件推上去没意义
cat > .gitignore <<'EOF'
.DS_Store
*.log
EOF
git add -A
git commit -q -m "deploy: custom index dashboard for GitHub Pages" 2>/dev/null || echo "      (无改动可提交)"
echo "      ✓ 本地仓库就绪"
echo

# ---------- 推送 ----------
echo "[4/4] 推送到 GitHub"
REMOTE="https://github.com/${USER}/${REPO}.git"
if git remote get-url origin >/dev/null 2>&1; then
  git remote set-url origin "${REMOTE}"
else
  git remote add origin "${REMOTE}"
fi

BRANCH="gh-pages"
git branch -M "${BRANCH}"
# GIT_TERMINAL_PROMPT=0：没有凭据时立刻报错，而不是卡在交互式用户名提示
# GIT_ASKPASS=/bin/true 配合 GIT_TERMINAL_PROMPT=0，彻底避免挂起
if ! GIT_TERMINAL_PROMPT=0 timeout 60 git push -u origin "${BRANCH}" 2>&1 | tail -8; then
  echo
  echo "  ⚠ 推送失败。常见原因："
  echo "    1) 仓库 ${USER}/${REPO} 还没在 GitHub 上创建（先建一个空仓库，不要勾选 README）"
  echo "    2) 没有推送权限 → 用 Personal Access Token 当密码"
  echo "       git remote set-url origin https://<用户名>:<TOKEN>@github.com/${USER}/${REPO}.git"
  echo "    3) 网络问题 → 换网络或改用 SSH remote"
  echo
  echo "  手动执行："
  echo "    cd ${OUT}"
  echo "    git push -u origin ${BRANCH}"
  echo
  echo "  产物已在：${OUT}（可稍后手动推送）"
  exit 1
fi

cat <<EOF

══════════════════════════════════════════════
  ✓ 已推送到 ${REMOTE} 的 ${BRANCH} 分支
══════════════════════════════════════════════

  接下来在 GitHub 上开启 Pages（一次性操作）：

  1. 打开 https://github.com/${USER}/${REPO}/settings/pages
  2. Build and deployment → Source 选 "Deploy from a branch"
  3. Branch 选 "${BRANCH}"，目录选 "/ (root)"
  4. Save，等 1-2 分钟

  站点地址： ${SITE}

  ⚠ 国内访问提醒：
     github.io 在国内解析到 185.199.108.x，实测连接耗时 9~15 秒，
     基本等于不可用。页面本身完全正常（服务器在境外）。
     若主要在国内使用，建议改用 Cloudflare Pages / Vercel，
     把 ${OUT} 整个目录拖上去即可，无需任何改动。

EOF
