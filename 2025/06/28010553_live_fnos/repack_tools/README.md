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
  如需使用传统网卡名称，在高级设置中开启第 4 项 `net.ifnames=0`。

## 启动 LiveCD

传统 BIOS 和关闭 Secure Boot 的 x86_64 UEFI 共用 GRUB 菜单。
用方向键选择，按回车确认。首次进入菜单后等待 5 秒会自动启动第一项。

| 序号 | 启动项 | 用途 |
| --- | --- | --- |
| 1 | FNOS Live | 从介质读取 SquashFS |
| 2 | FNOS Live DEBUG | 从介质读取并输出详细启动日志 |
| 3 | FNOS Live toRam | 复制 SquashFS 到内存后运行 |
| 4 | FNOS Live toRam DEBUG | 在内存中运行并输出详细启动日志 |
| 5 | Advanced Settings | 调整本次启动参数，返回后选择前四项之一 |

所有启动项都将内核日志输出到首个串口（`ttyS0`，115200 波特）和本地屏幕，优先使用本地控制台。
非 DEBUG 启动项保留 `quiet splash`，日志较少。

从控制台查看 DHCP 分配的地址，在浏览器中访问 `http://设备地址:5666/`。

重启后，Live 系统根目录中的更改会丢失，128 MB 的 GreenDamTan 内存盘也会重新创建。

**对其他硬盘进行的格式化、建池和文件写入会保留。**

前两项需保留启动介质。

使用 `toRam` 时，运行 `findmnt /run/live/medium` 确认文件系统为 `tmpfs`。
飞牛还可能将光盘挂载到 `/mnt/trim/ext/`。
移除光盘前，请在飞牛中检查外接设备占用并正常弹出。

### 高级设置

进入 `Advanced Settings` 后输入编号并按回车。第 1 至 10 项和第 12 至 15 项独立切换，`[x]` 表示追加参数，
`[ ]` 表示省略。默认全部不勾选。第 11 项打开 Intel i915 选择页。

输入 `0` 并回车返回主菜单，倒计时停止。四个启动项共用刚才的设置。
可以反复进入修改，输入 `R` 并回车恢复全部默认值。设置只在本次引导中有效，重启后清空。

| 编号 | 内核参数 | 勾选后的作用 |
| --- | --- | --- |
| 1 | `pcie_aspm=off` | 让内核保留固件的 PCIe 链路节能配置 |
| 2 | `intremap=off` | 禁用中断重映射 |
| 3 | `amd_iommu_intr=legacy` | 使用 AMD IOMMU 传统中断模式 |
| 4 | `net.ifnames=0` | 使用 `eth0` 等传统网卡名称 |
| 5 | `split_lock_detect=off` | 关闭分裂锁检测 |
| 6 | `intel_pstate=disable` | 禁用 Intel P-State 调频驱动 |
| 7 | `amd_pstate=disable` | 禁用 AMD P-State 调频驱动 |
| 8 | `nox2apic` | 禁用 x2APIC |
| 9 | `spectre_v2=off` | 关闭 Spectre V2 缓解措施 |
| 10 | `pci=nomsi` | 禁用 PCI MSI |
| 11 | `i915.enable_guc` | 进入 GuC / HuC 选择页，取值见下表 |
| 12 | `apparmor=0` | 仅本次启动关闭内核 AppArmor |
| 13 | `nomodeset` | 禁用内核显示模式设置，用于排查启动黑屏 |
| 14 | `nvme_core.default_ps_max_latency_us=0` | 默认关闭 NVMe 自主电源状态转换（APST），用于排查掉盘 |
| 15 | `usbcore.autosuspend=-1` | 默认关闭 USB 自动休眠，用于排查空闲后设备掉线 |

原 `Compatibility` 参数对应第 1 至 9 项全部勾选。只排查 MSI 问题时可以单独勾选第 10 项。

打包时保留原系统的 `apparmor.service` 设置。第 12 项只影响 LiveCD 本次启动，
与构建容器的 `apparmor:unconfined` 设置相互独立。

### Intel i915 GuC / HuC

在第 11 项中输入下表的选项并回车，选择后自动返回高级设置。
这里的 `0` 表示禁用，恢复默认请用 `D`。

| 输入 | 参数 | 作用 |
| --- | --- | --- |
| D | 省略 | 使用驱动默认值 |
| 0 | `i915.enable_guc=0` | 禁用 GuC 提交和 HuC 加载 |
| 1 | `i915.enable_guc=1` | 请求 GuC 提交 |
| 2 | `i915.enable_guc=2` | 请求 HuC 加载 |
| 3 | `i915.enable_guc=3` | 同时请求两者 |

例如，需要在内存模式下排查 MSI 并启用 GuC 和 HuC 时，依次输入 `10`、`11`、`3`、`0`，
每次输入后按回车，最后选择 `FNOS Live toRam DEBUG`。
启动后用 `cat /proc/cmdline` 核对传入的参数。实际启用情况取决于 Intel GPU、驱动和固件。

### 基础启动参数

四项均使用 `boot=live modprobe.blacklist=pcspkr console=ttyS0,115200 console=tty0`。
以下参数与高级设置叠加。

| 启动项 | 追加参数 |
| --- | --- |
| FNOS Live | `quiet splash panic=5` |
| FNOS Live DEBUG | `debug=1 panic=0` |
| FNOS Live toRam | `toram=filesystem.squashfs quiet splash panic=5` |
| FNOS Live toRam DEBUG | `toram=filesystem.squashfs debug=1 panic=0` |

有关内核选择、已验证的安装盘和已知问题，请参阅[构建与故障排查](DEVELOPMENT.md)。
虚拟机启动与检查步骤见 [QEMU 回归测试](tests/README.md)。
