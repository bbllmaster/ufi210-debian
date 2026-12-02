#!/usr/bin/env bash
# 通过 adb 把镜像写入设备分区（无需 fastboot/9008）。
# 用法：scripts/flash_partition_adb.sh boot out/.../boot.img [--reboot]
# 依赖：设备已启动 Debian、adbd 可连（USB RNDIS 或 TCP 5555），adbd 以 root 运行。
set -euo pipefail
export LC_ALL=C.UTF-8

PARTITION="${1:?用法: $0 <boot|system|cache|userdata> <image> [--reboot]}"
IMAGE="${2:?缺少镜像路径}"
REBOOT="${3:-}"
ADB="${ADB:-adb}"
SERIAL="${ADB_SERIAL:-}"

case "$PARTITION" in
    boot)     DEV=/dev/block/mmcblk0p20 ;;
    system)   DEV=/dev/block/mmcblk0p21 ;;
    cache)    DEV=/dev/block/mmcblk0p23 ;;
    userdata) DEV=/dev/block/mmcblk0p29 ;;
    *) echo "不支持的分区：$PARTITION" >&2; exit 2 ;;
esac

[[ -s "$IMAGE" ]] || { echo "镜像不存在：$IMAGE" >&2; exit 1; }

adb_cmd() {
    if [[ -n "$SERIAL" ]]; then
        "$ADB" -s "$SERIAL" "$@"
    else
        "$ADB" "$@"
    fi
}

local_sha="$(sha256sum "$IMAGE" | awk '{print $1}')"
remote="/tmp/ufi210-flash-$(basename "$IMAGE")"

echo "推送 $(stat -c %s "$IMAGE") 字节到设备"
adb_cmd push "$IMAGE" "$remote" >/dev/null
remote_sha="$(adb_cmd shell "sha256sum '$remote'" | awk '{print $1}')"
[[ "$local_sha" == "$remote_sha" ]] || { echo "传输校验失败" >&2; exit 1; }

echo "写入 $PARTITION ($DEV)"
adb_cmd shell "dd if='$remote' of='$DEV' bs=1M conv=fsync && sync && rm -f '$remote'"

if [[ "$REBOOT" == "--reboot" ]]; then
    echo "重启设备"
    adb_cmd reboot || true
fi
echo "完成：$PARTITION"
