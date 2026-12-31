# fnOS LiveCD 构建与故障排查

## 构建工具镜像

在本目录执行以下命令。
构建镜像时可用 `--build-arg DEBIAN_MIRROR=镜像站地址` 指定 Debian 软件源。
以下示例将工作区放在内存盘，避免占用 Docker 数据盘。
使用默认匿名卷时，去掉 `WORKSPACE=tmpfs`。

```bash
docker build --build-arg REPACK_BUILD_EPOCH="$(date +%s)" -t fnos-live:local .
WORKSPACE=tmpfs REPACK_IMAGE=fnos-live:local bash build.sh /mnt/d/BaiduYunDownload/fnos_Mainland-PE_x86_1.2.1200_3312.iso ./_work/output
```

构建时传入当前 Unix 时间戳，确保即使源码没有变化，发布镜像也会刷新打包器构建时间。
省略 `REPACK_BUILD_EPOCH` 时，Docker 使用该层首次构建的时间，命中缓存会沿用旧值。
容器启动和封装 ISO 均读取镜像内的 `/tools/repack-build.txt`，统一使用 UTC+08:00。

## 内核来源与验收

**只能使用 `trimfs.tgz` 内目标 rootfs 的内核。**
安装 ISO 中用于启动安装器的内核和构建主机的内核均不得用于 LiveCD。
即使版本号相同，也要从目标 rootfs 复制内核文件。

在目标 rootfs 中按同一个版本号匹配以下三项。

- `/boot/vmlinuz-<版本>`
- `/boot/config-<版本>`
- `/lib/modules/<版本>/`

只有唯一匹配时才能继续。
找不到或匹配到多组时，先检查安装盘布局和残留文件，禁止回退到安装器内核。
将选中的内核原样复制到成品的 `/live/vmlinuz`，在目标 rootfs 内为该版本重新生成 initramfs。

验收时分别提取成品的 `/live/vmlinuz` 和原始 `trimfs.tgz` 中的 `./boot/vmlinuz-<版本>`。
用 `cmp` 比对文件内容，启动后再用 `uname -r` 核对实际运行版本。

## 适配新的安装盘

1. 检查 [repack.sh](scripts/repack.sh) 读取的 `config/trimfs.conf`。
   核对 `trimfs.tgz` 的大小和解包后的 `usr/trim/etc/version`。
   解包时保留数字属主，排除模板遗留的 Docker 块设备 `backingFsBlockDev`。
2. 检查 [prepare.sh](scripts/prepare.sh) 能否在目标 rootfs 中唯一配对
   `boot/vmlinuz-*`、`boot/config-*` 和 `lib/modules/` 下的模块目录。
   安装器和目标系统可能使用不同内核，根目录的旧符号链接也可能失效。
3. 核对 [rootfs.sh](scripts/rootfs.sh) 中的服务名、配置文件路径和权限。
   工具清空模板中的 `fstab`，避免挂载制作机器的分区。
   启动后检查 `triminit` 是否将 `trimafs` 挂载到 `/fs`。
4. 在目标系统的 chroot 中生成 initramfs，用 `lsinitramfs` 检查 live-boot 脚本和存储驱动。
   [iso.sh](scripts/iso.sh) 使用同一套参数生成 BIOS 与 UEFI 菜单。
   写入 ISO 后检查两种引导记录，再按 [QEMU 回归步骤](tests/README.md) 验证启动。

## GRUB 引导与高级设置

构建镜像预装 `grub-pc-bin` 和 `grub-efi-amd64-bin`。
BIOS 使用 `cdboot.img` 和独立核心生成 El Torito 引导镜像，使用 `boot_hybrid.img` 支持写盘引导。
UEFI 从追加的 FAT 分区加载 `EFI/BOOT/BOOTX64.EFI`。

每次封装生成一个 UUID。两套引导器按 `.disk/fnos-<UUID>` 定位介质并读取 `boot/grub/grub.cfg`。
内核版本取自准备阶段配对的 rootfs 内核。live-boot 将 initramfs 里的 `conf/uuid.conf`
与介质上的 `.disk/live-uuid` 匹配。追加的 newc 归档需从 4 字节边界开始。
`Live medium` 通过 `live-media=` 优先指定设备，允许绕过自动匹配。

