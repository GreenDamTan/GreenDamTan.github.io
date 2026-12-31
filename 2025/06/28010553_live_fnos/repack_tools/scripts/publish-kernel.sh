#!/bin/bash
# update-initramfs post-update hook. Only the persistent Live system needs a copy.
set -euo pipefail
[[ -s /run/live/fnos-label ]] || exit 0
kernel=$1
[[ $kernel =~ ^[a-zA-Z0-9._+-]+$ && -f /boot/vmlinuz-$kernel && -f /boot/initrd.img-$kernel ]] || exit 0
[[ -d /lib/modules/$kernel ]] || { echo "缺少模块目录 $kernel" >&2; exit 1; }
dir=/run/live/fnos/fnos-live/live-boot
cd "$dir"
exec 8<.
flock 8
stage=$(mktemp -d ./.new.XXXXXXXX)
trap 'rm -rf --one-file-system -- "$stage"' EXIT
# 同一版本的 initramfs 也可能反复更新，使用独立代次并最后切换记录。
generation=$kernel-${stage##*.}
# 先记录官方产物。适配过程中的任何变化都阻止切换。
sha256sum "/boot/vmlinuz-$kernel" "/boot/initrd.img-$kernel" \
    "/lib/modules/$kernel"/modules.* >"$stage/originals.sha256"
cp --reflink=auto "/boot/vmlinuz-$kernel" "$stage/vmlinuz"
/usr/local/lib/fnos-live/live-initrd.sh "$kernel" "$dir/$stage/initrd.img"
sha256sum -c --quiet "$stage/originals.sha256"
cmp "/boot/vmlinuz-$kernel" "$stage/vmlinuz"
mv "$stage/vmlinuz" "vmlinuz-$generation-fnos-live"
mv "$stage/initrd.img" "initrd.img-$generation-fnos-live"
# Ventoy 把 ISO 的 initramfs 包装成 initrd001。只保存 newc 文件头，
# GRUB 直接在它后面拼接这一代的 Live 副本，避免再存一份大文件。
size=$(stat -c %s "initrd.img-$generation-fnos-live")
(( size > 0 && size <= 4294967295 ))
printf '070701%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08xinitrd001\0' \
    30 0100644 0 0 1 0 "$size" 0 0 0 0 10 0 >"$generation-ventoy.hdr"
[[ $(stat -c %s "$generation-ventoy.hdr") == 120 ]]
sha256sum "vmlinuz-$generation-fnos-live" "initrd.img-$generation-fnos-live" "$generation-ventoy.hdr" >"$stage/live.sha256"
mv "$stage/live.sha256" "$generation-fnos-live.sha256"
mv "$stage/originals.sha256" "$generation-originals.sha256"
grub-editenv "$stage/current.cfg" create
grub-editenv "$stage/current.cfg" set "fn_generation=$generation"
grub-editenv "$stage/current.cfg" list | grep -Fxq "fn_generation=$generation"
sync -f .
if [[ -f current.cfg ]]; then
    cp current.cfg "$stage/previous.cfg"
    mv -fT "$stage/previous.cfg" previous.cfg
fi
mv -fT "$stage/current.cfg" current.cfg
sync -f .
