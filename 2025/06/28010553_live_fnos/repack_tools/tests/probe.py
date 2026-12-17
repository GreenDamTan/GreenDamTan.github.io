"""检查 tests/vm.py 启动的本地虚拟机。依赖 Paramiko。"""
import argparse
import socket
import struct
import sys
from urllib.request import urlopen

import paramiko
from vm import pg_port, ssh_port, web_port


def check_database():
    # PostgreSQL v3 启动报文不提供密码。AuthenticationOk 后再执行一条查询。
    with socket.create_connection(("127.0.0.1", pg_port), 10) as sock:
        def send(data):
            sock.sendall(struct.pack("!I", len(data) + 4) + data)

        def read_until_ready():
            rows = []
            while True:
                kind = stream.read(1)
                if not kind:
                    raise RuntimeError("数据库断开连接")
                size, = struct.unpack("!I", stream.read(4))
                data = stream.read(size - 4)
                if kind == b"E":
                    raise RuntimeError(data)
                if kind == b"R" and data != bytes(4):
                    raise RuntimeError("数据库请求认证")
                if kind == b"D":
                    rows.append(data[6:].decode())
                if kind == b"Z":
                    return rows

        with sock.makefile("rb") as stream:
            send(b"\x00\x03\x00\x00user\0postgres\0database\0postgres\0\0")
            read_until_ready()
            sock.sendall(b"Q")
            send(b"SELECT current_user\0")
            if read_until_ready() != ["postgres"]:
                raise RuntimeError("数据库查询结果异常")
    print("PostgreSQL 免密查询通过")


def check_guest(uefi, toram):
    with paramiko.SSHClient() as client:
        client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
        client.connect("127.0.0.1", ssh_port, "root", "root", timeout=15,
                       allow_agent=False, look_for_keys=False)
        script = r"""
set -eu
uname -r
cat /proc/cmdline
ip -br -4 address
lsblk -do NAME,SIZE,MODEL
findmnt -n -o TARGET,SOURCE,FSTYPE /fs
test "$(findmnt -n -o FSTYPE /fs)" = trimafs
test "$(findmnt -n -o FSTYPE /)" = overlay
lsblk -bndo SIZE,MODEL | grep -E '134217728 +GreenDamTan'
systemctl is-enabled --quiet ssh
for unit in ssh trim_init trim_main postgresql@15-main trim_nginx nmbd; do
    printf '%s ' "$unit"
    systemctl is-active "$unit"
done
for unit in docker dsmgr apparmor; do
    if systemctl is-enabled --quiet "$unit"; then echo "仍启用 $unit"; exit 1; fi
done
systemctl --failed --no-pager
"""
        script += "test -d /sys/firmware/efi\n" if uefi else "test ! -d /sys/firmware/efi\n"
        if toram:
            script += "grep -qw toram=filesystem.squashfs /proc/cmdline\n"
            script += 'test "$(findmnt -n -o FSTYPE /run/live/medium)" = tmpfs\n'
        else:
            script += 'test "$(findmnt -n -o FSTYPE /run/live/medium)" = iso9660\n'
        _, out, err = client.exec_command(script, timeout=40)
        print(out.read().decode(errors="replace"))
        print(err.read().decode(errors="replace"), file=sys.stderr)
        if out.channel.recv_exit_status():
            raise RuntimeError("来宾检查失败")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--uefi", action="store_true")
    parser.add_argument("--toram", action="store_true")
    options = parser.parse_args()
    with urlopen(f"http://127.0.0.1:{web_port}/", timeout=15) as page:
        print("Web", page.status, len(page.read()), "bytes")
    check_database()
    check_guest(options.uefi, options.toram)
