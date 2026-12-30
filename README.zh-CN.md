# Vibe Watch

[English](README.md) | [日本語](README.ja.md) | **简体中文**

Vibe Watch 将 **Waveshare ESP32-C6-Touch-AMOLED-1.8** 变为 macOS 无线低功耗蓝牙（BLE）快捷键遥控器，并在手表 AMOLED 屏幕上实时显示按键标签与触发反馈。

![Vibe Watch 设置界面（简体中文）](docs/images/settings-zh.png)

> **实机验证状态：** macOS 应用（`Vibe Watch.app`）已完成构建、单元测试、`--self-test` 与离线 `--preview` 验证。在 **Waveshare ESP32-C6-Touch-AMOLED-1.8 V2**（CO5300 + CST820）实机上，已通过串口日志确认：固件编译、全擦除后烧录、V2 自动识别、屏幕初始化与 BLE 广播启动。**与应用连接、按键发送快捷键、屏幕观感仍待实机确认。** 仅物理按键（`BOOT` / `PWR`）触发操作，已移除屏幕触摸按键替代（触摸芯片 I2C 地址仅用于识别 V1/V2 屏幕）。

## 功能特点

- **2 个物理按键，4 组自定义手势**（带防抖的单击与双击）：
  - **按键 1 · 单击（`BOOT`，GPIO 9）** — 默认 `fn ×2`（macOS 内置听写）
  - **按键 1 · 双击（`BOOT ×2`）** — 默认 `Esc`
  - **按键 2 · 单击（`PWR`，AXP2101）** — 默认 `Return`
  - **按键 2 · 双击（`PWR ×2`）** — 默认 `⌘Z`
- **BLE 实时屏幕同步：** 设备以 `Vibe Watch` 广播自定义 GATT 服务。快捷键变更或触发时，Mac 应用会向手表 AMOLED 屏幕写入 ASCII 标签和确认闪烁（`ok` / `skip`）。
- **AMOLED 彩色 BLE 状态指示：** 顶部圆点、状态胶囊与分隔线会实时变色——**蓝色（`ADV`）** 表示正在广播 `Vibe Watch` 等待连接，**绿色（`LINK`）** 表示已连接 Mac，**琥珀色（`RETRY`）** 表示断开后自动重新广播。
- **双按键 3 秒重置 BLE：** 同时按住 `BOOT` 与 `PWR` 物理按键 3 秒，屏幕底部会显示进度条（`Hold 3s: Reset BLE`），自动断开当前连接、清除 BLE 配对/绑定状态并立即重新广播（`BLE Reset -> Advertising`），无需插 USB 线。看到确认提示后即可松开（远早于 AXP2101 约 6 秒的强制关机阈值）。
- **实时单行事件日志：** 屏幕底部显示最近一次按键结果（如 `Sent: BTN1 (fn x2)`、`Mac OK: BTN1`、`Mac skip: BTN1` 或 `Not connected`），1 秒内即可区分是手表未发送还是 Mac 权限/焦点拦截。
- **交互式手表模型与离线预览：** 使用 `--preview` 可在无硬件情况下体验界面并点击模型按键预览反馈。
- **一键 `fn` / `fn ×2` 支持：** 每行内置快捷 `fn` 与 `fn ×2` 按钮、原生按键录制框和独立开关。
- **统一焦点安全策略：** 仅在已授权辅助功能、非安全输入、前置应用非 Vibe Watch 本身且无物理修饰键/并发输入时发送快捷键。
- **三语实时切换：** 无需重启即可在 English / 日本語 / 简体中文 之间切换。

## 硬件要求与引脚

目标开发板：**Waveshare ESP32-C6-Touch-AMOLED-1.8**（368 × 448 QSPI AMOLED）。启动时通过 I2C 触摸芯片自动识别硬件版本：
- **V1：** SH8601 AMOLED + FT3168 触摸（`0x38`）
- **V2：** CO5300 AMOLED + CST820 触摸（`0x15`）

| 功能 | 引脚 / 地址 | 说明 |
| --- | --- | --- |
| QSPI AMOLED | `SCLK=0`, `D0=1`, `D1=2`, `D2=3`, `D3=4`, `CS=5` | 368 × 448（偶数坐标局部刷新） |
| 共享 I2C | `SDA=8`, `SCL=7` | IO 扩展、PMU 与触摸共享 |
| IO 扩展 | TCA9554（`0x20`） | `P4=LCD_RST`, `P5=TOUCH_RST`, `P7=AUDIO_PA` |
| 触摸中断 | `GPIO 15` | FT3168（`0x38`）/ CST820（`0x15`） |
| 按键 1（`BOOT`） | `GPIO 9` | 低电平有效，内部上拉 |
| 按键 2（`PWR`） | AXP2101（`0x34`） | `PWRON` 短按中断（`INTSTS2` bit 3） |

