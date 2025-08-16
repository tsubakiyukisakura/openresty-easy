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

VHOST_DIR="/usr/local/openresty/nginx/conf/vhost"
TEMPLATE_FILE="$VHOST_DIR/.proxy_template.conf"

function ensure_vhost_dir() {
  [ -d "$VHOST_DIR" ] || mkdir -p "$VHOST_DIR"
}

function performance_opt_menu() {
  while true; do
    echo "========= 性能优化 ========="
    echo "1. 开启/关闭 Gzip 压缩"
    echo "2. 开启/关闭静态文件缓存"
    echo "3. 开启/关闭 HTTP/2"
    echo "4. 开启/关闭 keepalive 设置"
    echo "5. 返回上一级"
    read -p "输入选项: " perfopt
    case $perfopt in
      1)
        # Gzip 开关
        GZIP_CONF="/usr/local/openresty/nginx/conf/nginx.conf"
        if grep -q '^\s*gzip\s\+on;' "$GZIP_CONF"; then
          sed -i 's/^\s*gzip\s\+on;/    gzip off;/' "$GZIP_CONF"
          echo "已关闭 Gzip 压缩。"
        else
          if grep -q '^\s*gzip\s\+off;' "$GZIP_CONF"; then
            sed -i 's/^\s*gzip\s\+off;/    gzip on;/' "$GZIP_CONF"
          else
            sed -i '/http {/a \    gzip on;\n    gzip_types text/plain text/css application/json application/javascript text/xml application/xml application/xml+rss text/javascript;\n    gzip_min_length 1k;\n    gzip_comp_level 2;' "$GZIP_CONF"
          fi
          echo "已开启 Gzip 压缩。"
        fi
        reload_openresty
        ;;
      2)
        # 静态文件缓存开关
        VHOST_FILES=(/usr/local/openresty/nginx/conf/vhost/*.conf)
        for conf in "${VHOST_FILES[@]}"; do
          if grep -q '# 静态缓存配置' "$conf"; then
            sed -i '/# 静态缓存配置/,/expires/d' "$conf"
            echo "已关闭 $conf 的静态文件缓存。"
          else
            sed -i '/location \/ {/a \        # 静态缓存配置\n        location ~* \\.(jpg|jpeg|png|gif|ico|css|js|woff|woff2|ttf|svg)$ {\n            expires 7d;\n        }' "$conf"
            echo "已开启 $conf 的静态文件缓存。"
          fi
        done
        reload_openresty
        ;;
      3)
        # HTTP/2 开关
        VHOST_FILES=(/usr/local/openresty/nginx/conf/vhost/*.conf)
        for conf in "${VHOST_FILES[@]}"; do
          if grep -q 'listen 443 ssl http2;' "$conf"; then
            sed -i 's/listen 443 ssl http2;/listen 443 ssl;/' "$conf"
            echo "已关闭 $conf 的 HTTP/2。"
          else
            sed -i 's/listen 443 ssl;/listen 443 ssl http2;/' "$conf"
            echo "已开启 $conf 的 HTTP/2。"
          fi
        done
        reload_openresty
        ;;
      4)
        # keepalive 开关
        GCONF="/usr/local/openresty/nginx/conf/nginx.conf"
        if grep -q '^\s*keepalive_timeout\s\+[0-9]\+;' "$GCONF"; then
          sed -i 's/^\s*keepalive_timeout\s\+[0-9]\+;/    keepalive_timeout 0;/' "$GCONF"
          echo "已关闭 keepalive。"
        else
          sed -i '/http {/a \    keepalive_timeout 65;' "$GCONF"
          echo "已开启 keepalive。"
        fi
        reload_openresty
        ;;
      5) break;;
      *) echo "无效选项";;
    esac
    echo "按任意键继续..."; read -n 1
  done
}

function add_proxy_menu() {
  while true; do
    echo "1. 本机端口"
    echo "2. 公网IP+端口"
    echo "3. 域名"
    echo "4. 静态网页"
    echo "5. 访问加密"
    echo "6. 防盗链设置"
    echo "7. 流量限制"
    echo "8. 性能优化"
    echo "0. 返回上一级"
    read -p "输入选项: " subopt
    case $subopt in
      1) add_local_port_proxy;;
      2) add_public_ip_proxy;;
      3) add_domain_proxy;;
      4) add_static_site;;
      5) python3 "$PWD/manage/config-access-encrypt.py";;
      6) python3 "$PWD/manage/config-hotlink-protect.py";;
      7) python3 "$PWD/manage/config-rate-limit.py";;
      8) python3 "$PWD/manage/config-performance-opt.py";;
      0) break;;
      *) echo "无效选项";;
    esac
    echo "按任意键继续..."; read -n 1
  done
}

function update_or_add_location() {
  local conf_file="$1"
  local new_proxy_pass="$2"
  local location_block
  # 检查是否已有 location / 段
  if grep -q "location /" "$conf_file"; then
    echo "检测到已有 location / 配置。"
    read -p "是否覆盖原有反向代理规则？[y/N] " yn
    if [[ "$yn" =~ ^[Yy]$ ]]; then
      # 备份
      cp "$conf_file" "${conf_file}.bak.$(date +%Y%m%d%H%M%S)"
      # 用 sed 替换 location / 段内的 proxy_pass 行
      sed -i "/location \\//, /}/s#proxy_pass .*;#proxy_pass $new_proxy_pass;#g" "$conf_file"
      echo "已覆盖 location / 的 proxy_pass。"
    else
      echo "操作取消。"
      return 1
    fi
  else
    # 没有 location /，追加
    cp "$conf_file" "${conf_file}.bak.$(date +%Y%m%d%H%M%S)"
    sed -i "/server_name/a \\    location / {\n        proxy_pass $new_proxy_pass;\n        proxy_set_header Host \$host;\n        proxy_set_header X-Real-IP \$remote_addr;\n        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;\n        proxy_set_header X-Forwarded-Proto \$scheme;\n    }" "$conf_file"
    echo "已追加 location / 配置。"
  fi
  return 0
}

function add_local_port_proxy() {
  ensure_vhost_dir
  read -p "请输入站点域名: " domain
  read -p "请输入本机端口（如 8080）: " port
  conf_file="$VHOST_DIR/$domain.conf"
  if [ -f "$conf_file" ]; then
    echo "该站点已存在配置: $conf_file"
    update_or_add_location "$conf_file" "http://127.0.0.1:$port" && reload_openresty
    return
  fi
  read -p "是否开启SSL(https)? (y/N): " enable_ssl
  if [[ "$enable_ssl" =~ ^[Yy]$ ]]; then
    cert1="/etc/letsencrypt/live/$domain/fullchain.pem"
    key1="/etc/letsencrypt/live/$domain/privkey.pem"
    cert2="$HOME/.acme.sh/${domain}_ecc/fullchain.cer"
    key2="$HOME/.acme.sh/${domain}_ecc/$domain.key"
    if [ -f "$cert1" ] && [ -f "$key1" ]; then
      ssl_cert="$cert1"
      ssl_key="$key1"
    elif [ -f "$cert2" ] && [ -f "$key2" ]; then
      ssl_cert="$cert2"
      ssl_key="$key2"
    else
      echo "未检测到 $domain 的SSL证书。"
      echo "请先到'7. 管理SSL证书'模块申请证书，然后再配置反向代理。"
      echo "未能成功检测或申请SSL证书，已中止SSL配置。"
      return
    fi
    read -p "是否开启强制https? (y/N): " force_https
    cat > "$conf_file" <<EOF
server {
    listen 443 ssl;
    server_name $domain;
    ssl_certificate $ssl_cert;
    ssl_certificate_key $ssl_key;
    ssl_session_cache shared:SSL:1m;
    ssl_session_timeout  5m;
    ssl_ciphers HIGH:!aNULL:!MD5;
    ssl_prefer_server_ciphers on;
    location / {
        proxy_pass http://127.0.0.1:$port;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF
    if [[ "$force_https" =~ ^[Yy]$ ]]; then
      cat >> "$conf_file" <<EOF
server {
    listen 80;
    server_name $domain;
    return 301 https://$domain\$request_uri;
}
EOF
    else
      cat >> "$conf_file" <<EOF
server {
    listen 80;
    server_name $domain;
    location / {
        proxy_pass http://127.0.0.1:$port;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF
    fi
    echo "已生成HTTPS配置: $conf_file"
    reload_openresty
    return
  fi
  # 非SSL配置
  cat > "$conf_file" <<EOF
server {
    listen 80;
    server_name $domain;
    location / {
        proxy_pass http://127.0.0.1:$port;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF
  echo "已生成配置: $conf_file"
  reload_openresty
}

function add_public_ip_proxy() {
  ensure_vhost_dir
  read -p "请输入站点域名: " domain
  read -p "请输入目标公网IP: " ip
  read -p "请输入目标端口: " port
  conf_file="$VHOST_DIR/$domain.conf"
  if [ -f "$conf_file" ]; then
    echo "该站点已存在配置: $conf_file"
    update_or_add_location "$conf_file" "http://$ip:$port" && reload_openresty
    return
  fi
  read -p "是否开启SSL(https)? (y/N): " enable_ssl
  if [[ "$enable_ssl" =~ ^[Yy]$ ]]; then
    cert1="/etc/letsencrypt/live/$domain/fullchain.pem"
    key1="/etc/letsencrypt/live/$domain/privkey.pem"
    cert2="$HOME/.acme.sh/${domain}_ecc/fullchain.cer"
    key2="$HOME/.acme.sh/${domain}_ecc/$domain.key"
    if [ -f "$cert1" ] && [ -f "$key1" ]; then
      ssl_cert="$cert1"
      ssl_key="$key1"
    elif [ -f "$cert2" ] && [ -f "$key2" ]; then
      ssl_cert="$cert2"
      ssl_key="$key2"
    else
      echo "未检测到 $domain 的SSL证书。"
      echo "请先到'7. 管理SSL证书'模块申请证书，然后再配置反向代理。"
      echo "未能成功检测或申请SSL证书，已中止SSL配置。"
      return
    fi
    read -p "是否开启强制https? (y/N): " force_https
    cat > "$conf_file" <<EOF
server {
    listen 443 ssl;
    server_name $domain;
    ssl_certificate $ssl_cert;
    ssl_certificate_key $ssl_key;
    ssl_session_cache shared:SSL:1m;
    ssl_session_timeout  5m;
    ssl_ciphers HIGH:!aNULL:!MD5;
    ssl_prefer_server_ciphers on;
    location / {
        proxy_pass http://$ip:$port;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF
    if [[ "$force_https" =~ ^[Yy]$ ]]; then
      cat >> "$conf_file" <<EOF
server {
    listen 80;
    server_name $domain;
    return 301 https://$domain\$request_uri;
}
EOF
    else
      cat >> "$conf_file" <<EOF
server {
    listen 80;
    server_name $domain;
    location / {
        proxy_pass http://$ip:$port;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF
    fi
    echo "已生成HTTPS配置: $conf_file"
    reload_openresty
    return
  fi
  # 非SSL配置
  cat > "$conf_file" <<EOF
server {
    listen 80;
    server_name $domain;
    location / {
        proxy_pass http://$ip:$port;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF
  echo "已生成配置: $conf_file"
  reload_openresty
}

function add_domain_proxy() {
  ensure_vhost_dir
  read -p "请输入站点域名: " domain
  read -p "请输入目标域名: " target_domain
  conf_file="$VHOST_DIR/$domain.conf"
  if [ -f "$conf_file" ]; then
    echo "该站点已存在配置: $conf_file"
    update_or_add_location "$conf_file" "http://$target_domain" && reload_openresty
    return
  fi
  read -p "是否开启SSL(https)? (y/N): " enable_ssl
  if [[ "$enable_ssl" =~ ^[Yy]$ ]]; then
    cert1="/etc/letsencrypt/live/$domain/fullchain.pem"
    key1="/etc/letsencrypt/live/$domain/privkey.pem"
    cert2="$HOME/.acme.sh/${domain}_ecc/fullchain.cer"
    key2="$HOME/.acme.sh/${domain}_ecc/$domain.key"
    if [ -f "$cert1" ] && [ -f "$key1" ]; then
      ssl_cert="$cert1"
      ssl_key="$key1"
    elif [ -f "$cert2" ] && [ -f "$key2" ]; then
      ssl_cert="$cert2"
      ssl_key="$key2"
    else
      echo "未检测到 $domain 的SSL证书。"
      echo "请先到'7. 管理SSL证书'模块申请证书，然后再配置反向代理。"
      echo "未能成功检测或申请SSL证书，已中止SSL配置。"
      return
    fi
    read -p "是否开启强制https? (y/N): " force_https
    cat > "$conf_file" <<EOF
server {
    listen 443 ssl;
    server_name $domain;
    ssl_certificate $ssl_cert;
    ssl_certificate_key $ssl_key;
    ssl_session_cache shared:SSL:1m;
    ssl_session_timeout  5m;
    ssl_ciphers HIGH:!aNULL:!MD5;
    ssl_prefer_server_ciphers on;
    location / {
        proxy_pass http://$target_domain;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF
    if [[ "$force_https" =~ ^[Yy]$ ]]; then
      cat >> "$conf_file" <<EOF
server {
    listen 80;
    server_name $domain;
    return 301 https://$domain\$request_uri;
}
EOF
    else
      cat >> "$conf_file" <<EOF
server {
    listen 80;
    server_name $domain;
    location / {
        proxy_pass http://$target_domain;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF
    fi
    echo "已生成HTTPS配置: $conf_file"
    reload_openresty
    return
  fi
  # 非SSL配置
  cat > "$conf_file" <<EOF
server {
    listen 80;
    server_name $domain;
    location / {
        proxy_pass http://$target_domain;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF
  echo "已生成配置: $conf_file"
  reload_openresty
}

function add_static_site() {
  ensure_vhost_dir
  read -p "请输入站点域名: " domain
  root_dir="/var/www/$domain"
  # 自动创建目录并提示
  if [ ! -d "$root_dir" ]; then
    mkdir -p "$root_dir"
    echo "已为你创建静态网页目录：$root_dir"
  else
    echo "静态网页目录已存在：$root_dir"
  fi
  # 询问是否已放入静态网页文件
  while true; do
    read -p "你是否已将静态网页文件放入该目录？[y/n]: " ready_static
    if [[ "$ready_static" =~ ^[Yy]$ ]]; then
      break
    elif [[ "$ready_static" =~ ^[Nn]$ ]]; then
      echo "请将静态网页文件放入 $root_dir 后再继续。"
      add_proxy_menu
      return
    else
      echo "请输入 y 或 n。"
    fi
  done
  conf_file="$VHOST_DIR/$domain.conf"
  if [ -f "$conf_file" ]; then
    echo "该站点已存在配置: $conf_file"
    return
  fi
  read -p "是否开启SSL(https)? (y/N): " enable_ssl
  if [[ "$enable_ssl" =~ ^[Yy]$ ]]; then
    cert1="/etc/letsencrypt/live/$domain/fullchain.pem"
    key1="/etc/letsencrypt/live/$domain/privkey.pem"
    cert2="$HOME/.acme.sh/${domain}_ecc/fullchain.cer"
    key2="$HOME/.acme.sh/${domain}_ecc/$domain.key"
    if [ -f "$cert1" ] && [ -f "$key1" ]; then
      ssl_cert="$cert1"
      ssl_key="$key1"
    elif [ -f "$cert2" ] && [ -f "$key2" ]; then
      ssl_cert="$cert2"
      ssl_key="$key2"
    else
      echo "未检测到 $domain 的SSL证书。"
      echo "请先到'7. 管理SSL证书'模块申请证书，然后再配置反向代理。"
      echo "未能成功检测或申请SSL证书，已中止SSL配置。"
      return
    fi
    read -p "是否开启强制https? (y/N): " force_https
    cat > "$conf_file" <<EOF
server {
    listen 443 ssl;
    server_name $domain;
    ssl_certificate $ssl_cert;
    ssl_certificate_key $ssl_key;
    ssl_session_cache shared:SSL:1m;
    ssl_session_timeout  5m;
    ssl_ciphers HIGH:!aNULL:!MD5;
    ssl_prefer_server_ciphers on;
    root $root_dir;
    index index.html index.htm;
    location / {
        try_files \$uri \$uri/ =404;
    }
}
EOF
    if [[ "$force_https" =~ ^[Yy]$ ]]; then
      cat >> "$conf_file" <<EOF
server {
    listen 80;
    server_name $domain;
    return 301 https://$domain\$request_uri;
}
EOF
    else
      cat >> "$conf_file" <<EOF
server {
    listen 80;
    server_name $domain;
    root $root_dir;
    index index.html index.htm;
    location / {
        try_files \$uri \$uri/ =404;
    }
}
EOF
    fi
    echo "已生成HTTPS配置: $conf_file"
    reload_openresty
    return
  fi
  # 非SSL配置
  cat > "$conf_file" <<EOF
server {
    listen 80;
    server_name $domain;
    root $root_dir;
    index index.html index.htm;
    location / {
        try_files \$uri \$uri/ =404;
    }
}
EOF
  echo "已生成配置: $conf_file"
  reload_openresty
}

function edit_proxy() {
  ensure_vhost_dir
  idx=1
  confs=()
  for conf in $VHOST_DIR/*.conf; do
    [ -e "$conf" ] || continue
    confs+=("$conf")
    idx=$((idx+1))
  done
  read -p "请输入要编辑的站点序号: " site_idx
  site_idx=$((site_idx-1))
  conf_file="${confs[$site_idx]}"
  if [[ -z "$conf_file" || ! -f "$conf_file" ]]; then
    echo "无效序号。"
    return
  fi
  echo "请选择编辑器：1. nano 2. vim"
  read -p "请输入选项: " editor_choice
  if [[ $editor_choice == 1 ]]; then
    nano "$conf_file"
  else
    vim "$conf_file"
  fi
  reload_openresty
}

BACKUP_DIR="$VHOST_DIR/backup"
[ -d "$BACKUP_DIR" ] || mkdir -p "$BACKUP_DIR"

function is_static_site() {
  local conf_file="$1"
  local domain
  domain=$(grep -m1 'server_name' "$conf_file" | awk '{print $2}' | sed 's/;//')
  local root_dir
  root_dir=$(grep -m1 'root /var/www/' "$conf_file" | awk '{print $2}' | sed 's/;//')
  if [[ "$root_dir" == "/var/www/$domain" ]]; then
    echo "$domain"
    return 0
  fi
  return 1
}

function backup_proxy() {
  ensure_vhost_dir
  idx=1
  confs=()
  for conf in $VHOST_DIR/*.conf; do
    [ -e "$conf" ] || continue
    confs+=("$conf")
    idx=$((idx+1))
  done
  read -p "请输入要备份的站点序号: " site_idx
  site_idx=$((site_idx-1))
  conf_file="${confs[$site_idx]}"
  if [[ -z "$conf_file" || ! -f "$conf_file" ]]; then
    echo "无效序号。"
    return
  fi
  server_name=$(grep -m1 'server_name' "$conf_file" | awk '{print $2}' | sed 's/;//')
  backup_file="$BACKUP_DIR/${server_name}_$(date +%Y%m%d%H%M%S).tar.gz"
  static_domain=$(is_static_site "$conf_file")
  tmpdir=$(mktemp -d)
  cp "$conf_file" "$tmpdir/"
  if [[ -n "$static_domain" && -d "/var/www/$static_domain" ]]; then
    cp -a "/var/www/$static_domain" "$tmpdir/"
  fi
  tar -czf "$backup_file" -C "$tmpdir" .
  rm -rf "$tmpdir"
  echo "已备份配置和静态网页目录到: $backup_file"
}

function restore_proxy() {
  ensure_vhost_dir
  echo "========= 备份文件列表 ========="
  idx=1
  backups=()
  for f in $BACKUP_DIR/*.tar.gz; do
    [ -e "$f" ] || continue
    echo "$idx. $(basename "$f")"
    backups+=("$f")
    idx=$((idx+1))
  done
  read -p "请输入要恢复的备份序号: " bak_idx
  bak_idx=$((bak_idx-1))
  bak_file="${backups[$bak_idx]}"
  if [[ -z "$bak_file" || ! -f "$bak_file" ]]; then
    echo "无效序号。"
    return
  fi
  tmpdir=$(mktemp -d)
  tar -xzf "$bak_file" -C "$tmpdir"
  # 还原 conf 文件
  for conf in "$tmpdir"/*.conf; do
    [ -f "$conf" ] && mv "$conf" "$VHOST_DIR/"
  done
  # 还原静态网页目录
  for dir in "$tmpdir"/*; do
    if [ -d "$dir" ]; then
      domain=$(basename "$dir")
      mv "$dir" "/var/www/$domain"
    fi
  done
  rm -rf "$tmpdir"
  echo "已恢复配置和静态网页目录。"
  reload_openresty
}

function delete_proxy() {
  ensure_vhost_dir
  idx=1
  confs=()
  for conf in $VHOST_DIR/*.conf; do
    [ -e "$conf" ] || continue
    confs+=("$conf")
    idx=$((idx+1))
  done
  read -p "请输入要删除的站点序号: " site_idx
  site_idx=$((site_idx-1))
  conf_file="${confs[$site_idx]}"
  if [[ -z "$conf_file" || ! -f "$conf_file" ]]; then
    echo "无效序号。"
    return
  fi
  server_name=$(grep -m1 'server_name' "$conf_file" | awk '{print $2}' | sed 's/;//')
  static_domain=$(is_static_site "$conf_file")
  rm -f "$conf_file"
  echo "已删除: $conf_file"
  if [[ -n "$static_domain" && -d "/var/www/$static_domain" ]]; then
    read -p "检测到静态网页目录 /var/www/$static_domain，是否一并删除？[y/N]: " del_static
    if [[ "$del_static" =~ ^[Yy]$ ]]; then
      rm -rf "/var/www/$static_domain"
      echo "已删除静态网页目录 /var/www/$static_domain"
    else
      echo "已保留静态网页目录 /var/www/$static_domain"
    fi
  fi
  reload_openresty
}

function reload_openresty() {
  if command -v systemctl >/dev/null 2>&1; then
    systemctl reload openresty 2>/dev/null || "$OPENRESTY_BIN" -s reload || true
  else
    "$OPENRESTY_BIN" -s reload || true
  fi
  echo "已重载OpenResty。"
}

function manage_backup() {
  ensure_vhost_dir
  BACKUP_DIR="$VHOST_DIR/backup"
  [ -d "$BACKUP_DIR" ] || mkdir -p "$BACKUP_DIR"
  while true; do
    echo "========= 站点备份管理 ========="
    echo "1. 列出所有备份"
    echo "2. 删除指定备份"
    echo "0. 返回上一级"
    read -p "请输入选项: " bopt
    case $bopt in
      1)
        echo "========= 备份文件列表 ========="
        idx=1
        for f in $BACKUP_DIR/*.tar.gz; do
          [ -e "$f" ] || continue
          echo "$idx. $(basename "$f")"
          idx=$((idx+1))
        done
        ;;
      2)
        echo "========= 备份文件列表 ========="
        idx=1
        files=()
        for f in $BACKUP_DIR/*.tar.gz; do
          [ -e "$f" ] || continue
          echo "$idx. $(basename "$f")"
          files+=("$f")
          idx=$((idx+1))
        done
        read -p "请输入要删除的备份序号: " del_idx
        del_idx=$((del_idx-1))
        del_file="${files[$del_idx]}"
        if [[ -n "$del_file" && -f "$del_file" ]]; then
          rm -f "$del_file"
          echo "已删除: $(basename "$del_file")"
        else
          echo "无效序号。"
        fi
        ;;
      0) break;;
      *) echo "无效选项";;
    esac
    echo "按任意键继续..."; read -n 1
  done
}

case "$1" in
  add) add_proxy_menu;;
  edit) edit_proxy;;
  delete) delete_proxy;;
  backup) backup_proxy;;
  restore) restore_proxy;;
  manage_backup) manage_backup;;
  *)
    echo "用法: $0 [add|edit|delete|backup|restore|manage_backup]"
    ;;
esac