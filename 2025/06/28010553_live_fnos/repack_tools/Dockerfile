FROM debian:bookworm-slim AS selector
ARG DEBIAN_MIRROR=http://deb.debian.org/debian
RUN printf 'deb %s bookworm main\n' "$DEBIAN_MIRROR" > /etc/apt/sources.list \
 && rm /etc/apt/sources.list.d/debian.sources \
 && apt-get -o Acquire::Retries=3 update \
 && apt-get install -y --no-install-recommends gcc \
 && rm -rf /var/lib/apt/lists/*
COPY templates/fnselect.c /src/
RUN flags="-Os -ffreestanding -fno-pic -fno-stack-protector -fno-asynchronous-unwind-tables -Wall -Werror" \
 && mkdir -p /mods/i386-pc /mods/x86_64-efi \
 && gcc $flags -m32 -mregparm=3 -c /src/fnselect.c -o /mods/i386-pc/fnselect.mod \
 && gcc $flags -m64 -mcmodel=large -mno-red-zone -c /src/fnselect.c -o /mods/x86_64-efi/fnselect.mod

FROM debian:bookworm-slim
ARG DEBIAN_MIRROR=http://deb.debian.org/debian
RUN printf 'deb %s bookworm main\n' "$DEBIAN_MIRROR" > /etc/apt/sources.list \
 && rm /etc/apt/sources.list.d/debian.sources \
 && apt-get -o Acquire::Retries=3 update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    libarchive-tools squashfs-tools xorriso grub-pc-bin \
    grub-efi-amd64-bin grub-common dosfstools mtools initramfs-tools-core zstd xz-utils \
 && mkdir /live-debs && cd /live-debs \
 && apt-get download live-boot live-boot-initramfs-tools \
 && rm -rf /var/lib/apt/lists/*
RUN apt-get -o Acquire::Retries=3 update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends aria2 ca-certificates gettext \
 && rm -rf /var/lib/apt/lists/*
COPY --from=selector /mods/ /tools/mods/
COPY scripts/*.sh /tools/scripts/
COPY templates/*.cfg /tools/templates/
ARG REPACK_BUILD_EPOCH
RUN TZ=UTC-8 date -d "@${REPACK_BUILD_EPOCH:-$(date +%s)}" '+%F %T UTC%:z' >/tools/repack-build.txt
VOLUME ["/scratch"]
ENTRYPOINT ["bash", "/tools/scripts/repack.sh"]
