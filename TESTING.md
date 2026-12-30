# Testing Vibe Watch

## Automated Verification (No Hardware Required)

### 1. Core unit tests

```bash
./test.sh
```

Covers:
- 4 gesture mappings (`button1Tap`, `button1Double`, `button2Tap`, `button2Double`) and defaults (`fn ×2`, `Esc`, `Return`, `⌘Z`)
- Valid / invalid shortcuts, modifier chords, single `fn`, double `fn ×2`, conflict rejection
- Enable/disable toggles, `UserDefaults` persistence, and safe fail-closed fallback on corrupt preferences
- BLE protocol decoding (`B1:1`, `B1:2`, `B2:1`, `B2:2`, `BAT:<0-100>`), invalid frame rejection
- ASCII legend sanitization, `K=V` encoding, flash payload encoding, and MTU-safe chunking

### 2. Build & code signing verification

```bash
./build.sh
```

Builds `.build/Vibe Watch.app`, signs it with `CODESIGN_IDENTITY` (default ad-hoc `-`), and runs `codesign --verify --strict --deep`.

### 3. Self-test & offscreen UI render

```bash
".build/Vibe Watch.app/Contents/MacOS/VibeWatch" --self-test --render
```

Covers:
- Focus safety rules (modifiers, quiet window, standalone `Fn` isolation)
- Preview mode isolation (never posts real key events)
- Balanced `Fn` (24 ms) and `Fn ×2` (0 / 28 / 120 / 148 ms) event timing
- All 3 UI languages (`en`, `ja`, `zh-Hans`) non-empty and distinct
- Offscreen rendering of the native settings window (`preview-en.png`, `preview-ja.png`, `preview-zh.png`)

### 4. Firmware compile check

```bash
./firmware/build.sh compile
```

## Physical Hardware Verification Checklist (Pending for v0.0.1)

Once a **Waveshare ESP32-C6-Touch-AMOLED-1.8** is connected:

1. Flash firmware via `PORT=/dev/cu.usbmodemXXXX ./firmware/build.sh upload`.
2. Verify boot auto-detection (`V1 SH8601 + FT3168` or `V2 CO5300 + CST820`) on serial monitor (`115200`).
3. Confirm AMOLED renders `Vibe Watch` with **blue (`ADV`)** header status, `BTN 1 / BOOT`, `BTN 2 / PWR` cards, and `Adv: Vibe Watch` in the bottom event bar without flicker.
4. Press `BOOT` or `PWR` while disconnected and confirm the bottom 1-line log shows `Not connected` with an amber indicator.
5. Launch `Vibe Watch.app`, grant Accessibility permission, and click **Start listening**.
6. Confirm BLE connects automatically, the watch header switches to **green (`LINK`)**, the bottom bar shows `Connected to Mac`, and legends update (`fn x2`, `Esc`, `Return`, `Cmd+Z`).
7. Change a shortcut on the Mac and confirm the watch screen updates immediately.
8. Focus a plain text editor (not Vibe Watch) and test:
   - `BOOT` single tap → macOS Dictation (`fn ×2`), watch log shows `Sent: BTN1 (fn x2)` then `Mac OK: BTN1`
   - `BOOT` double tap → `Esc`
   - `PWR` single tap → `Return`
   - `PWR` double tap → `⌘Z`
9. Confirm both the watch LCD and Mac live feedback bar flash confirmation on send (`Mac OK`) and skip (`Mac skip`) when Vibe Watch itself or a password field is focused.
10. Temporarily stop listening / close the Mac app and confirm the watch header switches to **amber (`RETRY`)** with `Reconnecting...`.
11. Hold **both `BOOT` + `PWR` together for 3 seconds** (release right after confirmation, before AXP2101 ~6s power-off): confirm the `Hold 3s: Reset BLE` progress bar fills, no accidental shortcut fires, and the watch resets to **blue (`ADV`)** with `BLE Reset -> Advertising`.
12. Confirm tapping the touchscreen does **not** trigger `B1:1` / `B2:1` (physical `BOOT` / `PWR` buttons only).
13. Disconnect/reconnect power on the watch and verify automatic BLE reconnection and legend re-sync.
