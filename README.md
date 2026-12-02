# pi-pan-guardian

Raspberry Pi Zero 2 W の **Bluetooth PAN (NAP)** と Ubuntu Host の **PANU** を既存の NetworkManager プロファイルのまま維持し、切断時の再アクティベーション、任意で有効化できる Wi-Fi 復旧 AP、Bash + `fzf` の TUI を提供します。

> **実機で一部確認済み。** 2026-12-01にZero 2 WでPAN経由SSH、シェルダッシュボード、USB Wi-Fiによる5GHz接続を観測しました。稼働中のcommitの厳密な照合、障害復旧、AP、長時間運用、新規診断CLIは未検証です。詳細は [実機構成](docs/HARDWARE.md) と [通信診断](docs/NETWORK-DIAGNOSTICS.md)。

## 1. GitHubへ公開後のインストール

公開リポジトリ: `github.com/yohi/Pi`。以下のURLは `master` にファイルが反映された後に使用できます。

### Pi Zero 2 W (Debian / Raspberry Pi OS, NetworkManager 使用)

```sh
curl -fsSL https://raw.githubusercontent.com/yohi/Pi/master/install.sh | sudo sh -s -- --role pi
sudo pi-panctl tui
```

### Ubuntu PC (Host)

```sh
curl -fsSL https://raw.githubusercontent.com/yohi/Pi/master/install.sh | sudo sh -s -- --role host
sudo pi-panctl tui
```

異なるリポジトリの場合は `PG_REPO=owner/repo` を `sudo env` 経由で渡し、インストールURLも合わせて変更してください。実運用では `master` ではなく**レビュー済みcommit SHA** でインストールURLと `--ref` を揃えて固定することを推奨します。`curl | sh` は取得したシェルコードをrootで実行するため、事前確認が必要です。

```sh
# Alternative: inspect first and run a local copy
curl -fsSLo install.sh https://raw.githubusercontent.com/yohi/Pi/master/install.sh
less install.sh
sudo sh install.sh --role pi
```

リポジトリには全ファイルが必要です。インストーラはGitHubの `MANIFEST.sha256` でファイル群の整合性を確認した後、`/usr/local/sbin/pi-panctl`、アンインストーラと4件の systemd unit をインストールします。必要に応じて `fzf` と `dnsmasq-base` を `apt-get` で導入します。`NetworkManager`/`bluetooth` は既存状態を前提とし、勝手に再インストール・再起動しません。

### Docker / CI でのオフライン検証

Dockerコンテナは通常、`systemd` がPID 1として稼働していないため、**通常の `--role pi` インストールは事前検査で停止**します。`systemctl` コマンドが存在するだけでは十分ではありません。依存パッケージを導入したり、`/etc` や `/usr/local/sbin` を変更したりする前に停止します。

コンテナ内では、インストールせずに以下を実行してください。**NetworkManager・BlueZ・systemdの起動、Bluetoothデバイス、実Wi-Fi機器、fzfの導入は不要**です。

```sh
curl -fsSL https://raw.githubusercontent.com/yohi/Pi/master/install.sh \
  | sh -s -- --role pi --offline-test
```

`--offline-test` は配布ファイルのSHA-256検証、シェル構文確認、NetworkManager・systemctlを模擬した8ケースのテストだけを行います。実ネットワークやサービス、インストール先は変更しません（root権限で実行する現行仕様）。`--role host --offline-test` でも同じ模擬テストを実行できます。`--dry-run` は取得・ハッシュ・構文検証のみ行います。

`fzf`の対話画面、実機のBluetooth PAN、Wi-Fi APの起動やDHCP動作はこのモードでは検証できません。**Docker内で `sudo pi-panctl tui` を起動するものではありません。**

### Dockerで実際のTUIを操作する（デモ）

非systemdのDockerでも、**インストールせず**に `fzf` メニューを体験できます。Pi/Hostの役割別メニューを表示し、選んだ項目にはサンプル応答だけを返します。NetworkManager、Bluetooth、systemd、Wi-Fiプロファイルを参照・変更しません。実際の接続操作は検証できません。

```sh
# fzfとcurlが利用できる対話型コンテナ (docker run -it) で実行
curl -fsSL https://raw.githubusercontent.com/yohi/Pi/master/install.sh \
  | sh -s -- --role pi --demo
# Hostの見た目を確認する場合
curl -fsSL https://raw.githubusercontent.com/yohi/Pi/master/install.sh \
  | sh -s -- --role host --demo
```

