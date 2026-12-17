# 从安装 ISO 创建 fnOS LiveCD

用 Docker 把本地安装盘或下载地址对应的 ISO 打包成支持 BIOS 和 UEFI 的 LiveCD。
构建机无需安装飞牛。
手工制作步骤见[旧版教程](../index.md)。

**仅在隔离测试网络中启动 LiveCD。**\
成品默认启用 SSH，用户名和密码均为 `root`。
PostgreSQL 监听所有地址，并在已有规则之后追加 `host all all 0.0.0.0/0 trust`。
匹配这条规则的 IPv4 客户端无需密码即可连接数据库。

## 内核来源

**LiveCD 必须使用安装盘内 `trimfs.tgz` 所含目标系统（rootfs）的内核。**
禁止使用安装 ISO 中启动安装器的内核，也不能使用构建主机的内核。
工具从 rootfs 的 `/boot` 选择内核，配对同版本的配置和模块，再生成 LiveCD 的 initramfs。

## 准备环境

使用运行 Linux 容器的 x86_64 Docker 主机。
Windows 用户可以在已配置 Docker 的 WSL 中执行 Bash 命令。
示例中的文件和目录均位于 Docker 主机上，使用 WebUI 时也要填写该主机上的路径。

工具镜像自带脚本、引导模板和依赖。
首次使用或更新时可执行以下命令，离线主机可提前导入镜像。

```bash
docker pull makedie/fnos:repack-livecd-tools
```

容器需要在 chroot 环境中挂载文件系统。
示例授予容器 `SYS_ADMIN` 并解除该容器的 AppArmor 限制。
请使用可信的安装盘和自定义文件。

按下表为示例版本预留空间。
工作区和输出目录在同一块盘时，需要合计两处的用量。

| 位置 | 建议可用空间 | 用途 |
| --- | --- | --- |
| 工作区 | 16 GiB | 默认使用 Docker 数据盘上的匿名卷 |
| 输出目录，使用本地 ISO | 3 GiB | 存放 LiveCD 和校验文件 |
| 输出目录，使用 URL | 7 GiB | 同时存放安装盘缓存、LiveCD 和校验文件 |

## 选择一种打包方式

### 使用脚本

在 [build.sh](build.sh) 所在目录运行。
第一个参数填本地 ISO 路径或下载地址。
第二个参数指定输出目录，省略时使用脚本所在目录下的 `_work/output/`。

读取本地安装盘时，脚本将文件只读挂载到容器，并禁用容器网络。

```bash
bash build.sh "/mnt/d/BaiduYunDownload/fnos_Mainland-PE_x86_1.2.1200_3312.iso" "./_work/output"
```

从 URL 下载时，脚本会先查找输出目录中的同名安装盘。

```bash
bash build.sh 'https://iso.liveupdate.fnnas.com/x86_64/trim/fnos_Mainland-PE_x86_1.2.1202_3296.iso?sign=09ea645356adf3e6f9c82c4592dae675&t=1797478565' /vol1/iso/output
```

### 使用 Docker WebUI 或 Compose

1. 根据输入来源选择 [本地 ISO 配置](docker-compose.yml) 或 [URL 下载配置](docker-compose.url.yml)，
   将文件内容粘贴到 WebUI 的 Compose 项目中。
2. 在项目环境变量中设置 `INPUT_ISO` 和 `OUTPUT_DIR`。
   前者填安装盘绝对路径或下载地址，后者填输出目录绝对路径。
   也可以直接修改 YAML 中的示例值。
   本地配置需保留 `&iso` 和 `*iso`。
3. 部署项目并查看日志。
   容器输出 SHA256 后以状态码 0 退出，表示打包成功。

使用 Compose 命令行时，在 YAML 所在目录选择下列命令之一。

```bash
INPUT_ISO=/vol1/iso/fnos_Mainland-PE_x86_1.2.1200_3312.iso OUTPUT_DIR=/vol1/iso/output docker compose run --rm repack
```

```bash
INPUT_ISO='https://iso.liveupdate.fnnas.com/x86_64/trim/fnos_Mainland-PE_x86_1.2.1202_3296.iso?sign=09ea645356adf3e6f9c82c4592dae675&t=1797478565' OUTPUT_DIR=/vol1/iso/output docker compose -f docker-compose.url.yml run --rm repack
```

### 直接使用 Docker

无需下载仓库。
在 Bash 中运行以下任一命令。
使用本地文件时，将 `iso` 和 `out` 改成实际路径。

