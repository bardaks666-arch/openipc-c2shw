# CS-C2SHW (Hi3518EV200) — OpenIPC с Marvell 88W8801 SDIO

Комплект для сборки образа OpenIPC с драйвером `mwifiex_sdio` и прошивкой
`sd8801_uapsta.bin`.

## Важно: сборка в этом окружении не запускалась

На этом ПК нет WSL, Docker и Linux-тулчейна (`wsl --status` — «WSL не
установлен», `docker` не найден, `make`/`gcc` отсутствуют, прав администратора
нет). Поэтому готового `firmware.bin` здесь нет. Всё, что можно было сделать без
Linux, сделано и проверено:

- `overlay/lib/firmware/mrvl/sd8801_uapsta.bin` — официальная прошивка
  linux-firmware, 255 988 байт, sha256
  `585e3779a779a394dcb26ab5dd3d2916fc58f19566935f6cac0a8982d8a6ba54`.
- `patches/0001-dts-hi3518ev20x-demb-add-sdio1-pinmux.patch` — патч DTS;
  проверен `git apply --check` на исходнике `hi3518ev20x-demb.dts` из ветки
  `openipc/linux` `hisilicon-hi3516cv200`.
- `build.sh` — скрипт сборки (синтаксис проверен `bash -n`, правки конфигов
  прогнаны на копиях `hi3518ev200.generic.config` и
  `hi3518ev200_lite_defconfig`).
- `run-in-docker.sh` — запуск сборки в контейнере `ubuntu:24.04`.

## Что делает build.sh

1. Клонирует `OpenIPC/firmware` (`work/firmware`).
2. В `br-ext-chip-hisilicon/board/hi3516cv200/hi3518ev200.generic.config`:
   - `# CONFIG_WLAN_VENDOR_MARVELL is not set` → `CONFIG_WLAN_VENDOR_MARVELL=y`
   - добавляет `CONFIG_MWIFIEX=m` и `CONFIG_MWIFIEX_SDIO=m`
3. Кладёт DTS-патч в `general/package/all-patches/linux/0020-...patch`.
   Патч добавляет в `hi3518ev20x-demb.dts`:
   - `&pmux { sdio1_pins: sdio1_pins { pinctrl-single,pins = <0x10 4 0x18 4
     0x1c 4 0x20 4 0x24 4 0x28 4 0x34 4>; }; };`
   - в `&mmc1_sd`: `pinctrl-names = "default"`, `pinctrl-0 = <&sdio1_pins>`,
     `cap-sdio-irq`, `non-removable` (там уже есть `bus-width = <4>`).
4. Кладёт `sd8801_uapsta.bin` в `general/overlay/lib/firmware/mrvl/` и
   добавляет `mwifiex_sdio` в `general/overlay/etc/modules` (автозагрузка).
5. Делает `br-ext-chip-hisilicon/configs/hi3518ev200_c2shw_defconfig` — копию
   lite-профиля с `BR2_OPENIPC_FLASH_SIZE="16"`.
6. Запускает `make BOARD=hi3518ev200_c2shw` и печатает проверки.

## Как собрать

Вариант A, WSL2 (Ubuntu 22.04/24.04), из папки `_build/c2shw`:

```bash
sudo apt-get update
sudo apt-get install -y build-essential git wget bc bzip2 cpio file perl patch \
    python3 rsync unzip tar gzip sed diffutils findutils libncurses-dev \
    libssl-dev xz-utils ca-certificates
chmod +x build.sh
./build.sh
```

Вариант B, Docker Desktop:

```bash
chmod +x build.sh run-in-docker.sh
./run-in-docker.sh
```

Сборка идёт долго (скачивание тулчейна и пакетов, сборка ядра и rootfs).

## Результат сборки

Пути после успешной сборки:

- `work/firmware/output/images/firmware.bin` — uImage (с пропатченным DTB) +
  squashfs.
- `work/firmware/output/images/openipc.hi3518ev200-nor-lite-split.tgz` — пакет
  для `sysupgrade` (firmware.bin + md5).
- `work/firmware/output/images/uImage`, `rootfs.squashfs` — по отдельности.
- `work/firmware/output/target/lib/modules/4.9.37/kernel/drivers/net/wireless/marvell/mwifiex/mwifiex.ko`
  и `mwifiex_sdio.ko`.
- `work/firmware/output/target/lib/firmware/mrvl/sd8801_uapsta.bin`.

Проверка, что патч DTB попал в образ (то же делает build.sh в конце):

```bash
python3 - work/firmware/output/images/firmware.bin <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()
print("size:", len(d), "sdio1_pins:", b"sdio1_pins" in d, "cap-sdio-irq:", b"cap-sdio-irq" in d)
PY
```

Ожидается `sdio1_pins: True`, `cap-sdio-irq: True`, размер не больше ~15.7 МБ.

## Прошивка (если камера уже на OpenIPC)

`sysupgrade` пишет только раздел `firmware` (с 0x50000). Разделы `u-boot`
(0x0–0x40000) и `env` (0x40000–0x50000) не трогаются: MAC (`ethaddr`) и
настройки Wi-Fi (`wlanssid`/`wlanpass`) в env сохраняются.

```bash
# на камере — бэкап env
fw_printenv > /tmp/env.backup
cat /tmp/env.backup

# с ПК — залить пакет
scp work/firmware/output/images/openipc.hi3518ev200-nor-lite-split.tgz root@<IP>:/tmp/

# на камере
sysupgrade --archive=/tmp/openipc.hi3518ev200-nor-lite-split.tgz
```

Профиль сборки тот же (`hi3518ev200`), а версия другая, поэтому
`--force_soc`/`--force_ver` не нужны. `-n` не использовать — он стирает
overlay. Если `sysupgrade` попросит, можно добавить `--force_ver`.

После перезагрузки проверить, что env на месте:

```bash
fw_printenv | grep -E "ethaddr|wlanssid|wlanpass"
```

Если камера ещё на стоковой прошивке: сначала установить OpenIPC через U-Boot
(tftp/`run u`) по инструкции OpenIPC для hi3518ev200, затем шить этот образ
через `sysupgrade` или тем же U-Boot.

## Проверка после перезагрузки

```bash
dmesg | grep -iE "mmc|sdio|mwifiex"
ls /sys/bus/sdio/devices/
modprobe mwifiex_sdio
lsmod | grep -E "mwifiex|cfg80211"
ip link
```

Ожидаемо:

- в dmesg: `mmc1: new high speed SDIO card ...`, `mwifiex_sdio ... firmware:
  mrvl/sd8801_uapsta.bin`, `mwifiex_sdio ... FW download over ...`;
- в `/sys/bus/sdio/devices/` есть устройство с `vendor` = `0x02df` и
  `device` = `0x9139`;
- появился интерфейс `wlan0` (`ip link`).

Если `02df:9139` в `/sys/bus/sdio/devices/` не появился: проверить pinmux
`devmem 0x200f0010`…`0x200f0034` (должно быть `0x4`) и питание/PDn (pin 31)
88W8801.
