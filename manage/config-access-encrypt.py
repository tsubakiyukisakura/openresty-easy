#!/usr/bin/env python3
import sys
import subprocess
import shutil
import os
import glob

def ensure_pip():
    if shutil.which('pip3') or shutil.which('pip'):
        return True
    print('未检测到 pip，正在自动安装...')
    try:
        if shutil.which('apt'):
            subprocess.check_call(['apt', 'update'])
            subprocess.check_call(['apt', 'install', '-y', 'python3-pip'])
        elif shutil.which('yum'):
            subprocess.check_call(['yum', 'install', '-y', 'python3-pip'])
        else:
            print('不支持的系统，请手动安装 pip。')
            return False
        return shutil.which('pip3') or shutil.which('pip')
    except Exception as e:
        print('pip 安装失败:', e)
        return False

def ensure_passlib():
    try:
        from passlib.hash import apache_sha512_crypt
        return 'apache_sha512_crypt'
    except ImportError:
        pass
    try:
        from passlib.hash import sha512_crypt
        return 'sha512_crypt'
    except ImportError:
        print('未检测到 passlib，正在自动安装...')
        # 1. 优先用 apt/yum 安装
        try:
            if shutil.which('apt'):
                subprocess.check_call(['apt', 'update'])
                subprocess.check_call(['apt', 'install', '-y', 'python3-passlib'])
            elif shutil.which('yum'):
                subprocess.check_call(['yum', 'install', '-y', 'python3-passlib'])
            # 再次检测
            try:
                from passlib.hash import apache_sha512_crypt
                return 'apache_sha512_crypt'
            except ImportError:
                from passlib.hash import sha512_crypt
                return 'sha512_crypt'
        except Exception as e:
            print('apt/yum 安装 passlib 失败:', e)
        # 2. fallback: pip3 --break-system-packages
        if not ensure_pip():
            print('无法自动安装 pip，请手动安装后重试。')
            return None
        pip_cmd = shutil.which('pip3') or shutil.which('pip')
        try:
            subprocess.check_call([pip_cmd, 'install', '--break-system-packages', 'passlib'])
            try:
                from passlib.hash import apache_sha512_crypt
                return 'apache_sha512_crypt'
            except ImportError:
                from passlib.hash import sha512_crypt
                return 'sha512_crypt'
        except Exception as e:
            print('pip --break-system-packages 安装 passlib 失败:', e)
            return None
    return None

hash_type = ensure_passlib()
if not hash_type:
    print('无法自动安装 passlib，请手动安装后重试。')
    sys.exit(1)
if hash_type == 'apache_sha512_crypt':
    from passlib.hash import apache_sha512_crypt as hash_func
else:
    from passlib.hash import sha512_crypt as hash_func

VHOST_DIR = '/usr/local/openresty/nginx/conf/vhost'
HTPASSWD_SUFFIX = '.htpasswd'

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

# 获取所有可用域名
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
        # print(f'{idx}. {server_name}')  # 移除域名序号输出
        domain_map[str(idx)] = (server_name, conf)
if not domain_map:
    print('未找到任何站点配置。')
    sys.exit(0)

print('1. 密码访问')
print('2. 黑白名单访问')
print('3. 关闭/重置密码访问')
print('4. 关闭/重置黑白名单访问')
enc_mode = input('请选择加密方式: ').strip()
if enc_mode not in {'1','2','3','4'}:
    print('无效选项')
    sys.exit(0)
site_idx = input('请输入要设置的域名序号: ').strip()
if site_idx not in domain_map:
    print('无效序号')
    sys.exit(0)
server_name, conf_file = domain_map[site_idx]
htpasswd_file = os.path.join(VHOST_DIR, f'{server_name}{HTPASSWD_SUFFIX}')

def gen_htpasswd(user, passwd):
    hash = hash_func.hash(passwd)
    return f'{user}:{hash}\n'