```bash
iso='/vol1/iso/fnos_Mainland-PE_x86_1.2.1200_3312.iso'; out='/vol1/iso/output'; test -f "$iso" && docker run --rm --network none --cap-add SYS_ADMIN --security-opt apparmor=unconfined --tmpfs /tmp:exec,size=512m -e INPUT_ISO="$iso" -v "$iso:/source.iso:ro" -v "$out:/output" makedie/fnos:repack-livecd-tools
```

使用下载地址时，修改 `INPUT_ISO` 和挂载到 `/output` 的目录。

```bash
docker run --rm --cap-add SYS_ADMIN --security-opt apparmor=unconfined --tmpfs /tmp:exec,size=512m -e INPUT_ISO='https://iso.liveupdate.fnnas.com/x86_64/trim/fnos_Mainland-PE_x86_1.2.1202_3296.iso?sign=09ea645356adf3e6f9c82c4592dae675&t=1797478565' -v /vol1/iso/output:/output makedie/fnos:repack-livecd-tools
```

查看用法和示例可执行 `bash build.sh --help` 或 `docker run --rm makedie/fnos:repack-livecd-tools --help`。

## 校验成品

工具保留安装盘文件主名，将最后的 `.iso` 扩展名替换为 `-live.iso`，扩展名不区分大小写。
打包成功后会替换同名成品和校验文件。
需要保留旧版本时，请先换一个输出目录。

进入输出目录，执行以下命令核对示例成品。
文件名后显示 `OK` 表示校验通过。

```bash
sha256sum -c fnos_Mainland-PE_x86_1.2.1202_3296-live.iso.sha256
```

上面的校验命令对应 CDN 示例。
使用本地安装盘示例时，文件名为 `fnos_Mainland-PE_x86_1.2.1200_3312-live.iso.sha256`。

## 管理下载缓存

示例 CDN 使用 `sign` 防刷。
下载时请保留完整地址，并在 Bash 中用引号包住 URL，避免 `&` 被解释成后台执行符。
即使 `sign` 或 `t` 发生变化，工具仍会复用输出目录中的同名 ISO。

URL 路径的最后一段应为 ISO 文件名。
工具解码文件名中的百分号编码，忽略查询参数和片段。
输出目录中已有同名安装盘时，工具直接复用，不访问下载源。

不同来源的同名文件会命中同一份缓存。
需要重新下载时，先移走原安装盘。

内置的 aria2 默认最多使用 8 个连接。
使用脚本或 URL 版 Compose 时可设置环境变量 `DOWNLOAD_THREADS`，

直接运行 Docker 时可在镜像名前加 `-e DOWNLOAD_THREADS=16`。
取值范围为 1 到 16，实际并发数取决于下载源和文件大小。

下载文件先存入输出目录的 `.fnos-download.*` 子目录。
下载完成且能读取安装配置后，工具才将文件移到输出目录并使用原文件名。
后续打包失败时仍保留安装盘，未完成的临时下载不会被复用。

## 选择工作区

默认无需配置。
自选存储时将其挂载到 `/scratch`，并确认可用空间、Linux 文件权限、符号链接和执行权限。
使用 Compose 时，在配置中取消所需挂载行的注释。
每次只启用一种工作区挂载。

| 工作区 | `build.sh` 命令前缀 | `docker run` 参数 |
| --- | --- | --- |
| 默认匿名卷 | 省略 | 省略 |
| 自选卷 | `WORKSPACE=fnos-work` | `-v fnos-work:/scratch` |
| 自选目录 | `WORKSPACE=/vol1/work` | `-v /vol1/work:/scratch` |
| 内存盘 | `WORKSPACE=tmpfs` | `--tmpfs /scratch:exec,size=16g` |

选择 tmpfs 时需为工作区、压缩进程和系统留足内存。
这里的选择与 LiveCD 启动时是否使用 `toram` 相互独立。

工具退出时清理本次创建的 `.fnos-repack.*` 工作子目录。
使用 `--rm` 时，Docker 会在移除容器时回收匿名卷。
强制中止后，可检查工作区和输出目录下的 `.fnos-repack.*`、`.fnos-download.*` 和 `.fnos-live.*` 残留目录。

## 添加自定义文件

使用脚本时，在脚本旁创建 `overlay/`，按目标系统的根目录布局放置文件。
直接运行 Docker 时，在镜像名前加 `-v /vol1/overlay:/tools/overlay:ro`。
工具会在生成 initramfs 前复制这些文件。
请勿提交本地定制文件。

- 固件放在 `overlay/usr/lib/firmware/`。
- 内核模块放在对应版本的目录，例如 `overlay/usr/lib/modules/6.18.51.c1221-trim/updates/`。
- 网卡命名可提供 `overlay/etc/systemd/network/99-default.link`。
  默认引导参数包含 `net.ifnames=0`。