构建工具镜像时，独立的 GCC 构建阶段将 [fnselect.c](templates/fnselect.c) 编译为两套 `fnselect.mod`。
封装时将模块放入 `boot/grub/i386-pc` 和 `boot/grub/x86_64-efi`。
`iso.sh` 用 `msgfmt` 生成只替换 GRUB 文本菜单标题的 `fnos.mo`，在系统和内核版本下方显示打包器构建时间。

进入高级设置时按当前平台加载模块。`fnselect` 逐键读取方向键、Enter 和 Esc，
按页面记录光标位置，通过 `fn_choice` 返回所选项。仅设备路径和自定义参数使用 `read`。
高级设置使用 `source` 执行 `advanced.cfg`，在主菜单环境中保留选择。
每次刷新按编号重建附加参数，GuC、设备和手动参数单独保存。
返回时如有变化，重新读取主菜单以更新第五项的摘要。不写入 `grubenv`。

升级 GRUB 时检查模块调用约定、按键常量和菜单标题原文。
调整交互命令时同步检查 BIOS 精简模块列表。语法检查不能发现运行时缺失的模块，
需在两种固件下实际进入高级设置并核对内核命令行。

## 回写和系统更新

`PERSISTENCE_LABEL` 只写入 GRUB，打包机无需挂载目标盘。
`fnselect.mod` 的 `fnlabel` 枚举分区，精确匹配文件系统卷标。
文件系统回调布局对应 Debian bookworm 的 GRUB 2.06，换 GRUB 时需核对两种架构的 `probe.mod`。
GRUB 把 ext4 显示为 `ext2`。Linux 再用 `blkid -p` 读取每个分区，检查实际类型和唯一性。

`live-hook.sh` 在 live-boot 复制完文件后插入回写调用。
`persistence.sh` 先挂载到 `/run/live/fnos`，检查目录、写入和扩展属性，再建立 OverlayFS。
首次启动从 rootfs 的 `boot.tar` 初始化 `fnos-live/boot`，以后直接挂载该目录。
不把 ISO 版本或介质 UUID 当作回写目录名。

官方升级需要把 `/usr/trim` 移到 `/usr/trim.old`，因此回写时启用 `redirect_dir=on`。
关闭后实测预更新成功，安装 trim 时重命名失败。
换 ISO 会改变下层，旧上层的重定向、删除记录和文件可能与新下层冲突。
做版本对比前请保留原盘，并固定使用同一份 ISO。

### 保护原始文件

- `prepare.sh` 将 live-boot 的 deb 解到 `/usr/local/lib/fnos-live/debs/`，
  不向系统的 `/usr/share/initramfs-tools` 安装 Live 钩子。
- `live-initrd.sh` 在独立挂载命名空间使用模块副本、临时 `/boot` 和临时配置。
  `depmod` 和 `mkinitramfs` 的输出均与系统原件分开。
- `/etc/initramfs/post-update.d/fnos-live` 在系统生成 initramfs 后调用 `publish-kernel.sh`。
  只在回写启动时工作，使用调用方传入的内核版本。新版本号的数字可能更小。
- 在 `fnos-live/live-boot/` 内加锁，检查原件的 SHA256、内核副本、initramfs 组件和模块，
  再写入带独立代次的成对文件。保留旧文件，用同目录重命名切换 `current.cfg`。
  `previous.cfg` 记录上一次发布的代次。两个文件都是 GRUB 环境块。
- GRUB 只读取 `fn_generation`。加载回写盘副本时追加当前 ISO 的 `/live/medium.cpio`，
  使 live-boot 继续按本次介质的 UUID 查找 SquashFS。
  ISO 内核分支要保留字面量 `initrd /live/initrd.img`，Ventoy 需要从配置里找到它。

### Ventoy 普通模式

`fnventoy` 读取 ISO 中 initramfs 的前 2 KiB，检查 Ventoy 引导程序的 `ventoy/init_chain`。
检测对象是正在启动的介质，插着其他 Ventoy U 盘不会触发这条路径。