`--demo` はroot、Bluetooth、NetworkManager、systemdを必要とせず、GitHubから取得したファイルのハッシュ検証後に一時ディレクトリから起動します。`fzf` の事前インストールとTTYが必要です。`--demo` はローカルの既存 `pi-panctl` を更新しません。`--offline-test` は従来どおり自動モック試験を実行します。

## 2. 何が起こるか

| 機能 | Pi | Ubuntu Host |
|---|---|---|
| 既存 PAN プロファイルの自動接続・無制限リトライ | `pi-bt-pan` (既存のNAP用Bridge `btnap0`) | `pi-zero2w-pan` (PANU) |
| PAN再接続のためのsystemd timer | 60秒程度ごとに未接続のみ接続試行 | 同左 |
| Wi-Fi復旧AP | 手動プロファイル設定、明示的に自動フォールバック有効化 | なし |
| Bash + fzf TUI | PAN, Wi-Fi, Bluetooth, 復旧AP, ログ | PAN, Bluetooth, ログ |

Pi側は既存の `btnap0` Bridgeプロファイルを再利用します（BlueZのNAP登録そのものは既存構成を前提とし、本ツールでは新規作成しません）。両方のPANは既存プロファイルを **上書きせず**、`autoconnect=yes`, `autoconnect-retries=0` のみ変更します。PANがすでに繋がっている場合はsystemd timerから接続操作を呼びません。タイマーを有効にすると初回実行が行われる場合があるため、設定を戻す場合は `sudo systemctl disable --now pi-pan-guardian-pan.timer` を使います。

### Wi-Fi復旧APの準備 (Piのみ)

```sh
sudo pi-panctl recovery setup     # 既存の Pi-Zero2W-Recovery プロファイルは維持
sudo pi-panctl recovery password  # root権限でPSKを見る (共有しない)
sudo pi-panctl recovery enable    # フォールバックの自動監視開始
```

**重要：** `recovery setup` だけではAPは起動しません。Wi-Fiが `disconnected` の状態で約90秒継続した場合に限り、起動後120秒以降から監視するtimerがAPを起動します。Wi-Fi接続中、接続処理中、管理外/Unavailable中はAPを起動しません。切断時間はRAM上で追跡し、再起動時にリセットします。

新規作成時のSSIDは `Pi-Zero2W-Recovery`、AP IPは `192.168.77.1/24`、WPA2-PSKは24桁のランダム16進文字列をroot権限のNMキーファイルに格納します。既存の同名APがあれば**秘密情報を保持して再利用**します。`ipv4.method shared` は NetworkManager により DHCP と NAT/ルーティングを有効にすることがあります。**このAPは厳密な隔離ネットワークではありません。** 他のネットワークへの共有を禁止したい場合はファイアウォールポリシー確認まで自動APを有効化しないでください。

**単一Wi-Fi無線の制約：** Wi-Fi APが起動している間、Piの `wlan0` を同時にiPhoneテザリングへ接続することは期待できません。iPhone Wi-Fiへ戻すときはPAN SSHを保持してから:

```sh
sudo pi-panctl recovery disable   # 自動AP監視を止める (AP自体は維持)
sudo pi-panctl recovery stop      # AP停止 (AP経由SSH中は拒否)
sudo nmcli --ask connection up 'YusukeOhi_iPhone17' ifname wlan0
```

`pi-recovery-wifi.timer` という旧システムが `enabled` または `active` の場合は競合防止のため、このツールは新しいAP自動監視を**拒否**します。旧タイマーを自動削除しません。移行すると判断した場合のみ、TUI の **「disable legacy recovery timer (explicit migration)」** または `sudo pi-panctl recovery legacy-disable` を選び、明示的に旧タイマーだけを停止・無効化できます。旧プロファイル・既存APは維持します。

### TUI表示スタイル

