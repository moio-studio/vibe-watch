# Credits and Licenses

Vibe Watch is an open-source macOS utility and ESP32-C6 BLE firmware released under the [MIT License](LICENSE).

## UI and Workflow Inspiration

- [moio-studio/dji-vibe-mic-2s](https://github.com/moio-studio/dji-vibe-mic-2s) (Vibe Mic 2S, MIT) — Inspired the dark macOS SwiftUI menu bar architecture, shortcut recorder (including `Fn` and `Fn ×2` dictation timing), unified Focus/Keyboard event posting, live last-press feedback bar, 3-language live UI (`en` / `ja` / `zh-Hans`), and ad-hoc-safe `build.sh` / `test.sh` scripts.
- [JosssphZhou/dji-vibe-mic](https://github.com/JosssphZhou/dji-vibe-mic) (Vibe Mic 3, MIT) — Established the studio-style dark settings window layout and interactive hardware preview paradigm.
- [Misakago/dji-vibe-mic](https://github.com/Misakago/dji-vibe-mic) (MIT, © 2026 Misakago) — Original project that introduced the `Shortcut`, `Keyboard`, `Instance`, and native key recorder concepts adapted here. Preserved license: [Licenses/dji-vibe-mic.txt](Licenses/dji-vibe-mic.txt).

## Hardware and Firmware References

- [waveshareteam/ESP32-C6-Touch-AMOLED-1.8](https://github.com/waveshareteam/ESP32-C6-Touch-AMOLED-1.8) — Official pinout and board revision details (V1 SH8601 + FT3168, V2 CO5300 + CST820).
- [GFX Library for Arduino](https://github.com/moononournation/Arduino_GFX) — QSPI AMOLED driver (`Arduino_SH8601`, `Arduino_CO5300`, `Arduino_Canvas`).
- [NimBLE-Arduino](https://github.com/h2zero/NimBLE-Arduino) — Lightweight BLE GATT peripheral stack for ESP32-C6.

## Artwork and Screenshots

The Vibe Watch app icon and in-app ESP32-C6 AMOLED preview are original programmatic drawings created for this repository. Screenshots in `docs/images/` are rendered directly from the app's offline preview mode (`--self-test --render`).
