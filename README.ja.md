# Vibe Watch

[English](README.md) | **日本語** | [简体中文](README.zh-CN.md)

Vibe Watch は、**Waveshare ESP32-C6-Touch-AMOLED-1.8** を macOS 向けのワイヤレス BLE ショートカットリモコンとして使うためのオープンソースアプリとファームウェアです。割り当てたショートカット名が本体の AMOLED 画面に表示され、押下時の結果も画面に反映されます。

![Vibe Watch 設定画面（日本語）](docs/images/settings-ja.png)

> **実機の確認状況:** macOS アプリ（`Vibe Watch.app`）のビルド、ユニットテスト、`--self-test`、オフライン `--preview` モードを確認済みです。実機の **Waveshare ESP32-C6-Touch-AMOLED-1.8 V2**（CO5300 + CST820）では、コンパイル、全消去後の書き込み、V2 自動判定、画面の初期化、Bluetooth 発信開始まで（シリアルログで）確認済みです。**アプリとの接続、ボタンからのキー送信、画面の見た目は未確認です。** 反応するのは物理ボタン（`BOOT` / `PWR`）のみで、液晶タッチによるボタン代用は無効化されています（タッチコントローラの I2C アドレスは V1/V2 画面判定のみに使用）。

## 主な機能

- **物理 2 ボタン・4 ジェスチャー割り当て**（デバウンス処理済みのシングルタップ / ダブルタップ）
  - **ボタン 1・シングル（`BOOT`, GPIO 9）** — 初期値 `fn ×2`（macOS 標準の音声入力）
  - **ボタン 1・ダブル（`BOOT ×2`）** — 初期値 `Esc`
  - **ボタン 2・シングル（`PWR`, AXP2101）** — 初期値 `Return`
  - **ボタン 2・ダブル（`PWR ×2`）** — 初期値 `⌘Z`
- **BLE による画面ラベル同期:** `Vibe Watch` という名前でカスタム GATT サービスをアドバタイズします。ショートカット変更時やボタン押下時に、ASCII 互換のラベルと送信結果（`ok` / `skip`）を Watch の AMOLED 画面へ送ります。
- **色分けされた BLE 接続ステータス表示:** ヘッダーのドット・バッジ・アクセントラインで状態をひと目で判別できます。**青（`ADV`）** は `Vibe Watch` として待機中、**緑（`LINK`）** は Mac 接続済み、**アンバー（`RETRY`）** は切断後の自動再アドバタイズ中です。
- **物理 2 ボタン同時長押しで BLE リセット（3 秒）:** `BOOT` と `PWR` を同時に 3 秒間長押しすると、画面下部に進捗バー（`Hold 3s: Reset BLE`）が表示され、接続中のクライアント切断・ボンド情報クリア・再アドバタイズ（`BLE Reset -> Advertising`）を USB 接続なしで実行できます。AXP2101 の強制電源オフ（約 6 秒）より前に完了表示が出るので、そのまま離してください。
- **1 行イベントログ:** 画面最下部に直前の結果（例: `Sent: BTN1 (fn x2)`、`Mac OK: BTN1`、`Mac skip: BTN1`、`Not connected`）を表示するため、Watch 側の未接続か Mac 側の権限・フォーカス制御かをすぐに切り分けられます。
- **オフラインプレビュー:** `--preview` オプションで起動すると、実機がなくても画面上のモックアップや各ボタンをクリックして挙動を確認できます。
- **`fn` / `fn ×2` ワンクリック設定:** 各行に `fn` / `fn ×2` のクイックボタン、ショートカット記録欄、有効/無効トグルを備えています。
- **フォーカス・入力状態の共通ガード:** アクセシビリティ権限が未許可の場合、セキュリティ入力中、Vibe Watch 自身が前面にある場合、修飾キー押下中、他の操作中は誤送信を避けてスキップします。
- **3 言語リアルタイム切替:** 再起動なしで English / 日本語 / 简体中文 を切り替えられます。

## 対応ハードウェアとピン配置

対象ボード: **Waveshare ESP32-C6-Touch-AMOLED-1.8**（368 × 448 QSPI AMOLED）。起動時にタッチコントローラの I2C アドレスから V1 / V2 を自動判別します。
- **V1:** SH8601 AMOLED + FT3168 タッチ（`0x38`）
- **V2:** CO5300 AMOLED + CST820 タッチ（`0x15`）

| 機能 | ピン / アドレス | 備考 |
| --- | --- | --- |
| QSPI AMOLED | `SCLK=0`, `D0=1`, `D1=2`, `D2=3`, `D3=4`, `CS=5` | 368 × 448（偶数座標の部分更新） |
| 共有 I2C | `SDA=8`, `SCL=7` | IO エクスパンダ / PMU / タッチ共有 |
| IO エクスパンダ | TCA9554（`0x20`） | `P4=LCD_RST`, `P5=TOUCH_RST`, `P7=AUDIO_PA` |
| タッチ割り込み | `GPIO 15` | FT3168（`0x38`） / CST820（`0x15`） |
| ボタン 1（`BOOT`） | `GPIO 9` | Active LOW、内部プルアップ |
| ボタン 2（`PWR`） | AXP2101（`0x34`） | `PWRON` 短押し IRQ（`INTSTS2` bit 3） |

### BLE GATT 仕様

