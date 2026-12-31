#!/bin/bash
set -euo pipefail
root=$work/root
cd "$root"
kernels=()
for image in boot/vmlinuz-*; do
    k=${image#boot/vmlinuz-}
    if [[ -f $image && -d lib/modules/$k && -f boot/config-$k ]]; then
        kernels+=("$k")
    fi
done
[[ ${#kernels[@]} == 1 ]] || { echo "无法唯一配对内核和模块：${kernels[*]}"; exit 1; }
kernel=${kernels[0]}
echo "目标内核 $kernel"
printf '%s\n' "$kernel" >"$work/kernel"
if [[ ${COMPRESSION:-balanced} == xz ]]; then
    grep -qx CONFIG_SQUASHFS_XZ=y "boot/config-$kernel" ||
        { echo '目标内核不支持 SquashFS XZ，请选择 Zstd'; exit 1; }
fi
mkdir -p dev run proc sys tmp var/tmp etc/live/boot
chmod 1777 tmp var/tmp
# 安装模板没有日志目录，避免 nmbd 抢在 smbd 创建目录之前启动。
mkdir -p var/log var/cache/samba
[[ -d var/log/samba ]] || mkdir -m 0740 var/log/samba
if [[ -d /tools/overlay ]]; then cp -a /tools/overlay/. .; fi

# 展开 live-boot 文件，避免安装脚本触发其他内核的更新。
mkdir -p $work/live
for deb in /live-debs/*.deb; do dpkg-deb -x "$deb" $work/live; done
cp $work/live/bin/live-boot bin/
cp -a $work/live/lib/live lib/
cp -a $work/live/usr/share/initramfs-tools/. usr/share/initramfs-tools/
mount --bind /dev dev
mount -t proc proc proc
mount --bind /sys sys
chroot . /bin/bash -s -- "$kernel" </tools/scripts/rootfs.sh
# UEFI 构建机上 mdadm 的 initramfs 钩子可能在 sys 下挂载 efivarfs。
umount -R "$root/sys"
umount proc dev

mkdir -p $work/iso/live
cp "boot/vmlinuz-$kernel" $work/iso/live/vmlinuz
mv boot/initrd.live $work/iso/live/initrd.img
lsinitramfs $work/iso/live/initrd.img >$work/contents
for path in scripts/live bin/live-boot lib/live/boot/9990-main.sh; do
    grep -Eq "^(usr/)?$path$" $work/contents || { echo "initramfs 缺少 $path"; exit 1; }
done
for module in loop squashfs overlay isofs sr_mod sd_mod ahci ata_piix usb-storage virtio_blk; do
    grep -F "/modules/$kernel/" $work/contents | grep -E "/$module\.ko(\..*)?$" >/dev/null ||
        { echo "initramfs 缺少 $module"; exit 1; }
done
echo 'initramfs 检查通过'
