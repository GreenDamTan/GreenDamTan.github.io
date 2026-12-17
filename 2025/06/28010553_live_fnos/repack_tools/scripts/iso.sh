#!/bin/bash
set -euo pipefail
stage=$work/iso
cd "$stage"
mkdir -p boot/grub EFI/BOOT isolinux
cp /usr/lib/ISOLINUX/isolinux.bin /usr/lib/syslinux/modules/bios/{ldlinux,menu,libutil,libcom32}.c32 isolinux/
cat >isolinux/isolinux.cfg <<'EOF'
UI menu.c32
MENU TITLE fnOS Live
MENU RESOLUTION 640 480
DEFAULT live
TIMEOUT 50
EOF
cat >boot/grub/grub.cfg <<'EOF'
set timeout=5
set default=0
set gfxmode=800x600,auto
insmod all_video
EOF
common='boot=live modprobe.blacklist=pcspkr console=ttyS0,115200 console=tty0'
compat='pcie_aspm=off intremap=off amd_iommu_intr=legacy net.ifnames=0 split_lock_detect=off intel_pstate=disable amd_pstate=disable nox2apic spectre_v2=off'
for mode in live toram; do
    for variant in normal debug compat compat-debug compat-debug-nomsi; do
        id=$mode
        title='FNOS Live'
        args=$common
        if [[ $mode == toram ]]; then
            title+=' toRam'
            args+=' toram=filesystem.squashfs'
        fi
        if [[ $variant != normal ]]; then id+="-$variant"; fi
        if [[ $variant == compat* ]]; then
            title+=' Compatibility'
            args+=" $compat"
        fi
        if [[ $variant == *debug* ]]; then
            title+=' DEBUG'
            args+=' debug=1 panic=0'
        else
            args+=' quiet splash panic=5'
        fi
        if [[ $variant == *-nomsi ]]; then
            title+=' nomsi'
            args+=' pci=nomsi'
        fi
        cat >>isolinux/isolinux.cfg <<EOF
LABEL $id
  MENU LABEL $title
  KERNEL /live/vmlinuz
  APPEND initrd=/live/initrd.img $args
EOF
        cat >>boot/grub/grub.cfg <<EOF
menuentry "$title" {
    linux /live/vmlinuz $args
    initrd /live/initrd.img
}
EOF
    done
done
grub-script-check boot/grub/grub.cfg
grub-mkstandalone -O x86_64-efi --modules="part_gpt part_msdos fat iso9660 search_fs_file normal linux" \
    --locales="" --themes="" --fonts="" -o EFI/BOOT/BOOTX64.EFI \
    "boot/grub/grub.cfg=/tools/templates/grub-embed.cfg"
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
    -isohybrid-mbr /usr/lib/ISOLINUX/isohdpfx.bin -partition_offset 16 \
    -c isolinux/boot.cat -b isolinux/isolinux.bin \
    -no-emul-boot -boot-load-size 4 -boot-info-table \
    -eltorito-alt-boot -e --interval:appended_partition_2:all:: \
    -no-emul-boot -isohybrid-gpt-basdat \
    -append_partition 2 C12A7328-F81F-11D2-BA4B-00A0C93EC93B "$esp" .
xorriso -indev "$tmp" -report_el_torito plain > $work/boot.txt
grep 'El Torito boot img' $work/boot.txt | grep BIOS
grep 'El Torito boot img' $work/boot.txt | grep UEFI
(cd "$stage_out" && mv image.iso "./$name" && sha256sum -- "$name" >image.iso.sha256)
mv -fT "$stage_out/$name" "$out/$name"
mv -fT "$tmp.sha256" "$out/$name.sha256"
cat "$out/$name.sha256"
