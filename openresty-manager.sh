#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}" )" && pwd)"
MANAGE_DIR="$SCRIPT_DIR/manage"
VHOST_DIR="/usr/local/openresty/nginx/conf/vhost"

function openresty_status() {
  if pgrep -x openresty >/dev/null 2>&1; then
    echo -e "\033[32mOpenResty Status: Running\033[0m"
  else
    echo -e "\033[31mOpenResty Status: Stopped\033[0m"
  fi
}

function show_sites() {
  if [ ! -d "$VHOST_DIR" ]; then
    echo "No sites configured."
    return
  fi
  header="No.   Domain               Port     Type     Status   HTTPS  CA             Days"
  line="======================================================================================="
  printf "%s\n%s\n" "$header" "$line"
  idx=1
  for conf in $VHOST_DIR/*.conf; do
    [ -e "$conf" ] || continue
    server_name=$(grep -m1 'server_name' "$conf" | awk '{print $2}' | sed 's/;//')
    proxy_pass=$(grep -m1 'proxy_pass' "$conf" | awk '{print $2}' | sed 's/;//')
    if ! grep -q 'proxy_pass' "$conf"; then
      type="Static   "
      target_port="-"
    else
      if [[ $proxy_pass =~ ([0-9]+)$ ]]; then
        target_port="${BASH_REMATCH[1]}"
      else
        target_port="-"
      fi
      if [[ $proxy_pass == http://127.0.0.1* ]]; then
        type="Local    "
      elif [[ $proxy_pass =~ ^http://[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+ ]]; then
        type="PublicIP "
      else
        type="Domain   "
      fi
    fi
    if [[ $target_port != "-" ]] && ss -lnt | grep -q ":$target_port "; then
      status="Running "
    else
      status="Stopped "
    fi
    https="No    "
    ca="-           "
    days="-     "
    ssl_cert=$(grep -m1 'ssl_certificate' "$conf" | awk '{print $2}' | sed 's/;//')
    if [[ -n "$ssl_cert" && ! "$ssl_cert" =~ ^# && -f "$ssl_cert" ]]; then
      https="Yes   "
      issuer=$(openssl x509 -in "$ssl_cert" -noout -issuer 2>/dev/null)
      if echo "$issuer" | grep -qi "let's encrypt"; then
        ca="Let'sEncrypt"
      elif echo "$issuer" | grep -qi "zerossl"; then
        ca="ZeroSSL     "
      else
        ca="-           "
      fi
      end_date=$(openssl x509 -in "$ssl_cert" -noout -enddate 2>/dev/null | cut -d= -f2)
      if [[ -n "$end_date" ]]; then
        end_ts=$(date -d "$end_date" +%s 2>/dev/null)
        now_ts=$(date +%s)
        if [[ -n "$end_ts" && $end_ts -gt $now_ts ]]; then
          days=$(printf "%-6s" $(( (end_ts-now_ts)/86400 )))
        else
          days="Expired"
        fi
      fi
    fi
    printf "%-4s %-20s %-8s %-8s %-8s %-6s %-12s %-8s\n" "$idx" "$server_name" "$target_port" "$type" "$status" "$https" "$ca" "$days"
    idx=$((idx+1))
  done
  echo "$line"
}

function main_menu() {
  while true; do
    clear
    openresty_status
    show_sites
    echo "1. 运行/停止OpenResty"
    echo "2. 备份OpenResty"
    echo "3. 恢复OpenResty"
    echo "4. 配置反向代理"
    echo "5. 编辑反向代理"
    echo "6. 删除反向代理"
    echo "7. 管理SSL证书"
    echo "8. 管理OpenResty备份"
    echo "9. 查看站点状态"
    echo "0. 返回主菜单"
    read -p "请输入选项: " choice
    case $choice in
      1) bash "$MANAGE_DIR/toggle-openresty.sh";;
      2) bash "$MANAGE_DIR/proxy-config.sh" backup;;
      3) bash "$MANAGE_DIR/proxy-config.sh" restore;;
      4) bash "$MANAGE_DIR/proxy-config.sh" add;;
      5) bash "$MANAGE_DIR/proxy-config.sh" edit;;
      6) bash "$MANAGE_DIR/proxy-config.sh" delete;;
      7) python3 "$MANAGE_DIR/ssl-cert.py";;
      8) bash "$MANAGE_DIR/proxy-config.sh" manage_backup;;
      9) bash "$MANAGE_DIR/site-status.sh";;
      0) break;;
      *) echo "无效选项"; sleep 1;;
    esac
    echo "按任意键继续..."; read -n 1
  done
}

main_menu 