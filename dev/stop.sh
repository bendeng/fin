#!/bin/bash
# 停止自定义指数工作台
set -u
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT=8765
PIDFILE="${DIR}/.serve.pid"

STOPPED=0

# 优先按 pid 文件停
if [ -f "${PIDFILE}" ]; then
  PID="$(cat "${PIDFILE}" 2>/dev/null || true)"
  if [ -n "${PID}" ] && kill -0 "${PID}" 2>/dev/null; then
    kill "${PID}" 2>/dev/null && echo "已停止 pid ${PID}"
    STOPPED=1
  fi
  rm -f "${PIDFILE}"
fi

# 兜底：按端口杀
PIDS="$(lsof -nP -tiTCP:${PORT} 2>/dev/null || true)"
if [ -n "${PIDS}" ]; then
  kill ${PIDS} 2>/dev/null && echo "已释放端口 ${PORT}"
  STOPPED=1
fi

if [ "${STOPPED}" -eq 0 ]; then
  echo "端口 ${PORT} 上没有运行中的服务。"
fi
