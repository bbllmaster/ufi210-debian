#!/usr/bin/env bash
# 构建 server 变体内核：关闭 MPSS(modem/GPS)、WCNSS(WiFi/BT)、相关 QMI 模块，
# 并在 DTB 中释放 modem/wcnss 的 reserved-memory，同时解锁 1.248/1.2672 GHz 档位。
set -euo pipefail
export LC_ALL=C.UTF-8
export LOCALVERSION=
SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-1781860238}"
export SOURCE_DATE_EPOCH
export KBUILD_BUILD_TIMESTAMP="@$SOURCE_DATE_EPOCH"
export KBUILD_BUILD_USER=msm8909
export KBUILD_BUILD_HOST=builder
export KBUILD_BUILD_VERSION=1

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_ROOT="${SOURCE_ROOT:-$PROJECT_ROOT/.build/msm8909-kernel-source}"
DONOR="$SRC_ROOT/linux-prep"
SRC="$SRC_ROOT/linux-server"
OBJ="${BUILD_DIR:-$PROJECT_ROOT/.build/server-kernel}"
OUT="${OUT_DIR:-$PROJECT_ROOT/out/mainline/kernel-server}"
REFERENCE_CONFIG="$PROJECT_ROOT/configs/linux-msm8909-reference.config"
PATCH_FILE="$PROJECT_ROOT/patches/linux/0001-arm-dts-qcom-add-zu02-dw01-minimal.patch"
KERNEL_COMMIT="${KERNEL_COMMIT:-410d5647742474d7ed3eaa1b12aef09df18c2633}"
KERNEL_REPO="${KERNEL_REPO:-https://github.com/weikaizhi4/linux.git}"
TARGET="${TARGET:-zu02-dw01}"
if [[ -f "$PROJECT_ROOT/targets/$TARGET.conf" ]]; then
    . "$PROJECT_ROOT/targets/$TARGET.conf"
fi
DTB_NAME="${DTB_NAME:-qcom-msm8909-zu02-dw01.dtb}"

log() { printf '[%(%H:%M:%S)T] %s\n' -1 "$*"; }

if [[ ! -d "$DONOR/.git" ]]; then
    log "缺少内核源码 donor，克隆 $KERNEL_REPO"
    rm -rf "$DONOR"
    git clone --filter=blob:none "$KERNEL_REPO" "$DONOR"
fi
[[ -d "$DONOR/.git" ]] || { echo "缺少内核源码 donor：$DONOR" >&2; exit 1; }
if [[ ! -d "$SRC/.git" ]]; then
    log "从 donor 克隆 server 源码树"
    git clone --shared "$DONOR" "$SRC"
fi
git -C "$SRC" checkout -f "$KERNEL_COMMIT"
if [[ "${WCN36XX_FIXED_RATE:-0}" == "1" ]] && ! grep -q 'FIXED_RATE, 135' "$SRC/drivers/net/wireless/ath/wcn36xx/smd.c"; then
    git -C "$SRC" apply "$PROJECT_ROOT/patches/linux/0002-wcn36xx-fixed-rate-135.patch"
    log "已应用 wcn36xx 固定速率实验补丁"
fi
if [[ "${WCN36XX_3610_CFG:-0}" == "1" ]] && ! grep -q 'RETRYRATE_SECONDARY, 131' "$SRC/drivers/net/wireless/ath/wcn36xx/smd.c"; then
    git -C "$SRC" apply "$PROJECT_ROOT/patches/linux/0003-wcn36xx-wcn3610-cfg.patch"
    log "已应用 WCN3610 参数实验补丁"
fi
if [[ "${WCN36XX_NO_PWR_CTRL:-0}" == "1" ]] && ! grep -q 'TX_PWR_CTRL_ENABLE, 0' "$SRC/drivers/net/wireless/ath/wcn36xx/smd.c"; then
    git -C "$SRC" apply "$PROJECT_ROOT/patches/linux/0004-wcn36xx-disable-pwr-ctrl.patch"
    log "已应用关闭功率控制实验补丁"
