# PAN運用のセキュリティ

## 基本方針と確認方法

PiはBluetooth PAN経由で管理し、Wi-Fi STAは外部接続用、Tailscaleは既存の認可を利用する。PC側の業務用機器・USB Hubを維持する。Bluetooth非検出は通常の機器検索を抑えるだけで、無線の存在や既知アドレスへの接続を隠すものではない。セキュリティ設定にPAN速度改善の根拠はない。

Pi/Host双方で実行（任意、読み取り専用）:

~~~sh
sudo pi-panctl security status
sudo pi-panctl security audit
~~~

statusはBluetooth既定コントローラーの現在値、SSHグローバル設定、待ち受けソケット、サービス状態、firewallテーブルを表示。auditはBlueZ General設定の限定項目、HCI情報、接続・ペアリング、経路、nftables全体を追加する。TUIのSecurity Status/Auditも同じ処理。デモは実行しない。UNKNOWNは未取得/失敗であり、安全や危険の判定ではない。Match条件付きSSH設定、実際の外部到達性、暗号鍵の種類、Tailnet認可、別のファイアウォール実装などは自動判定しない。結果に識別子・アドレス等を含むため外部公開前に匿名化する。

## Bluetooth（Pi/Host共通）

新規登録時以外は次の状態を維持する。既存ペアリングを削除しない。Connectableを強制OFFにしない。

~~~sh
sudo bluetoothctl discoverable off
sudo bluetoothctl pairable off
bluetoothctl show
sudo btmgmt info
sudo hcitool con
bluetoothctl devices Paired
bluetoothctl devices Trusted
~~~

既存の /etc/bluetooth/main.conf の [General] セクションを確認して必要な項目だけ編集する（重複セクション・キーを作らない）。

~~~ini
[General]
DiscoverableTimeout = 120
PairableTimeout = 120
AlwaysPairable = false
JustWorksRepairing = never
SecureConnections = on
DebugKeys = false
~~~

設定ファイルと実際の状態は別。反映にBluetooth再起動が必要なら独立した管理経路を確保して保守時に実施する。新規登録時のみ一時的にdiscoverable/pairableをONにし、登録後は必ず双方OFFに戻す。AUTH/ENCRYPTはリンクの認証・暗号化の観測で、Secure Connectionsの鍵種別を証明しない。BLE・音声プロファイルやUART/AFH等を一律に変更しない。

## 不要サービス（Pi）

~~~sh
sudo ss -lntup
systemctl is-active iperf3.service avahi-daemon.socket avahi-daemon.service rpcbind.socket rpcbind.service
~~~

常駐iperf3が不要なら sudo systemctl disable --now iperf3.service 。手動起動のサーバーはpsでPID・引数を確認して個別に終了。今後の測定は pi-panctl bench serve（前景・最大180秒）。mDNS/.localが不要ならavahi-daemon.socketとavahi-daemon.serviceを、NFS/RPCを使用していない場合のみrpcbind.socketとrpcbind.serviceを disable --now する。事前に findmnt -t nfs,nfs4、/etc/fstab、依存unitを確認する。socketとservice双方の停止を確認。必要なら個別のunitを元の有効状態へ戻す。NetworkManager管理のdnsmasq、SSH、Bluetooth、Tailscale、Guardianは維持。

## SSH（Pi）

既存の一般ユーザー公開鍵ログインが成功することと、root/X11の用途がないことを確認。既存の設定をバックアップし、重複・優先順を確認してから例として /etc/ssh/sshd_config.d/00-pi-hardening.conf に設定する。

~~~text
PermitRootLogin no
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitEmptyPasswords no
X11Forwarding no
~~~

~~~sh
sudo sshd -t
sudo sshd -T | grep -E '^(permitrootlogin|pubkeyauthentication|passwordauthentication|kbdinteractiveauthentication|permitemptypasswords|x11forwarding) '
~~~

期待値を確認後 sudo systemctl reload ssh.service 。現在のSSHを残し、別セッションでPANから新規接続を確認する。Match条件がある場合は sshd -T -C で対象ユーザー/接続元も確認。失敗したら既存セッションから変更を戻し再検証・reloadする。ポート転送は一律に禁止しない。

## Wi-Fi受信ファイアウォール（Pi、任意・手動）

**以下は現在のwlan0がSTA専用で、復旧APを使わない構成に限る。** Wi-Fi復旧APは同じwlan0を使うため、以下のポリシーのままではAPからのDHCP/DNS/SSHが遮断される。自動復旧APを有効にしないこと。AP利用には別途APとSTAを区別するルールが必要。

既存NetworkManager NATとTailscaleのiptables-nftテーブルを保持し、独立したinet pi_guard INPUTだけを追加する。PAN・Tailnet・FORWARD・OUTPUTを制限する一般的なホストファイアウォールではない。ICMP、DHCPクライアント応答、Tailscale UDP 41641、既存通信を許可する。Tailscaleの実際の使用ポートや組織のネットワークポリシーを確認。インターフェース名が変わると防御が適用されない。

~~~sh
sudo nft list ruleset
systemctl is-enabled nftables.service
systemctl is-active nftables.service
sudo cat /etc/nftables.conf
ip -br addr
ip route
~~~

