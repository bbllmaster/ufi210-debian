#!/usr/bin/env bash
# 把已构建好的 boot 镜像打成 Debian 包，安装时由 postinst 写入 boot 分区。
#
# 用法：
#   scripts/build_kernel_deb.sh --boot <boot.img> --variant server|normal \
#       --target jz04_v21 --version 7.0.0-msm8909-1 --output out/deb
#
# 产物：<output>/ufi210-<target>-kernel-image[-n-modem-gps]_<version>_armhf.deb
# server = 不带 modem/GPS 的省内存版；normal = 带 modem/GPS。
set -euo pipefail
export LC_ALL=C.UTF-8

BOOT_IMG=""
VARIANT="server"
TARGET="zu02-dw01"
VERSION=""
OUTPUT="$PWD/out/deb"
MAINTAINER="ufi210 <ufi210@localhost>"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --boot) BOOT_IMG="$2"; shift 2 ;;
        --variant) VARIANT="$2"; shift 2 ;;
        --target) TARGET="$2"; shift 2 ;;
        --version) VERSION="$2"; shift 2 ;;
        --output) OUTPUT="$2"; shift 2 ;;
        -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
        *) echo "未知参数：$1" >&2; exit 2 ;;
    esac
done

[[ -s "$BOOT_IMG" ]] || { echo "缺少 boot 镜像：$BOOT_IMG" >&2; exit 1; }
[[ -n "$VERSION" ]] || { echo "缺少 --version" >&2; exit 1; }

# normal 包不能混进 server boot（cmdline 带 modprobe.blacklist 会禁用 modem）
if [[ "$VARIANT" == "normal" ]] \
    && head -c 1632 "$BOOT_IMG" | grep -aq 'modprobe.blacklist'; then
    echo "boot 镜像带 modprobe.blacklist，疑似 server boot，拒绝打包 normal" >&2
    exit 1
fi

SLUG="${TARGET//-/_}"
case "$VARIANT" in
    server) PKG="ufi210-$SLUG-kernel-image-n-modem-gps"; OTHER_PKG="ufi210-$SLUG-kernel-image" ;;
    normal) PKG="ufi210-$SLUG-kernel-image"; OTHER_PKG="ufi210-$SLUG-kernel-image-n-modem-gps" ;;
    *) echo "variant 只能是 server 或 normal" >&2; exit 2 ;;
esac

TARGET_CONF="$PWD/targets/$TARGET.conf"
if [[ -f "$TARGET_CONF" ]]; then
    . "$TARGET_CONF"
fi
MODEL="${DTB_MODEL:-}"

STAGE="$PWD/.build/deb/${PKG}_${VERSION}"
rm -rf "$STAGE"
mkdir -p "$STAGE/DEBIAN" "$STAGE/usr/lib/ufi210/boot" "$STAGE/usr/lib/ufi210/kernel" "$STAGE/etc/ufi210"

install -m 0644 "$BOOT_IMG" "$STAGE/usr/lib/ufi210/boot/boot.img"
BOOT_SHA="$(sha256sum "$BOOT_IMG" | awk '{print $1}')"

cat > "$STAGE/etc/ufi210/kernel-target" <<EOF
target=$TARGET
variant=$VARIANT
version=$VERSION
boot_sha256=$BOOT_SHA
model='$MODEL'
EOF

cat > "$STAGE/DEBIAN/control" <<EOF
Package: $PKG
Version: $VERSION
Architecture: armhf
Maintainer: $MAINTAINER
Section: kernel
Priority: optional
Installed-Size: $(du -sk "$STAGE/usr" | awk '{print $1}')
Conflicts: $OTHER_PKG
Replaces: $OTHER_PKG
Description: ufi210 kernel boot image ($VARIANT, $TARGET)
 预组装的 Android boot 镜像（kernel + DTB + QCDT + initramfs）。
 安装后由 postinst 写入 boot 分区，旧镜像备份到 /boot/ufi210/。
 与 $OTHER_PKG 互斥，安装时自动替换。
EOF

cat > "$STAGE/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e

BOOT=/dev/mmcblk0p20
IMG=/usr/lib/ufi210/boot/boot.img
BACKUP_DIR=/boot/ufi210

if [ ! -b "$BOOT" ]; then
    echo "ufi210-kernel: $BOOT 不存在，跳过写入" >&2
    exit 0
fi
if [ ! -s "$IMG" ]; then
    echo "ufi210-kernel: 缺少 $IMG" >&2
    exit 1
fi

MODEL="$(tr -d '\0' < /proc/device-tree/model 2>/dev/null || true)"
. /etc/ufi210/kernel-target 2>/dev/null || true
if [ -n "${model:-}" ] && [ -n "$MODEL" ] && [ "$MODEL" != "$model" ]; then
    echo "ufi210-kernel: 设备 model '$MODEL' 与包 '$model' 不匹配，拒绝写入" >&2
    echo "ufi210-kernel: 确需写入请设置 UFI210_KERNEL_FORCE=1" >&2
    if [ "${UFI210_KERNEL_FORCE:-0}" != "1" ]; then
        exit 1
    fi
fi

mkdir -p "$BACKUP_DIR"
if [ -b "$BOOT" ]; then
    dd if="$BOOT" of="$BACKUP_DIR/boot.img.prev" bs=1M count=11 2>/dev/null || true
fi

echo "ufi210-kernel: 写入 $IMG -> $BOOT"
dd if="$IMG" of="$BOOT" bs=1M conv=fsync
sync
echo "ufi210-kernel: 完成，旧镜像已备份到 $BACKUP_DIR/boot.img.prev"
EOF
chmod 0755 "$STAGE/DEBIAN/postinst"

mkdir -p "$OUTPUT"
DEB="$OUTPUT/${PKG}_${VERSION}_armhf.deb"
dpkg-deb --root-owner-group --build "$STAGE" "$DEB" >/dev/null
echo "$DEB"
