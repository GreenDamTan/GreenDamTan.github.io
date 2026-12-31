# 从安装 ISO 创建 fnOS LiveCD

用 Docker 把本地安装盘或下载地址对应的 ISO 打包成支持 BIOS 和 UEFI 的 LiveCD。
构建机无需安装飞牛。
手工制作步骤见[旧版教程](../index.md)。

**仅在隔离测试网络中启动 LiveCD。**\
成品默认启用 SSH，用户名和密码均为 `root`。
PostgreSQL 监听所有地址，并在已有规则之后追加 `host all all 0.0.0.0/0 trust`。
匹配这条规则的 IPv4 客户端无需密码即可连接数据库。

容器日志第一行显示打包器的构建时间（UTC+08:00）。同一工具镜像多次打包时，这个时间保持不变。
查看已有成品时，可直接打开 ISO 中的 `/boot/grub/repack-build.txt` 核对。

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

工具默认保留安装盘文件主名，将最后的 `.iso` 扩展名替换为 `-live.iso`，扩展名不区分大小写。
打包成功后会替换同名成品和校验文件。
需要保留旧版本时，请先换一个输出目录。

进入输出目录，执行以下命令核对示例成品。
文件名后显示 `OK` 表示校验通过。

```bash
sha256sum -c fnos_Mainland-PE_x86_1.2.1202_3296-live.iso.sha256
```

上面的校验命令对应 CDN 示例。
使用本地安装盘示例时，文件名为 `fnos_Mainland-PE_x86_1.2.1200_3312-live.iso.sha256`。

## 设置输出后缀和压缩方式

`OUTPUT_SUFFIX` 默认是 `-live`，只替换安装盘文件名与 `.iso` 之间的后缀。
例如，使用下面的命令会生成 `fnos_Mainland-PE_x86_1.2.1200_3312-lab.iso` 和对应的校验文件。

```bash
OUTPUT_SUFFIX=-lab COMPRESSION=xz bash build.sh /vol1/iso/fnos_Mainland-PE_x86_1.2.1200_3312.iso /vol1/iso/output
```

使用 Compose 时修改 `environment` 中的同名变量。
直接运行 Docker 时可在镜像名前加 `-e OUTPUT_SUFFIX=-lab -e COMPRESSION=xz`。

| COMPRESSION | SquashFS 参数 | 适用场景 |
| --- | --- | --- |
| `fast` | Zstd 6，128 KiB 块 | 沿用原来的打包参数 |
| `balanced`（默认） | Zstd 6，1 MiB 块 | 兼顾压缩时间和体积 |
| `zstd19` | Zstd 19，1 MiB 块 | 接受更长的打包时间以缩小体积 |
| `xz` | XZ，1 MiB 块，x86 BCJ | 优先缩小体积，要求目标内核支持 SquashFS XZ |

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
使用脚本或 URL 版 Compose 时可设置环境变量 `DOWNLOAD_THREADS`。
直接运行 Docker 时可在镜像名前加 `-e DOWNLOAD_THREADS=16`。
取值范围为 1 到 16，实际并发数取决于下载源和文件大小。

下载文件先存入输出目录的 `.fnos-download.*` 子目录。
下载完成且能读取安装配置后，工具才将文件移到输出目录并使用原文件名。
后续打包失败时仍保留安装盘。下载中断时保留暂存文件及 aria2 进度。
只要输出目录和解码后的 ISO 文件名不变，下次就会尝试续传，可以更换 URL 签名。
实际续传需要服务器支持 HTTP Range。若同名文件的内容已更换，使用新的输出目录。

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
强制中止后，可检查工作区和输出目录下的 `.fnos-repack.*` 和 `.fnos-live.*` 残留目录。需要续传时保留 `.fnos-download.*`。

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
顶部标题第一行显示 fnOS、rootfs 内核和 GRUB 版本，第二行显示打包器构建时间。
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

默认把根目录的更改写入内存，重启后丢失。128 MB 的 GreenDamTan 内存盘每次启动都会重新创建。

**对其他硬盘进行的格式化、建池和文件写入会保留。**

前两项需保留启动介质。

使用 `toRam` 时，运行 `findmnt /run/live/medium` 确认文件系统为 `tmpfs`。
飞牛还可能将光盘挂载到 `/mnt/trim/ext/`。
移除光盘前，请在飞牛中检查外接设备占用并正常弹出。

### 把改动写回分区

准备一个已有的 ext4、Btrfs 或 XFS 分区，给文件系统设置唯一卷标，例如 `FNOS_RW`。
可以用 Ventoy U 盘上另分的分区，也可以用另一块硬盘上的分区。
用 `lsblk -o NAME,FSTYPE,LABEL,PARTLABEL` 查看，填写 `LABEL` 这一列，区分大小写。
卷标可以包含英文字母、数字、点、连字符和下划线。

打包时可以预填卷标。

```bash
PERSISTENCE_LABEL=FNOS_RW bash build.sh "/vol1/iso/fnos.iso" "/vol1/iso/output"
```

直接运行 Docker 时加 `-e PERSISTENCE_LABEL=FNOS_RW`。
用 Compose 或飞牛 Docker 项目时，把环境变量 `PERSISTENCE_LABEL` 填成相同的值。
留空时，仍然可以在启动时指定。

1. 打开 `Advanced Settings` → `Persistence` → `Set filesystem LABEL`，输入卷标并按 Enter。
2. 查看页面底部的分区和内核。按 Esc 返回主菜单，选择任意启动项。
3. 进入系统后用 `findmnt -no OPTIONS /` 检查 `upperdir` 指向 `/run/live/fnos/fnos-live/rw`。
   用 `findmnt /boot` 确认启动文件也在回写分区上。

