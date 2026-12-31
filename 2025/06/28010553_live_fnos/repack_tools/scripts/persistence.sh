#!/bin/sh
# Sourced by live-boot inside the initramfs. Save no state in the upper tree.
fnos_find_partition() {
    local dev candidate matches
    udevadm settle --timeout=10 || :
    matches=
    for candidate in /sys/class/block/*/partition; do
        [ -f "$candidate" ] || continue
        dev=${candidate%/partition}
        dev=/dev/${dev##*/}
        [ -b "$dev" ] || continue
        [ "$(fnos-blkid -p -s LABEL -o value "$dev" 2>/dev/null)" = "$fnos_label" ] || continue
        matches="$matches $dev"
    done
    set -- $matches
    if [ $# = 0 ]; then echo "No partition labelled $fnos_label"; return 1; fi
    if [ $# != 1 ]; then echo "Duplicate label $fnos_label:$matches"; return 1; fi
    fnos_dev=$1
    fnos_type=$(fnos-blkid -p -s TYPE -o value "$1") || return 1
    case $fnos_type in
        ext4|btrfs|xfs) modprobe "$fnos_type" || return 1 ;;
        *) echo "Unsupported filesystem: $fnos_type"; return 1 ;;
    esac
    if grep -q "^$fnos_dev " /proc/mounts; then echo "$fnos_dev is already mounted"; return 1; fi
    echo "$fnos_label: $fnos_dev ($fnos_type)"
}

fnos_mount_root() {
    local opts dir scratch seed
    fnos_find_partition || return 1
    mkdir -p "$fnos_mount" || return 1
    mount -t "$fnos_type" -o rw,noatime "$fnos_dev" "$fnos_mount" || return 1
    for dir in "$fnos_base" "$fnos_base/rw" "$fnos_base/work" "$fnos_base/boot" "$fnos_base/live-boot"; do
        if [ -L "$dir" ]; then echo "Unexpected symlink: $dir"; return 1; fi
    done
    mkdir -p "$fnos_base/rw" "$fnos_base/work" "$fnos_base/live-boot" || return 1
    scratch=$(mktemp -d "$fnos_base/.check.XXXXXX") || return 1
    if ! fnos-setfattr -n trusted.fnos -v test "$scratch"; then
        rmdir "$scratch"; return 1
    fi
    rmdir "$scratch" || return 1
    if [ ! -d "$fnos_base/boot" ]; then
        seed=$(mktemp -d "$fnos_base/.boot.XXXXXX") || return 1
        if ! fnos-tar --numeric-owner --xattrs --acls -xpf "$rootfs/usr/local/lib/fnos-live/boot.tar" -C "$seed" ||
           ! mv "$seed" "$fnos_base/boot"; then
            rm -rf "$seed"
            return 1
        fi
    fi
    opts="lowerdir=$rootfs,upperdir=$fnos_base/rw,workdir=$fnos_base/work"
    # 官方更新会将合并目录 /usr/trim 重命名为 /usr/trim.old。
    opts="$opts,redirect_dir=on,index=off,metacopy=off,xino=off"
    mount -t overlay -o "noatime,$opts" overlay "$rootmnt" || return 1
    if [ -L "$rootmnt/boot" ] || ! mkdir -p "$rootmnt/boot" ||
       ! mount -o bind "$fnos_base/boot" "$rootmnt/boot"; then
        umount "$rootmnt" || panic "Cannot unmount overlay"
        return 1
    fi
    echo "$fnos_label" >/run/live/fnos-label
}

fnos_setup_overlay() {
    local arg fnos_dev fnos_type fnos_label fnos_mount fnos_base ans rootfs updated
    fnos_label=
    updated=
    for arg in $(cat /proc/cmdline); do
        case "$arg" in
            fnos.persistence=*) fnos_label=${arg#*=} ;;
            fnos.updated=1) updated=yes ;;
        esac
    done
    [ -n "$fnos_label" ] || return 1
    fnos_mount=/run/live/fnos
    fnos_base=$fnos_mount/fnos-live
    rootfs=${rootfslist%% }
    while :; do
        case "$fnos_label" in
            *[!a-zA-Z0-9_.-]*) echo 'Invalid LABEL' >/dev/console ;;
            *) if fnos_mount_root >/dev/console 2>&1; then return 0; fi ;;
        esac
        if grep -q " $fnos_mount " /proc/mounts; then
            umount "$fnos_mount" || panic 'Cannot release persistence partition'
        fi
        echo "Persistence failed: $fnos_label" >/dev/console
        if [ -n "$updated" ]; then
            echo "[R] Retry   [M] Reboot to disable persistence and use ISO kernel" >/dev/console
        else
            echo "[R] Retry   [M] Continue without persistence" >/dev/console
        fi
        read -r ans </dev/console || continue
        case "$ans" in
            m|M)
                if [ -n "$updated" ]; then
                    echo 'Restarting. Disable Persistence in Advanced Settings.' >/dev/console
                    sleep 4
                    reboot -f
                fi
                return 1 ;;
        esac
    done
}
