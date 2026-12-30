#!/bin/bash
set -euo pipefail
stage=$work/iso
cd "$stage"
mkdir -p boot/grub/i386-pc EFI/BOOT
cp /tools/templates/{grub,advanced}.cfg boot/grub/
for cfg in /tools/templates/*.cfg; do grub-script-check "$cfg"; done

modules="part_gpt part_msdos fat iso9660 search search_fs_file normal configfile linux read echo test true"
embed="boot/grub/grub.cfg=/tools/templates/grub-embed.cfg"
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
