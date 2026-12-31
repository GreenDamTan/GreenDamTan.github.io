# 在 Windows 上运行 QEMU 回归测试

准备 Python 3、Paramiko 和带 EDK II 固件及用户态网络的 Windows QEMU。
默认安装目录为 `C:\Program Files\qemu`，可用 `QEMU_DIR` 覆盖。
虚拟机使用 4 核、8 GiB 内存，默认使用 TCG。
可用 `--accel whpx` 切换加速方式。
建议一次只启动一台。

## 启动测试机

在 `repack_tools/` 目录下打开 PowerShell，执行以下命令。
若成品保存在其他目录，请修改 `$iso`。

```powershell
$iso = '_work/output/fnos_Mainland-PE_x86_1.2.1200_3312-live.iso'
python tests/vm.py $iso --disk
```

- 默认从 BIOS 启动，测试 UEFI 时在启动命令末尾加 `--uefi`。
- `--disk` 创建或复用 32 GiB 的稀疏 qcow2 文件，退出后保留数据。
  不要接入物理盘。
- 默认工作目录为 `_work/qemu/0/`，串口输出在 `serial.log`。
  设置 `FNOS_VM_SLOT` 可切换编号。
  默认编号 0 使用原端口。
  并行运行时，为额外实例指定正整数编号。
  启动、监视器和探测脚本使用相同的编号。
- 虚拟机后台运行。
  用 `python tests/vm.py --monitor "screendump screen.png -f png"` 查看屏幕。
  在菜单倒计时内用 `python tests/vm.py --monitor "sendkey down"` 下移，按需重复，
  再用 `python tests/vm.py --monitor "sendkey ret"` 确认。

## 验证 GRUB 菜单

分别检查 BIOS 和 UEFI 的[四个启动项和高级设置](../README.md)。
确认顶部标题显示 fnOS 和 rootfs 内核版本，第一项仅显示 `FNOS Live`。
核对标题第二行的打包器构建时间与容器日志首行、ISO 中的 `/boot/grub/repack-build.txt` 一致。
首次进入等待 5 秒，确认自动启动第一项。其他测试在倒计时内操作。

1. 依次选择四种启动方式，核对 `/proc/cmdline` 与[基础参数表](../README.md)。
   四项均应包含 `console=ttyS0,115200 console=tty0`，默认不追加高级设置中的参数。
2. 选中第五项并按 Enter，再按 Enter 进入首个分类。
   用监视器发送四次 `sendkey down` 选中第 10 项，再发送 `sendkey ret`。
   检查勾选状态和光标位置，重复按 Enter 确认开关可反复切换。
   用 `sendkey up` 上移，发送两次 `sendkey esc` 返回主菜单，等待超过 5 秒，确认不会自动启动。
3. 重进高级页核对勾选状态。在 `Display / Intel i915` 选中第 11 项，依次验证 0、1、2、3 和 Default。
   按 Esc 取消选择应保留原模式。选择 `Reset defaults` 清空所有设置，重启后也应为默认值。
4. 用第 1、4、10 项和 GuC 模式 3 启动，确认仅追加一次
   `pcie_aspm=off pci=nomsi net.ifnames=0 i915.enable_guc=3`。
   在没有 Intel GPU 的虚拟机中只验证参数传递。实机还需核对 i915 加载日志和固件状态。
5. 在 `PCIe / IOMMU / IRQ` 分类先选 17，再选 18，确认仅保留 `intel_iommu=off`。
   用 `Custom kernel arguments` 输入 `loglevel=7`，返回主菜单核对摘要。
   再用 `Reset defaults` 清空，确认不再追加任何参数。
6. 同时挂载两张不同构建的光盘，从第二张启动 DEBUG，核对串口中的 `matches_uuid` 和实际挂载设备。
   用 `Live medium` 手动指定设备时，应先尝试该设备。

除了虚拟光驱，还要将同一 ISO 作为只读原始磁盘接到虚拟 USB 控制器上测试直写引导，
再把 ISO 作为文件复制进 Ventoy 测试盘验证。两种方式都不应同时挂载虚拟光驱。
Ventoy 还需检查 `/run/live/medium` 的实际来源。

## 等待服务就绪并检查

服务端口绑定在本机 `127.0.0.1`。
额外实例从编号 1 开始，每增加一个编号，本机端口增加 1000。