## 启动 LiveCD

使用传统 BIOS 或关闭 Secure Boot 的 x86_64 UEFI，选择光驱启动。
两种固件的菜单顺序相同，等待 5 秒后自动进入第一项。

| 序号 | 启动项 | 用途 |
| --- | --- | --- |
| 1 | FNOS Live | 从介质读取 SquashFS，写入内存 |
| 2 | FNOS Live DEBUG | 用默认硬件参数查看详细启动日志 |
| 3 | FNOS Live Compatibility | 使用旧教程的硬件兼容参数 |
| 4 | FNOS Live Compatibility DEBUG | 调试兼容模式 |
| 5 | FNOS Live Compatibility DEBUG nomsi | 调试兼容模式并禁用 PCI MSI |
| 6 | FNOS Live toRam | 复制 SquashFS 到内存后运行 |
| 7 | FNOS Live toRam DEBUG | 在内存中调试默认配置 |
| 8 | FNOS Live toRam Compatibility | 在内存中运行兼容模式 |
| 9 | FNOS Live toRam Compatibility DEBUG | 在内存中调试兼容模式 |
| 10 | FNOS Live toRam Compatibility DEBUG nomsi | 在内存中调试兼容模式并禁用 PCI MSI |

所有启动项都将内核日志输出到首个串口（`ttyS0`，115200 波特）和本地屏幕，优先使用本地控制台。
普通启动保留 `quiet splash`，需要详细日志时选择对应的 `DEBUG` 项。

默认配置使用系统的网卡命名规则。若启动遇到硬件兼容问题，可尝试 `Compatibility`。
该模式恢复 `eth0` 等传统网卡命名，调整中断和 CPU 调频设置，并关闭 Spectre V2 缓解措施。

从控制台查看 DHCP 分配的地址，在浏览器中访问 `http://设备地址:5666/`。

重启后，Live 系统根目录中的更改会丢失，128 MB 的 GreenDamTan 内存盘也会重新创建。

**对其他硬盘进行的格式化、建池和文件写入会保留。**

普通模式需保留启动介质。

使用 `toRam` 时，运行 `findmnt /run/live/medium` 确认文件系统为 `tmpfs`。
飞牛还可能将光盘挂载到 `/mnt/trim/ext/`。
移除光盘前，请在飞牛中检查外接设备占用并正常弹出。

### 启动参数对照

表中五列依次对应菜单第 1 至 5 项。第 6 至 10 项沿用对应列的参数，另加 `toram=filesystem.squashfs`。
✓ 表示传入该参数，— 表示省略。普通启动和普通 DEBUG 均沿用内核默认的 PCIe ASPM 策略。

| 内核参数 | 普通 | 普通 DEBUG | 兼容 | 兼容 DEBUG | 兼容 DEBUG nomsi |
| --- | --- | --- | --- | --- | --- |
| `boot=live` | ✓ | ✓ | ✓ | ✓ | ✓ |
| `modprobe.blacklist=pcspkr` | ✓ | ✓ | ✓ | ✓ | ✓ |
| `console=ttyS0,115200` | ✓ | ✓ | ✓ | ✓ | ✓ |
| `console=tty0` | ✓ | ✓ | ✓ | ✓ | ✓ |
| `quiet` | ✓ | — | ✓ | — | — |
| `splash` | ✓ | — | ✓ | — | — |
| `panic=5` | ✓ | — | ✓ | — | — |
| `debug=1` | — | ✓ | — | ✓ | ✓ |
| `panic=0` | — | ✓ | — | ✓ | ✓ |
| `pcie_aspm=off` | — | — | ✓ | ✓ | ✓ |
| `intremap=off` | — | — | ✓ | ✓ | ✓ |
| `amd_iommu_intr=legacy` | — | — | ✓ | ✓ | ✓ |
| `net.ifnames=0` | — | — | ✓ | ✓ | ✓ |
| `split_lock_detect=off` | — | — | ✓ | ✓ | ✓ |
| `intel_pstate=disable` | — | — | ✓ | ✓ | ✓ |
| `amd_pstate=disable` | — | — | ✓ | ✓ | ✓ |
| `nox2apic` | — | — | ✓ | ✓ | ✓ |
| `spectre_v2=off` | — | — | ✓ | ✓ | ✓ |
| `pci=nomsi` | — | — | — | — | ✓ |

有关内核选择、已验证的安装盘和已知问题，请参阅[构建与故障排查](DEVELOPMENT.md)。
虚拟机启动与检查步骤见 [QEMU 回归测试](tests/README.md)。
