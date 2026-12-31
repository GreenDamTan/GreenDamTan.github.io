#!/bin/bash
set -euo pipefail
stage=$work/iso
cd "$stage"
mkdir -p boot/grub/i386-pc EFI/BOOT
# 让 GRUB 和 live-boot 都按本次打包的标识定位介质。
id=$(cat /proc/sys/kernel/random/uuid)
mkdir -p .disk "$work/marker/conf"
printf '%s\n' "$id" >.disk/live-uuid
touch ".disk/fnos-$id"
cp .disk/live-uuid "$work/marker/conf/uuid.conf"
# 内核要求追加的未压缩 newc 归档从 4 字节边界开始。
truncate -s %4 live/initrd.img
(cd "$work/marker" && printf '%s\n' conf conf/uuid.conf | cpio -o -H newc --quiet) >live/medium.cpio
cat live/medium.cpio >>live/initrd.img
sed "s/@MEDIA_ID@/$id/g" /tools/templates/grub-embed.cfg >"$work/embed.cfg"
cp /tools/templates/{grub,advanced,persistence}.cfg boot/grub/
[[ ${PERSISTENCE_LABEL:-} =~ ^[a-zA-Z0-9_.-]*$ ]] || exit 1
sed -i "s/@LABEL@/${PERSISTENCE_LABEL:-}/g" boot/grub/grub.cfg
[[ $version =~ ^[0-9.]+$ && $kernel =~ ^[a-zA-Z0-9._+-]+$ ]] || exit 1
cp -r /tools/mods/. boot/grub/
cp /tools/repack-build.txt boot/grub/
repack_build=$(<boot/grub/repack-build.txt)
# Translate only the text menu banner, leaving all five entries selectable.
msgfmt -o boot/grub/fnos.mo - <<EOF
msgid "GNU GRUB  version %s"
msgstr "   fnOS LiveCD $version  |  Linux $kernel  |  GRUB %s\n                  Repacker built $repack_build"
EOF
for cfg in "$work/embed.cfg" boot/grub/*.cfg; do grub-script-check "$cfg"; done

modules="part_gpt part_msdos fat iso9660 search search_fs_file normal configfile linux read echo test true regexp gettext ext2 btrfs xfs exfat loadenv"
embed="boot/grub/grub.cfg=$work/embed.cfg"
grub-mkstandalone -O i386-pc --install-modules="$modules biosdisk" --modules="$modules biosdisk" \
    --locales="" --themes="" --fonts="" -o "$work/core.img" "$embed"
cat /usr/lib/grub/i386-pc/cdboot.img "$work/core.img" >boot/grub/i386-pc/eltorito.img
grub-mkstandalone -O x86_64-efi --modules="$modules" \
    --locales="" --themes="" --fonts="" -o EFI/BOOT/BOOTX64.EFI "$embed"
esp=$work/efi.img
truncate -s 20M "$esp"
mkfs.vfat "$esp"
mcopy -si "$esp" EFI ::/
out=/output
name=$1
if [[ "$source_iso" -ef "$out/$name" || "$source_iso" -ef "$out/$name.sha256" ]]; then
    echo "输入与成品路径相同" >&2
    exit 1
fi
stage_out=$(mktemp -d "$out/.fnos-live.XXXXXXXX")
trap 'rm -f -- "$tmp" "$tmp.sha256" "$stage_out/$name"; rmdir "$stage_out"' EXIT
tmp="$stage_out/image.iso"
xorriso -as mkisofs -iso-level 3 -r -J -V FNOS_LIVE -o "$tmp" \
    --grub2-mbr /usr/lib/grub/i386-pc/boot_hybrid.img -partition_offset 16 \
    -c boot/grub/boot.cat -b boot/grub/i386-pc/eltorito.img \
    -no-emul-boot -boot-load-size 4 -boot-info-table --grub2-boot-info \
    -eltorito-alt-boot -e --interval:appended_partition_2:all:: \
    -no-emul-boot -appended_part_as_gpt \
    -append_partition 2 C12A7328-F81F-11D2-BA4B-00A0C93EC93B "$esp" .
xorriso -indev "$tmp" -report_el_torito plain > $work/boot.txt
grep 'El Torito boot img' $work/boot.txt | grep BIOS
grep 'El Torito boot img' $work/boot.txt | grep UEFI
(cd "$stage_out" && mv image.iso "./$name" && sha256sum -- "$name" >image.iso.sha256)
mv -fT "$stage_out/$name" "$out/$name"
mv -fT "$tmp.sha256" "$out/$name.sha256"
cat "$out/$name.sha256"