只想临时用内存时选 `Disable persistence`。下次开机恢复打包时的预设。
找不到分区或有重名时，可以重试或选 `Continue without persistence`。
Linux 挂载失败时按提示输入 `R` 重试或 `M` 使用内存，按 Enter 确认。
如果已经加载了回写盘里的内核，挂载失败后按 `M` 会重启。
重新进入高级设置，选 `Disable persistence`，再从 ISO 内核启动。

使用同一块 U 盘回写时，即使选了 toRam 也要保留 U 盘。

同一个卷标只用一套 `fnos-live/`。换 ISO 后，原来的文件和删除记录继续覆盖新镜像里的内容。
实测换用 1.2.1202 ISO 后，能读回 1.2.1200 的数据，内核日志也出现了 `invalid origin`。
做版本对比时请保留原 ISO 和对应的回写分区副本。

查看系统改动时，根目录的改动在 `rw/`，原始内核和 initramfs 在 `boot/`。
`work/` 由 OverlayFS 管理，`live-boot/` 存放单独生成的 Live 启动副本。

`Boot kernel` 默认选 `Auto`。有可用的 Live 副本时优先用它，否则使用 ISO 内核。
临时选择 `ISO kernel` 只切换内核和 initramfs，仍然使用指定的回写层。

从飞牛 Web 升级时，先备份整个回写分区。安装盘 `1.2.1200_3312` 升级到 `1.2.1202` 时，
实测官方更新缺少新内核包，系统文件已经更新，内核仍是旧版。
[测试记录](tests/README.md#回写与升级测试)里列出了当时的包名和检查方法。

### 高级设置

选中 `Advanced Settings` 并按 Enter。用 ↑ 和 ↓ 移动光标，按 Enter 进入分类或切换当前开关。
切换后光标留在原行，再按一次 Enter 即可撤销。按 Esc 或选择 `Back` 返回上一级。
编号用于对照下表，无需输入。

| 分类 | 编号 |
| --- | --- |
| PCIe / IOMMU / IRQ | 1、2、3、8、10、16–19 |
| CPU / Security | 5、6、7、9、12、20 |
| Display / Intel i915 | 11、13、21、22 |
| Storage / USB / Network | 4、14、15、23 |
| Boot diagnostics | 24、25 |

`[x]` 表示追加参数，`[ ]` 表示省略。第 11 项打开 GuC 选择页。第 17、18 项互斥，后选的生效。

在分类列表按 Esc 或选择 `Back to main menu` 返回主菜单，倒计时停止。
四个启动项共用本次选择。选择 `Reset defaults` 恢复默认，重新启动也会清空设置。

主菜单第五行显示已选参数。内容过长时显示编号或摘要，展开高级页可查看完整的 `Active` 行。

- 选择 `Custom kernel arguments` 输入临时内核参数，例如 `loglevel=7`。用空格分隔，直接回车清除。
  参数追加在末尾，避免与已有开关重复。摘要中的 `K` 表示有自定义参数。
- 选择 `Live medium` 指定 live-boot 优先尝试的 Linux 设备，例如 `/dev/sr1`。直接回车恢复自动匹配。
  默认按本次构建的唯一标识寻找系统。手动指定会跳过该设备的标识匹配，
  只应用于与当前内核和 initramfs 配套的介质。摘要中的 `M` 表示已指定设备。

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
| 16 | `iommu=pt` | 请求 IOMMU 默认直通模式 |
| 17 | `intel_iommu=on` | 启用 Intel IOMMU |
| 18 | `intel_iommu=off` | 关闭 Intel IOMMU |
| 19 | `amd_iommu=off` | 关闭 AMD IOMMU |
| 20 | `intel_idle.max_cstate=1` | 将 intel_idle 可用的空闲状态索引限制为 1 |
| 21 | `i915.enable_psr=0` | 关闭 i915 面板自刷新（PSR） |
| 22 | `i915.enable_dc=0` | 关闭 i915 显示节能状态 |
| 23 | `libata.force=noncq` | 禁用 SATA NCQ |
| 24 | `initcall_debug` | 输出内核初始化调用及耗时 |
| 25 | `ignore_loglevel` | 忽略控制台日志级别限制 |

原 `Compatibility` 参数对应第 1 至 9 项全部勾选。只排查 MSI 问题时可以单独勾选第 10 项。

打包时保留原系统的 `apparmor.service` 设置。第 12 项只影响 LiveCD 本次启动，
与构建容器的 `apparmor:unconfined` 设置相互独立。

### Intel i915 GuC / HuC

进入 `Display / Intel i915`，选中第 11 项并按 Enter。
用 ↑ 和 ↓ 选择模式，按 Enter 确认后自动返回显示设置，按 Esc 保留原值。

| 模式 | 参数 | 作用 |
| --- | --- | --- |
| Default | 省略 | 使用驱动默认值 |
| 0 | `i915.enable_guc=0` | 禁用 GuC 提交和 HuC 加载 |
| 1 | `i915.enable_guc=1` | 请求 GuC 提交 |
| 2 | `i915.enable_guc=2` | 请求 HuC 加载 |
| 3 | `i915.enable_guc=3` | 同时请求两者 |

例如，需要在内存模式下排查 MSI 并启用 GuC 和 HuC 时，在 `PCIe / IOMMU / IRQ` 中勾选第 10 项。
按 Esc 返回分类列表，在 `Display / Intel i915` 的第 11 项选择模式 3。
按两次 Esc 返回主菜单，选择 `FNOS Live toRam DEBUG`。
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
