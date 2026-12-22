#!/usr/bin/env bash
#
# Build OpenIPC firmware for EZVIZ CS-C2SHW (Hi3518EV200, 16 MB NOR)
# with the Marvell 88W8801 SDIO Wi-Fi module (02df:9139).
#
# Run on Linux (Ubuntu 22.04/24.04, WSL2 or Docker). Needs the usual Buildroot
# host packages: build-essential git wget bc bzip2 cpio file perl patch
# python3 rsync unzip tar gzip sed diffutils findutils libncurses-dev
# libssl-dev xz-utils.
#
# Result:
#   work/firmware/output/images/firmware.bin
#   work/firmware/output/images/openipc.hi3518ev200-nor-lite-split.tgz
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="${WORK:-$HERE/work}"
FW="$WORK/firmware"
BOARD="hi3518ev200_c2shw"
DEFCONFIG="br-ext-chip-hisilicon/configs/${BOARD}_defconfig"
KCONFIG="br-ext-chip-hisilicon/board/hi3516cv200/hi3518ev200.generic.config"
PATCH_SRC="$HERE/patches/0001-dts-hi3518ev20x-demb-add-sdio1-pinmux.patch"
PATCH_DST="general/package/all-patches/linux/0020-hi3518ev20x-demb-add-sdio1-pinmux.patch"
KPATCH_SRC="$HERE/patches/0021-himci-nonremovable-card-detect.patch"
KPATCH_DST="general/package/all-patches/linux/0021-himci-nonremovable-card-detect.patch"
RPATCH_SRC="$HERE/patches/0022-himci-sysfs-rescan.patch"
RPATCH_DST="general/package/all-patches/linux/0022-himci-sysfs-rescan.patch"
FW_BIN="$HERE/overlay/lib/firmware/mrvl/sd8801_uapsta.bin"

command -v make >/dev/null || { echo "make not found" >&2; exit 1; }
command -v git  >/dev/null || { echo "git not found"  >&2; exit 1; }
[ -f "$PATCH_SRC" ] || { echo "missing $PATCH_SRC" >&2; exit 1; }
[ -f "$KPATCH_SRC" ] || { echo "missing $KPATCH_SRC" >&2; exit 1; }
[ -f "$RPATCH_SRC" ] || { echo "missing $RPATCH_SRC" >&2; exit 1; }
[ -f "$FW_BIN" ]    || { echo "missing $FW_BIN" >&2; exit 1; }

mkdir -p "$WORK"

if [ ! -d "$FW/.git" ]; then
    git clone --depth 1 https://github.com/OpenIPC/firmware.git "$FW"
fi
cd "$FW"

echo "== 1/6 kernel config: Marvell wireless + mwifiex_sdio"
sed -i 's|^# CONFIG_WLAN_VENDOR_MARVELL is not set$|CONFIG_WLAN_VENDOR_MARVELL=y|' "$KCONFIG"
grep -q '^CONFIG_WLAN_VENDOR_MARVELL=y$' "$KCONFIG" || {
    echo "CONFIG_WLAN_VENDOR_MARVELL not found in $KCONFIG" >&2; exit 1; }
sed -i '/^# CONFIG_MWIFIEX is not set$/d; /^# CONFIG_MWIFIEX_SDIO is not set$/d' "$KCONFIG"
grep -q '^CONFIG_MWIFIEX=m$'      "$KCONFIG" || echo 'CONFIG_MWIFIEX=m'      >> "$KCONFIG"
grep -q '^CONFIG_MWIFIEX_SDIO=m$' "$KCONFIG" || echo 'CONFIG_MWIFIEX_SDIO=m' >> "$KCONFIG"

echo "== 2/6 kernel patches: SDIO1 pinmux + himci non-removable detect"
install -m 644 "$PATCH_SRC" "$PATCH_DST"
install -m 644 "$KPATCH_SRC" "$KPATCH_DST"
install -m 644 "$RPATCH_SRC" "$RPATCH_DST"

echo "== 3/6 firmware + overlay"
install -d general/overlay/lib/firmware/mrvl
install -m 644 "$FW_BIN" general/overlay/lib/firmware/mrvl/sd8801_uapsta.bin
install -d general/overlay/etc/init.d
install -m 755 "$HERE/overlay/etc/init.d/S71sdio" general/overlay/etc/init.d/S71sdio
mkdir -p general/overlay/etc
touch general/overlay/etc/modules
grep -qx 'mwifiex_sdio' general/overlay/etc/modules || echo 'mwifiex_sdio' >> general/overlay/etc/modules

echo "== 4/6 board defconfig: lite + 16 MB flash"
sed 's|^BR2_OPENIPC_FLASH_SIZE="8"$|BR2_OPENIPC_FLASH_SIZE="16"|' \
    br-ext-chip-hisilicon/configs/hi3518ev200_lite_defconfig > "$DEFCONFIG"
grep -q '^BR2_OPENIPC_FLASH_SIZE="16"$' "$DEFCONFIG" || {
    echo "flash size 8 not found in lite defconfig" >&2; exit 1; }

echo "== 5/6 build (this takes a while)"
make BOARD="$BOARD"

echo "== 6/6 checks"
IMG="$FW/output/images"
ls -l "$IMG/firmware.bin" "$IMG/openipc.hi3518ev200-nor-lite-split.tgz"
python3 - "$IMG/firmware.bin" <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()
print("firmware.bin size:", len(d))
print("has sdio1_pins in DTB:", b"sdio1_pins" in d)
print("has cap-sdio-irq in DTB:", b"cap-sdio-irq" in d)
PY
ls -l "$FW"/output/target/lib/modules/*/kernel/drivers/net/wireless/marvell/mwifiex/*.ko
ls -l "$FW/output/target/lib/firmware/mrvl/sd8801_uapsta.bin"
echo "DONE: $IMG/firmware.bin"
echo "      $IMG/openipc.hi3518ev200-nor-lite-split.tgz"