if enc_mode == '1':
    # 密码访问
    users = []
    while True:
        user = input('请输入用户名（留空结束）: ').strip()
        if not user:
            break
        passwd = getpass.getpass('请输入密码: ')
        users.append((user, passwd))
    if not users:
        print('未添加任何用户。')
        sys.exit(0)
    with open(htpasswd_file, 'w') as f:
        for user, passwd in users:
            f.write(gen_htpasswd(user, passwd))
    print(f'已生成密码文件: {htpasswd_file}')
    # 插入/更新 nginx 配置
    with open(conf_file, 'r') as f:
        lines = f.readlines()
    new_lines = []
    in_loc = False
    for line in lines:
        if 'location /' in line:
            in_loc = True
            new_lines.append(line)
            new_lines.append(f'        auth_basic "Protected";\n')
            new_lines.append(f'        auth_basic_user_file {htpasswd_file};\n')
            continue
        if in_loc and ('auth_basic' in line or 'auth_basic_user_file' in line):
            continue
        if in_loc and '}' in line:
            in_loc = False
        new_lines.append(line)
    with open(conf_file, 'w') as f:
        f.writelines(new_lines)
    print(f'已为 {server_name} 启用多用户密码访问保护（80/443端口均生效）。')
    reload_openresty()
elif enc_mode == '2':
    print('1. 白名单（只允许这些IP访问）')
    print('2. 黑名单（拒绝这些IP访问）')
    list_mode = input('请选择模式: ').strip()
    ip_list = input('请输入IP（多个用逗号分隔）: ').strip()
    if not ip_list:
        print('未输入IP')
        sys.exit(0)
    ip_rules = ''
    for ip in [i.strip() for i in ip_list.split(',') if i.strip()]:
        if list_mode == '1':
            ip_rules += f'        allow {ip};\n'
        else:
            ip_rules += f'        deny {ip};\n'
    if list_mode == '1':
        ip_rules += '        deny all;\n'
    else:
        ip_rules += '        allow all;\n'
    # 插入/更新 nginx 配置
    with open(conf_file, 'r') as f:
        lines = f.readlines()
    new_lines = []
    in_loc = False
    for line in lines:
        if 'location /' in line:
            in_loc = True
            new_lines.append(line)
            new_lines.append(ip_rules)
            continue
        if in_loc and ('allow' in line or 'deny' in line or 'satisfy' in line):
            continue
        if in_loc and '}' in line:
            in_loc = False
        new_lines.append(line)
    with open(conf_file, 'w') as f:
        f.writelines(new_lines)
    print(f'已为 {server_name} 启用IP访问控制。')
    reload_openresty()
elif enc_mode == '3':
    # 关闭/重置密码访问
    if os.path.exists(htpasswd_file):
        os.remove(htpasswd_file)
    with open(conf_file, 'r') as f:
        lines = f.readlines()
    new_lines = []
    in_loc = False
    for line in lines:
        if 'location /' in line:
            in_loc = True
            new_lines.append(line)
            continue
        if in_loc and ('auth_basic' in line or 'auth_basic_user_file' in line):
            continue
        if in_loc and '}' in line:
            in_loc = False
        new_lines.append(line)
    with open(conf_file, 'w') as f:
        f.writelines(new_lines)
    print(f'已关闭 {server_name} 的密码访问保护。')
    reload_openresty()
elif enc_mode == '4':
    # 关闭/重置黑白名单
    with open(conf_file, 'r') as f:
        lines = f.readlines()
    new_lines = []
    in_loc = False
    for line in lines:
        if 'location /' in line:
            in_loc = True
            new_lines.append(line)
            continue
        if in_loc and ('allow' in line or 'deny' in line or 'satisfy' in line):
            continue
        if in_loc and '}' in line:
            in_loc = False
        new_lines.append(line)
    with open(conf_file, 'w') as f:
        f.writelines(new_lines)
    print(f'已关闭 {server_name} 的IP访问控制。')
    reload_openresty()
