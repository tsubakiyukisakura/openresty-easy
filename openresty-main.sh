#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}" )" && pwd)"

function install_uninstall() {
  bash "$SCRIPT_DIR/install-openresty.sh"
  echo "按任意键返回主菜单..."
  read -n 1
}

function manage_openresty() {
  bash "$SCRIPT_DIR/openresty-manager.sh"
  echo "按任意键返回主菜单..."
  read -n 1
}

function main_menu() {
  while true; do
    clear
    echo "==============================="
    echo "        OpenResty管理工具"
    echo "==============================="
    echo "1. 安装/卸载"
    echo "2. 管理"
    echo "3. 退出"
    echo "==============================="
    read -p "请输入选项: " choice
    case $choice in
      1) install_uninstall;;
      2) manage_openresty;;
      3)
        echo "感谢使用 OpenResty 管理工具！"
        exit 0
        ;;
      *)
        echo "无效选项，请重新选择"
        sleep 1
        ;;
    esac
  done
}

main_menu 