| FNOS_VM_SLOT | SSH | PostgreSQL | Web |
| --- | --- | --- | --- |
| 未设置或 0 | 22 | 5432 | 5666 |
| 1 | 20022 | 20543 | 20566 |
| 2 | 21022 | 21543 | 21566 |

默认实例使用原端口。
端口被占用时启动失败，可查看工作目录中的 `qemu.log`。

TCG 启动可能需要数分钟。
默认地址为 `http://127.0.0.1:5666/`。
等到对应的 Web 地址可以访问后，再运行探测脚本。
按实际启动方式追加 `--uefi`、`--toram` 或两者。

```powershell
python tests/probe.py
```

探测脚本检查 HTTP、数据库免密查询、SSH 密码登录、Live 挂载、内存盘和核心服务，并列出失败单元。
验收 Web 初始化和建池时，使用获授权的一次性管理员，仅选择 32 GiB 测试盘，确认能创建存储空间并读写文件。

只在已确认 `/run/live/medium` 为 `tmpfs` 的虚拟机上测试强制弹出只读光盘。
执行以下命令，确认 `live` 显示 `[not inserted]` 后，按原参数再次运行探测脚本。

```powershell
python tests/vm.py --monitor "eject -f live"
python tests/vm.py --monitor "info block"
```

完成测试并同步数据后，退出虚拟机。

```powershell
python tests/vm.py --monitor "quit"
```

## 回写与升级测试

把虚拟磁盘、安装盘和输出放到 `_work/persistence/`。
下面的命令假定 `ext4.raw` 已经分区，第一分区是卷标为 `FNOS_RW` 的 ext4 文件系统。
同样准备 Btrfs、XFS 测试盘，每次只接一块，重名测试时接两块。

```powershell
$iso = "_work/persistence/fnos_Mainland-PE_x86_1.2.1200_3312-live.iso"
python tests/vm.py $iso --persistence-disk _work/persistence/ext4.raw
python tests/vm.py $iso --uefi --persistence-disk _work/persistence/btrfs.raw
python tests/vm.py $iso --persistence-disk _work/persistence/xfs.raw
python tests/vm.py _work/persistence/v.img --ventoy
```

每条启动命令单独运行，关机后再启动下一台。Ventoy 测试盘是可写的整盘镜像，
第一分区放 ISO，第三分区做回写。不要把主机物理盘传给 QEMU。

1. 留空卷标，检查根的 `upperdir` 在内存。指定卷标后检查 `findmnt /` 和 `findmnt /boot`。
   写入测试文件，正常关机，再从同一块盘启动，检查文件内容。
2. 指定不存在的卷标、接入两块同名分区，分别测试重试和仅本次内存启动。
   测试挂载失败时可在临时分区上将 `fnos-live` 建成同名普通文件。
3. 在独立测试盘上调用 `/etc/initramfs/post-update.d/fnos-live "$(uname -r)"`，
   核对生成前后 `/boot` 和模块索引的 SHA256。重启时检查 `/proc/cmdline` 中
   `BOOT_IMAGE` 指向 `live-boot/`。再测试临时选用 ISO 内核。
4. 实际升级时先初始化并正常关机，冻结原盘。创建一个以该盘为 backing file 的 qcow2，
   给启动命令加 `--online-update`，在飞牛 Web 的“更新和还原”中检查并安装。
   该参数只放开测试机的 QEMU 用户网络出站，端口仍绑定本机回环。
5. 检查 `journalctl -b -t trim-update`、`/var/log/dpkg.error.log`、`/boot` 和 `live-boot/`。
   完成后核对 Web 版本、`uname -r`、模块目录、服务、测试文件以及原件清单。
   仅看到新版版本号或同一内核的 Live 副本不能算跨内核成功。

### 重复生成 Live 副本

在打包工具目录下运行以下命令。脚本在临时容器中解开 Live ISO，生成两套副本，
再故意移走临时系统里的 Live 钩子，让第三次构建失败。
检查当前记录、上一套记录和官方原件。退出容器时丢弃临时文件。