### BLE GATT 协议

- **广播名称：** `Vibe Watch`
- **Service UUID：** `7b8f0001-4c2a-4f38-9a6e-566962655761`
- **Notify 特征值（Watch → Mac）：** `7b8f0002-4c2a-4f38-9a6e-566962655761`（`B1:1`, `B1:2`, `B2:1`, `B2:2`, `BAT:<0-100>`）
- **Write 特征值（Mac → Watch）：** `7b8f0003-4c2a-4f38-9a6e-566962655761`（换行分隔 `B1T=`, `B1D=`, `B2T=`, `B2D=`, `ST=`, `FL=B1:1:ok`）

## 固件编译与烧录

已验证编译通过的版本组合：
- `arduino-cli` 与核心 **`esp32:esp32` 4.0.0**
- 库：**`GFX Library for Arduino` 1.7.0**、**`NimBLE-Arduino` 2.6.1**

> 请先执行 `arduino-cli lib update-index`。若索引过旧，可能会选到旧版本（例如 GFX 1.3.7 和 NimBLE 1.4.1）。

```bash
# 更新索引并安装已验证版本
arduino-cli core update-index
arduino-cli core install esp32:esp32@4.0.0
arduino-cli lib update-index
arduino-cli lib install "GFX Library for Arduino@1.7.0" "NimBLE-Arduino@2.6.1"

# 仅编译检查
./firmware/build.sh compile

# 烧录到 ESP32-C6（请替换为实际串口）
PORT=/dev/cu.usbmodem1101 ./firmware/build.sh upload
```

### 从其他固件切换的步骤

如果开发板此前刷写过其他固件，请按以下顺序切换至 Vibe Watch：

1. **备份现有固件**（请替换为实际串口）：
   ```bash
   esptool --chip esp32c6 --port /dev/cu.usbmodem1101 read-flash 0x0 0x1000000 backup-16mb.bin
   ```
2. **全片擦除**：
   ```bash
   esptool --chip esp32c6 --port /dev/cu.usbmodem1101 erase-flash
   ```
3. **烧录 Vibe Watch**：
   ```bash
   PORT=/dev/cu.usbmodem1101 ./firmware/build.sh upload
   ```
4. **删除 Mac 上残留的旧蓝牙记录**：打开 **系统设置 → 蓝牙**，若列表中存在旧固件设备，请选择「忽略此设备」。Vibe Watch 无需在系统蓝牙设置中配对，在应用内点击「开始」即可。

## macOS 应用安装

### 1. 下载 v0.0.1 预发布版（arm64，ad-hoc 签名）

前往 [v0.0.1 发布页面](https://github.com/moio-studio/vibe-watch/releases/tag/v0.0.1) 下载 `Vibe-Watch-0.0.1-macOS-arm64-adhoc.zip`，解压后将 `Vibe Watch.app` 拖入 `/Applications`。

若首次启动被 macOS 拦截，请执行：

```bash
xattr -dr com.apple.quarantine "/Applications/Vibe Watch.app"
```

### 2. 本地构建

需要 macOS 14.0+ 与 Xcode Command Line Tools（`swiftc`）。

```bash
./test.sh
./build.sh
```

构建脚本默认使用 ad-hoc 签名（`CODESIGN_IDENTITY="-"`）。如需在重新构建后保留辅助功能授权，可传入本地证书身份：

```bash
CODESIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./build.sh
```

### 离线预览模式

```bash
".build/Vibe Watch.app/Contents/MacOS/VibeWatch" --preview
```

### 辅助功能权限与更新后重新授权

1. 打开 **系统设置 → 隐私与安全性 → 辅助功能** 并启用 **Vibe Watch**。
2. 覆盖更新 ad-hoc 签名版本后，如果快捷键失效，请先用 **`-`** 删除旧的 **Vibe Watch**，再用 **`+`** 重新添加新版本。
3. 使用 `fn ×2` 触发听写时，请在 **系统设置 → 键盘 → 听写** 中将快捷键设置为“连按两次 Fn 键”。

## 测试

请查看 [TESTING.md](TESTING.md)。

## 致谢

界面与交互流程灵感来自 [Vibe Mic 2S](https://github.com/moio-studio/dji-vibe-mic-2s)（`moio-studio`）、[Vibe Mic 3](https://github.com/JosssphZhou/dji-vibe-mic)（`JosssphZhou`）与 [dji-vibe-mic](https://github.com/Misakago/dji-vibe-mic)（`Misakago`）。详见 [NOTICE.md](NOTICE.md) 与 [LICENSE](LICENSE)。
