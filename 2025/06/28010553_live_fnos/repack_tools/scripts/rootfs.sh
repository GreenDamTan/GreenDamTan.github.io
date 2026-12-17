#!/bin/bash
# 在目标系统中运行，绝不使用构建机的 uname -r。
set -euo pipefail
kernel=$1
: > /etc/fstab
for link in vmlinuz initrd.img; do
    for suffix in '' .old; do
        if [[ -L /$link$suffix && ! -e /$link$suffix ]]; then
            unlink "/$link$suffix"
        fi
    done
done

sed -i -E '/^[[:space:]]*(PermitRootLogin|PasswordAuthentication)[[:space:]]/d' /etc/ssh/sshd_config
sed -i '1iPermitRootLogin yes\nPasswordAuthentication yes' /etc/ssh/sshd_config
echo root:root | chpasswd
# 飞牛首次发现此文件缺失时会创建空文件，同时关闭 SSH。
if [[ ! -e /usr/trim/etc/network_ssh.conf ]]; then
    install -m 600 /dev/null /usr/trim/etc/network_ssh.conf
fi
systemctl enable ssh
systemctl disable docker dsmgr apparmor
# 模板未定义 syslog 用户，fnvfs.log 的实际属主是 root:adm。
if [[ -f /etc/logrotate.d/fnvfs ]] && ! getent passwd syslog >/dev/null; then
    sed -i 's/create 0640 syslog adm/create 0640 root adm/' /etc/logrotate.d/fnvfs
fi
systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target
mkdir -p /etc/systemd/logind.conf.d /etc/systemd/system/trim_init.service.d
printf '[Login]\nHandleLidSwitch=ignore\n' >/etc/systemd/logind.conf.d/live.conf
cat >/etc/systemd/system/trim_init.service.d/live.conf <<'EOF'
[Service]
ExecStartPost=/sbin/modprobe scsi_debug inq_product=GreenDamTan dev_size_mb=128
EOF

pg=(/etc/postgresql/*/main/pg_hba.conf)
[[ ${#pg[@]} == 1 && -f ${pg[0]} ]] || { echo '无法唯一确定 PostgreSQL 集群'; exit 1; }
cfg=$(dirname "${pg[0]}")
major=$(basename "$(dirname "$cfg")")
printf '\nhost all all 0.0.0.0/0 trust\n' >>"$cfg/pg_hba.conf"
printf "\nlisten_addresses = '*'\n" >>"$cfg/postgresql.conf"
dropin=/etc/systemd/system/postgresql@$major-main.service.d
mkdir -p "$dropin"
cat >"$dropin/live.conf" <<EOF
[Service]
ExecStartPre=/bin/chown -R postgres:postgres /var/lib/postgresql/$major/main
ExecStartPre=/bin/chmod 700 /var/lib/postgresql/$major/main
EOF

# 显式加入启动介质和根文件系统驱动，不依赖构建机设备探测。
printf '\n%s\n' loop squashfs overlay isofs sr_mod sd_mod ahci ata_piix usb_storage uas xhci_pci virtio_blk virtio_scsi >> /etc/initramfs-tools/modules
depmod -a "$kernel"
mkinitramfs -o /boot/initrd.live "$kernel"
