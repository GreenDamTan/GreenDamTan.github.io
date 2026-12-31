#!/usr/bin/env bash
set -euo pipefail
usage() {
    echo '用法  bash build.sh <fnOS 安装 ISO 路径或 URL> [输出目录]'
    echo '示例  bash build.sh "https://iso.liveupdate.fnnas.com/x86_64/trim/fnos_Mainland-PE_x86_1.2.1202_3296.iso?sign=09ea645356adf3e6f9c82c4592dae675&t=1797478565" "/vol1/iso/output"'
    echo '示例  bash build.sh "/vol1/iso/fnos_Mainland-PE_x86_1.2.1200_3312.iso" "/vol1/iso/output"'
    echo '可选 PERSISTENCE_LABEL=FNOS_RW，默认不回写'
    echo '可选 OUTPUT_SUFFIX=-live，COMPRESSION=fast|balanced|zstd19|xz'
    echo '省略输出目录时写入脚本所在目录下的 _work/output/'
    echo '工作区默认使用 Docker 匿名卷。命令前可加 WORKSPACE=/vol1/work、WORKSPACE=卷名 或 WORKSPACE=tmpfs'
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
(( $# >= 1 && $# <= 2 )) || usage_error '请提供输入 ISO 路径，可选填一个输出目录'
[[ $# == 1 || -n $2 ]] || usage_error '输出目录不能为空'
if [[ $1 == http://* || $1 == https://* ]]; then
    iso=$1
    extra=(-e DOWNLOAD_THREADS)
else
    [[ -f $1 && -r $1 && ${1##*/} == ?*.[iI][sS][oO] ]] || usage_error '请指定可读的 .iso 文件或 HTTP(S) URL'
    iso=$(realpath -s -- "$1")
    extra=(--network none -v "$iso:/source.iso:ro")
fi
base=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
out=${2:-"$base/_work/output"}
mkdir -p -- "$out" || usage_error "无法创建输出目录 $out"
mkdir -p -- "$base/_work/logs"
out=$(realpath -- "$out")
case ${WORKSPACE:-} in
    '') ;;
    tmpfs) extra+=(--tmpfs /scratch:exec,size=16g) ;;
    *) extra+=(-v "$WORKSPACE:/scratch") ;;
esac
if [[ -d $base/overlay ]]; then
    extra+=(-v "$base/overlay:/tools/overlay:ro")
fi
docker run --rm --cap-add SYS_ADMIN --security-opt apparmor=unconfined \
    --tmpfs /tmp:exec,size=512m \
    -e PERSISTENCE_LABEL -e OUTPUT_SUFFIX -e COMPRESSION -e INPUT_ISO="$iso" -v "$out:/output" \
    "${extra[@]}" "${REPACK_IMAGE:-makedie/fnos:repack-livecd-tools}" 2>&1 |
    tee "$base/_work/logs/build.log"
