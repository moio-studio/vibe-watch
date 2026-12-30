# Vibe Watch

**English** | [日本語](README.ja.md) | [简体中文](README.zh-CN.md)

Vibe Watch turns a **Waveshare ESP32-C6-Touch-AMOLED-1.8** into a wireless Bluetooth Low Energy (BLE) shortcut remote for macOS with live shortcut legends and press feedback on its AMOLED screen.

![Vibe Watch Settings (English)](docs/images/settings-en.png)

> **Hardware verification status:** The macOS app (`Vibe Watch.app`) builds cleanly, passes unit and `--self-test` checks, and includes an interactive `--preview` mode. On a physical **Waveshare ESP32-C6-Touch-AMOLED-1.8 V2** (CO5300 + CST820), firmware compile, flash after full erase, V2 auto-detection, display initialization, and BLE advertising start have been confirmed via serial log. **App connection, key sending from watch buttons, and on-screen visuals are still unverified.** Only physical buttons (`BOOT` / `PWR`) trigger actions; touchscreen button fallback has been removed (the touch controller I2C address is probed only to detect V1 vs V2 display panels).

## Features

- **2 physical buttons, 4 customizable gestures** (debounced single-tap and double-tap):
  - **Button 1 · Tap (`BOOT`, GPIO 9)** — default `fn ×2` (macOS built-in Dictation)
  - **Button 1 · Double (`BOOT ×2`)** — default `Esc`
  - **Button 2 · Tap (`PWR`, AXP2101)** — default `Return`
  - **Button 2 · Double (`PWR ×2`)** — default `⌘Z`
- **Live BLE screen sync:** Advertises as `Vibe Watch` over a custom GATT service. Whenever shortcuts change or a gesture fires, the Mac app writes ASCII-safe shortcut legends and confirmation flashes (`ok` / `skip`) back to the watch AMOLED screen.
- **Color-coded BLE status on AMOLED:** Instantly shows link state via the header dot, pill badge, and accent line — **Blue (`ADV`)** while advertising as `Vibe Watch`, **Green (`LINK`)** when connected to your Mac, and **Amber (`RETRY`)** while disconnected and auto re-advertising.
- **Dual-button BLE reset (hold 3s):** Hold both physical buttons (`BOOT` + `PWR`) together for 3 seconds to see the live progress bar (`Hold 3s: Reset BLE`), force-disconnect any active client, clear BLE bonding/security state, and immediately restart advertising (`BLE Reset -> Advertising`) — no USB cable required. Release once the confirmation appears (well before the AXP2101 ~6s hard power-off).
- **Live 1-line last-event log:** The bottom status bar reports exactly what happened on the last press (e.g. `Sent: BTN1 (fn x2)`, `Mac OK: BTN1`, `Mac skip: BTN1`, or `Not connected`) so you can tell within 1 second whether the watch sent the event or Mac permissions/focus blocked it.
- **Interactive watch mockup & offline preview:** Run with `--preview` to explore the UI, click buttons on the watch mockup, and test live visual feedback without hardware.
- **One-click `fn` / `fn ×2` support:** Each row includes quick `fn` and `fn ×2` pills alongside a native key recorder and enable toggle.
- **Unified Focus & Keyboard safety:** Requires Accessibility permission, skips posting during secure input, skips when Vibe Watch itself is focused, and guards against held modifiers or concurrent user input.
- **3-language live UI:** Switch between English, 日本語, and 简体中文 immediately with no restart.

## Hardware Requirements

Board: **Waveshare ESP32-C6-Touch-AMOLED-1.8** (368 × 448 QSPI AMOLED). The firmware auto-detects both revisions at boot via I2C touch probing:
- **V1:** SH8601 AMOLED + FT3168 touch (`0x38`)
- **V2:** CO5300 AMOLED + CST820 touch (`0x15`)

| Function | Pin / Address | Notes |
| --- | --- | --- |
| QSPI AMOLED | `SCLK=0`, `D0=1`, `D1=2`, `D2=3`, `D3=4`, `CS=5` | 368 × 448 (even-aligned partial updates) |
| Shared I2C | `SDA=8`, `SCL=7` | Shared by IO expander, PMU, and touch |
| IO Expander | TCA9554 (`0x20`) | `P4=LCD_RST`, `P5=TOUCH_RST`, `P7=AUDIO_PA` |
| Touch Interrupt | `GPIO 15` | FT3168 (`0x38`) / CST820 (`0x15`) |
| Button 1 (`BOOT`) | `GPIO 9` | Active LOW, internal pull-up |
| Button 2 (`PWR`) | AXP2101 (`0x34`) | `PWRON` short-press IRQ (`INTSTS2` bit 3) |

### BLE GATT Contract

- **Device Name:** `Vibe Watch`
- **Service UUID:** `7b8f0001-4c2a-4f38-9a6e-566962655761`
- **Notify Characteristic (Watch → Mac):** `7b8f0002-4c2a-4f38-9a6e-566962655761`
  - Payloads: `B1:1`, `B1:2`, `B2:1`, `B2:2`, `BAT:<0-100>`
