#!/usr/bin/env bash
# 为一个 target 生成发布包：刷机镜像 zip + 内核 deb（含 apt 索引）。
#
# 用法：
#   scripts/build_release_bundle.sh --target jz04_v21 --version v1.3
#   scripts/build_release_bundle.sh --target zu02-dw01 --version v1.3 \
#       --rootfs-dir out/mainline/trixie/debian-large-rootfs \
#       --server-boot out/mainline/kernel-server/boot-no-gps-no-modem.img
set -euo pipefail
export LC_ALL=C.UTF-8

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET="zu02-dw01"
VERSION=""
OUT_ROOT="$PROJECT_ROOT/out/release"
ROOTFS_DIR=""
SERVER_BOOT=""
SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-1781860238}"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --target) TARGET="$2"; shift 2 ;;
        --version) VERSION="$2"; shift 2 ;;
        --out) OUT_ROOT="$2"; shift 2 ;;
        --rootfs-dir) ROOTFS_DIR="$2"; shift 2 ;;
        --server-boot) SERVER_BOOT="$2"; shift 2 ;;
        -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
        *) echo "未知参数：$1" >&2; exit 2 ;;
    esac
done

[[ -n "$VERSION" ]] || { echo "缺少 --version" >&2; exit 1; }

case "$TARGET" in
    zu02-dw01)
        ROOTFS_DIR="${ROOTFS_DIR:-$PROJECT_ROOT/out/mainline/trixie/debian-large-rootfs}"
        SERVER_BOOT="${SERVER_BOOT:-$PROJECT_ROOT/out/mainline/kernel-server/boot-no-gps-no-modem.img}"
        ;;
    jz04_v21)
        ROOTFS_DIR="${ROOTFS_DIR:-$PROJECT_ROOT/out/mainline/trixie/jz04_v21/debian-large-rootfs}"
        SERVER_BOOT="${SERVER_BOOT:-$PROJECT_ROOT/out/mainline/kernel-jz04/boot-jz04dts.img}"
        ;;
    ufi-1-wam-v1.13|ufi_1_wam_v1.13)
        ROOTFS_DIR="${ROOTFS_DIR:-$PROJECT_ROOT/out/mainline/trixie/$TARGET/debian-large-rootfs}"
        SERVER_BOOT="${SERVER_BOOT:-$PROJECT_ROOT/out/mainline/kernel-$TARGET/boot.img}"
        ;;
    *) echo "未知 target：$TARGET" >&2; exit 2 ;;
esac

NORMAL_BOOT="$ROOTFS_DIR/boot.img"
for f in "$ROOTFS_DIR/system.img" "$ROOTFS_DIR/cache.img" "$ROOTFS_DIR/userdata.img" "$NORMAL_BOOT" "$SERVER_BOOT"; do
    [[ -s "$f" ]] || { echo "缺少发布输入：$f" >&2; exit 1; }
done

TARGET_OUT="$OUT_ROOT/$VERSION/$TARGET"
STAGE="$TARGET_OUT/stage/ufi210-$TARGET-$VERSION"
rm -rf "$TARGET_OUT/stage"
mkdir -p "$STAGE" "$TARGET_OUT/deb"

install -m 0644 "$ROOTFS_DIR/system.img" "$STAGE/system.img"
install -m 0644 "$ROOTFS_DIR/cache.img" "$STAGE/cache.img"
install -m 0644 "$ROOTFS_DIR/userdata.img" "$STAGE/userdata.img"
install -m 0644 "$NORMAL_BOOT" "$STAGE/boot.img"
install -m 0644 "$SERVER_BOOT" "$STAGE/boot-no-gps-no-modem.img"

cat > "$STAGE/README.md" <<EOF
# ufi210 Debian $VERSION ($TARGET)

## 分区

| 文件 | 分区 | 说明 |
|---|---|---|
| boot.img | boot | 正常内核（modem/WiFi 可用） |
| boot-no-gps-no-modem.img | boot | 关闭 modem/GPS，内存 486 MB，可选 |
| system.img | system | Debian 根文件系统 |
| cache.img | cache | 恢复出厂分区 |
| userdata.img | userdata | 首次启动的 dm 根卷 |

## 写入

9008 EDL：

\`\`\`
edl.py w boot boot.img
edl.py w system system.img
edl.py w cache cache.img
edl.py w userdata userdata.img
edl.py reset
\`\`\`

或系统内 adb：

\`\`\`
scripts/flash_partition_adb.sh boot boot.img
scripts/flash_partition_adb.sh system system.img
scripts/flash_partition_adb.sh cache cache.img
scripts/flash_partition_adb.sh userdata userdata.img
\`\`\`

boot 分区位置：\`/dev/mmcblk0p20\`。
EOF

(cd "$STAGE" && sha256sum system.img cache.img userdata.img boot.img boot-no-gps-no-modem.img > SHA256SUMS)

python3 "$PROJECT_ROOT/scripts/create_deterministic_zip.py" \
    "$STAGE" "$TARGET_OUT/ufi210-$TARGET-$VERSION.zip" \
    --source-date-epoch "$SOURCE_DATE_EPOCH" >/dev/null

# 内核 deb：normal + server
bash "$PROJECT_ROOT/scripts/build_kernel_deb.sh" \
    --boot "$NORMAL_BOOT" --variant normal --target "$TARGET" \
    --version "${VERSION#v}" --output "$TARGET_OUT/deb" >/dev/null
bash "$PROJECT_ROOT/scripts/build_kernel_deb.sh" \
    --boot "$SERVER_BOOT" --variant server --target "$TARGET" \
    --version "${VERSION#v}" --output "$TARGET_OUT/deb" >/dev/null

# 文件名加 target 前缀，避免两个 target 的 deb 在 Release 中同名覆盖
for deb in "$TARGET_OUT"/deb/ufi210-kernel-image*_"${VERSION#v}"_armhf.deb; do
    [[ -e "$deb" ]] || continue
    base="$(basename "$deb")"
    mv "$deb" "$TARGET_OUT/deb/ufi210-$TARGET-${base#ufi210-}"
done

UFI210_REPO_GNUPGHOME="${UFI210_REPO_GNUPGHOME:-}" \
    bash "$PROJECT_ROOT/scripts/build_kernel_deb_repo.sh" "$TARGET_OUT/deb" >/dev/null

# apt 索引也加 target 前缀，避免多 target Release 中同名覆盖
for meta in Packages Packages.gz Release Release.gpg InRelease; do
    [[ -e "$TARGET_OUT/deb/$meta" ]] || continue
    mv "$TARGET_OUT/deb/$meta" "$TARGET_OUT/deb/$TARGET-$meta"
done

rm -rf "$TARGET_OUT/stage"
echo "刷机包：$TARGET_OUT/ufi210-$TARGET-$VERSION.zip"
echo "内核 deb：$TARGET_OUT/deb"