```bash
iso="$PWD/_work/persistence/fnos_Mainland-PE_x86_1.2.1202_3296-live.iso"
docker run --rm --network none --cap-add SYS_ADMIN \
    --security-opt apparmor=unconfined --tmpfs /scratch:exec,size=16g \
    -v "$iso:/live.iso:ro" -v "$PWD/tests:/tests:ro" \
    --entrypoint bash "${REPACK_IMAGE:-makedie/fnos:repack-livecd-tools}" /tests/check-publication.sh
```

### 2026-12-31 回写实测

- Windows QEMU TCG，BIOS + ext4、UEFI + Btrfs、BIOS + XFS 均挂载并在重启后读回测试文件。
  BIOS 缺盘和 UEFI 两个分区同名均停在选择页。
- Ventoy 1.1.12 普通模式，BIOS 从 `/dev/mapper/ventoy` 读 ISO，在同盘 `/dev/sda3` 写入。
  使用 ISO 内核，换 UEFI 读回原文件。
  另一次用最终 ISO 在 BIOS 下从 Btrfs 加载回写副本。串口同时显示
  `/dev/mapper/ventoy` 和该副本独有的挂载参数，证明启动时使用了配套的 initramfs。
- 重新打包后，GRUB 手填卷标能读回 XFS 旧数据。UEFI 留空卷标时，即使接着有回写数据的盘也使用内存。
  `toRam DEBUG` 临时选 ISO 内核后，介质为 tmpfs，Btrfs 回写照常挂载。
  用同名普通文件阻止回写目录创建，按 R 重试后仍报错，按 M 进入内存系统。
- Btrfs 单独验证了副本构建和 UEFI Auto 启动。原始启动文件和模块索引校验一致。
  对最终 ISO 解出的系统在 Docker tmpfs 中连续生成两套启动副本，核对当前及上一代内容。
  再在临时副本里移走 Live 钩子，确认生成失败后两份记录均未变化。
  对照生成前的 SHA256 清单，1.2.1200 的 3867 个文件和 1.2.1202 的 3869 个文件均一致。
- 用已初始化的 1.2.1200 回写盘创建 `swap-1202.qcow2`，保持卷标不变。
  使用 1.2.1202 ISO 从 UEFI 启动，实际内核和模块为 `6.18.18.c1274-trim`。
  原有主机名、测试文件和 Web 登录有效，SSH、PostgreSQL、trim_nginx 正常运行。
  `/boot` 四份原件哈希仍与 1.2.1200 相同。未安装更新包。
  串口记录了 OverlayFS 的 `invalid origin`，涉及 PostgreSQL 和飞牛的配置文件。
  nut-server 启动失败。未清洗回写层或重建用户数据。
- 从 `swap-1202.qcow2` 再派生 `swap-web.qcow2`，用 BIOS 重启后进入 Web 检查更新。
  页面显示 1.2.1202 已是最新版本。通过 Web 安装了 12 月安全与稳定更新，
  随后显示暂无可用更新。启动目录的四个文件哈希与安装前相同，
  没有发布新的内核副本。这项补丁没有触发跨内核升级。
  从补丁安装后的盘派生 `recheck-web.qcow2` 再用 UEFI 启动，
  Web 仍显示已是最新版本、12 月补丁已安装、暂无可用更新。
  实际引导路径为 `/live/vmlinuz`，运行 `6.18.18.c1274-trim`，
  `live-boot/` 为空，回写盘中四份原始启动文件的 SHA256 与补丁前一致。
- 安装盘 `1.2.1200_3312` 在线升级到 `1.2.1202` 未通过。
  启用目录重定向后，官方程序成功安装 trim 和新头文件，但安装
  `linux-modules-trim-6.18.18.c1274-trim` 时缺少 `linux-image-6.18.18.c1274-trim`。
  Web 重试仍只提供模块包，原始 `/boot` 四个文件哈希未变。
  `/usr/trim/etc/version` 已写入 1.2.1202，但仍运行 `6.18.51.c1221-trim`。
  保留 `ext4.raw`、`before-update.qcow2` 和 `after-update.qcow2` 的完整依赖链。
  最后一块盘是升级失败的现场。
- 使用以失败盘为基础的 `post-check.qcow2` 启动，能进入 Web 桌面，用户文件仍在。
  SSH、PostgreSQL 和 trim_nginx 已运行。PostgreSQL 仅监听回环地址，
  docker 和 nut-server 启动失败。以上为升级中断后的状态，未修改回写内容进行修复。

