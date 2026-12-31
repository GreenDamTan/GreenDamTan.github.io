"""Windows 上运行隔离的 fnOS LiveCD 测试机。"""
import argparse
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import time

base = Path(__file__).resolve().parents[1] / "_work"
slot = int(os.environ.get("FNOS_VM_SLOT", "0"))
offset = slot * 1000
ssh_port, pg_port, web_port = (22, 5432, 5666) if slot == 0 else (
    19022 + offset, 19543 + offset, 19566 + offset
)
work = base / "qemu" / str(slot)
qemu = Path(os.environ.get("QEMU_DIR", r"C:\Program Files\qemu"))
work.mkdir(parents=True, exist_ok=True)


def monitor(command):
    with socket.create_connection(("127.0.0.1", 19444 + offset), timeout=8) as conn:
        f = conn.makefile("r", encoding="utf-8")
        assert "QMP" in json.loads(f.readline())
        for name, args in [("qmp_capabilities", {}),
                           ("human-monitor-command", {"command-line": command})]:
            conn.sendall(json.dumps({"execute": name, "arguments": args}).encode() + b"\n")
            while True:
                msg = json.loads(f.readline())
                if "event" not in msg:
                    break
            if "error" in msg:
                raise RuntimeError(msg)
        return msg["return"]


def start(opts):
    iso = Path(opts.iso).resolve()
    if not iso.is_file():
        raise FileNotFoundError(iso)
    exe = qemu / "qemu-system-x86_64.exe"
    accel = "whpx,kernel-irqchip=off" if opts.accel == "whpx" else "tcg"
    args = [exe, "-accel", accel, "-smp", "4", "-m", "8192",
            "-display", "none", "-serial", "file:serial.log",
            "-qmp", f"tcp:127.0.0.1:{19444+offset},server=on,wait=off",
            "-boot", "order=d", "-drive", f"file={iso},media=cdrom,id=live,readonly=on",
            "-netdev", f"user,id=n,restrict=on,hostfwd=tcp:127.0.0.1:{ssh_port}-:22,"
            f"hostfwd=tcp:127.0.0.1:{pg_port}-:5432,hostfwd=tcp:127.0.0.1:{web_port}-:5666",
            "-device", "e1000,netdev=n"]
    if opts.accel == "tcg":
        args += ["-cpu", "max"]
    if opts.uefi:
        share = qemu / "share"
        shutil.copyfile(share / "edk2-i386-vars.fd", work / "vars.fd")
        args += ["-machine", "q35", "-drive",
                 f"if=pflash,format=raw,readonly=on,file={share / 'edk2-x86_64-code.fd'}",
                 "-drive", "if=pflash,format=raw,file=vars.fd"]
    if getattr(opts, "online_update", False):
        net = args.index("-netdev") + 1
        args[net] = args[net].replace("restrict=on,", "")
    if getattr(opts, "ventoy", False):
        idx = args.index("order=d")
        args[idx:idx+3] = ["order=c", "-device", "qemu-xhci", "-drive",
                           f"if=none,file={iso},format=raw,id=usb",
                           "-device", "usb-storage,drive=usb,bootindex=1"]
    for image in getattr(opts, "persistence_disk", []):
        path = Path(image).resolve()
        if not path.is_file() or path.suffix not in (".raw", ".qcow2"):
            raise ValueError(f"请选择测试用的 .raw 或 .qcow2 分区盘镜像 {path}")
        args += ["-drive", f"file={path},if=virtio,format={path.suffix[1:]}"]
    if opts.disk:
        if not (work / "data.qcow2").exists():
            subprocess.run([qemu / "qemu-img.exe", "create", "-f", "qcow2",
                            "data.qcow2", "32G"], cwd=work, check=True)
        args += ["-drive", "file=data.qcow2,format=qcow2,if=virtio,cache=writeback"]
    with (work / "qemu.log").open("w") as log:
        p = subprocess.Popen(args, cwd=work, stdout=log, stderr=log,
                             creationflags=subprocess.CREATE_NO_WINDOW)
    print("PID", p.pid, flush=True)
    time.sleep(1)
    if p.poll() is not None:
        raise RuntimeError((work / "qemu.log").read_text(errors="replace"))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("iso", nargs="?")
    parser.add_argument("--uefi", action="store_true")
    parser.add_argument("--disk", action="store_true")
    parser.add_argument("--persistence-disk", action="append", default=[],
                        help="带文件系统卷标的测试盘，可重复指定")
    parser.add_argument("--ventoy", action="store_true", help="将输入当作可写的 Ventoy USB 测试盘镜像")
    parser.add_argument("--online-update", action="store_true", help="允许测试机通过 QEMU 用户网络联网更新")
    parser.add_argument("--accel", choices=["whpx", "tcg"], default="tcg")
    parser.add_argument("--monitor")
    options = parser.parse_args()
    if options.monitor:
        print(monitor(options.monitor))
    elif options.iso:
        start(options)
    else:
        parser.error("请输入 ISO 路径或 --monitor 命令")
