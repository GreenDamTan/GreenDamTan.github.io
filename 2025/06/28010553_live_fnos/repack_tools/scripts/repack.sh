#!/bin/bash
set -euo pipefail
export LC_ALL=C
printf 'fnOS LiveCD 打包器构建时间 %s\n' "$(< /tools/repack-build.txt)"
trap 'echo "构建失败，行号 $LINENO" >&2' ERR
usage() {
    cat <<'HELP'
示例（在 Docker 主机上修改 iso 和 out 两个绝对路径后执行）
iso='/vol1/iso/fnos_Mainland-PE_x86_1.2.1200_3312.iso'; out='/vol1/iso/output'; test -f "$iso" && docker run --rm --network none --cap-add SYS_ADMIN --security-opt apparmor=unconfined --tmpfs /tmp:exec,size=512m -e INPUT_ISO="$iso" -v "$iso:/source.iso:ro" -v "$out:/output" makedie/fnos:repack-livecd-tools

URL 下载示例（输出目录中已有同名安装盘时跳过下载）
docker run --rm --cap-add SYS_ADMIN --security-opt apparmor=unconfined --tmpfs /tmp:exec,size=512m -e INPUT_ISO='https://iso.liveupdate.fnnas.com/x86_64/trim/fnos_Mainland-PE_x86_1.2.1202_3296.iso?sign=09ea645356adf3e6f9c82c4592dae675&t=1797478565' -v /vol1/iso/output:/output makedie/fnos:repack-livecd-tools

可选 PERSISTENCE_LABEL=FNOS_RW，默认不回写。
可选环境变量 OUTPUT_SUFFIX=-live，COMPRESSION=balanced（fast、balanced、zstd19 或 xz）。
默认使用 Docker 匿名卷。可在镜像名前加 -v /vol1/work:/scratch 或 --tmpfs /scratch:exec,size=16g

Compose 示例（在 docker-compose.yml 所在目录执行）
INPUT_ISO=/vol1/iso/fnos_Mainland-PE_x86_1.2.1200_3312.iso OUTPUT_DIR=/vol1/iso/output docker compose run --rm repack
HELP
}
usage_error() {
    echo "$1" >&2
    usage >&2
    exit 2
}
if [[ $# == 1 && ( $1 == --help || $1 == -h ) ]]; then
    usage
    exit 0
fi
(( $# == 0 )) || usage_error '请通过环境变量与挂载传入路径，镜像名后仅支持 --help 或 -h'
[[ ${PERSISTENCE_LABEL:-} =~ ^[a-zA-Z0-9_.-]*$ ]] || usage_error 'PERSISTENCE_LABEL 仅支持字母、数字、点、连字符和下划线'
INPUT_ISO=${INPUT_ISO:-}
source_iso=/source.iso
name=${INPUT_ISO##*/}
if [[ $INPUT_ISO == http://* || $INPUT_ISO == https://* ]]; then
    path=${INPUT_ISO%%[?#]*}
    [[ $path =~ ^https?://[^/]+/.+ ]] || usage_error 'URL 路径需包含 ISO 文件名'
    name=${path##*/}
    [[ ! $name =~ %00 ]] || usage_error 'URL 文件名无效'
    printf -v name '%b' "$(sed -E 's/\\/\\\\/g;s/%([a-fA-F0-9]{2})/\\x\1/g' <<<"$name")"
    [[ $name != */* && $name != *[[:cntrl:]]* ]] || usage_error 'URL 文件名无效'
    source_iso=/output/$name
elif [[ ! -f /source.iso || ! -r /source.iso ]]; then
    usage_error '请将安装 ISO 文件只读挂载到 /source.iso 或设置 INPUT_ISO 为下载 URL'
fi
[[ $name == ?*.[iI][sS][oO] && $name != *$'\n'* ]] || usage_error '请输入以 .iso 结尾的文件路径或 URL'
suffix=${OUTPUT_SUFFIX:--live}
[[ $suffix != */* && $suffix != *[[:cntrl:]]* && $suffix != *'\'* ]] || usage_error 'OUTPUT_SUFFIX 只能是文件名后缀，例如 -live-test'
case ${COMPRESSION:-balanced} in
    fast)     compression=(-comp zstd -b 128K -Xcompression-level 6) ;;
    balanced) compression=(-comp zstd -b 1M -Xcompression-level 6) ;;
    zstd19)   compression=(-comp zstd -b 1M -Xcompression-level 19) ;;
    xz)       compression=(-comp xz -b 1M -Xbcj x86) ;;
    *) usage_error 'COMPRESSION 可选 fast、balanced、zstd19、xz' ;;
esac
export source_iso
mountpoint -q /output && [[ -d /output && -w /output ]] || usage_error '请将可写输出目录挂载到 /output'
mountpoint -q /scratch && [[ -d /scratch && -w /scratch ]] || usage_error '请检查 /scratch 工作区挂载和写入权限'
exec 9</output
flock -n 9 || { echo '输出目录正忙' >&2; exit 1; }
if [[ $source_iso != /source.iso ]]; then
    if [[ -f $source_iso ]]; then
        echo "复用缓存 $source_iso"
    else
        connections=${DOWNLOAD_THREADS:-8}
        [[ $connections =~ ^([1-9]|1[0-6])$ ]] || usage_error 'DOWNLOAD_THREADS 取值 1 至 16'
        echo "下载 $name，最多 $connections 个连接"
        key=$(printf %s "$name" | sha256sum)
        download=/output/.fnos-download.${key%% *}
        if [[ ! -d $download ]]; then mkdir -m 700 -- "$download"; fi
        [[ ! -L $download && ! -L $download/source.iso && ! -L $download/source.iso.aria2 ]] ||
            { echo '下载暂存路径不能是符号链接' >&2; exit 1; }
        aria2c --no-conf --enable-color=false --follow-torrent=false --follow-metalink=false \
            --continue=true --auto-save-interval=5 --file-allocation=none --auto-file-renaming=false --max-tries=3 --retry-wait=2 \
            -x "$connections" -s "$connections" -k 4M -d "$download" -o source.iso "$INPUT_ISO"
        if ! bsdtar -xOf "$download/source.iso" config/trimfs.conf >/dev/null; then
            rm -f -- "$download/source.iso"
            usage_error '下载内容缺少 fnOS 安装配置，未写入缓存'
        fi
        mv -T "$download/source.iso" "$source_iso"
        rmdir "$download"
    fi
fi
name="${name%.*}${suffix}.iso"
echo "输出 /output/$name"
work=$(mktemp -d /scratch/.fnos-repack.XXXXXXXX)
export work
cleanup() {
    cd /
    # chroot 中途失败时先卸载，绝不跨入仍挂载的文件系统清理。
    for path in "$work"/root/{sys,proc,dev}; do
        if mountpoint -q "$path"; then umount -R "$path" || return 1; fi
    done
    rm -rf --one-file-system -- "$work"
}
trap cleanup EXIT
trap 'exit 143' TERM
trap 'exit 130' INT
echo "工作区 $work ($(stat -f -c %T "$work"))"
cd "$work"
bsdtar -xOf "$source_iso" config/trimfs.conf >trimfs.conf || usage_error '无法读取安装盘配置，请检查输入的 fnOS 安装 ISO'
version=$(sed -nE 's/^trimfs_version=V?([0-9]+(\.[0-9]+)+)\r?$/\1/p' trimfs.conf)
expected=$(sed -nE 's/^trimfs_tgz_size=([0-9]+)\r?$/\1/p' trimfs.conf)
actual=$(bsdtar -tvf "$source_iso" trimfs.tgz | awk '{print $5}')
[[ $version =~ ^[0-9]+(\.[0-9]+)+$ && $expected =~ ^[0-9]+$ && $actual == "$expected" ]] ||
    { echo "trimfs 版本或压缩包大小不符 ($actual / $expected)"; exit 1; }
echo "提取 fnOS $version ($actual bytes)"
mkdir root
# 安装模板残留的 Docker 后端块设备不属于 Live 系统。
bsdtar -xOf "$source_iso" trimfs.tgz |
    tar -xzf - --numeric-owner --exclude=./var/lib/docker/volumes/backingFsBlockDev -C root
[[ $(cat root/usr/trim/etc/version) == "$version" ]] || { echo 'rootfs 版本不符'; exit 1; }
bash /tools/scripts/prepare.sh
kernel=$(cat "$work/kernel")
export kernel version
threads=$(nproc)
if ((threads > 12)); then threads=12; fi
mksquashfs root iso/live/filesystem.squashfs -processors "$threads" "${compression[@]}" \
    -noappend -no-progress -no-xattrs -e boot
bash /tools/scripts/iso.sh "$name"
