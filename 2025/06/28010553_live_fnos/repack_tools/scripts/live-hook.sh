#!/bin/sh
set -eu
case "${1:-}" in prereqs) echo live; exit 0;; esac
. /usr/share/initramfs-tools/hook-functions
copy_exec /usr/sbin/blkid /bin/fnos-blkid
copy_exec /usr/bin/tar /bin/fnos-tar
copy_exec /usr/bin/setfattr /bin/fnos-setfattr
cp /usr/local/lib/fnos-live/persistence.sh "$DESTDIR/lib/live/boot/9990-fnos.sh"
# 插入点必须唯一，否则上游 live-boot 升级时停止打包。
script=$DESTDIR/lib/live/boot/9990-overlay.sh
anchor='^[[:space:]]*# tmpfs file systems$'
[ "$(grep -c "$anchor" "$script")" = 1 ]
sed -i "/$anchor/a\\    if fnos_setup_overlay; then return 0; fi" "$script"
grep -q 'if fnos_setup_overlay; then return 0; fi' "$script"