- **アドバタイズ名:** `Vibe Watch`
- **Service UUID:** `7b8f0001-4c2a-4f38-9a6e-566962655761`
- **Notify Characteristic（Watch → Mac）:** `7b8f0002-4c2a-4f38-9a6e-566962655761`
  - 形式: `B1:1`, `B1:2`, `B2:1`, `B2:2`, `BAT:<0-100>`
- **Write Characteristic（Mac → Watch）:** `7b8f0003-4c2a-4f38-9a6e-566962655761`
  - 改行区切りの `K=V` コマンド: `B1T=`, `B1D=`, `B2T=`, `B2D=`, `ST=`, `FL=B1:1:ok` / `FL=B1:1:skip`

## ファームウェアのビルドと書き込み

コンパイル確認済みの版:
- `arduino-cli` とコア **`esp32:esp32` 4.0.0**
- ライブラリ: **`GFX Library for Arduino` 1.7.0**、**`NimBLE-Arduino` 2.6.1**

> 先に `arduino-cli lib update-index` を実行してください。古い一覧のまま入れると、GFX 1.3.7 や NimBLE 1.4.1 など古い版が選ばれることがあります。

```bash
# 一覧を更新して確認済みの版をインストール
arduino-cli core update-index
arduino-cli core install esp32:esp32@4.0.0
arduino-cli lib update-index
arduino-cli lib install "GFX Library for Arduino@1.7.0" "NimBLE-Arduino@2.6.1"

# コンパイルのみ
./firmware/build.sh compile

# ESP32-C6 へ書き込み（ポート名は環境に合わせて変更）
PORT=/dev/cu.usbmodem1101 ./firmware/build.sh upload
```

使用する FQBN:

```text
esp32:esp32:esp32c6:CDCOnBoot=cdc,FlashSize=16M,PartitionScheme=app3M_fat9M_16MB
```

### 別のファームウェアから乗り換える手順

以前別のファームウェアを書き込んでいた実機へ Vibe Watch を入れるときは、次の順で作業してください。

1. **今の中身を退避する**（ポート名は環境に合わせて変更）:
   ```bash
   esptool --chip esp32c6 --port /dev/cu.usbmodem1101 read-flash 0x0 0x1000000 backup-16mb.bin
   ```
2. **全消去する**:
   ```bash
   esptool --chip esp32c6 --port /dev/cu.usbmodem1101 erase-flash
   ```
3. **Vibe Watch を書き込む**:
   ```bash
   PORT=/dev/cu.usbmodem1101 ./firmware/build.sh upload
   ```
4. **Mac に残った古い Bluetooth 登録を削除する**: **システム設定 → Bluetooth** を開き、以前のファームウェアのデバイスが残っていれば「このデバイスの登録を解除」します。なお Vibe Watch の接続に macOS の Bluetooth 設定でのペアリング操作は不要です。

## macOS アプリの導入

### 1. v0.0.1 プレリリースをダウンロード（arm64・アドホック署名）

[v0.0.1 リリースページ](https://github.com/moio-studio/vibe-watch/releases/tag/v0.0.1) から `Vibe-Watch-0.0.1-macOS-arm64-adhoc.zip` をダウンロードして展開し、`Vibe Watch.app` を `/Applications` へ移動してください。

公証なしのアドホック署名版のため、初回起動時に macOS にブロックされた場合は quarantine 属性を削除します。

```bash
xattr -dr com.apple.quarantine "/Applications/Vibe Watch.app"
```

### 2. ローカルでビルドする

macOS 14.0 以降と Xcode Command Line Tools（`swiftc`）が必要です。

```bash
./test.sh
./build.sh
```

`.build/Vibe Watch.app` が生成されます。

> **署名について:** `build.sh` は既定でアドホック署名（`CODESIGN_IDENTITY="-"`）を行います。再ビルド後もアクセシビリティ権限を維持したい場合は、任意の署名 ID を指定できます。
>
> ```bash
> CODESIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./build.sh
> ```

### 実機なしのプレビュー起動

```bash
".build/Vibe Watch.app/Contents/MacOS/VibeWatch" --preview
```

### アクセシビリティ権限の設定・更新時の再登録

1. **Vibe Watch** を起動して **アクセスを許可…** を押すか、**システム設定 → プライバシーとセキュリティ → アクセシビリティ** を開きます。
2. **Vibe Watch** をオンにします。
3. アドホック署名版を上書き更新したあとにショートカットが送れなくなった場合は、一覧から **Vibe Watch** を **`-`** で一度削除し、新しい `Vibe Watch.app` を **`+`** で追加し直してください。
4. `fn ×2` を音声入力に使う場合は、**システム設定 → キーボード → 音声入力** をオンにし、ショートカットを「Fn キーを 2 回押す」に設定してください。

## テスト

自動テスト、セルフテスト、実機確認項目については [TESTING.md](TESTING.md) を参照してください。

## クレジット

UI や操作フローの設計は、[Vibe Mic 2S](https://github.com/moio-studio/dji-vibe-mic-2s)（`moio-studio`）、[Vibe Mic 3](https://github.com/JosssphZhou/dji-vibe-mic)（`JosssphZhou`）、[dji-vibe-mic](https://github.com/Misakago/dji-vibe-mic)（`Misakago`）を参考にしています。詳細は [NOTICE.md](NOTICE.md) と [LICENSE](LICENSE) をご覧ください。