- **Write Characteristic (Mac → Watch):** `7b8f0003-4c2a-4f38-9a6e-566962655761`
  - Newline-delimited `K=V` commands: `B1T=`, `B1D=`, `B2T=`, `B2D=`, `ST=`, `FL=B1:1:ok` / `FL=B1:1:skip`

## Firmware Build & Flash

Tested toolchain versions:
- `arduino-cli` with core **`esp32:esp32` 4.0.0**
- Libraries: **`GFX Library for Arduino` 1.7.0** and **`NimBLE-Arduino` 2.6.1**

> Run `arduino-cli lib update-index` first. An outdated library index can resolve older versions (such as GFX 1.3.7 and NimBLE 1.4.1) that fail to compile.

```bash
# Refresh index and install exact verified versions
arduino-cli core update-index
arduino-cli core install esp32:esp32@4.0.0
arduino-cli lib update-index
arduino-cli lib install "GFX Library for Arduino@1.7.0" "NimBLE-Arduino@2.6.1"

# Compile only
./firmware/build.sh compile

# Upload to connected ESP32-C6 (replace with your serial port)
PORT=/dev/cu.usbmodem1101 ./firmware/build.sh upload
```

Underlying FQBN:

```text
esp32:esp32:esp32c6:CDCOnBoot=cdc,FlashSize=16M,PartitionScheme=app3M_fat9M_16MB
```

### Switching from another firmware

When flashing Vibe Watch over a board that previously ran different firmware:

1. **Back up the current flash** (adjust the serial port as needed):
   ```bash
   esptool --chip esp32c6 --port /dev/cu.usbmodem1101 read-flash 0x0 0x1000000 backup-16mb.bin
   ```
2. **Erase the entire flash**:
   ```bash
   esptool --chip esp32c6 --port /dev/cu.usbmodem1101 erase-flash
   ```
3. **Upload Vibe Watch**:
   ```bash
   PORT=/dev/cu.usbmodem1101 ./firmware/build.sh upload
   ```
4. **Remove stale Bluetooth pairing on macOS**: Open **System Settings → Bluetooth**, find the previous device entry (if listed), and choose **Forget This Device**. Note that Vibe Watch does **not** pair through macOS Bluetooth Settings — start listening inside the Vibe Watch app instead.

## macOS App Installation

### Option 1: Download v0.0.1 prerelease (arm64, ad-hoc signed)

Download `Vibe-Watch-0.0.1-macOS-arm64-adhoc.zip` from the [v0.0.1 release page](https://github.com/moio-studio/vibe-watch/releases/tag/v0.0.1), unzip it, and move `Vibe Watch.app` to `/Applications`.

Because the prerelease is ad-hoc signed (not Apple notarized), remove the quarantine flag once if macOS blocks the first launch:

```bash
xattr -dr com.apple.quarantine "/Applications/Vibe Watch.app"
```

### Option 2: Build locally

Requires macOS 14.0+ and Xcode Command Line Tools (`swiftc`).

```bash
./test.sh
./build.sh
```

The built app is placed at `.build/Vibe Watch.app`.

> **Signing tip:** `build.sh` defaults to ad-hoc signing (`CODESIGN_IDENTITY="-"`). To keep macOS Accessibility permissions intact across rebuilds, pass your own local certificate or Developer ID:
>
> ```bash
> CODESIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./build.sh
> ```

### Offline Preview Mode (no hardware required)

```bash
".build/Vibe Watch.app/Contents/MacOS/VibeWatch" --preview
```

### Accessibility Permission & Re-Grant After Updates

1. Launch **Vibe Watch** and click **Allow access…** (or open **System Settings → Privacy & Security → Accessibility**).
2. Enable **Vibe Watch**.
3. If you replace an ad-hoc signed build with a newer version and shortcuts stop firing, macOS may still trust the previous signature hash. In **Accessibility**, select **Vibe Watch**, remove it with **`-`**, then add the new `Vibe Watch.app` back with **`+`**.
4. For `fn ×2` dictation, ensure **System Settings → Keyboard → Dictation** is turned on with shortcut set to **Press Fn Key Twice**.

## Testing

See [TESTING.md](TESTING.md) for automated unit tests, `--self-test`, screenshot rendering, and the physical hardware verification checklist.

## Credits

UI and workflow design are respectfully inspired by [Vibe Mic 2S](https://github.com/moio-studio/dji-vibe-mic-2s) (`moio-studio`), [Vibe Mic 3](https://github.com/JosssphZhou/dji-vibe-mic) (`JosssphZhou`), and [dji-vibe-mic](https://github.com/Misakago/dji-vibe-mic) (`Misakago`). See [NOTICE.md](NOTICE.md) and [LICENSE](LICENSE).
