# 通信品質診断

## 手動CLI

- `sudo pi-panctl bt quality`：BNEPのsysfs親hciN:handleと接続中ACLを照合。特定できない場合はUNKNOWNと候補一覧を表示し、別のBluetooth機器をPANと誤認しない。明示的に調べる場合は `sudo pi-panctl bt quality hci0 02:00:00:00:00:01` （例示MACを実際のACL peerに変更）。明示指定はPANとの対応を保証しない。
- `sudo pi-panctl bt monitor`：6回の手動スナップショット（各回後5秒、Ctrl-C可）。HCIデータやMACをキャッシュ・永続記録しない。hcitool/hciconfigは旧式で、利用不可・権限不足ならUNKNOWN。
- `sudo pi-panctl diagnose`：リンク、ドライバ、ルート、BNEP/bridgeカウンター、qdisc、Bluetooth品質。ローカル出力にネットワーク識別子が含まれるので外部共有前に匿名化する。
- `pi-status`：既存キャッシュに周波数帯・MHz・RX/TX PHY Mbps。実効速度ではない。古いキャッシュ・未対応コマンドはUNKNOWN。HCI問い合わせは通常のステータス更新に追加しない。

## iperf3

任意でインストールする場合は常駐サービスの公開範囲を確認する（Debianのパッケージ設定でサービス起動する場合あり）。ツールは既存サービスを停止しない。

Pi: `sudo pi-panctl bench serve`（btnap0/192.168.44.1:5202にアドレスとデバイスを束縛、最大180秒、前景起動、Ctrl-Cで終了）。Host: `sudo pi-panctl bench pan`、`sudo pi-panctl bench pan --udp`（TCP両方向20秒/4KiB、UDP 100/200/300/500Kbps、512B、各15秒）。Hostは直接BNEP経路とPAN送信元IPを要求し、デバイス束縛失敗時に別経路へフォールバックしない。別のPANアドレス体系・BNEP命名には未対応。ポート競合時は失敗し、他プロセスを停止しない。測定は回線を飽和させ得るため業務中は注意。

`sudo pi-panctl bench wan` は接続中STA wlan0からCloudflareへ25MBダウンロード/10MBアップロードを行う。外部通信でありWi-Fi単体速度ではない。企業ネットワークでの実行可否を確認する。CLIは自動実行しない。

## 実測記録（2026-12-01、匿名化）

| 指標 | 観測値 |
|---|---|
| USB Wi-Fi | 5660 MHz、40 MHz、RSSI -68 dBm、PHY RX 81/TX 135 Mbps |
| WAN ping | 20/20応答、平均90.062 ms、0% loss |
| PAN ping | 50/50応答、平均41.233 ms、最大164.911 ms |
| TCP PAN、4 KiB | PC→Pi 305 Kbps、Pi→PC 441 Kbps（受信側） |
| UDP 100K/512B | 99.7 Kbps、0/367 loss、10.509 ms jitter |
| UDP 200K/512B | 200 Kbps、0/733 loss、16.615 ms jitter |
| UDP 300K/512B | 299 Kbps、0/1099 loss、15.514 ms jitter |
| UDP 500K/512B | 328 Kbps、363/1698 loss (21%)、9.368 ms jitter |
| AFH | 2回とも20/79 channels |
| Classic RSSI/LQ/TX power | 0 (relative)、107–117 (vendor-specific)、12/12 dBm |

300Kbpsでロス0%はPC→Pi、15秒の観測であり保証帯域ではない。500Kbpsで飽和。TCPはreceiver summaryを採用し、senderはソケットへの投入量を含む。AFHの少なさは干渉等の手掛かりだが原因を断定しない。RSSI 0は0 dBmではない。Link policy SNIFFは許可状態であり現在のモードではない。TCP再送0は無線再送0を意味しない。UART速度は設定値、qdiscは観測時点の情報。USB Hub/HDMI/Boltは運用上保持。変更前の比較測定はなく、5GHz化による改善量は未確定。新CLI・タイマーの実機検証は別途必要。設定変更や追加測定は自動実施しない。

参照: https://manpages.debian.org/trixie/iperf3/iperf3.1.en.html 、https://github.com/bluez/bluez/blob/master/doc/hcitool.rst
