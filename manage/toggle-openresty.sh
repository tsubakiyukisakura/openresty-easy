#!/bin/bash
set -e

# 自动检测 openresty 命令路径
OPENRESTY_BIN="$(command -v openresty 2>/dev/null || true)"
if [ -z "$OPENRESTY_BIN" ]; then
  if [ -x /usr/local/openresty/bin/openresty ]; then
    OPENRESTY_BIN="/usr/local/openresty/bin/openresty"
  elif [ -x /usr/local/openresty/nginx/sbin/openresty ]; then
    OPENRESTY_BIN="/usr/local/openresty/nginx/sbin/openresty"
  else
    echo "未找到 openresty 命令，请确认已正确安装并配置 PATH。"
    exit 1
  fi
fi

PID_FILE="/usr/local/openresty/nginx/logs/nginx.pid"
CONF_FILE="/usr/local/openresty/nginx/conf/nginx.conf"

function openresty_status() {
  if pgrep -x openresty >/dev/null 2>&1; then
    echo -e "\033[32mOpenResty状态：运行中\033[0m"
    return 0
  else
    echo -e "\033[31mOpenResty状态：未运行\033[0m"
    return 1
  fi
}

function auto_fix_openresty() {
  [ -d "/usr/local/openresty/nginx/conf/vhost" ] || mkdir -p /usr/local/openresty/nginx/conf/vhost
  [ -d "/usr/local/openresty/nginx/logs" ] || mkdir -p /usr/local/openresty/nginx/logs
  if pgrep -x openresty >/dev/null 2>&1; then
    local pid=$(pgrep -x openresty | head -1)
    echo "$pid" > "$PID_FILE" 2>/dev/null || true
  else
    [ -f "$PID_FILE" ] && rm -f "$PID_FILE"
  fi
  if [ -x "$OPENRESTY_BIN" ]; then
    "$OPENRESTY_BIN" -t || return 1
  fi
  return 0
}

function toggle_openresty() {
  if pgrep -x openresty >/dev/null 2>&1; then
    echo "OpenResty当前正在运行，是否停止？(y/N): "
    read -r stopit
    if [[ $stopit =~ ^[Yy]$ ]]; then
      echo "正在停止OpenResty..."
      "$OPENRESTY_BIN" -s quit 2>/dev/null || "$OPENRESTY_BIN" -s stop 2>/dev/null
      sleep 2
      if pgrep -x openresty >/dev/null 2>&1; then
        echo "强制停止剩余的OpenResty进程..."
        pkill -9 openresty 2>/dev/null || true
        sleep 2
      fi
      [ -f "$PID_FILE" ] && rm -f "$PID_FILE"
      echo "OpenResty已停止。"
    else
      echo "操作已取消。"
    fi
  else
    echo "OpenResty当前未运行，是否启动？(y/N): "
    read -r startit
    if [[ $startit =~ ^[Yy]$ ]]; then
      # 启动前强制释放80端口
      echo "启动前检查并释放80端口..."
      lsof -i:80 -t | xargs -r kill -9 2>/dev/null || true
      fuser -k 80/tcp 2>/dev/null || true
      if auto_fix_openresty; then
        echo "正在启动OpenResty..."
        "$OPENRESTY_BIN"
        sleep 2
        if pgrep -x openresty >/dev/null 2>&1; then
          echo "✅ OpenResty启动成功"
          echo "进程ID: $(pgrep -x openresty)"
        else
          echo "❌ OpenResty启动失败，请检查错误日志。"
        fi
      else
        echo "❌ 配置检测失败，无法启动OpenResty。"
      fi
    else
      echo "操作已取消。"
    fi
  fi
}

toggle_openresty