標準nftables.serviceや既存のfirewall管理ツールが稼働している場合は競合を解消するまで適用しない。flush ruleset を含む既定設定を起動・reloadしない。標準サービス停止時にも全体flushの実装があり得るため既存サービスを安易に操作しない。

pi_guardというテーブル、ファイル、unit名が既存の別用途と衝突しないことを確認。既存なら上書きせずバックアップと管理者判断を行う。PAN以外の独立した復旧手段を確保できれば望ましい。

~~~sh
sudo install -d -m 755 /etc/nftables.d
sudo tee /etc/nftables.d/pi-guard.nft >/dev/null <<'EOF'
destroy table inet pi_guard

table inet pi_guard {
    chain input {
        type filter hook input priority 10; policy accept;

        iifname "wlan0" ct state invalid counter drop
        iifname "wlan0" ct state established,related accept
        iifname "wlan0" udp sport 67 udp dport 68 accept
        iifname "wlan0" udp sport 547 udp dport 546 accept
        iifname "wlan0" ip protocol icmp accept
        iifname "wlan0" meta l4proto ipv6-icmp accept
        iifname "wlan0" udp dport 41641 accept
        iifname "wlan0" counter drop
    }
}
EOF
sudo nft -c -f /etc/nftables.d/pi-guard.nft
~~~

構文検証が成功した場合のみ、初回の一時適用:

~~~sh
sudo systemd-run --unit=pi-guard-rollback --on-active=180s \
  /usr/sbin/nft destroy table inet pi_guard \
  && sudo nft -f /etc/nftables.d/pi-guard.nft
sudo nft list table inet pi_guard
systemctl list-timers pi-guard-rollback.timer
~~~

タイマーが有効な間に別端末から新規PAN SSH、Wi-Fi再接続、DHCP・WAN・Tailscale疎通を可能な範囲で確認し、許可されたネットワークからWi-Fi側SSHが拒否されることも確認する。確認できない経路は未検証と記録し、永続化はOwner判断とする。接続喪失時にはタイマーによる解除を待つ。タイマーが先に発火した場合はテーブルが残っていると仮定しない。問題がなければ sudo systemctl stop pi-guard-rollback.timer を実行してテーブルが存在することを再確認。

永続化する場合、/etc/systemd/system/pi-guard.service を作成（既存ファイルがあれば上書きしない）。

~~~ini
[Unit]
Description=Pi Wi-Fi ingress firewall
After=local-fs.target
Before=NetworkManager.service tailscaled.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/sbin/nft -f /etc/nftables.d/pi-guard.nft
ExecReload=/usr/sbin/nft -f /etc/nftables.d/pi-guard.nft
ExecStop=/usr/sbin/nft destroy table inet pi_guard

[Install]
WantedBy=multi-user.target
~~~

~~~sh
sudo systemctl daemon-reload
sudo systemctl enable --now pi-guard.service
systemctl status pi-guard.service --no-pager
sudo nft list tables
sudo nft list table inet pi_guard
~~~

active (exited) はoneshotの正常状態。ただしテーブル存在やunit状態はルールの正しさや再起動後の動作を証明しない。起動失敗をNetworkManagerの起動禁止にはしていないためfail-closed保証はない。初回の設定は手動管理とし、リポジトリのインストール/アンインストールはこのファイルやサービスを操作しない。

ロールバック（自分が作ったpi_guardに限る）:

~~~sh
sudo systemctl disable --now pi-guard.service
sudo nft destroy table inet pi_guard
~~~

## PC側

既存Bluetooth機器を維持し、非検出・非ペアリングを確認。ip route、ip rule、nmcli connection show、sudo ss -lntup、sudo nft list ruleset で経路と公開サービスを確認する。PANを管理専用とする場合のみ、対象PANプロファイルに ipv4.never-default yes / ipv6.never-default yes を検討する。インターネット共有用途では設定しない。Wi-Fi省電力やLEの変更は効果を測定できる場合だけ検討し、PC全体のBluetooth方式やUSB省電力を一律変更しない。

## 実機観測（2026-12-02、匿名化）

| 項目 | 状態 |
|---|---|
| BlueZ General設定 | Pi/PCとも推奨6項目の記載を確認 |
| Pi Bluetooth | 非検出・非bondable、ACL AUTH/ENCRYPT観測 |
| PC Bluetooth | ACL AUTH/ENCRYPT観測、discoverable/bondable ONのログあり（OFFの再確認なし） |
| 不要サービス | iperf3・Avahi・rpcbind停止と待ち受け消失を確認 |
| SSH | 構文・有効値・reload成功、別セッションでの新規接続は未確認 |
| pi_guard | 構文、適用、unit enabled/active (exited)、既存テーブル保持、既存PAN接続維持を確認 |
| Wi-Fi/WAN/Tailscale | Wi-Fi DOWN時に適用。復帰・外部遮断実測・再起動後維持は未確認 |
| 新CLI | 実機未検証 |

この記録は現場の設定・観測であり、稼働commit identity、第三者到達性、完全な安全性を保証しない。

参照: https://github.com/bluez/bluez/blob/master/src/main.conf 、https://manpages.debian.org/trixie/openssh-server/sshd_config.5.en.html 、https://manpages.debian.org/trixie/nftables/nft.8.en.html