fi
if [[ -n "${WCN36XX_MAX_POWER_DBM:-}" ]] \
    && ! grep -q 'msg_body.max_tx_power = 10;' "$SRC/drivers/net/wireless/ath/wcn36xx/smd.c"; then
    git -C "$SRC" apply "$PROJECT_ROOT/patches/linux/0005-wcn36xx-max-tx-power-10.patch"
    log "已应用 max_tx_power=10dBm 实验补丁"
fi
if [[ -f "$SRC/arch/arm/boot/dts/qcom/qcom-msm8909-zu02-dw01.dts" ]]; then
    log "DTS 补丁已应用"
else
    git -C "$SRC" apply "$PATCH_FILE"
    log "DTS 补丁已应用"
fi

target_dts="$PROJECT_ROOT/patches/linux/dts/${DTB_NAME%.dtb}.dts"
if [[ -f "$target_dts" ]]; then
    install -m 0644 "$target_dts" "$SRC/arch/arm/boot/dts/qcom/${DTB_NAME%.dtb}.dts"
    if ! grep -q "$DTB_NAME" "$SRC/arch/arm/boot/dts/qcom/Makefile"; then
        printf 'dtb-$(CONFIG_ARCH_QCOM) += %s\n' "$DTB_NAME" >> "$SRC/arch/arm/boot/dts/qcom/Makefile"
    fi
    log "已加入目标 DTS：${DTB_NAME%.dtb}.dts"
fi

mkdir -p "$OBJ" "$OUT"
cp "$REFERENCE_CONFIG" "$OBJ/.config"
make -s -C "$SRC" O="$OBJ" ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- olddefconfig

log "关闭 modem/GPS 相关配置（保留 WCNSS/Wi-Fi/蓝牙）"
"$SRC/scripts/config" --file "$OBJ/.config" \
    -d QCOM_Q6V5_MSS \
    -d QCOM_BAM_DMUX \
    -d RPMSG_WWAN_CTRL \
    -e WCN36XX -e QCOM_WCNSS_PIL -e QCOM_WCNSS_CTRL -e QCOM_RMTFS_MEM \
    -d USB_G_SERIAL -e USB_CONFIGFS -e USB_F_RNDIS -e USB_F_ACM
make -s -C "$SRC" O="$OBJ" ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- olddefconfig

log "编译 server zImage 与 DTB"
rm -f "$OBJ/arch/arm/boot/dts/qcom/$DTB_NAME"
make -C "$SRC" O="$OBJ" ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- -j"${JOBS:-8}" \
    zImage "qcom/$DTB_NAME"

DTB="$OBJ/arch/arm/boot/dts/qcom/$DTB_NAME"
log "释放 reserved-memory 并解锁高频 OPP"
for node in mpss@88000000 mba@8dc00000; do
    fdtput -t x "$DTB" "/reserved-memory/$node" reg 0 0
done
fdtput -t x "$DTB" /cpu-opp-table/opp-1248000000 opp-supported-hw 0xff
fdtput -t x "$DTB" /cpu-opp-table/opp-1267200000 opp-supported-hw 0xff

install -m 0644 "$OBJ/arch/arm/boot/zImage" "$OUT/vmlinuz"
install -m 0644 "$DTB" "$OUT/$DTB_NAME"
install -m 0644 "$OBJ/.config" "$OUT/config"
install -m 0644 "$OBJ/System.map" "$OUT/System.map"
{
    printf 'kernel_profile=server\n'
    printf 'kernel_release=%s\n' "$(make -s -C "$SRC" O="$OBJ" ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- kernelrelease)"
    printf 'kernel_commit=%s\n' "$KERNEL_COMMIT"
    printf "disabled=qcom_q6v5_mss,qcom_bam_dmux,rpmsg_wwan_ctrl\n"
    printf "released_reserved=mpss@88000000,mba@8dc00000\n"
    printf 'opp_unlocked=1248000000,1267200000\n'
    printf 'kernel_sha256=%s\n' "$(sha256sum "$OUT/vmlinuz" | awk '{print $1}')"
    printf 'dtb_sha256=%s\n' "$(sha256sum "$OUT/$DTB_NAME" | awk '{print $1}')"
} > "$OUT/BUILD-MANIFEST.txt"
log "完成：$OUT"
ls -lh "$OUT"
