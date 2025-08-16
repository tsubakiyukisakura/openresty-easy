#!/bin/bash
set -e

# 检测系统类型
if [ -f /etc/os-release ]; then
  . /etc/os-release
  OS=$ID
else
  echo "无法检测系统类型，仅支持常见Linux发行版。"
  exit 1
fi

# 获取openresty版本列表（只列出大于等于1.21.4.1的所有版本）
function get_openresty_versions() {
  echo "正在获取OpenResty版本列表..."
  local html=$(curl -s https://openresty.org/en/download.html)
  local all_versions=$(echo "$html" | grep -oE 'openresty-[0-9]+\.[0-9]+\.[0-9]+(\.[0-9]+)?' | sed 's/openresty-//' | sort -Vu)
  for ver in $all_versions; do
    v_major=$(echo $ver | cut -d. -f1)
    v_minor=$(echo $ver | cut -d. -f2)
    v_patch=$(echo $ver | cut -d. -f3)
    v_patch2=$(echo $ver | cut -d. -f4)
    if (( v_major > 1 )); then
      echo "$ver"
    elif (( v_major == 1 && v_minor > 21 )); then
      echo "$ver"
    elif (( v_major == 1 && v_minor == 21 && v_patch > 4 )); then
      echo "$ver"
    elif (( v_major == 1 && v_minor == 21 && v_patch == 4 )); then
      if [[ -n "$v_patch2" && $v_patch2 -ge 1 ]]; then
        echo "$ver"
      fi
    fi
  done
}

# 显示版本选择菜单
function show_version_menu() {
  local version_list=()
  while IFS= read -r line; do
    version_list+=("$line")
  done < <(get_openresty_versions)

  echo "========= OpenResty 版本选择 ========="
  echo "（数据来源：https://openresty.org/en/download.html）"
  echo ""
  local counter=1
  for ver in "${version_list[@]}"; do
    printf "%3d. %s\n" "$counter" "$ver"
    counter=$((counter+1))
  done
  printf "%3d. %s\n" 0 "返回上一级"
  echo "=================================="

  read -p "请选择版本序号: " choice
  if [ "$choice" = "0" ]; then
    return 1
  fi
  if [ "$choice" -ge 1 ] && [ "$choice" -le ${#version_list[@]} ]; then
    local selected_version="${version_list[$((choice-1))]}"
    echo "已选择版本: $selected_version"
    install_openresty_from_source "$selected_version"
  else
    echo "无效的版本序号"
    return 1
  fi
}

# 从源码编译安装openresty
function install_openresty_from_source() {
  local version="$1"
  echo "========= 安装 OpenResty $version (源码编译) ========="

  # 检查是否已安装
  if command -v openresty >/dev/null 2>&1; then
    echo "检测到已安装的OpenResty，版本信息："
    openresty -v
    read -p "是否继续安装？这将覆盖现有安装 (y/N): " continue_install
    if [[ ! $continue_install =~ ^[Yy]$ ]]; then
      echo "安装已取消"
      return
    fi
  fi

  # 安装依赖
  echo "正在安装依赖包..."
  if [[ $OS == "ubuntu" || $OS == "debian" ]]; then
    apt update && apt install -y curl wget gnupg2 ca-certificates lsb-release build-essential gcc make libpcre3 libpcre3-dev zlib1g-dev libssl-dev perl
  elif [[ $OS == "centos" || $OS == "rocky" || $OS == "almalinux" ]]; then
    yum install -y epel-release
    yum install -y curl wget ca-certificates lsb-release gcc make pcre pcre-devel zlib-devel openssl-devel perl
  else
    echo "暂不支持该系统: $OS"
    return 1
  fi

  # 下载openresty源码
  echo "正在下载OpenResty $version..."
  cd /tmp
  if [ -f "openresty-$version.tar.gz" ]; then
    echo "发现已存在的源码包，跳过下载"
  else
    wget "https://openresty.org/download/openresty-$version.tar.gz"
  fi

  if [ ! -f "openresty-$version.tar.gz" ]; then
    echo "下载失败，请检查网络连接"
    return 1
  fi

  # 解压并编译
  echo "正在编译OpenResty..."
  tar zxvf "openresty-$version.tar.gz"
  cd "openresty-$version"

  # 配置编译选项
  ./configure \
    --prefix=/usr/local/openresty \
    --with-http_ssl_module \
    --with-http_v2_module \
    --with-http_realip_module \
    --with-http_stub_status_module \
    --with-http_gzip_static_module \
    --with-pcre-jit \
    --with-file-aio \
    --with-http_secure_link_module

  # 编译
  make -j$(nproc)

  # 安装
  echo "正在安装OpenResty..."
  make install

  # 创建软链接
  ln -sf /usr/local/openresty/nginx/sbin/openresty /usr/bin/openresty
  ln -sf /usr/local/openresty/nginx/sbin/nginx /usr/bin/nginx

  # 自动修复PATH
  if ! echo "$PATH" | grep -q "/usr/local/openresty/nginx/sbin"; then
    echo 'export PATH=/usr/local/openresty/nginx/sbin:$PATH' >> ~/.bashrc
    export PATH=/usr/local/openresty/nginx/sbin:$PATH
    echo "已将 /usr/local/openresty/nginx/sbin 添加到PATH。请重新登录或执行 source ~/.bashrc 以永久生效。"
  fi

  # 创建必要的目录
  mkdir -p /usr/local/openresty/nginx/conf/vhost
  mkdir -p /usr/local/openresty/nginx/logs

  # 显示安装结果
  echo ""
  echo "✅ OpenResty $version 安装完成！"
  echo "安装路径: /usr/local/openresty"
  echo "配置文件: /usr/local/openresty/nginx/conf/nginx.conf"
  echo "可执行文件: /usr/local/openresty/nginx/sbin/openresty"
  echo ""
  if ! openresty -v 2>/dev/null; then
    echo "[自动修复] openresty 命令未找到，尝试自动 source ~/.bashrc ..."
    source ~/.bashrc
    if ! openresty -v 2>/dev/null; then
      echo "[提示] openresty 命令仍不可用，请手动重新登录或 source ~/.bashrc 后再试。"
    fi
  fi
}

function uninstall_openresty() {
  echo "========= 卸载 OpenResty ========="
  # 1. 检查源码编译安装（目录存在即可）
  if [ -d "/usr/local/openresty" ]; then
    echo "检测到源码编译安装的OpenResty，正在深度卸载..."
    # 停止OpenResty服务
    if command -v openresty >/dev/null 2>&1; then
      openresty -s stop || true
    fi
    # 删除主目录和软链接
    rm -rf /usr/local/openresty
    [ -L /usr/bin/openresty ] && rm -f /usr/bin/openresty
    [ -L /usr/bin/nginx ] && rm -f /usr/bin/nginx
    # 删除常见配置和日志
    rm -rf /etc/openresty
    rm -rf /var/log/openresty
    rm -rf /usr/local/openresty/nginx/conf/vhost
    # 删除 systemd 服务文件
    rm -f /etc/systemd/system/openresty.service
    systemctl daemon-reload 2>/dev/null || true
    # 删除用户家目录下的隐藏配置
    rm -rf ~/.openresty*
    echo "✅ OpenResty源码安装及相关残留已彻底清理！"
    echo "已清理：/usr/local/openresty /etc/openresty /var/log/openresty /usr/local/openresty/nginx/conf/vhost /etc/systemd/system/openresty.service ~/.openresty* 及相关软链接。"
    return 0
  fi

  # 2. 检查包管理器安装
  if command -v openresty >/dev/null 2>&1; then
    # Debian/Ubuntu
    if dpkg -l | grep openresty >/dev/null 2>&1; then
      echo "检测到通过apt/dpkg安装的OpenResty，正在卸载..."
      apt remove --purge -y openresty || true
      apt autoremove -y || true
      echo "✅ OpenResty (apt) 卸载完成！"
      return 0
    fi
    # CentOS/RHEL/Rocky/AlmaLinux
    if rpm -qa | grep openresty >/dev/null 2>&1; then
      echo "检测到通过yum/rpm安装的OpenResty，正在卸载..."
      yum remove -y openresty || dnf remove -y openresty || true
      echo "✅ OpenResty (yum/dnf) 卸载完成！"
      return 0
    fi
    # Fedora
    if command -v dnf >/dev/null 2>&1 && dnf list installed | grep openresty >/dev/null 2>&1; then
      echo "检测到通过dnf安装的OpenResty，正在卸载..."
      dnf remove -y openresty
      echo "✅ OpenResty (dnf) 卸载完成！"
      return 0
    fi
    # OpenSUSE
    if command -v zypper >/dev/null 2>&1 && zypper se --installed-only openresty | grep openresty >/dev/null 2>&1; then
      echo "检测到通过zypper安装的OpenResty，正在卸载..."
      zypper rm -y openresty
      echo "✅ OpenResty (zypper) 卸载完成！"
      return 0
    fi
    # Arch Linux
    if command -v pacman >/dev/null 2>&1 && pacman -Qs openresty >/dev/null 2>&1; then
      echo "检测到通过pacman安装的OpenResty，正在卸载..."
      pacman -Rns --noconfirm openresty
      echo "✅ OpenResty (pacman) 卸载完成！"
      return 0
    fi
    echo "检测到openresty命令，但无法确定安装方式，请手动卸载。"
    return 1
  fi

  echo "未检测到OpenResty。"
  return 1
}

function install_uninstall_menu() {
  while true; do
    clear
    echo "========= OpenResty 安装/卸载 ========="
    echo "1. 安装 OpenResty"
    echo "2. 卸载 OpenResty"
    echo "0. 返回主菜单"
    echo "=================================="
    read -p "请输入选项: " choice
    case $choice in
      1)
        if ! command -v curl >/dev/null 2>&1; then
          echo "未检测到curl，正在安装curl..."
          if [ -f /etc/os-release ]; then
            . /etc/os-release
            OS_FAMILY=$ID
          else
            OS_FAMILY="unknown"
          fi
          case $OS_FAMILY in
            ubuntu|debian)
              apt update && apt install -y curl
              ;;
            centos|rocky|almalinux)
              yum install -y curl
              ;;
            fedora)
              dnf install -y curl
              ;;
            opensuse*|suse)
              zypper install -y curl
              ;;
            arch)
              pacman -Sy --noconfirm curl
              ;;
            *)
              echo "暂不支持该系统: $OS_FAMILY，请手动安装curl后重试。"; return 1;
              ;;
          esac
        fi
        show_version_menu
        echo "按任意键返回安装/卸载菜单..."; read -n 1
        ;;
      2)
        uninstall_openresty
        echo "按任意键返回安装/卸载菜单..."; read -n 1
        ;;
      0) break;;
      *) echo "无效选项"; sleep 1;;
    esac
  done
}

install_uninstall_menu
 