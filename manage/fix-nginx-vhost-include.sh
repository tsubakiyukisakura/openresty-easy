#!/bin/bash

NGINX_CONF="/usr/local/openresty/nginx/conf/nginx.conf"
VHOST_INCLUDE="    include /usr/local/openresty/nginx/conf/vhost/*.conf;"

# 检查是否已包含
if grep -qF "$VHOST_INCLUDE" "$NGINX_CONF"; then
    echo "vhost/*.conf 已经包含，无需修改。"
    exit 0
fi

awk -v inc="$VHOST_INCLUDE" '
BEGIN {in_http=0}
/http[ \t]*{/ {in_http=1}
{
    lines[NR]=$0
}
{if (in_http && /^}/) {http_end=NR; in_http=0}}
END {
    if (http_end) {
        for(i=1;i<http_end;i++) print lines[i]
        print inc
        for(i=http_end;i<=NR;i++) print lines[i]
        print "已自动插入 vhost/*.conf include 到 nginx.conf。" > "/dev/stderr"
    } else {
        for(i=1;i<=NR;i++) print lines[i]
        print "未找到http段，未做修改。" > "/dev/stderr"
    }
}
' "$NGINX_CONF" > "$NGINX_CONF.tmp" && mv "$NGINX_CONF.tmp" "$NGINX_CONF"