`sudo pi-panctl tui` のメニューは [dotfiles-term の `tmux-selector.sh`](https://github.com/yohi/dotfiles-term/blob/master/tmux/tmux-selector.sh) に合わせ、角括弧付きのアクション名（`[Status]`、`[PAN Activate]` など）、`fzf --height=40% --reverse --border`、役割ごとの `Select Pi action: ` / `Select Host action: ` プロンプトを使います。Escで終了し、設定変更は従来どおり `YES` の明示確認が必要です。無線サービスの制御ロジックや役割別メニューの権限制限は変更していません。


TUIのWi-Fi項目は `[Wi-Fi Scan & Connect]`（受信できるSSID・BSSID・チャンネル・周波数・信号強度・セキュリティを表示）と `[Saved Wi-Fi Profiles]`（登録済みWi-Fiのみ表示）、`[Wi-Fi Connect Saved]`（登録済みWi-FiをUUIDで選択）に分離しています。接続先選択後に `YES` を要求し、復旧APが動作中なら暗黙に停止せず接続処理を拒否します。Bluetooth PANや既存NetworkManagerサービスは操作しません。

### 主なCLI

```sh
sudo pi-panctl tui
pi-panctl status
sudo pi-panctl pan configure
sudo pi-panctl pan ensure
pi-panctl wifi profiles          # 保存済みWi-Fiのみ表示
sudo pi-panctl wifi connect     # 保存済みWi-Fiから選択、接続前にYES確認
sudo pi-panctl wifi scan        # 周辺SSID/BSSIDをスキャン・選択、接続前にYES確認
pi-panctl bt info
sudo pi-panctl recovery start   # wlan0切断中に限る
sudo pi-panctl recovery stop
sudo pi-panctl recovery disable
sudo pi-panctl recovery legacy-disable # 旧タイマーの明示的停止（必要な場合のみ）
```

## 3. 運用上のガード

- Bluetooth停止、`rfkill`、`brcmfmac`再読み込み、NetworkManager再起動、IPアドレス/Bridgeの無断変更は**実装しません**。
- Pi NAPとHost PANUを同じ役割にしない。Roleが違うマシンへの上書きインストールは拒否します。
- PANのパスワード、Wi-Fi PSK、Bluetooth鍵、SSH鍵、Tailscaleの設定は変更しません。
- タイマーはデバイスが未接続のときだけ1回の接続を試み、失敗時はログに残し次周期に再試行します。
- Wi-Fiの強制切断や自動的なAP⇄STA切替は行いません。復旧AP稼働中はユーザーがPANで切り替えます。
- 旧リカバリタイマーとの競合を検出した場合はAP自動化を停止します。
- Bluetooth PANは機能維持を意図しますが、Bluetoothと2.4GHz Wi-Fiは同じ無線系を使うため、実機での安定性は保証されません。
- `curl | sh` 形式は公開URLとハッシュ・commit pinningを確認して利用してください。MANIFESTは同じGitHub refから取得するため、独立した署名検証ではありません。

## 4. アンインストール

```sh
sudo pi-pan-guardian-uninstall
```

インストールしたプログラム/タイマーだけ削除します。シェル機能も導入済みなら同時に削除されます。Guardianだけ残したい場合のシェル単独削除、またはGuardianだけ削除する `--guardian-only` は第6節を参照してください。**既存のNetworkManagerプロファイル、生成したリカバリAP、PSK、`/etc/pi-pan-guardian` は消しません。** 元に戻す必要がある場合は別途Human Owner判断が必要です。

## 5. 検証・残余リスク

```sh
bash -n bin/pi-panctl
sh -n install.sh
sh -n uninstall.sh
bash tests/test_guardian.sh
bash tests/test_installer_dryrun.sh  # --offline-test / non-systemd fail-fast を含む
sha256sum -c MANIFEST.sha256
```

部分的な実機観測に限られるため、BlueZ/NetworkManagerのバージョンによる挙動、AP+PAN同時運用、ブート直後のタイミング、旧タイマー移行時の競合、既存APプロファイルのフォーマット差は未確定です。**最初は既存PANを維持してPiとHostに導入し、APを無効のまま確認**することを推奨します。

### Reference

- NetworkManager Bluetooth NAP/PANU example: https://networkmanager.pages.freedesktop.org/NetworkManager/NetworkManager/nmcli-examples.html
- NetworkManager settings: https://networkmanager.pages.freedesktop.org/NetworkManager/NetworkManager/nm-settings-nmcli.html
- BlueZ NAP registration: https://github.com/bluez/bluez/blob/master/doc/org.bluez.NetworkServer.rst
- Raspberry Pi Zero 2 W wireless: https://www.raspberrypi.com/documentation/computers/zero.html

## 6. シェルダッシュボード（任意・Guardianから独立）

システムへの導入（root）とユーザーごとの有効化（一般ユーザー）を分離しています。Dockerは検証専用で、Pi実機への導入には不要です。

| 操作 | コマンド（install.shの引数） |
|---|---|
| Pi Guardianのみ | `--role pi` |
| Ubuntu Host Guardianのみ | `--role host` |
| Pi Guardianとシェル機能を同時導入 | `--role pi --shell-dashboard` |
| シェル機能のみ導入・更新 | `--shell-only` |
| シェル機能のみ削除 | `--shell-only --uninstall` |
| シェル配布ファイルの検証 | `--shell-only --dry-run` / `--shell-only --offline-test` |

### シェル機能だけを導入・更新

以下はmaster反映後の例です。実運用ではレビュー済みの完全なcommit SHAをREFに指定し、取得するinstall.shと--refを同じ値にしてください。

```sh
REF=master
curl -fsSLo install.sh "https://raw.githubusercontent.com/yohi/Pi/$REF/install.sh"
less install.sh
sudo sh install.sh --ref "$REF" --shell-only --dry-run
sudo sh install.sh --ref "$REF" --shell-only
```

再実行でシェル機能を更新できます。シェル単独経路は必要なファイルだけ取得し、MANIFESTの対応するSHA-256を検証します。Guardianのファイル、PANプロファイル、Wi-Fi、Bluetooth、既存Guardianタイマー、パッケージには変更を加えません。稼働中のsystemdが必要で、`pi-status.timer` を有効化します。各観測用コマンドが存在しない場合はUNKNOWN表示になります。combined経路は従来のGuardian設定処理も実行します。

### ユーザーごとの有効化・無効化

rootやsudoではなく、対象の一般ユーザーで実行してください。シェル指定を省略した場合はOSに登録されたログインシェルを使用します。

```sh
pi-shell enable bash
# Zshの場合
pi-shell enable zsh
pi-shell status zsh
pi-shell version
```

新しいシェルまたはSSHセッションで反映されます。Bashは~/.bashrc、ZshはZDOTDIR（未指定ならHOME）の.zshrcに、存在確認付きの管理対象1行を追加します。既存の手動source設定は重複追加・削除しません。symlinkや他ユーザー所有のrcは拒否します。ファイルの既存パーミッションを維持し、rcを実行せずに編集します。編集の際に末尾改行が追加される場合があります。ほかの編集と同時に実行しないでください。

```sh
pi-shell disable bash
pi-shell disable zsh
```

手動で設定する場合（Bashの例、Zshならprompt.zsh）:

```sh
[ ! -r /usr/local/share/pi-status/prompt.bash ] || . /usr/local/share/pi-status/prompt.bash
```

既存のカスタムプロンプトとの競合時は手動設定を選択してください。インストーラ自身はユーザーrc、ログインシェル、SSH設定を変更しません。

### シェル機能のみのアンインストール

必要なら先に一般ユーザーで `pi-shell disable bash` または `pi-shell disable zsh` を実行し、システム側を削除します。

```sh
sudo pi-shell-uninstall
# または、上記と同じrefのinstall.shから
sudo sh install.sh --ref "$REF" --shell-only --uninstall
```

削除対象はシェル機能のコマンド、共有ファイル、バージョン記録、専用systemd unitとキャッシュだけです。Guardian本体は保持します。ユーザーrcの管理行は自動削除しませんが、共有ファイルがなくなると次のシェル起動時に何もしません。従来の `sudo pi-pan-guardian-uninstall` は両方を削除し、`--guardian-only` を付けるとGuardianのみ削除します（更新後のアンインストーラを使用）。

### 配置先と状態確認

| 対象 | パス |
|---|---|
| 一般ユーザーCLI | /usr/local/bin/pi-status, /usr/local/bin/pi-shell |
| 管理者CLI | /usr/local/sbin/pi-status-refresh, /usr/local/sbin/pi-shell-uninstall |
| 描画・バージョン | /usr/local/share/pi-status/ |
| systemd | /etc/systemd/system/pi-status.service, pi-status.timer |
| キャッシュ | /run/pi-status/snapshot |

```sh
pi-status
pi-shell version
systemctl status pi-status.timer
```

バージョン記録はインストール時のrepository/refです。masterのような可変refは厳密なcommit identityではありません。完全SHAで固定することを推奨します。サンプリングを停止するだけなら `sudo systemctl disable --now pi-status.timer` を使用します。

SSH対話ログイン時にダッシュボードを1回、各プロンプトでキャッシュの状態を表示します。フォント設定はauto（不明時ASCII）が標準です。

PAN UP means a bnep port is attached to btnap0, READY means bridge exists without a detected peer; this is not an end-to-end reachability test. Wi-Fi/AP uses wlan0 and the existing Pi-Zero2W-Recovery profile. WAN uses the NetworkManager cached connectivity result (UNKNOWN if unavailable; not an active internet test). Tailscale status requires tailscale and Python 3; UP is local online state, not peer reachability. Power HISTORY indicates historical throttle/undervoltage flags; ALERT indicates a current flag. Missing tools and readings are UNKNOWN. Cache older than 90 seconds is STALE and all values are discarded. Cache is local, world-readable, and contains no SSIDs, IPs, or secrets. The sample interval is 30 seconds after each completed collection.

Docker/local checkout preview (no installation, no hardware, no service changes):
```sh
bash bin/pi-status --demo
bash tests/test_status.sh
```

Basic real Pi observations were recorded on 2026-12-01; exact deployed commit, new diagnostics, recovery and long-term behavior remain unverified. Noninteractive SSH, SCP and SFTP do not get dashboard output. The demo uses fixed synthetic values.

### Docker Compose: interactive shell preview

The preview image uses Debian 13 (Trixie), not Raspberry Pi OS. It runs as the unprivileged `pi` user, with a read-only root filesystem, temporary cache, no runtime network, no devices, no host mounts and no systemd. Image build needs network access to fetch the base image/packages. No host or Pi configuration is changed. All status values and the SSH marker are synthetic; the real Bash/Zsh prompt and renderer are used.

```sh
docker compose build
docker compose run --rm bash
docker compose run --rm zsh
PI_STATUS_FONT=nerd docker compose run --rm zsh
PI_SCENARIO=recovery-ap docker compose run --rm bash
```

Inside the preview, switch scenarios without restarting (the next prompt reflects the selected fixture):

```sh
pi-scenario --list
pi-scenario wifi-down
pi-scenario recovery-ap
pi-scenario undervoltage
pi-scenario stale
pi-scenario unknown
pi-scenario normal
pi-status
pi-tui
```

The fixture refresher updates timestamps every 30 seconds while the shell runs. The `stale` and `unknown` scenarios deliberately remain stale or missing. `pi-tui` opens the existing read-only fzf demo; it does not operate hardware. Nerd Font glyphs require a compatible font in the host terminal.

Noninteractive preview and automated smoke test:

```sh
docker compose run --rm -T bash status
docker compose run --rm -T bash test
```

CI builds the image, checks Compose configuration, and tests both shells using a pseudo-terminal. It does not demonstrate physical Bluetooth/Wi-Fi, firmware power/temperature, real SSH transport, or systemd timers. Actual Pi installation and hardware validation remain separate.

### Font selection (Bash and Zsh)

The default is `PI_STATUS_FONT=auto`. A remote shell cannot inspect the font that the SSH client actually uses, so a terminal name (including WezTerm, Kitty and iTerm2) or UTF-8 alone is not proof of Nerd Font support. Auto selects Nerd Font only if the client explicitly advertises `PI_STATUS_NERD_FONT=1`, a UTF-8 locale is advertised, and TERM is not a basic/unknown terminal. `PI_STATUS_NERD_FONT=0`, missing/invalid hints, basic consoles and unknown/non-UTF-8 locales fall back to ASCII. Explicit `nerd` or `ascii` overrides win, including on basic consoles. No terminal escape-sequence probes, remote font scans, network calls, or subprocesses are used for font detection.

After sourcing the prompt, use the shell function (not a separate executable) to switch immediately for the current session and child processes:

```sh
pi-font status
pi-font nerd
pi-font ascii
pi-font auto
```

The next prompt and `pi-status` use the selected mode. `pi-font status` reports the requested mode, effective font and reason. It does not persist changes to shell rc files. For a persistent explicit preference, set `export PI_STATUS_FONT=nerd` (or `ascii`) before sourcing the prompt in your own rc file. Existing explicit settings are supported. The renderer resolves the setting using shell builtins, so changing the mode or client hint does not need a new shell or add external commands to prompt rendering.

For SSH auto detection, a known Nerd Font client can send its explicit hint with OpenSSH `SetEnv PI_STATUS_NERD_FONT=1` (e.g. `ssh -o SetEnv=PI_STATUS_NERD_FONT=1 pi@host`). This requires the SSH server administrator to permit the exact variable using `AcceptEnv PI_STATUS_NERD_FONT`. The installer does not edit SSH client/server configuration; if the hint is not received, auto remains ASCII. Do not enable wildcard AcceptEnv for this feature. A terminal switch within tmux or an SSH session may require a manual override.

Docker examples (client capability is simulated; no actual font detection):

```sh
docker compose run --rm bash
PI_STATUS_NERD_FONT=1 docker compose run --rm zsh
PI_STATUS_FONT=nerd docker compose run --rm bash
PI_STATUS_FONT=ascii PI_STATUS_NERD_FONT=1 docker compose run --rm zsh
```

Nerd Font glyphs still require the appropriate font in the terminal displaying the session. Docker and CI can verify emitted characters and switching logic, not actual glyph rendering.

### Prompt layout

Both shells use the same four-section layout: host and network segments; temperature, RAM, power, disk and uptime; user/path and right-aligned clock; input marker. Nerd mode uses individual glyphs and a chevron; ASCII uses textual labels and a dollar sign. Root uses a hash sign. Failed commands show a red input marker and exit code. Segments use state/metric colors and wrap at segment boundaries based on the shell's COLUMNS value. The clock moves to another line if there is insufficient space. Layout uses at most 100 columns and reserves three cells to reduce edge clipping; this is a readability cap, not a full-terminal-width alignment. NO_COLOR disables prompt colors. The effective username is resolved once from the OS at shell initialization, not from USER/LOGNAME. Names/paths are sanitized for prompt safety and long values are shortened. The renderer uses shell builtins only, without a per-prompt subprocess or terminal cursor-position probe. Glyph width is estimated conservatively; actual display depends on terminal/font settings. Very narrow terminals may still wrap individual segments. `pi-status` and the interactive login dashboard now share the same status segments and palette, with additional system/network detail.

After updating the checkout, rebuild the preview image before comparing the new layout:

```sh
docker compose build
PI_STATUS_FONT=nerd docker compose run --rm zsh
PI_STATUS_FONT=ascii docker compose run --rm bash
```

The dashboard shares the common per-segment renderer in both font modes. Zsh uses explicitly marked non-printing ANSI color spans and escapes literal percent signs; tests compare fully expanded prompt text and check PTY output for extra percent markers. The Docker preview sets USER/LOGNAME to pi for consistency, but rendering does not trust those environment values.

## 7. 通信品質診断（任意・手動）

```sh
sudo pi-panctl bt quality
sudo pi-panctl bt monitor
sudo pi-panctl diagnose
# Piの別端末で一時サーバー（最大180秒、Ctrl-Cで停止）
sudo pi-panctl bench serve
# Hostから、別々に実行
sudo pi-panctl bench pan
sudo pi-panctl bench pan --udp
# Piで明示的に外部WAN測定（合計約35 MB）
sudo pi-panctl bench wan
```

診断は既存接続・サービス設定を変更しません。ベンチマークは明示的な操作のみで、通信を飽和させる可能性があります。iperf3、旧式BlueZツール、iw等は任意の依存関係です。追加インストールやサービス起動は自動で行いません。PANベンチマークは既存のbtnap0 / 192.168.44.1 / TCP・UDP 5202を前提にインターフェースとIPを束縛します。Host側で直接BNEP経路を確認できなければ拒否します。Wi-Fi周波数とPHYリンク速度は既存の30秒キャッシュに追加し、Bluetooth品質は手動診断に限定します。[詳細](docs/NETWORK-DIAGNOSTICS.md)

## 8. セキュリティ診断（任意・読み取り専用）

```sh
sudo pi-panctl security status
sudo pi-panctl security audit
```

Pi/Host双方のCLIとTUIに対応。Bluetoothの現在値、SSHのグローバル有効設定、公開待ち受け、不要サービスの状態、nftablesの観測情報を表示します。auditはさらに設定ファイルの限定項目、接続・ペアリング、経路とルールセットを表示します。未取得・失敗はUNKNOWNとし、安全性を自動認定しません。インストーラや診断による設定変更は行いません。手動設定・復旧・実機確認手順は [SECURITY.md](docs/SECURITY.md) を参照してください。出力の外部共有前に識別子を匿名化してください。
