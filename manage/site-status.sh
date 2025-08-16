#!/bin/bash
set -e

VHOST_DIR="/usr/local/openresty/nginx/conf/vhost"
LOG_DIR="/usr/local/openresty/nginx/logs"

function list_sites() {
  idx=1
  site_list=()
  for conf in $VHOST_DIR/*.conf; do
    [ -e "$conf" ] || continue
    server_name=$(grep -m1 'server_name' "$conf" | awk '{print $2}' | sed 's/;//')
    printf "%2d. %s\n" "$idx" "$server_name"
    site_list+=("$server_name")
    idx=$((idx+1))
  done
}

function stat_top_ip() {
  list_sites
  read -p "请输入要统计的站点序号: " site_idx
  site_idx=$((site_idx-1))
  site_list=($(for conf in $VHOST_DIR/*.conf; do grep -m1 'server_name' "$conf" | awk '{print $2}' | sed 's/;//'; done))
  domain="${site_list[$site_idx]}"
  access_log="$LOG_DIR/access.log"
  if [ ! -f "$access_log" ]; then echo "未找到日志文件 $access_log"; return; fi
  echo "访问最多的IP："
  awk '{print $1}' "$access_log" | sort | uniq -c | sort -nr | head -20
}

function stat_traffic() {
  list_sites
  read -p "请输入要统计流量的站点序号: " site_idx
  site_idx=$((site_idx-1))
  access_log="$LOG_DIR/access.log"
  if [ ! -f "$access_log" ]; then echo "未找到日志文件 $access_log"; return; fi
  echo "总流量统计："
  awk '{sum+=$10} END {print sum/1024/1024 " MB"}' "$access_log"
}

function show_log() {
  list_sites
  read -p "请输入要实时查看日志的站点序号: " site_idx
  site_idx=$((site_idx-1))
  access_log="$LOG_DIR/access.log"
  if [ ! -f "$access_log" ]; then echo "未找到日志文件 $access_log"; return; fi
  tail -f "$access_log"
}

function stat_trend() {
  list_sites
  read -p "请输入要查看趋势图的站点序号: " site_idx
  site_idx=$((site_idx-1))
  access_log="$LOG_DIR/access.log"
  if [ ! -f "$access_log" ]; then echo "未找到日志文件 $access_log"; return; fi
  echo "最近7天访问趋势："
  awk '{print $4}' "$access_log" | cut -d: -f1 | tr -d '[' | sort | uniq -c | tail -7
}

function stat_hoturl() {
  list_sites
  read -p "请输入要统计热门URL的站点序号: " site_idx
  site_idx=$((site_idx-1))
  access_log="$LOG_DIR/access.log"
  if [ ! -f "$access_log" ]; then echo "未找到日志文件 $access_log"; return; fi
  echo "热门请求URL："
  awk '{print $7}' "$access_log" | sort | uniq -c | sort -nr | head -20
}

function security_scan() {
  list_sites
  read -p "请输入要安全扫描的站点序号: " site_idx
  site_idx=$((site_idx-1))
  access_log="$LOG_DIR/access.log"
  if [ ! -f "$access_log" ]; then echo "未找到日志文件 $access_log"; return; fi
  echo "常见攻击关键字统计："
  grep -E 'select |union |sleep\(|benchmark\(|/etc/passwd|/bin/bash|cmd=|eval\(|base64|\bOR\b|\bAND\b' "$access_log" | wc -l
}

function download_report() {
  list_sites
  read -p "请输入要下载报表的站点序号: " site_idx
  site_idx=$((site_idx-1))
  access_log="$LOG_DIR/access.log"
  if [ ! -f "$access_log" ]; then echo "未找到日志文件 $access_log"; return; fi
  report_file="$HOME/openresty-report-$(date +%Y%m%d%H%M%S).txt"
  awk '{print $0}' "$access_log" > "$report_file"
  echo "已导出报表: $report_file"
}

while true; do
  echo "========= 查看站点状态 ========="
  echo "1. 列出访问最多的IP"
  echo "2. 统计站点流量"
  echo "3. 查看站点日志"
  echo "4. 访问趋势图（文本版）"
  echo "5. 热门请求URL/资源统计"
  echo "6. 安全扫描与告警"
  echo "7. 一键下载日志/流量报表"
  echo "0. 返回上一级"
  read -p "请输入选项: " subchoice
  case $subchoice in
    1) stat_top_ip;;
    2) stat_traffic;;
    3) show_log;;
    4) stat_trend;;
    5) stat_hoturl;;
    6) security_scan;;
    7) download_report;;
    0) break;;
    *) echo "无效选项";;
  esac
  echo "按任意键继续..."; read -n 1
done 