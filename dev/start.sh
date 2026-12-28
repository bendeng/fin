#!/bin/bash
# 自定义指数工作台 —— 一键启动
# 双击运行，或终端执行： bash start.sh
#
# 会做三件事：
#   1) 检查 8765 端口是否已有服务（避免重复启动报错）
#   2) 后台启动 serve.py（静态 + 行情代理）
#   3) 打开浏览器
#
# 停止： bash stop.sh

set -u
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT=8765
URL="http://127.0.0.1:${PORT}/index.html"
PIDFILE="${DIR}/.serve.pid"
LOGFILE="${DIR}/.serve.log"

# 端口已有服务 → 直接开浏览器
if lsof -nP -iTCP:${PORT} -sTCP:LISTEN >/dev/null 2>&1; then
  echo "端口 ${PORT} 已有服务在运行，直接打开浏览器。"
  open "${URL}"
  exit 0
fi

# Python 解释器：优先系统 python3
PY="$(command -v python3 || true)"
if [ -z "${PY}" ]; then
  echo "未找到 python3，请先安装 Python 3。"
  exit 1
fi

cd "${DIR}" || exit 1
# nohup + disown：脱离当前 shell，终端关掉后服务仍存活
nohup "${PY}" serve.py "${PORT}" > "${LOGFILE}" 2>&1 &
SERVER_PID=$!
disown "${SERVER_PID}" 2>/dev/null || true
echo "${SERVER_PID}" > "${PIDFILE}"

# 等待端口就绪（最多 10 秒）
for i in $(seq 1 40); do
  if lsof -nP -iTCP:${PORT} -sTCP:LISTEN >/dev/null 2>&1; then
    sleep 0.3
    echo "已启动：${URL}"
    open "${URL}"
    exit 0
  fi
  sleep 0.25
done

echo "启动超时，请查看日志：${LOGFILE}"
exit 1
