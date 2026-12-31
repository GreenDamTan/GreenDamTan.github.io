#!/bin/bash
# 在私有挂载命名空间内生成 Live 副本，官方模块索引及 /boot 不参与写入。
set -euo pipefail
kernel=$1
output=$2
assets=/usr/local/lib/fnos-live
[[ $kernel =~ ^[a-zA-Z0-9._+-]+$ && -f /boot/vmlinuz-$kernel && -d /lib/modules/$kernel ]]
if [[ $# == 2 ]]; then
    tmp=$(mktemp -d "$(dirname "$output")/.make-live.XXXXXXXX")
    trap 'rm -rf --one-file-system -- "$tmp"' EXIT
    local_propagation=private
    # 容器内 chroot 的 / 只是目录，使用容器已有的私有传播设置。
    if [[ ${FNOS_IN_CHROOT:-} == 1 ]]; then local_propagation=unchanged; fi
    unshare --mount --propagation "$local_propagation" -- /bin/bash "$0" "$kernel" "$output" "$tmp"
    exit
fi
tmp=$3
export TMPDIR=$tmp
modules=/lib/modules/$kernel
# 用副本运行 depmod，避免写入原始 modules.*，也不在原始 /boot 创建临时文件。
cp -a --reflink=auto "$modules" "$tmp/modules"
mount --bind "$tmp/modules" "$modules"
mkdir "$tmp/boot"
if [[ -f /boot/config-$kernel ]]; then cp /boot/config-"$kernel" "$tmp/boot/"; fi
mount --bind "$tmp/boot" /boot
depmod -a "$kernel"
cp -a /etc/initramfs-tools "$tmp/conf"
cp -a "$assets/debs/usr/share/initramfs-tools/." "$tmp/conf/"
# 只在这份临时 hooks 中替换 live-boot 的源路径。
sed -i "s|/bin/live-boot|$assets/debs/bin/live-boot|g; s|/lib/live/boot|$assets/debs/lib/live/boot|g" "$tmp/conf/hooks/live"
install -m755 "$assets/live-hook.sh" "$tmp/conf/hooks/zz-fnos-live"
printf '\n%s\n' loop squashfs overlay isofs sr_mod sd_mod ahci ata_piix usb_storage uas xhci_pci virtio_blk virtio_scsi nvme ext4 btrfs xfs >>"$tmp/conf/modules"
mkinitramfs -d "$tmp/conf" -o "$output" "$kernel"
lsinitramfs "$output" >"$tmp/contents"
for path in scripts/live bin/live-boot lib/live/boot/9990-main.sh lib/live/boot/9990-fnos.sh bin/fnos-blkid bin/fnos-tar; do
    grep -Eq "^(usr/)?$path$" "$tmp/contents" || { echo "initramfs 缺少 $path" >&2; exit 1; }
done
for module in loop squashfs overlay isofs sr_mod sd_mod ahci ata_piix usb-storage virtio_blk ext4 btrfs xfs; do
    grep -E "/modules/$kernel/.*/$module\.ko(\..*)?$" "$tmp/contents" >/dev/null ||
        grep -Eq "/${module//-/_}\.ko$" "$modules/modules.builtin" ||
        { echo "initramfs 缺少 $module" >&2; exit 1; }
done
echo "initramfs 检查通过"
