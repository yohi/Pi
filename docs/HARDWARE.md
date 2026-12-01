# 実機構成とUSB Wi-Fi

## 2026-12-01の観測

Raspberry Pi Zero 2 W、Debian 13、Linux 6.18.50+rpt-rpi-v8。TP-Link Archer T2U Nano (USB 2357:011e、RTL8811AU) は標準カーネルドライバ rtw88_8821au にバインドされ、追加DKMSなしで5GHz接続できた。内蔵BCM43430B0 Bluetooth 4.2はカーネルhci_uart_bcmで稼働し、専用ファームウェアbuild 0092をロード。PL011のDevice Tree max-speedは3,000,000 baud（実測UART速度ではない）。

## 手動移行

USB子機を接続し `lsusb`、`iw dev`、`nmcli device status`、`readlink -f /sys/class/net/wlan1/device/driver` で認識を確認する。インターフェース名は環境依存。Bluetooth PANなど独立した管理経路と復旧手段を確保してから `/boot/firmware/config.txt` をバックアップし、適用対象の `[all]` に `dtoverlay=disable-wifi` を追加する。再起動後に `iw dev`、`nmcli device status`、`bluetoothctl show` で検証。USB子機が wlan0 になる可能性がある。問題時は追加行を除去して再起動する。Bluetoothを維持するため `disable-bt` を使用せず、全Wi-Fiを止めるrfkillやnmcli radio wifi offも使用しない。

実機ではUSB子機がwlan0として5GHz STA接続し、Bluetooth PAN経由SSH、WAN疎通、Tailscaleのローカル稼働を観測した。実機のリポジトリcommitは照合していない。外付け子機での復旧AP、障害回復、長時間安定性、Tailscaleピア到達性は未検証。複数無線・AP同時使用は保証しない。Guardianのwlan0固定制約は維持する。インストーラはboot設定・ドライバを変更しない。

参照: https://www.raspberrypi.com/documentation/computers/configuration.html