## 已验证范围

### 2026-12-31 引导与压缩

使用已有 1.2.1200_3312 LiveCD 的文件树、内核和 initramfs 重新封装，未从原安装盘全流程构建。
以下各组在 Windows QEMU TCG 中均已进入 systemd 启动阶段。

| 固件 | 构建 | 验证内容 |
| --- | --- | --- |
| BIOS | balanced | 两张虚拟光盘并存，自动跳过旧盘，匹配第二张的 UUID |
| UEFI | zstd19 | 通过 M 指定 `/dev/sr0`，启用第 24 项 |
| BIOS | xz | 自动匹配介质并挂载 XZ 压缩的 SquashFS |
| UEFI | balanced | toRam DEBUG 完成复制，17 和 18 号互斥，22 号参数生效 |

以上仅验证引导和参数传递。此次未重新验证 Ventoy、物理设备和系统服务。

### GRUB 高级设置

2026-12-30 使用已有 1.2.1200_3312 LiveCD 的内核、initramfs 和 SquashFS 重建引导层。
以下测试在 Windows QEMU TCG 上进行，未重新解包安装盘。

| 介质 | 固件 | 启动项 | 高级设置 |
| --- | --- | --- | --- |
| 光驱 | BIOS | DEBUG | 第 1、4、10 项，GuC 3 |
| 光驱 | UEFI | 默认倒计时 | 默认 |
| USB 直写 | BIOS | toRam DEBUG | GuC 1 |
| USB 直写 | UEFI | toRam | 默认 |
| Ventoy 1.1.12 普通模式 | BIOS | DEBUG | 第 1 项开关两次，GuC 2 |
| Ventoy 1.1.12 普通模式 | UEFI | DEBUG | GuC 0 |

六组均核对了内核命令行、Web、SSH、PostgreSQL、内存盘和 Live 挂载。
USB 直写两组的介质挂载类型均为 `tmpfs`，Ventoy 两组均从 `/dev/mapper/ventoy` 读取。
BIOS 光驱和 UEFI 直写两组的 `nmbd` 冷启动报 `protocol`，手动重启该服务后复测通过。

另检查了重复进入、无效输入、重置和重启清空。未验证物理机或 i915 固件实际加载。

### 早期平铺菜单

2026-12-16 使用 Windows QEMU TCG 分批测试了[样本安装盘](../DEVELOPMENT.md)生成的 LiveCD。
本机 WHPX 曾在启动时停顿，改用 TCG 后完成以下四组测试。

| 编号 | 固件 | 菜单 | 验证结果 |
| --- | --- | --- | --- |
| 0 | BIOS | 默认 | 从 ISO 读取，完成 Web 初始化和建盘后复测通过 |
| 1 | UEFI | DEBUG nomsi | 从 ISO 读取，内核命令行含 pci=nomsi，检查通过 |
| 2 | BIOS | toram DEBUG | 确认 tmpfs 并弹盘，Web 就绪后检查通过 |
| 3 | UEFI | toram | 确认 tmpfs 并弹盘，检查通过 |

四组均通过 DHCP、Web、SSH、PostgreSQL 免密查询、内存盘和核心服务检查。
未配置 UPS 时，`nut-server.service` 报告没有设备定义。

BIOS 默认模式下通过 Web 创建了 Basic 单盘 ext4 存储空间。
确认 `/vol1` 挂载选项包含 `trimacl` 和 `prjquota`，并完成了临时文件的写入、同步、读回与删除。
另在修复 Samba 目录前的构建上验证了重启后 `/etc` 下的临时标记消失。

2026-12-17 对 1.2.1200 的容器打包与 URL 下载版本检查了 BIOS 和 UEFI 引导记录。
这些构建未重新运行上述四组测试。

### 1.2.1202 公开 CDN 样本

使用 BIOS 默认模式启动，运行内核为 `6.18.18.c1274-trim`。
已通过本机 22、5432 和 5666 端口分别验证 SSH 登录、PostgreSQL 免密查询和 Web 访问。

首次探测时 `nmbd` 启动失败，systemd 记录的结果为 `protocol`。
手动重启该服务后探测通过，冷启动失败原因尚未确定。
本次未验证 UEFI 实际启动、内存启动或物理机。
