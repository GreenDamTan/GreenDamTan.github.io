#!/bin/bash
# 在打包器的独立 tmpfs 中验证原件与副本。只读挂入已生成的 Live ISO。
set -euo pipefail
[[ -f /live.iso && $(stat -f -c %T /scratch) == tmpfs ]]
cd "$(mktemp -d /scratch/publication.XXXXXXXX)"
bsdtar -xOf /live.iso live/filesystem.squashfs > filesystem.squashfs
unsquashfs -no-progress -d root filesystem.squashfs >/dev/null
cd root
mkdir -p boot run/live/fnos/fnos-live/live-boot
echo FNOS_RW >run/live/fnos-label
tar -xf usr/local/lib/fnos-live/boot.tar -C boot
mount --bind /dev dev
mount --bind /sys sys
mount -t proc proc proc
trap 'umount -R sys; umount proc dev' EXIT
FNOS_IN_CHROOT=1 chroot . /bin/bash -es <<'EOF'
set -uo pipefail
set -- /boot/vmlinuz-*
[[ $# == 1 && -f $1 ]]
kernel=${1#/boot/vmlinuz-}
cd /run/live/fnos/fnos-live/live-boot
hook=/etc/initramfs/post-update.d/fnos-live
find /boot "/lib/modules/$kernel" -type f -exec sha256sum {} + >/tmp/before.sha256
publish() {
    "$hook" "$kernel" "/boot/initrd.img-$kernel"
}
publish
cp current.cfg /tmp/first
publish
cmp /tmp/first previous.cfg
if cmp -s current.cfg previous.cfg; then exit 1; fi
cp current.cfg /tmp/current
for record in current.cfg previous.cfg; do
    generation=$(grub-editenv "$record" list | sed -n 's/^fn_generation=//p')
    [[ $generation == "$kernel"-* ]]
    sha256sum -c "$generation-fnos-live.sha256"
    sha256sum -c --quiet "$generation-originals.sha256"
    cmp "/boot/vmlinuz-$kernel" "vmlinuz-$generation-fnos-live"
    [[ $(stat -c %s "$generation-ventoy.hdr") == 120 ]]
done
# 故意让第三次生成失败，已发布的两套记录应保持不变。
mv /usr/local/lib/fnos-live/live-hook.sh /tmp/broken-hook
if publish >/tmp/failure.log 2>&1; then exit 1; fi
grep -Fq 'live-hook.sh' /tmp/failure.log
cmp current.cfg /tmp/current
cmp previous.cfg /tmp/first
sha256sum -c --quiet /tmp/before.sha256
echo "原件校验通过，共 $(wc -l </tmp/before.sha256) 个文件"
EOF
