#!/usr/bin/env python3
import os
import sys
import glob
import re
import subprocess

VHOST_DIR = '/usr/local/openresty/nginx/conf/vhost'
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

def list_sites():
    confs = sorted(glob.glob(os.path.join(VHOST_DIR, '*.conf')))
    domain_map = {}
    for idx, conf in enumerate(confs, 1):
        server_name = ''
        with open(conf) as f:
            for line in f:
                if 'server_name' in line:
                    server_name = line.split()[1].replace(';', '')
                    break
        if server_name:
            domain_map[str(idx)] = (server_name, conf)
    return domain_map

def gen_hotlink_conf(referers):
    return (
        '    # 防盗链配置\n'
        '    location ~* \\.(gif|jpg|jpeg|png|bmp|swf|flv|mp4|ico|webp)$ {\n'
        f'        valid_referers {referers};\n'
        '        if ($invalid_referer) {\n'
        '            return 403;\n'
        '        }\n'
        '    }\n'
    )

def add_hotlink(conf_file, referers):
    with open(conf_file, 'r') as f:
        lines = f.readlines()
    new_lines = []
    in_server = False
    inserted = False
    for line in lines:
        new_lines.append(line)
        if re.match(r'\s*server\s*{', line):
            in_server = True
        if in_server and 'server_name' in line and not inserted:
            new_lines.append(gen_hotlink_conf(referers))
            inserted = True
        if in_server and '}' in line:
            in_server = False
    with open(conf_file, 'w') as f:
        f.writelines(new_lines)
    print('已添加防盗链配置。')

def remove_hotlink(conf_file):
    with open(conf_file, 'r') as f:
        lines = f.readlines()
    new_lines = []
    in_hotlink = False
    brace_count = 0
    for line in lines:
        if not in_hotlink and '# 防盗链配置' in line:
            in_hotlink = True
            # 统计本行大括号
            brace_count += line.count('{')
            brace_count -= line.count('}')
            continue
        if in_hotlink:
            brace_count += line.count('{')
            brace_count -= line.count('}')
            # 只要还在 hotlink 块内就跳过
            if brace_count <= 0 and '}' in line:
                in_hotlink = False
            continue
        new_lines.append(line)
    with open(conf_file, 'w') as f:
        f.writelines(new_lines)
    print('已删除防盗链配置。')

def show_hotlink(conf_file):
    with open(conf_file, 'r') as f:
        lines = f.readlines()
    in_server = False
    for line in lines:
        if re.match(r'\s*server\s*{', line):
            in_server = True
        if in_server and '# 防盗链配置' in line:
            print(''.join(lines[lines.index(line):lines.index(line)+8]))
            return
        if in_server and '}' in line:
            in_server = False
    print('未检测到防盗链配置。')

def main():
    domain_map = list_sites()
    if not domain_map:
        print('未找到任何站点配置。')
        sys.exit(0)
    # 不再输出站点序号和域名列表
    site_idx = input('请输入站点序号: ').strip()
    if site_idx not in domain_map:
        print('无效序号')
        sys.exit(0)
    server_name, conf_file = domain_map[site_idx]
    print('1. 添加防盗链')
    print('2. 删除防盗链')
    print('3. 查看当前防盗链配置')
    op = input('请选择操作: ').strip()
    if op == '1':
        referers = input('请输入referer白名单（如 none blocked 域名1 域名2 ...）: ').strip() or 'none blocked'
        add_hotlink(conf_file, referers)
        reload_openresty()
    elif op == '2':
        remove_hotlink(conf_file)
        reload_openresty()
    elif op == '3':
        show_hotlink(conf_file)
    else:
        print('无效操作')

if __name__ == '__main__':
    main()
