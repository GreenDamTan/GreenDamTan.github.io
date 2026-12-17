FROM debian:bookworm-slim
ARG DEBIAN_MIRROR=http://deb.debian.org/debian
RUN printf 'deb %s bookworm main\n' "$DEBIAN_MIRROR" > /etc/apt/sources.list \
 && rm /etc/apt/sources.list.d/debian.sources \
 && apt-get -o Acquire::Retries=3 update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    libarchive-tools squashfs-tools xorriso isolinux syslinux-common \
    grub-efi-amd64-bin grub-common dosfstools mtools initramfs-tools-core zstd xz-utils \
 && mkdir /live-debs && cd /live-debs \
 && apt-get download live-boot live-boot-initramfs-tools \
 && rm -rf /var/lib/apt/lists/*
RUN apt-get -o Acquire::Retries=3 update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends aria2 ca-certificates \
 && rm -rf /var/lib/apt/lists/*
COPY scripts/*.sh /tools/scripts/
COPY templates/grub-embed.cfg /tools/templates/
VOLUME ["/scratch"]
ENTRYPOINT ["bash", "/tools/scripts/repack.sh"]
