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

# 只供独立 Live 构建程序读取，不将 hooks 安装到系统的 initramfs-tools 中。
assets=/usr/local/lib/fnos-live
mkdir -p ".$assets/debs" etc/initramfs/post-update.d
chmod 755 ".$assets" ".$assets/debs" etc/initramfs/post-update.d
for deb in /live-debs/*.deb; do dpkg-deb -x "$deb" ".$assets/debs"; done
install -m755 /tools/scripts/{live-initrd,live-hook,persistence,publish-kernel}.sh ".$assets/"
ln -s "$assets/publish-kernel.sh" etc/initramfs/post-update.d/fnos-live
tar --numeric-owner --acls --xattrs -cpf ".$assets/boot.tar" -C boot .
mkdir -p "$work/iso/live"
mount --bind /dev dev
mount -t proc proc proc
mount --bind /sys sys
chroot . /bin/bash -s -- "$kernel" </tools/scripts/rootfs.sh
FNOS_IN_CHROOT=1 chroot . /bin/bash "$assets/live-initrd.sh" "$kernel" /tmp/initrd.live
mv tmp/initrd.live "$work/iso/live/initrd.img"
# UEFI 构建机上 mdadm 的 initramfs 钩子可能在 sys 下挂载 efivarfs。
umount -R "$root/sys"
umount proc dev

cp "boot/vmlinuz-$kernel" "$work/iso/live/vmlinuz"
