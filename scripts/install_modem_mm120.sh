#!/usr/bin/env bash
# 把 Debian 12 的 ModemManager 1.20.4 侧载进 rootfs（仅 jz04 使用）。
#
# 用法：install_modem_mm120.sh <rootfs> <cache-dir> <url> <sha256> <dropin>
#
# 不经过 dpkg、不写 /usr、不注册包：只把 .deb 解包到 /opt/mm120，
# 再装一个排序最后的 systemd drop-in 让 ExecStart 指向它。删目录即回滚。
#
# 由 build_debian_cache.sh 在 MODEM_MANAGER_VARIANT=mm120 时调用。
set -euo pipefail

die() {
    printf '错误：%s\n' "$*" >&2
    exit 1
}

[[ $# -eq 5 ]] || die "用法：$0 <rootfs> <cache-dir> <url> <sha256> <dropin>"
ROOTFS="$1"
CACHE_DIR="$2"
URL="$3"
EXPECTED_SHA256="$4"
DROPIN_SOURCE="$5"

[[ -d "$ROOTFS" ]] || die "rootfs 目录不存在：$ROOTFS"
[[ -s "$DROPIN_SOURCE" ]] || die "缺少 drop-in 源文件：$DROPIN_SOURCE"
[[ "$EXPECTED_SHA256" =~ ^[0-9a-f]{64}$ ]] || die "SHA256 格式非法：$EXPECTED_SHA256"

for command_name in dpkg-deb file grep install sha256sum wget; do
    command -v "$command_name" >/dev/null 2>&1 || die "缺少命令：$command_name"
done

deb_name="${URL##*/}"
deb_path="$CACHE_DIR/$deb_name"
if [[ ! -s "$deb_path" ]]; then
    install -d -m 0755 "$CACHE_DIR"
    printf '下载 ModemManager 1.20.4：%s\n' "$URL"
    wget -q -O "$deb_path.part" "$URL" || die "下载失败：$URL"
    mv "$deb_path.part" "$deb_path"
fi
actual_sha256="$(sha256sum "$deb_path" | awk '{print $1}')"
[[ "$actual_sha256" == "$EXPECTED_SHA256" ]] \
    || die "ModemManager 1.20.4 校验失败：期望 $EXPECTED_SHA256，实际 $actual_sha256"

install -d -m 0755 "$ROOTFS/opt/mm120"
dpkg-deb -x "$deb_path" "$ROOTFS/opt/mm120"
[[ -x "$ROOTFS/opt/mm120/usr/sbin/ModemManager" ]] \
    || die "解包后缺少 /opt/mm120/usr/sbin/ModemManager"
file "$ROOTFS/opt/mm120/usr/sbin/ModemManager" | grep -q 'ELF 32-bit.*ARM' \
    || die "/opt/mm120/usr/sbin/ModemManager 不是 32 位 ARM ELF"

dropin_dir="$ROOTFS/etc/systemd/system/ModemManager.service.d"
install -d -m 0755 "$dropin_dir"
install -m 0644 "$DROPIN_SOURCE" "$dropin_dir/zzz-ufi210-mm120.conf"
grep -q 'ExecStart=/opt/mm120/usr/sbin/ModemManager' \
    "$dropin_dir/zzz-ufi210-mm120.conf" \
    || die "zzz-ufi210-mm120.conf 的 ExecStart 未指向 /opt/mm120"

printf '已固化 ModemManager 1.20.4：/opt/mm120 + zzz-ufi210-mm120.conf\n'
