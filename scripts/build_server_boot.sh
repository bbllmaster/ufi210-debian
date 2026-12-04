#!/usr/bin/env bash
# 组装 no-GPS / no-modem 的 server boot 镜像（保留 Wi-Fi/蓝牙）。
set -euo pipefail
export LC_ALL=C.UTF-8

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KERNEL_DIR="${KERNEL_DIR:-$PROJECT_ROOT/out/mainline/kernel-server}"
INITRAMFS="${INITRAMFS:-$PROJECT_ROOT/out/mainline/trixie/debian-large-rootfs/initramfs-zu02-debian}"
REFERENCE_BOOT="${REFERENCE_BOOT:-$PROJECT_ROOT/resource/backup/${TARGET:-zu02-dw01}/19.boot.img}"
OUTPUT="${OUTPUT:-$KERNEL_DIR/boot-no-gps-no-modem.img}"
if [[ -f "$PROJECT_ROOT/targets/${TARGET:-zu02-dw01}.conf" ]]; then
    . "$PROJECT_ROOT/targets/${TARGET:-zu02-dw01}.conf"
fi
DTB="$KERNEL_DIR/${DTB_NAME:-qcom-msm8909-zu02-dw01.dtb}"
KERNEL="$KERNEL_DIR/vmlinuz"
MANIFEST="$KERNEL_DIR/BUILD-MANIFEST.txt"

[[ -s "$KERNEL" && -s "$DTB" ]] || { echo "缺少 server 内核产物：$KERNEL_DIR" >&2; exit 1; }
[[ -s "$INITRAMFS" ]] || { echo "缺少 initramfs：$INITRAMFS" >&2; exit 1; }
[[ -s "$REFERENCE_BOOT" ]] || { echo "缺少参考 boot：$REFERENCE_BOOT" >&2; exit 1; }

qcdt="$(mktemp)"
trap 'rm -f "$qcdt"' EXIT
qcdt_extra=()
[[ "${QCDT_ALL_PLATFORMS:-0}" == "1" ]] && qcdt_extra+=(--all-platforms)
python3 "$PROJECT_ROOT/scripts/build_stock_qcdt.py" \
    --stock-boot "$REFERENCE_BOOT" --dtb "$DTB" --out "$qcdt" "${qcdt_extra[@]}" >/dev/null

python3 "$PROJECT_ROOT/scripts/repack_android_boot.py" \
    --original "$REFERENCE_BOOT" \
    --kernel "$KERNEL" \
    --ramdisk "$INITRAMFS" \
    --qcdt "$qcdt" \
    --output "$OUTPUT" \
    --cmdline "console=ttyMSM0,115200n8 console=tty0 earlycon panic=0 loglevel=8 ignore_loglevel clk_ignore_unused pd_ignore_unused reboot=warm root=/dev/mapper/ufi210-root rootfstype=ext4 rw rootwait modprobe.blacklist=qcom_q6v5_mss,qcom_bam_dmux,rpmsg_wwan_ctrl" \
    --name "deb-no-modem"

sed -i '/^boot_image=/d;/^boot_image_sha256=/d' "$MANIFEST"
{
    printf 'boot_image=%s\n' "$(basename "$OUTPUT")"
    printf 'boot_image_sha256=%s\n' "$(sha256sum "$OUTPUT" | awk '{print $1}')"
} >> "$MANIFEST"
echo "wrote $OUTPUT"
