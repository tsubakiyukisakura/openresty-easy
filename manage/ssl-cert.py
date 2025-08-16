#!/usr/bin/env python3
import os
import subprocess
import sys
import time
import glob

SSL_TOOL_FILE = os.path.expanduser('~/.ssl_tool')
VHOST_DIR = '/usr/local/openresty/nginx/conf/vhost'
ACME_SH = os.path.expanduser('~/.acme.sh/acme.sh')

CA_MAP = {
    '1': 'letsencrypt',
    '2': 'zerossl'
}

def detect_nginx_cmd():
    """
    自动检测 openresty/nginx 的可执行路径和启动命令。
    返回可用命令列表。
    """
    candidates = []
    # which 检查
    for cmd in ['openresty', 'nginx']:
        try:
            path = subprocess.check_output(['which', cmd], text=True).strip()
            if path and os.path.isfile(path):
                candidates.append(path)
        except Exception:
            pass
    # 常见绝对路径
    for path in [
        '/usr/local/openresty/nginx/sbin/openresty',
        '/usr/local/openresty/nginx/sbin/nginx',
        '/usr/sbin/openresty',
        '/usr/sbin/nginx',
        '/usr/bin/openresty',
        '/usr/bin/nginx'
    ]:
        if os.path.isfile(path):
            candidates.append(path)
    # systemctl 服务名
    for svc in ['openresty', 'nginx']:
        try:
            ret = subprocess.call(['systemctl', 'status', svc], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if ret == 0:
                candidates.append(f'systemctl start {svc}')
        except Exception:
            pass
    # PATH 里的命令
    candidates += ['openresty', 'nginx']
    return candidates

def ensure_acme_sh():
    if not os.path.isfile(ACME_SH):
        print("未检测到 acme.sh，正在自动安装...")
        subprocess.call("curl https://get.acme.sh | sh", shell=True)
        if not os.path.isfile(ACME_SH):
            print("acme.sh 安装失败，请检查网络或手动安装。")
            return False
    return True

def ensure_certbot():
    if subprocess.call(['which', 'certbot'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) != 0:
        print("未检测到 certbot，正在自动安装...")
        os_release = '/etc/os-release'
        os_id = ''
        if os.path.isfile(os_release):
            with open(os_release) as f:
                for line in f:
                    if line.startswith('ID='):
                        os_id = line.strip().split('=')[1].replace('"','')
                        break
        if os_id in ['ubuntu', 'debian']:
            subprocess.call(['apt', 'update'])
            subprocess.call(['apt', 'install', '-y', 'certbot'])
        elif os_id in ['centos', 'rocky', 'almalinux']:
            subprocess.call(['yum', 'install', '-y', 'certbot'])
        else:
            print("暂不支持该系统自动安装 certbot，请手动安装。")
            return False
        if subprocess.call(['which', 'certbot'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) != 0:
            print("certbot 安装失败，请检查网络或手动安装。")
            return False
    return True

def ensure_socat():
    if subprocess.call(['which', 'socat'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) != 0:
        print("未检测到 socat，正在自动安装...")
        os_release = '/etc/os-release'
        os_id = ''
        if os.path.isfile(os_release):
            with open(os_release) as f:
                for line in f:
                    if line.startswith('ID='):
                        os_id = line.strip().split('=')[1].replace('"','')
                        break
        if os_id in ['ubuntu', 'debian']:
            subprocess.call(['apt', 'update'])
            subprocess.call(['apt', 'install', '-y', 'socat'])
        elif os_id in ['centos', 'rocky', 'almalinux']:
            subprocess.call(['yum', 'install', '-y', 'socat'])
        else:
            print("暂不支持该系统自动安装 socat，请手动安装。")
            return False
        if subprocess.call(['which', 'socat'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) != 0:
            print("socat 安装失败，请检查网络或手动安装。")
            return False
    return True

def ensure_vhost_include():
    nginx_conf = '/usr/local/openresty/nginx/conf/nginx.conf'
    vhost_include = '    include /usr/local/openresty/nginx/conf/vhost/*.conf;'
    try:
        with open(nginx_conf, 'r') as f:
            lines = f.readlines()
        # 删除所有错误位置的 include
        filtered_lines = [line for line in lines if 'include /usr/local/openresty/nginx/conf/vhost/*.conf;' not in line]
        # 找到 http 段的起止
        http_start = -1
        brace_count = 0
        http_end = -1
        for i, line in enumerate(filtered_lines):
            if 'http' in line and '{' in line:
                http_start = i
                brace_count = 1
                for j in range(i+1, len(filtered_lines)):
                    brace_count += filtered_lines[j].count('{')
                    brace_count -= filtered_lines[j].count('}')
                    if brace_count == 0:
                        http_end = j
                        break
                break
        # 只在 http 段最后一个 } 前插入
        if http_start != -1 and http_end != -1:
            result_lines = filtered_lines[:http_end]
            result_lines.append(vhost_include + '\n')
            result_lines += filtered_lines[http_end:]
            with open(nginx_conf, 'w') as f:
                f.writelines(result_lines)
            print('已自动插入 vhost/*.conf include 到 http 段内。')
        else:
            with open(nginx_conf, 'w') as f:
                f.writelines(filtered_lines)
            print('未找到 http 段，未做修改。')
    except Exception as e:
        print(f'自动插入 vhost/*.conf include 失败: {e}')

def select_tool():
    print("请选择证书工具：")
    print("1. certbot (推荐)")
    print("2. acme.sh")
    tool = input("输入选项: ").strip()
    if tool == '1':
        print("已选择 certbot 作为证书工具。")
        with open(SSL_TOOL_FILE, 'w') as f:
            f.write('certbot')
    elif tool == '2':
        print("已选择 acme.sh 作为证书工具。")
        with open(SSL_TOOL_FILE, 'w') as f:
            f.write('acme.sh')
    else:
        print("无效选项")

def get_tool():
    if os.path.exists(SSL_TOOL_FILE):
        with open(SSL_TOOL_FILE) as f:
            return f.read().strip()
    return 'certbot'

def set_acme_ca():
    if not ensure_acme_sh():
        return
    if not ensure_socat():
        return
    print("请选择证书颁发机构（CA）：")
    print("1. Let's Encrypt (letsencrypt.org) - 推荐，稳定快速")
    print("2. ZeroSSL (zerossl.com) - 需要邮箱注册")
    print("0. 返回上一级")
    ca_choice = input("请输入选项: ").strip()
    if ca_choice in CA_MAP:
        ca = CA_MAP[ca_choice]
        subprocess.call([ACME_SH, '--set-default-ca', '--server', ca])
        print(f"✅ 已切换到 {ca}")
        if ca == 'zerossl':
            print("⚠️  注意：ZeroSSL需要邮箱注册，首次申请时会提示输入邮箱。")
    elif ca_choice == '0':
        return
    else:
        print("无效选项")

def kill_80_port_process():
    try:
        out = subprocess.check_output("lsof -i:80 -t || netstat -tlnp | grep ':80' | awk '{print $7}' | cut -d'/' -f1", shell=True, text=True)
        pids = set([pid.strip() for pid in out.split() if pid.strip().isdigit()])
        for pid in pids:
            print(f'强制杀死占用80端口的进程: {pid}')
            subprocess.call(f'kill -9 {pid}', shell=True)
    except Exception as e:
        print(f'检查/释放80端口时出错: {e}')

def stop_nginx_if_needed():
    # 检查80端口是否被nginx占用，若是则自动停止，申请后恢复
    need_restart = False
    try:
        out = subprocess.check_output("ss -lnt | grep ':80 ' || true", shell=True)
        if out.strip():
            # 检查nginx进程
            if subprocess.call(['pgrep', '-x', 'openresty'], stdout=subprocess.DEVNULL) == 0 or \
               subprocess.call(['pgrep', '-x', 'nginx'], stdout=subprocess.DEVNULL) == 0:
                print("检测到Nginx/OpenResty占用80端口，正在临时停止以完成证书申请...")
                subprocess.call('systemctl stop openresty 2>/dev/null || systemctl stop nginx 2>/dev/null || /usr/local/openresty/nginx/sbin/openresty -s stop || nginx -s stop', shell=True)
                need_restart = True
    except Exception as e:
        print(f"检测80端口时出错: {e}")
    if need_restart:
        kill_80_port_process()
    return need_restart

def start_nginx_if_needed(need_restart):
    if need_restart:
        print("正在彻底清理残留 nginx/openresty 进程...")
        subprocess.call("pkill -9 nginx", shell=True)
        subprocess.call("pkill -9 openresty", shell=True)
        print("正在恢复Nginx/OpenResty运行...")
        # 优先用实际可用路径
        cmds = [
            "/usr/local/openresty/bin/openresty",
            "openresty",
            "systemctl start openresty",
            "nginx"
        ]
        for cmd in cmds:
            ret = subprocess.call(cmd, shell=True)
            time.sleep(2)
            # 检查进程
            check = subprocess.call("ps aux | grep -E 'openresty|nginx: master process' | grep -v grep", shell=True)
            if ret == 0 and check == 0:
                print("Nginx/OpenResty已恢复运行。")
                return
        print("❌ Nginx/OpenResty启动失败，请手动检查日志。")

def fix_nginx_cert_paths(domain, cert_type):
    vhost_conf = os.path.join(VHOST_DIR, f'{domain}.conf')
    if not os.path.isfile(vhost_conf):
        print(f"未找到域名 {domain} 的vhost配置文件: {vhost_conf}，请先通过'配置反向代理'功能创建。")
        return False
    if cert_type == 'certbot':
        cert_path = f'/etc/letsencrypt/live/{domain}/fullchain.pem'
        key_path = f'/etc/letsencrypt/live/{domain}/privkey.pem'
    else:
        # 优先ECC
        ecc_dir = os.path.expanduser(f'~/.acme.sh/{domain}_ecc')
        rsa_dir = os.path.expanduser(f'~/.acme.sh/{domain}')
        if os.path.isfile(os.path.join(ecc_dir, 'fullchain.cer')):
            cert_path = os.path.join(ecc_dir, 'fullchain.cer')
            key_path = os.path.join(ecc_dir, f'{domain}.key')
        else:
            cert_path = os.path.join(rsa_dir, 'fullchain.cer')
            key_path = os.path.join(rsa_dir, f'{domain}.key')
    with open(vhost_conf, 'r') as f:
        lines = f.readlines()
    with open(vhost_conf, 'w') as f:
        for line in lines:
            if 'ssl_certificate ' in line:
                f.write(f'    ssl_certificate {cert_path};\n')
            elif 'ssl_certificate_key ' in line:
                f.write(f'    ssl_certificate_key {key_path};\n')
            else:
                f.write(line)
    print(f"已修复 {domain} 的证书路径。")
    return True

def apply_cert():
    tool = get_tool()
    domain = input("请输入要申请证书的域名: ").strip()
    if not domain:
        print("域名不能为空。")
        return
    # 首次开启https时自动检测并插入vhost include
    ensure_vhost_include()
    openresty_start_script = os.path.join(os.path.dirname(__file__), 'toggle-openresty.sh')
    if tool == 'certbot':
        if not ensure_certbot():
            return
        need_restart = stop_nginx_if_needed()
        print("使用 certbot 申请证书...")
        result = subprocess.run([
            'certbot', 'certonly', '--standalone', '-d', domain,
            '--non-interactive', '--agree-tos', '--force-renewal'
        ], capture_output=True, text=True)
        print(result.stdout)
        print(result.stderr)
        if "Could not bind TCP port 80" in result.stderr:
            print("❌ 80端口被其他进程占用，无法自动释放。请手动释放80端口后重试。")
            os.system("lsof -i:80 || netstat -tlnp | grep ':80'")
        else:
            fix_nginx_cert_paths(domain, 'certbot')
        start_nginx_if_needed(need_restart)
        # 证书申请后自动启动OpenResty
        if os.path.isfile(openresty_start_script):
            print("证书申请后自动启动OpenResty...")
            subprocess.call(['bash', openresty_start_script])
    else:
        if not ensure_acme_sh():
            return
        if not ensure_socat():
            return
        print("========= acme.sh 证书管理 =========")
        print("当前CA设置:")
        subprocess.call([ACME_SH, '--info'])
        need_restart = stop_nginx_if_needed()
        print("开始申请证书...")
        acme_cmd = [ACME_SH, '--issue', '--standalone', '-d', domain]
        try:
            result = subprocess.run(acme_cmd, capture_output=True, text=True, timeout=120)
            output = result.stdout + '\n' + result.stderr
            print(output)
            # 检查是否需要 --force
            if 'Domain key exists' in output or 'add --force' in output:
                print("检测到密钥已存在，自动加 --force 重新申请...")
                acme_cmd.append('--force')
                result = subprocess.run(acme_cmd, capture_output=True, text=True, timeout=120)
                output = result.stdout + '\n' + result.stderr
                print(output)
            if 'Skipping. Next renewal time is' in output:
                print("✅ 证书未到期，acme.sh 已自动跳过续签。如需强制续签，请加 --force 选项。")
                force_renew = input("是否现在强制续签？(y/N): ").strip().lower()
                if force_renew == 'y':
                    acme_cmd.append('--force')
                    result = subprocess.run(acme_cmd, capture_output=True, text=True, timeout=120)
                    print(result.stdout + '\n' + result.stderr)
            if 'Please update your account with an email address first' in output:
                email = input("ZeroSSL 需要邮箱注册，请输入邮箱: ").strip()
                subprocess.call([ACME_SH, '--register-account', '-m', email, '--server', 'zerossl'])
                print("ZeroSSL邮箱注册成功，正在重新申请证书...")
                result = subprocess.run(acme_cmd, capture_output=True, text=True, timeout=120)
                print(result.stdout + '\n' + result.stderr)
            ecc_cert = os.path.expanduser(f'~/.acme.sh/{domain}_ecc/fullchain.cer')
            rsa_cert = os.path.expanduser(f'~/.acme.sh/{domain}/fullchain.cer')
            if os.path.isfile(ecc_cert) or os.path.isfile(rsa_cert):
                print("✅ acme.sh证书申请/续期完成，证书已生成。")
                fix_nginx_cert_paths(domain, 'acme')
                # 证书申请后自动启动OpenResty
                if os.path.isfile(openresty_start_script):
                    print("证书申请后自动启动OpenResty...")
                    subprocess.call(['bash', openresty_start_script])
            else:
                print("❌ acme.sh证书申请失败，请检查上方输出和acme.sh日志。\n日志路径: ~/.acme.sh/acme.sh.log")
        except subprocess.TimeoutExpired:
            print("❌ acme.sh 命令执行超时，请检查网络和域名解析。")
        finally:
            start_nginx_if_needed(need_restart)

def revoke_delete_cert():
    tool = get_tool()
    domain = input("请输入要撤销/删除的域名: ").strip()
    if tool == 'certbot':
        if not ensure_certbot():
            return
        subprocess.call(['certbot', 'delete', '--cert-name', domain])
    else:
        if not ensure_acme_sh():
            return
        subprocess.call([ACME_SH, '--remove', '-d', domain])
    print("证书已撤销/删除。")

def renew_cert():
    tool = get_tool()
    if tool == 'certbot':
        if not ensure_certbot():
            return
        subprocess.call(['certbot', 'renew'])
    else:
        if not ensure_acme_sh():
            return
        if not ensure_socat():
            return
        subprocess.call([ACME_SH, '--renew-all'])
    print("已尝试自动续签所有证书。")

def manual_upload():
    domain = input("请输入域名: ").strip()
    cert_path = input("请输入证书文件路径: ").strip()
    key_path = input("请输入私钥文件路径: ").strip()
    vhost_conf = os.path.join(VHOST_DIR, f'{domain}.conf')
    if not os.path.isfile(vhost_conf):
        print(f"未找到该域名的vhost配置文件: {vhost_conf}")
        return
    with open(vhost_conf, 'r') as f:
        lines = f.readlines()
    with open(vhost_conf, 'w') as f:
        for line in lines:
            if 'ssl_certificate ' in line:
                f.write(f'    ssl_certificate {cert_path};\n')
            elif 'ssl_certificate_key ' in line:
                f.write(f'    ssl_certificate_key {key_path};\n')
            else:
                f.write(line)
    print(f"已更新 {domain} 的证书路径。")

def show_sites():
    header="序号  站点                目标端口  类型    状态    HTTPS  证书颁发机构     剩余天数"
    line="======================================================================================="
    print(f"{header}\n{line}")
    idx = 1
    for conf in glob.glob(os.path.join(VHOST_DIR, "*.conf")):
        # 读取 server_name、proxy_pass 等信息，原有 shell 逻辑转为 Python
        server_name = ""
        proxy_pass = ""
        try:
            with open(conf, 'r') as f:
                for line in f:
                    if 'server_name' in line and not server_name:
                        server_name = line.split()[1].replace(';', '')
                    if 'proxy_pass' in line and not proxy_pass:
                        proxy_pass = line.split()[1].replace(';', '')
        except Exception:
            continue
        # 其余变量 type, target_port, status, https, ca, days 可按原有逻辑处理
        # 类型判断
        type = "域名   "
        if proxy_pass == "http://127.0.0.1*":
            type = "本机端口 "
        elif proxy_pass.startswith("http://"):
            if proxy_pass.endswith(":"):
                target_port = proxy_pass[len("http://"):-1]
            else:
                target_port = proxy_pass[len("http://"):].split(":")[0]
        else:
            target_port = "-"

        # 判断端口监听状态
        status = "未监听 "
        if target_port != "-":
            try:
                result = subprocess.run(
                    f"ss -lnt | grep -q ':{target_port} '",
                    shell=True
                )
                if result.returncode == 0:
                    status = "运行中 "
            except Exception:
                status = "未监听 "

        https = "否   "
        ca = "-            "
        days = "-     "
        ssl_cert = ""
        try:
            with open(conf, 'r') as f:
                for line in f:
                    if 'ssl_certificate' in line:
                        ssl_cert = line.split()[1].replace(';', '')
                        break
        except Exception:
            pass

        if ssl_cert and not ssl_cert.startswith('#') and os.path.isfile(ssl_cert):
            https = "是   "
            try:
                issuer = subprocess.check_output(['openssl', 'x509', '-in', ssl_cert, '-noout', '-issuer'], text=True).strip()
                # 只显示 Let's Encrypt 或 ZeroSSL
                if "Let's Encrypt" in issuer or "letsencrypt" in issuer.lower():
                    ca = "Let's Encrypt "
                elif "ZeroSSL" in issuer or "zerossl" in issuer.lower():
                    ca = "ZeroSSL      "
                else:
                    ca = "-            "
                end_date = subprocess.check_output(['openssl', 'x509', '-in', ssl_cert, '-noout', '-enddate'], text=True).strip()
                if end_date:
                    end_ts = int(time.mktime(time.strptime(end_date.split('=')[1], '%b %d %H:%M:%S %Y')))
                    now_ts = int(time.time())
                    if end_ts > now_ts:
                        days = f"{((end_ts - now_ts) // 86400):<6}"
                    else:
                        days = "过期   "
            except Exception:
                pass

        print(f"%-4s %-20s %-8s %-8s %-8s %-6s %-14s %-8s" % (idx, server_name, target_port, type, status, https, ca, days))
        idx += 1
    print(line)

def main_menu():
    while True:
        print("========= SSL证书管理 =========")
        print("1. 选择证书工具（certbot 或 acme.sh）")
        print("2. 申请/续期证书")
        print("3. 撤销并删除证书")
        print("4. 自动续签所有证书")
        print("5. 手动上传/填写证书")
        print("6. 选择证书颁发机构（CA）")
        print("0. 返回上一级")
        choice = input("请输入选项: ").strip()
        if choice == '1':
            select_tool()
        elif choice == '2':
            apply_cert()
        elif choice == '3':
            revoke_delete_cert()
        elif choice == '4':
            renew_cert()
        elif choice == '5':
            manual_upload()
        elif choice == '6':
            set_acme_ca()
        elif choice == '0':
            break
        else:
            print("无效选项")
        input("按任意键继续...")

if __name__ == '__main__':
    main_menu()
