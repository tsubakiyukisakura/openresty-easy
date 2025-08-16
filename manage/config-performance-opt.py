#!/usr/bin/env python3
import os
import sys
import glob
import re
import subprocess

VHOST_DIR = '/usr/local/openresty/nginx/conf/vhost'
NGINX_MAIN_CONF = '/usr/local/openresty/nginx/conf/nginx.conf'
RELOAD_CMDS = [
    ['openresty', '-s', 'reload'],
    ['nginx', '-s', 'reload'],
    ['systemctl', 'reload', 'openresty'],
    ['systemctl', 'reload', 'nginx'],
]
def reload_openresty():
    for cmd in RELOAD_CMDS:
        try:
            result = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            if result.returncode == 0:
                print('已重载OpenResty/Nginx。')
                return
        except Exception:
            continue
    print('OpenResty/Nginx重载失败，请手动检查。')

def toggle_gzip():
    with open(NGINX_MAIN_CONF, 'r') as f:
        lines = f.readlines()
    found = False
    for i, line in enumerate(lines):
        if re.match(r'\s*gzip\s+on;', line):
            lines[i] = re.sub(r'on;', 'off;', line)
            found = True
            print('已关闭 Gzip 压缩。')
            break
        elif re.match(r'\s*gzip\s+off;', line):
            lines[i] = re.sub(r'off;', 'on;', line)
            found = True
            print('已开启 Gzip 压缩。')
            break
    if not found:
        # 插入到 http { 后
        for i, line in enumerate(lines):
            if re.match(r'\s*http\s*{', line):
                lines.insert(i+1, '    gzip on;\n    gzip_types text/plain text/css application/json application/javascript text/xml application/xml application/xml+rss text/javascript;\n    gzip_min_length 1k;\n    gzip_comp_level 2;\n')
                print('已开启 Gzip 压缩。')
                break
    with open(NGINX_MAIN_CONF, 'w') as f:
        f.writelines(lines)
    reload_openresty()

def toggle_static_cache():
    vhost_files = sorted(glob.glob(os.path.join(VHOST_DIR, '*.conf')))
    if not vhost_files:
        print('未找到任何站点配置文件。')
        return
    domains = []
    for conf in vhost_files:
        domain = os.path.basename(conf).replace('.conf', '')
        domains.append((domain, conf))
    sel = input('请输入要操作的站点序号: ').strip()
    try:
        idx = int(sel)
        if idx < 1 or idx > len(domains):
            print('无效序号。')
            return
    except Exception:
        print('无效输入。')
        return
    conf = domains[idx-1][1]
    with open(conf, 'r') as f:
        lines = f.readlines()
    found = False
    new_lines = []
    removed = False
    for line in lines:
        if not found and '# 静态缓存配置' in line:
            found = True
            removed = True
            continue  # 跳过注释行
        if found:
            if '}' in line:
                found = False
            continue  # 跳过整个 location 块
        new_lines.append(line)
    if removed:
        print(f'已关闭 {conf} 的静态文件缓存。')
    else:
        inserted = False
        for i, line in enumerate(new_lines):
            if re.match(r'\s*server\s*{', line):
                new_lines.insert(i+1, '    # 静态缓存配置\n    location ~* \\.(jpg|jpeg|png|gif|ico|css|js|woff|woff2|ttf|svg|webp)$ {\n        expires 30d;\n        add_header Cache-Control "public, no-transform";\n    }\n')
                inserted = True
                print(f'已开启 {conf} 的静态文件缓存。')
                break
        if not inserted:
            print(f'未找到 {conf} 的 server {{，未插入静态缓存配置。')
    with open(conf, 'w') as f:
        f.writelines(new_lines)
    reload_openresty()

def toggle_http2():
    vhost_files = sorted(glob.glob(os.path.join(VHOST_DIR, '*.conf')))
    if not vhost_files:
        print('未找到任何站点配置文件。')
        return
    domains = []
    for conf in vhost_files:
        domain = os.path.basename(conf).replace('.conf', '')
        domains.append((domain, conf))
    sel = input('请输入要操作的站点序号: ').strip()
    try:
        idx = int(sel)
        if idx < 1 or idx > len(domains):
            print('无效序号。')
            return
    except Exception:
        print('无效输入。')
        return
    conf = domains[idx-1][1]
    with open(conf, 'r') as f:
        lines = f.readlines()
    new_lines = []
    changed = False
    for line in lines:
        if 'listen 443 ssl http2;' in line:
            new_lines.append(line.replace('listen 443 ssl http2;', 'listen 443 ssl;'))
            changed = True
            print(f'已关闭 {conf} 的 HTTP/2。')
        elif 'listen 443 ssl;' in line and 'http2' not in line:
            new_lines.append(line.replace('listen 443 ssl;', 'listen 443 ssl http2;'))
            changed = True
            print(f'已开启 {conf} 的 HTTP/2。')
        else:
            new_lines.append(line)
    if not changed:
        print(f'{conf} 未检测到 listen 443 ssl 配置，未做修改。')
    with open(conf, 'w') as f:
        f.writelines(new_lines)
    reload_openresty()

def toggle_keepalive():
    with open(NGINX_MAIN_CONF, 'r') as f:
        lines = f.readlines()
    found = False
    for i, line in enumerate(lines):
        if re.match(r'\s*keepalive_timeout\s+[0-9]+;', line):
            lines[i] = '    keepalive_timeout 0;\n'
            found = True
            print('已关闭 keepalive。')
            break
    if not found:
        # 插入到 http { 后
        for i, line in enumerate(lines):
            if re.match(r'\s*http\s*{', line):
                lines.insert(i+1, '    keepalive_timeout 65;\n')
                print('已开启 keepalive。')
                break
    with open(NGINX_MAIN_CONF, 'w') as f:
        f.writelines(lines)
    reload_openresty()

def main():
    while True:
        print('========= 性能优化 =========')
        print('1. 开启/关闭 Gzip 压缩')
        print('2. 开启/关闭静态文件缓存')
        print('3. 开启/关闭 HTTP/2')
        print('4. 开启/关闭 keepalive 设置')
        print('0. 返回上一级')
        perfopt = input('输入选项: ').strip()
        if perfopt == '1':
            toggle_gzip()
        elif perfopt == '2':
            toggle_static_cache()
        elif perfopt == '3':
            toggle_http2()
        elif perfopt == '4':
            toggle_keepalive()
        elif perfopt == '0':
            break
        else:
            print('无效选项')
        input('按任意键继续...')

if __name__ == '__main__':
    main()