Ventoy 1.1.12 把 ISO 的 initramfs 包装成 `initrd001`。
从回写盘启动时，GRUB 保留映射 ISO 所需的 Ventoy 文件，再依次拼接介质标记、
`<代次>-ventoy.hdr` 和回写盘的 Live initramfs。
这个 120 字节的 newc 文件头记录副本大小和文件名，让内核解包时用这份副本替换 `initrd001`。
不要改用 GRUB 2.06 的 `newc:` 参数。实测它生成的文件名缺少末尾的空字符，
内核报告 `initramfs name without nulterm`，随后可能继续使用 ISO 里的旧文件。

在回写盘上核对当前副本时执行以下命令。原件清单记录生成副本时的内容，
后续系统更新可能重新生成原件。

```bash
cd /run/live/fnos/fnos-live/live-boot
generation=$(grub-editenv current.cfg list | sed -n 's/^fn_generation=//p')
sha256sum -c "$generation-fnos-live.sha256"
sha256sum -c "$generation-originals.sha256"
```

## 压缩对照

在同一份 1.2.1200_3312 LiveCD 文件树上使用 10 个压缩线程，保留所有文件。
时间只统计 SquashFS 压缩阶段。原 128 KiB 块样本大小为 2,718,384,128 字节。

| 档位 | SquashFS 字节数 | 压缩耗时 |
| --- | ---: | ---: |
| balanced | 2,578,677,760 | 17 秒 |
| zstd19 | 2,369,212,416 | 202 秒 |
| xz | 2,152,800,256 | 389 秒 |

## 已知问题

- `mkinitramfs` 报缺少 `/var/tmp` 时，检查目标系统是否已创建该目录并设置权限为 `1777`。
  WSL 未加载 MD 子系统时，`mdadm` 可能提示无法自动扫描阵列。
  已验证的样本仍能正常启动。
- 如果 SSH 在网络服务初始化后被关闭，检查 `/usr/trim/etc/network_ssh.conf`。
  样本中的网络服务在首次创建此文件时会关闭 SSH，工具提前创建权限为 `0600` 的空文件。
- 如果 `nmbd` 在冷启动时报缺少目录，检查 `/var/log/samba` 和 `/var/cache/samba`。
  如果 `fnvfs` 日志轮转报找不到 `syslog` 账户，检查轮转配置是否使用实际存在的 `root:adm`。

### UEFI 构建机卸载 root/sys 时报 target is busy

在 UEFI 构建机上，普通绑定挂载 `/sys` 后，chroot 内可能看不到 EFI 变量。
fnOS 1.2.1200 的 `mdadm` 钩子会尝试在 `/sys/firmware/efi/efivars` 挂载 `efivarfs`。
如果子挂载仍在，直接卸载父目录就会失败。

在构建容器退出前，用 `findmnt -R "$work/root/sys"` 查看挂载树。
正常流程和异常清理均使用 `umount -R` 卸载工作区内的挂载树。
卸载失败时保留工作区，避免清理仍在挂载的文件系统。

## 已验证的安装盘

### 本地安装盘 1.2.1200

样本为 `fnos_Mainland-PE_x86_1.2.1200_3312.iso`，SHA256 为
`098249356601116fe76668f548955ec192288290464d64a2cd91629534309b18`。

安装器使用 Debian 13，目标系统使用 Debian 12.12。
目标系统残留 `6.12.18-trim` 模块，实际配对的内核为 `6.18.51.c1221-trim`。
成品 `/live/vmlinuz` 与安装包中对应的内核文件 SHA256 一致。

完整打包使用 tmpfs，工作区峰值约 11 GiB。
默认匿名卷和自选目录验证了失败清理与已有文件保留。
URL 下载验证了多连接分段、服务器忽略 Range 时的下载，以及断网复用同名缓存。
缓存命中测试在开始提取系统后停止。

### CDN 安装盘 1.2.1202

样本为 `fnos_Mainland-PE_x86_1.2.1202_3296.iso`，SHA256 为
`554b95449ae7ef8879c2e5d293c695bd7a57550fe130427b8a687b07ba0559bb`。

使用包含 `sign` 和 `t` 的完整 URL 下载，缓存和成品文件名均不含查询参数。
再次打包时复用已下载的安装盘，配对的内核为 `6.18.18.c1274-trim`。
已检查 BIOS 和 UEFI 引导记录，并在 Windows 下核对成品校验文件。
`cmp` 确认两份内核逐字节一致，内核 SHA256 为
`406f96678dea52f2c1c088fc0316e67353d7bb9d85d8cacb7bc215a5ed7f5990`。
