#!/usr/bin/env python3
import os
import sys
import glob
import re
import subprocess

VHOST_DIR = '/usr/local/openresty/nginx/conf/vhost'
NGINX_MAIN_CONF = '/usr/local/openresty/nginx/conf/nginx.conf'

# 自动检测 reload 命令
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

def ensure_zones(req_limit, conn_limit):
    # 检查主配置文件 http{} 内是否有 limit_req_zone/limit_conn_zone，没有则插入
    with open(NGINX_MAIN_CONF, 'r') as f:
        lines = f.readlines()
    has_req = any('limit_req_zone' in l for l in lines)
    has_conn = any('limit_conn_zone' in l for l in lines)
    if has_req and has_conn:
        return
    # 插入到 http { 后面
    new_lines = []
    inserted = False
    for line in lines:
        new_lines.append(line)
        if not inserted and re.match(r'\s*http\s*{', line):
            new_lines.append(f'    # 流量限制区域定义\n')
            new_lines.append(f'    limit_req_zone $binary_remote_addr zone=req_limit_per_ip:10m rate={req_limit}r/s;\n')
            new_lines.append(f'    limit_conn_zone $binary_remote_addr zone=conn_limit_per_ip:10m;\n')
            inserted = True
    with open(NGINX_MAIN_CONF, 'w') as f:
        f.writelines(new_lines)

def gen_rate_limit_conf(req_limit, conn_limit, body_size):
    burst = 10 if req_limit <= 5 else 20
    return (
        f'    # 流量限制配置\n'
        f'    client_max_body_size {body_size}k;\n'
        f'    limit_req zone=req_limit_per_ip burst={burst} nodelay;\n'
        f'    limit_conn conn_limit_per_ip {conn_limit};\n'
        f'    limit_req_status 429;\n'
        f'    limit_conn_status 429;\n'
    )

def add_rate_limit(conf_file, req_limit, conn_limit, body_size):
    with open(conf_file, 'r') as f:
        lines = f.readlines()
    # 查找server块
    new_lines = []
    in_server = False
    inserted = False
    for line in lines:
        new_lines.append(line)
        if re.match(r'\s*server\s*{', line):
            in_server = True
        if in_server and 'server_name' in line and not inserted:
            # 插入流量限制配置
            new_lines.append(gen_rate_limit_conf(req_limit, conn_limit, body_size))
            inserted = True
        if in_server and '}' in line:
            in_server = False
    with open(conf_file, 'w') as f:
        f.writelines(new_lines)
    print('已添加流量限制配置。')

def remove_rate_limit(conf_file):
    with open(conf_file, 'r') as f:
        lines = f.readlines()
    new_lines = []
    in_server = False
    skip = False
    for line in lines:
        if re.match(r'\s*server\s*{', line):
            in_server = True
        if in_server and '# 流量限制配置' in line:
            skip = True
            continue
        if skip and ('limit_req' in line or 'limit_conn' in line or 'client_max_body_size' in line or 'limit_req_status' in line or 'limit_conn_status' in line):
            continue
        if skip and not any(x in line for x in ['limit_req', 'limit_conn', 'client_max_body_size', 'limit_req_status', 'limit_conn_status']):
            skip = False
        new_lines.append(line)
        if in_server and '}' in line:
            in_server = False
    with open(conf_file, 'w') as f:
        f.writelines(new_lines)
    print('已删除流量限制配置。')

def show_rate_limit(conf_file):
    with open(conf_file, 'r') as f:
        lines = f.readlines()
    in_server = False
    for line in lines:
        if re.match(r'\s*server\s*{', line):
            in_server = True
        if in_server and '# 流量限制配置' in line:
            print(''.join(lines[lines.index(line):lines.index(line)+6]))
            return
        if in_server and '}' in line:
            in_server = False
    print('未检测到流量限制配置。')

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
    print('1. 添加流量限制')
    print('2. 删除流量限制')
    print('3. 查看当前流量限制')
    op = input('请选择操作: ').strip()
    if op == '1':
        req_limit = input('请输入每秒最大请求数(默认5): ').strip() or '5'
        conn_limit = input('请输入最大并发连接数(默认10): ').strip() or '10'
        body_size = input('请输入最大上传体积(kB, 默认1024): ').strip() or '1024'
        ensure_zones(req_limit, conn_limit)
        add_rate_limit(conf_file, int(req_limit), int(conn_limit), int(body_size))
        reload_openresty()
    elif op == '2':
        remove_rate_limit(conf_file)
        reload_openresty()
    elif op == '3':
        show_rate_limit(conf_file)
    else:
        print('无效操作')

if __name__ == '__main__':
    main() 