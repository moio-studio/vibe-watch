/*
 * Vibe Watch v0.2.3 — ESP32-C6 BLE Shortcut Remote Firmware
 * Target board: Waveshare ESP32-C6-Touch-AMOLED-1.8 (368x448 QSPI AMOLED)
 *
 * Features:
 *  - Auto-detects board revision V1 (SH8601 + FT3168 @ 0x38) and V2 (CO5300 + CST820 @ 0x15)
 *  - Advertises as BLE peripheral "Vibe Watch" with custom GATT service:
 *      Service: 7b8f0001-4c2a-4f38-9a6e-566962655761
 *      Notify:  7b8f0002-4c2a-4f38-9a6e-566962655761 (B1:1, B1:2, B2:1, B2:2, BAT:<pct>)
 *      Write:   7b8f0003-4c2a-4f38-9a6e-566962655761 (B1T=, B1D=, B2T=, B2D=, ST=, FL=)
 *  - Color-coded BLE connection status on AMOLED:
 *      Blue  = Advertising (waiting for Mac, showing "Vibe Watch")
 *      Green = Connected (Mac connected)
 *      Amber = Reconnecting / Disconnected (auto re-advertising after disconnect)
 *  - Physical dual-button BLE reset: hold BOTH BOOT (GPIO 9) + PWR (AXP2101) for 3 seconds
 *    to disconnect active client, clear BLE bonds, and immediately restart advertising
 *  - Live 1-line last-event log on AMOLED ("Sent: BTN1 (fn x2)", "Not connected",
 *    "Mac OK: BTN1", "Mac skip: BTN1")
 *  - Cleanly debounced single-tap & double-tap detection for both buttons
 *  - Physical buttons only (BOOT + PWR); touch chip I2C probe is used solely for V1/V2 display auto-detection
 */

#include <Arduino.h>
#include <Wire.h>
#include <cstring>
#include <cstdio>
#include <vector>

#include <Arduino_GFX_Library.h>
#include <NimBLEDevice.h>

#include "pin_config.h"

// ============================================================================
// BLE GATT Protocol Constants
// ============================================================================
static constexpr const char *DEVICE_NAME   = "Vibe Watch";
static constexpr const char *SVC_UUID      = "7b8f0001-4c2a-4f38-9a6e-566962655761";
static constexpr const char *NOTIFY_UUID   = "7b8f0002-4c2a-4f38-9a6e-566962655761";
static constexpr const char *WRITE_UUID    = "7b8f0003-4c2a-4f38-9a6e-566962655761";

// Timing Constants (milliseconds)
static constexpr uint32_t DEBOUNCE_MS       = 30;
static constexpr uint32_t DOUBLE_TAP_MS     = 320;
static constexpr uint32_t MAX_TAP_HOLD_MS   = 700;
static constexpr uint32_t DUAL_HOLD_SHOW_MS = 250;
static constexpr uint32_t DUAL_RESET_MS     = 3000;
static constexpr uint32_t PWR_STUCK_MAX_MS  = 12000;
static constexpr uint32_t PMU_POLL_MS       = 25;
static constexpr uint32_t BATT_POLL_MS      = 15000;
static constexpr uint32_t FLASH_HOLD_MS     = 360;
static constexpr uint32_t DISPLAY_DIM_MS    = 30000;   // 30s idle -> dim
static constexpr uint32_t DISPLAY_OFF_MS    = 120000;  // 2min idle -> sleep off
static constexpr uint8_t  BRIGHTNESS_ACTIVE = 220;
static constexpr uint8_t  BRIGHTNESS_DIM    = 48;
static constexpr uint8_t  BRIGHTNESS_OFF    = 0;

// AXP2101 INTEN2 (0x41) / INTSTS2 (0x49) PWRON IRQ bitmasks (Write-1-to-Clear)
static constexpr uint8_t AXP_IRQ2_PKEY_POS   = 0x01;  // Bit 0: PWRON rising edge (released)
static constexpr uint8_t AXP_IRQ2_PKEY_NEG   = 0x02;  // Bit 1: PWRON falling edge (pressed)
static constexpr uint8_t AXP_IRQ2_PKEY_LONG  = 0x04;  // Bit 2: PWRON long press
static constexpr uint8_t AXP_IRQ2_PKEY_SHORT = 0x08;  // Bit 3: PWRON short press
static constexpr uint8_t AXP_IRQ2_PKEY_MASK  =
    AXP_IRQ2_PKEY_POS | AXP_IRQ2_PKEY_NEG | AXP_IRQ2_PKEY_LONG | AXP_IRQ2_PKEY_SHORT;

// Colors (RGB565) — Dark AMOLED palette matching the Vibe Watch macOS app
static constexpr uint16_t C_BG          = 0x0000;  // #000000
static constexpr uint16_t C_CARD        = 0x10A2;  // #121417
static constexpr uint16_t C_CARD_FLASH  = 0x0A53;  // Deep sky tint flash
static constexpr uint16_t C_CARD_OK     = 0x0B26;  // Deep emerald tint flash
static constexpr uint16_t C_CARD_SKIP   = 0x39E2;  // Deep amber tint flash
static constexpr uint16_t C_BORDER      = 0x3186;  // Subtle hairline
static constexpr uint16_t C_BLUE        = 0x7E5F;  // Advertising / accent sky blue
static constexpr uint16_t C_BLUE_DARK   = 0x0A53;  // Subtle blue header pill bg
static constexpr uint16_t C_GREEN       = 0x76CC;  // Connected / confirmed emerald
static constexpr uint16_t C_GREEN_DARK  = 0x0B26;  // Subtle green header pill bg
static constexpr uint16_t C_AMBER       = 0xFDAE;  // Reconnecting / disconnected amber
static constexpr uint16_t C_AMBER_DARK  = 0x39E2;  // Subtle amber header pill bg
static constexpr uint16_t C_WHITE       = 0xF7BE;  // Soft white
static constexpr uint16_t C_SILVER      = 0xA535;  // Secondary text
static constexpr uint16_t C_DIM         = 0x5AEB;  // Tertiary label

// Layout (368 x 448) — all coordinates and sizes are even for QSPI alignment
static constexpr int16_t CARD_X       = 20;
static constexpr int16_t CARD_W       = 328;
static constexpr int16_t CARD_H       = 154;
static constexpr int16_t CARD_RADIUS  = 22;
static constexpr int16_t CARD1_Y      = 68;
static constexpr int16_t CARD2_Y      = 236;
static constexpr int16_t BAR_H        = 56;
static constexpr size_t  FOOTER_MAX   = 25;

// ============================================================================
// Hardware & Display State
// ============================================================================
enum BoardVariant {
  VARIANT_V1_SH8601_FT3168 = 1,
  VARIANT_V2_CO5300_CST820 = 2,
};

enum BleUiState {
  BLE_UI_ADVERTISING = 0,  // Blue: waiting for Mac
  BLE_UI_CONNECTED   = 1,  // Green: Mac connected
  BLE_UI_RECONNECT   = 2,  // Amber: disconnected -> auto re-advertising
};

enum DisplayPowerState {
  DISPLAY_ACTIVE = 0,
  DISPLAY_DIM    = 1,
  DISPLAY_OFF    = 2,
};

static BoardVariant gVariant = VARIANT_V1_SH8601_FT3168;
static bool gHasPmu = false;
static int gBatteryPercent = -1;
static DisplayPowerState gDisplayState = DISPLAY_ACTIVE;
static uint32_t gLastActivityMs = 0;
static int gLastDrawnBleState = -1;
static int gLastDrawnBattery = -999;
static char gLastDrawnFooter[FOOTER_MAX + 1] = "";
static int gLastDrawnFooterTone = -1;
static uint8_t gLastDrawnResetPct = 0;
static int gActiveBarBtn = 0;
static bool gActiveBarDouble = false;

static Arduino_DataBus *gBus = nullptr;
static Arduino_SH8601 *gSh8601 = nullptr;
static Arduino_CO5300 *gCo5300 = nullptr;
static Arduino_GFX *gGfx = nullptr;

// Offscreen partial canvases eliminate flicker on QSPI updates
static Arduino_Canvas *gCardCanvas = nullptr;
static Arduino_Canvas *gBarCanvas = nullptr;

// ============================================================================
// BLE State & Thread-Safe Write Queue
// ============================================================================
static NimBLEServer *gBleServer = nullptr;
static NimBLECharacteristic *gNotifyChar = nullptr;
static volatile bool gBleConnected = false;
static volatile bool gBleEncrypted = false;
static volatile bool gBleDisconnectedEvent = false;
static volatile uint32_t gIgnoreDisconnectUntilMs = 0;
static bool gLastBleConnected = false;
static BleUiState gBleUiState = BLE_UI_ADVERTISING;

static portMUX_TYPE gRxMux = portMUX_INITIALIZER_UNLOCKED;
static char gRxQueue[1024];
static size_t gRxLen = 0;

// ============================================================================
// Physical Button Hold Tracking (for 3-second dual-button BLE reset)
// ============================================================================
static bool gBootHeld = false;
static bool gPwrHeld = false;
static uint32_t gPwrPressStartMs = 0;
static bool gDualHolding = false;
static uint32_t gDualHoldStartMs = 0;
static bool gDualResetFired = false;
static bool gSuppressUntilBothReleased = false;
static uint32_t gLastProgressBucket = 0;

// ============================================================================
// Shortcut Legends & UI Dirty Flags
// ============================================================================
struct WatchUiState {
  char b1Tap[20]     = "fn x2";
  char b1Double[20]  = "Esc";
  char b2Tap[20]     = "Return";
  char b2Double[20]  = "Cmd+Z";
  char status[16]    = "ADV";
  char lastEvent[32] = "Adv: Vibe Watch";
  int lastTone       = 0;     // 0=blue/info, 1=green/sent-ok, 2=amber/warn-notconn
  int flashBtn       = 0;     // 0=none, 1=BTN1, 2=BTN2
  int flashDouble    = 0;     // 0=tap, 1=double
  int flashTone      = 0;     // 0=blue, 1=green, 2=amber
  uint32_t flashUntilMs = 0;
  uint8_t resetProgressPct = 0;  // 0 when idle, 1..100 during dual-button 3s hold
};

static WatchUiState gUi;
static bool gDirtyHeader = true;
static bool gDirtyCard1  = true;
static bool gDirtyCard2  = true;
static bool gDirtyFooter = true;

// ============================================================================
// Tap / Double-Tap Classifier
// ============================================================================
struct TapClassifier {
  uint8_t buttonId;
  bool waitingSecond = false;
  uint32_t firstReleaseMs = 0;

  // Returns 0 (none) or 2 (double tap)
  uint8_t feedTap(uint32_t now) {
    if (waitingSecond && (now - firstReleaseMs) <= DOUBLE_TAP_MS) {
      waitingSecond = false;
      return 2;
    }
    waitingSecond = true;
    firstReleaseMs = now;
    return 0;
  }

  uint8_t tick(uint32_t now) {
    if (waitingSecond && (now - firstReleaseMs) > DOUBLE_TAP_MS) {
      waitingSecond = false;
      return 1;
    }
    return 0;
  }

  void cancel() {
    waitingSecond = false;
  }
};

static TapClassifier gBtn1Tap = {1};
static TapClassifier gBtn2Tap = {2};

// ============================================================================
// Low-Level I2C, TCA9554 Expander, AXP2101 PMU
// ============================================================================
static bool i2cProbe(uint8_t addr) {
  Wire.beginTransmission(addr);
  return Wire.endTransmission() == 0;
}

static bool i2cWriteReg(uint8_t addr, uint8_t reg, uint8_t val) {
  Wire.beginTransmission(addr);
  Wire.write(reg);
  Wire.write(val);
  return Wire.endTransmission() == 0;
}

static bool i2cReadReg(uint8_t addr, uint8_t reg, uint8_t *out, size_t len) {
  Wire.beginTransmission(addr);
  Wire.write(reg);
  if (Wire.endTransmission(false) != 0) return false;
  if (Wire.requestFrom(addr, len) != len) return false;
  for (size_t i = 0; i < len; ++i) out[i] = Wire.read();
  return true;
}

static void initExpanderAndResetPanel() {
  if (!i2cProbe(I2C_ADDR_TCA9554)) {
    Serial.println("[EXIO] TCA9554 (0x20) not detected");
    return;
  }
  uint8_t cfg = 0xFF, out = 0x00;
  i2cReadReg(I2C_ADDR_TCA9554, 0x03, &cfg, 1);
  i2cReadReg(I2C_ADDR_TCA9554, 0x01, &out, 1);
  cfg &= ~(EXIO_RESET_MASK | (1 << EXIO_AUDIO_PA_BIT));
  i2cWriteReg(I2C_ADDR_TCA9554, 0x03, cfg);
  out &= ~(EXIO_RESET_MASK | (1 << EXIO_AUDIO_PA_BIT));
  i2cWriteReg(I2C_ADDR_TCA9554, 0x01, out);
  delay(150);
  out |= EXIO_RESET_MASK;
  i2cWriteReg(I2C_ADDR_TCA9554, 0x01, out);
  delay(150);
  Serial.println("[EXIO] TCA9554 P4/P5 reset complete");
}

static void initPmu() {
  if (!i2cProbe(I2C_ADDR_AXP2101)) {
    Serial.println("[PMU] AXP2101 (0x34) not detected");
    return;
  }
  gHasPmu = true;
  uint8_t inten2 = 0;
  if (i2cReadReg(I2C_ADDR_AXP2101, 0x41, &inten2, 1)) {
    // Enable positive/negative edges + short/long press IRQs for dual-button BLE reset
    inten2 |= AXP_IRQ2_PKEY_MASK;
    i2cWriteReg(I2C_ADDR_AXP2101, 0x41, inten2);
  }
  i2cWriteReg(I2C_ADDR_AXP2101, 0x49, 0xFF);
  uint8_t pct = 0;
  if (i2cReadReg(I2C_ADDR_AXP2101, 0xA4, &pct, 1) && pct <= 100) {
    gBatteryPercent = pct;
  }
  Serial.printf("[PMU] AXP2101 ready (batt=%d%%)\n", gBatteryPercent);
}

// Polls AXP2101 PWR button edge + short-press events.
// Returns true when a valid PWR short press should be fed to the tap classifier.
static bool pollPwrButton(uint32_t now) {
  if (!gHasPmu) return false;
  bool shortPressed = false;
  uint8_t sts2 = 0;
  if (i2cReadReg(I2C_ADDR_AXP2101, 0x49, &sts2, 1) && sts2 != 0) {
    i2cWriteReg(I2C_ADDR_AXP2101, 0x49, sts2);
    if (sts2 & AXP_IRQ2_PKEY_NEG) {
      gPwrHeld = true;
      gPwrPressStartMs = now;
    }
    if (sts2 & AXP_IRQ2_PKEY_SHORT) {
      shortPressed = true;
    }
    if (sts2 & AXP_IRQ2_PKEY_POS) {
      gPwrHeld = false;
    }
  }
  // Safety guard if a rising edge IRQ was ever missed
  if (gPwrHeld && (now - gPwrPressStartMs > PWR_STUCK_MAX_MS)) {
    gPwrHeld = false;
  }
  return shortPressed;
}

static void refreshBattery(bool notifyBle) {
  if (!gHasPmu) return;
  uint8_t pct = 0;
  if (i2cReadReg(I2C_ADDR_AXP2101, 0xA4, &pct, 1) && pct <= 100) {
    if (pct != gBatteryPercent) {
      gBatteryPercent = pct;
      gDirtyHeader = true;
      if (notifyBle && gBleConnected && gBleEncrypted && gNotifyChar) {
        char payload[16];
        snprintf(payload, sizeof(payload), "BAT:%d", gBatteryPercent);
        gNotifyChar->setValue(reinterpret_cast<const uint8_t *>(payload), strlen(payload));
        gNotifyChar->notify();
      }
    }
  }
}

// ============================================================================
// AMOLED Display Driver
// ============================================================================
static void setPanelBrightness(uint8_t level) {
  if (gVariant == VARIANT_V2_CO5300_CST820 && gCo5300) {
    gCo5300->setBrightness(level);
  } else if (gSh8601) {
    gSh8601->setBrightness(level);
  }
}

static void setPanelPower(bool on) {
  if (gVariant == VARIANT_V2_CO5300_CST820 && gCo5300) {
    if (on && gBus) {
      // Send SLPOUT -> delay -> DISPON explicitly: GFX CO5300::displayOn() reverses this order.
      gBus->sendCommand(CO5300_C_SLPOUT);
      delay(CO5300_SLPOUT_DELAY);
      gBus->sendCommand(CO5300_C_DISPON);
    } else {
      gCo5300->displayOff();
    }
  } else if (gSh8601) {
    if (on) gSh8601->displayOn();
    else gSh8601->displayOff();
  }
}

static void wakeDisplay(uint32_t now) {
  gLastActivityMs = now;
  if (gDisplayState == DISPLAY_ACTIVE) return;
  bool wasOff = (gDisplayState == DISPLAY_OFF);
  gDisplayState = DISPLAY_ACTIVE;
  if (wasOff) {
    setPanelPower(true);
    gLastDrawnBleState = -1;
    gLastDrawnFooter[0] = '\0';
    gDirtyHeader = true;
    gDirtyCard1 = true;
    gDirtyCard2 = true;
    gDirtyFooter = true;
    Serial.println("[LCD] Display wake");
  }
  setPanelBrightness(BRIGHTNESS_ACTIVE);
}

static void updateDisplayPower(uint32_t now) {
  if (!gGfx) return;
  if (gDualHolding) {
    wakeDisplay(now);
    return;
  }
  int32_t diff = static_cast<int32_t>(now - gLastActivityMs);
  if (diff <= 0) return;
  uint32_t idle = static_cast<uint32_t>(diff);
  if (idle >= DISPLAY_OFF_MS && gDisplayState != DISPLAY_OFF) {
    gDisplayState = DISPLAY_OFF;
    setPanelBrightness(BRIGHTNESS_OFF);
    setPanelPower(false);
    Serial.println("[LCD] Display off (idle)");
  } else if (idle >= DISPLAY_DIM_MS && gDisplayState == DISPLAY_ACTIVE) {
    gDisplayState = DISPLAY_DIM;
    setPanelBrightness(BRIGHTNESS_DIM);
    Serial.println("[LCD] Display dimmed (idle)");
  }
}

static bool isDoubleEnabled(uint8_t buttonId) {
  const char *dbl = (buttonId == 1) ? gUi.b1Double : gUi.b2Double;
  return strcmp(dbl, "Off") != 0;
}

static void initDisplay() {
  // Probe touch controller I2C address solely to auto-detect display panel revision (V1 vs V2).
  if (i2cProbe(I2C_ADDR_CST820)) {
    gVariant = VARIANT_V2_CO5300_CST820;
    Serial.println("[BOARD] Detected V2: CO5300 AMOLED (CST820 @ 0x15)");
  } else if (i2cProbe(I2C_ADDR_FT3168)) {
    gVariant = VARIANT_V1_SH8601_FT3168;
    Serial.println("[BOARD] Detected V1: SH8601 AMOLED (FT3168 @ 0x38)");
  } else {
    gVariant = VARIANT_V1_SH8601_FT3168;
    Serial.println("[BOARD] Board variant probe not found; defaulting to V1 SH8601");
  }

  gBus = new Arduino_ESP32QSPI(
      LCD_CS, LCD_SCLK, LCD_SDIO0, LCD_SDIO1, LCD_SDIO2, LCD_SDIO3);

  if (gVariant == VARIANT_V2_CO5300_CST820) {
    gCo5300 = new Arduino_CO5300(
        gBus, GFX_NOT_DEFINED, 0, LCD_WIDTH, LCD_HEIGHT, 16, 0, 0, 0);
    gGfx = gCo5300;
  } else {
    gSh8601 = new Arduino_SH8601(
        gBus, GFX_NOT_DEFINED, 0, LCD_WIDTH, LCD_HEIGHT);
    gGfx = gSh8601;
  }

  if (!gGfx->begin()) {
    Serial.println("[LCD] ERROR: gfx->begin() failed");
    return;
  }
  gGfx->fillScreen(C_BG);
  setPanelBrightness(BRIGHTNESS_ACTIVE);
  gDisplayState = DISPLAY_ACTIVE;
  gLastActivityMs = millis();

  gCardCanvas = new Arduino_Canvas(CARD_W, CARD_H, gGfx, CARD_X, 0);
  if (gCardCanvas) gCardCanvas->begin(GFX_SKIP_OUTPUT_BEGIN);
  gBarCanvas = new Arduino_Canvas(LCD_WIDTH, BAR_H, gGfx, 0, 0);
  if (gBarCanvas) gBarCanvas->begin(GFX_SKIP_OUTPUT_BEGIN);

  Serial.println("[LCD] QSPI AMOLED initialized (368x448)");
}

// ============================================================================
// UI Rendering (Color-Coded BLE Status + Live Event Log + Reset Progress)
// ============================================================================
static void copyTrimmed(char *dst, size_t dstSize, const char *src, size_t maxChars = 0) {
  if (!dst || dstSize == 0) return;
  size_t limit = dstSize - 1;
  if (maxChars > 0 && maxChars < limit) limit = maxChars;
  size_t i = 0;
  while (src[i] != '\0' && i < limit) {
    char c = src[i];
    // Keep printable ASCII so built-in bitmap font stays crisp
    dst[i] = (c >= 0x20 && c <= 0x7E) ? c : ' ';
    ++i;
  }
  dst[i] = '\0';
}

static void drawSlotAccent(int buttonId, bool isDouble, uint16_t color) {
  if (!gGfx || (buttonId != 1 && buttonId != 2)) return;
  int16_t cardY = (buttonId == 1) ? CARD1_Y : CARD2_Y;
  // Strictly even coordinates and sizes for CO5300 QSPI alignment (6 x 34 px = 408 bytes).
  int16_t x = CARD_X + 14;
  int16_t y = cardY + (isDouble ? 108 : 54);
  gGfx->fillRect(x, y, 6, 34, color);
}

static uint16_t flashAccentColor(int tone) {
  if (tone == 1) return C_GREEN;
  if (tone == 2) return C_AMBER;
  return C_BLUE;
}

static void setLastEvent(const char *msg, int tone) {
  char next[FOOTER_MAX + 1];
  copyTrimmed(next, sizeof(next), msg, FOOTER_MAX);
  if (strcmp(gUi.lastEvent, next) == 0 && gUi.lastTone == tone) return;
  copyTrimmed(gUi.lastEvent, sizeof(gUi.lastEvent), next, FOOTER_MAX);
  gUi.lastTone = tone;
  gDirtyFooter = true;
}

static void setBleUiState(BleUiState state) {
  gBleUiState = state;
  switch (state) {
    case BLE_UI_ADVERTISING:
      copyTrimmed(gUi.status, sizeof(gUi.status), "ADV");
      break;
    case BLE_UI_CONNECTED:
      copyTrimmed(gUi.status, sizeof(gUi.status), "LINK");
      break;
    case BLE_UI_RECONNECT:
      copyTrimmed(gUi.status, sizeof(gUi.status), "RETRY");
      break;
  }
  if (static_cast<int>(state) != gLastDrawnBleState) {
    gDirtyHeader = true;
  }
}

static void triggerFlash(int buttonId, bool isDouble, int tone) {
  if (gActiveBarBtn != 0 && (gActiveBarBtn != buttonId || gActiveBarDouble != isDouble)) {
    drawSlotAccent(gActiveBarBtn, gActiveBarDouble, C_BORDER);
  }
  gUi.flashBtn = buttonId;
  gUi.flashDouble = isDouble ? 1 : 0;
  gUi.flashTone = tone;
  gUi.flashUntilMs = millis() + FLASH_HOLD_MS;
  gActiveBarBtn = buttonId;
  gActiveBarDouble = isDouble;
  if (gDisplayState != DISPLAY_OFF) {
    drawSlotAccent(buttonId, isDouble, flashAccentColor(tone));
  }
}

static void drawHeader() {
  if (!gGfx || !gBarCanvas) return;
  gBarCanvas->fillScreen(C_BG);

  uint16_t stateColor = C_BLUE;
  uint16_t pillBg = C_BLUE_DARK;
  switch (gBleUiState) {
    case BLE_UI_ADVERTISING:
      stateColor = C_BLUE;
      pillBg = C_BLUE_DARK;
      break;
    case BLE_UI_CONNECTED:
      stateColor = C_GREEN;
      pillBg = C_GREEN_DARK;
      break;
    case BLE_UI_RECONNECT:
      stateColor = C_AMBER;
      pillBg = C_AMBER_DARK;
      break;
  }

  // Color-coded BLE status dot + advertised device name
  gBarCanvas->fillCircle(28, 29, 7, stateColor);
  gBarCanvas->setTextSize(2);
  gBarCanvas->setTextColor(C_WHITE);
  gBarCanvas->setCursor(44, 22);
  gBarCanvas->print(DEVICE_NAME);

  // Right-side color-coded status pill (ADV / LINK / RETRY + optional battery %)
  char pillText[20];
  if (gBatteryPercent >= 0) {
    snprintf(pillText, sizeof(pillText), "%s %d%%", gUi.status, gBatteryPercent);
  } else {
    snprintf(pillText, sizeof(pillText), "%s", gUi.status);
  }
  int16_t tw = static_cast<int16_t>(strlen(pillText)) * 12;
  int16_t pillW = tw + 18;
  int16_t pillX = LCD_WIDTH - 20 - pillW;
  gBarCanvas->fillRoundRect(pillX, 15, pillW, 28, 10, pillBg);
  gBarCanvas->drawRoundRect(pillX, 15, pillW, 28, 10, stateColor);
  gBarCanvas->setTextColor(stateColor);
  gBarCanvas->setCursor(pillX + 9, 22);
  gBarCanvas->print(pillText);

  gBarCanvas->drawFastHLine(20, 52, LCD_WIDTH - 40, stateColor);
  gBarCanvas->drawFastHLine(20, 53, LCD_WIDTH - 40, stateColor);
  gGfx->draw16bitRGBBitmap(0, 0, gBarCanvas->getFramebuffer(), LCD_WIDTH, BAR_H);
  gLastDrawnBleState = static_cast<int>(gBleUiState);
  gLastDrawnBattery = gBatteryPercent;
  gDirtyHeader = false;
}

static void drawLegendRow(int16_t rowY, const char *badge, const char *label, uint16_t barColor) {
  // Small left accent bar (updated partially on press without redrawing the whole card)
  gCardCanvas->fillRect(14, rowY + 6, 6, 34, barColor);
  // Crisp 1x / 2x pill badge
  gCardCanvas->fillRoundRect(28, rowY + 10, 42, 26, 6, C_BORDER);
  gCardCanvas->setTextSize(2);
  gCardCanvas->setTextColor(C_WHITE);
  gCardCanvas->setCursor(37, rowY + 16);
  gCardCanvas->print(badge);

  const char *text = (label && label[0] != '\0') ? label : "Off";
  bool isOff = (strcmp(text, "Off") == 0);
  uint8_t scale = (strlen(text) <= 11) ? 3 : 2;
  int16_t ty = (scale == 3) ? (rowY + 12) : (rowY + 16);
  gCardCanvas->setTextSize(scale);
  gCardCanvas->setTextColor(isOff ? C_DIM : C_WHITE);
  gCardCanvas->setCursor(82, ty);
  gCardCanvas->print(text);
}

static void drawButtonCard(int buttonId, int16_t yPos, const char *hwLabel,
                           const char *tapLegend, const char *dblLegend) {
  if (!gGfx || !gCardCanvas) return;

  gCardCanvas->fillScreen(C_BG);
  gCardCanvas->fillRoundRect(0, 0, CARD_W, CARD_H, CARD_RADIUS, C_CARD);
  gCardCanvas->drawRoundRect(0, 0, CARD_W, CARD_H, CARD_RADIUS, C_BORDER);

  // Header: clearly identifies physical button
  gCardCanvas->setTextSize(2);
  gCardCanvas->setTextColor(C_SILVER);
  gCardCanvas->setCursor(20, 14);
  gCardCanvas->printf("BTN %d  (%s)", buttonId, hwLabel);
  gCardCanvas->drawFastHLine(16, 40, CARD_W - 32, C_BORDER);

  uint16_t tapBar = (gActiveBarBtn == buttonId && !gActiveBarDouble && millis() < gUi.flashUntilMs)
                        ? flashAccentColor(gUi.flashTone)
                        : C_BORDER;
  uint16_t dblBar = (gActiveBarBtn == buttonId && gActiveBarDouble && millis() < gUi.flashUntilMs)
                        ? flashAccentColor(gUi.flashTone)
                        : C_BORDER;

  // Equal, unmistakable rows for 1x press and 2x press
  drawLegendRow(48, "1x", tapLegend, tapBar);
  gCardCanvas->drawFastHLine(28, 98, CARD_W - 48, C_BORDER);
  drawLegendRow(102, "2x", dblLegend, dblBar);

  gGfx->draw16bitRGBBitmap(CARD_X, yPos, gCardCanvas->getFramebuffer(), CARD_W, CARD_H);
  if (buttonId == 1) gDirtyCard1 = false;
  if (buttonId == 2) gDirtyCard2 = false;
}

static void drawFooter() {
  if (!gGfx || !gBarCanvas) return;
  if (gUi.resetProgressPct == 0 && gLastDrawnResetPct == 0 &&
      strcmp(gLastDrawnFooter, gUi.lastEvent) == 0 && gLastDrawnFooterTone == gUi.lastTone) {
    gDirtyFooter = false;
    return;
  }

  gBarCanvas->fillScreen(C_BG);
  gBarCanvas->drawFastHLine(20, 4, LCD_WIDTH - 40, C_BORDER);

  if (gUi.resetProgressPct > 0) {
    gBarCanvas->setTextSize(2);
    gBarCanvas->setTextColor(C_AMBER);
    gBarCanvas->setCursor(22, 12);
    gBarCanvas->print("Hold 3s: Reset BLE");

    int16_t barX = 22;
    int16_t barY = 36;
    int16_t barW = LCD_WIDTH - 44;
    int16_t barH = 10;
    int16_t fillW = static_cast<int16_t>((barW * gUi.resetProgressPct) / 100);
    gBarCanvas->drawRoundRect(barX, barY, barW, barH, 4, C_BORDER);
    if (fillW > 2) {
      gBarCanvas->fillRoundRect(barX + 1, barY + 1, fillW - 2, barH - 2, 3,
                                gUi.resetProgressPct >= 95 ? C_GREEN : C_AMBER);
    }
  } else {
    uint16_t dot = C_BLUE;
    uint16_t textCol = C_SILVER;
    if (gUi.lastTone == 1) {
      dot = C_GREEN;
      textCol = C_WHITE;
    } else if (gUi.lastTone == 2) {
      dot = C_AMBER;
      textCol = C_AMBER;
    } else if (gBleUiState == BLE_UI_CONNECTED) {
      dot = C_GREEN;
      textCol = C_SILVER;
    }
    gBarCanvas->fillCircle(28, 28, 5, dot);
    gBarCanvas->setTextSize(2);
    gBarCanvas->setTextColor(textCol);
    gBarCanvas->setCursor(44, 21);
    gBarCanvas->print(gUi.lastEvent);
  }

  gGfx->draw16bitRGBBitmap(0, LCD_HEIGHT - BAR_H, gBarCanvas->getFramebuffer(), LCD_WIDTH, BAR_H);
  copyTrimmed(gLastDrawnFooter, sizeof(gLastDrawnFooter), gUi.lastEvent, FOOTER_MAX);
  gLastDrawnFooterTone = gUi.lastTone;
  gLastDrawnResetPct = gUi.resetProgressPct;
  gDirtyFooter = false;
}

static void renderIfDirty() {
  if (gDisplayState == DISPLAY_OFF) return;
  if (gUi.flashBtn != 0 && millis() >= gUi.flashUntilMs) {
    // Clear ONLY the tiny 6x34 accent bar — never redraw the full card!
    drawSlotAccent(gActiveBarBtn, gActiveBarDouble, C_BORDER);
    gUi.flashBtn = 0;
    gActiveBarBtn = 0;
  }
  if (gDirtyHeader) drawHeader();
  if (gDirtyCard1) drawButtonCard(1, CARD1_Y, "BOOT", gUi.b1Tap, gUi.b1Double);
  if (gDirtyCard2) drawButtonCard(2, CARD2_Y, "PWR",  gUi.b2Tap, gUi.b2Double);
  if (gDirtyFooter) drawFooter();
}

// ============================================================================
// BLE Callbacks, Reset & Protocol Handling
// ============================================================================
class WatchServerCallbacks : public NimBLEServerCallbacks {
  void onConnect(NimBLEServer * /*server*/, NimBLEConnInfo &connInfo) override {
    gBleConnected = true;
    gBleEncrypted = connInfo.isEncrypted();
    gBleDisconnectedEvent = false;
    Serial.printf("[BLE] Connected (encrypted=%d bonded=%d)\n",
                  connInfo.isEncrypted() ? 1 : 0,
                  connInfo.isBonded() ? 1 : 0);
    if (!connInfo.isEncrypted()) {
      NimBLEDevice::startSecurity(connInfo.getConnHandle());
    }
  }

  void onAuthenticationComplete(NimBLEConnInfo &connInfo) override {
    gBleEncrypted = connInfo.isEncrypted();
    Serial.printf("[BLE] Auth complete (encrypted=%d bonded=%d)\n",
                  connInfo.isEncrypted() ? 1 : 0,
                  connInfo.isBonded() ? 1 : 0);
    if (!connInfo.isEncrypted() && gBleServer) {
      Serial.println("[BLE] Disconnecting unencrypted peer");
      gBleServer->disconnect(connInfo.getConnHandle());
    }
  }

  void onDisconnect(NimBLEServer * /*server*/, NimBLEConnInfo & /*connInfo*/, int reason) override {
    gBleConnected = false;
    gBleEncrypted = false;
    if (millis() >= gIgnoreDisconnectUntilMs) {
      gBleDisconnectedEvent = true;
    }
    Serial.printf("[BLE] Disconnected (reason=%d), restarting advertising\n", reason);
    NimBLEDevice::startAdvertising();
  }
};

class WatchWriteCallbacks : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic *chr, NimBLEConnInfo &connInfo) override {
    if (!connInfo.isEncrypted()) {
      Serial.println("[BLE] Ignored unencrypted write");
      return;
    }
    std::string val = chr->getValue();
    if (val.empty()) return;
    portENTER_CRITICAL(&gRxMux);
    for (char c : val) {
      if (gRxLen + 1 < sizeof(gRxQueue)) {
        gRxQueue[gRxLen++] = c;
      }
    }
    if (gRxLen == 0 || gRxQueue[gRxLen - 1] != '\n') {
      if (gRxLen + 1 < sizeof(gRxQueue)) {
        gRxQueue[gRxLen++] = '\n';
      }
    }
    gRxQueue[gRxLen] = '\0';
    portEXIT_CRITICAL(&gRxMux);
  }
};

static WatchServerCallbacks gServerCallbacks;
static WatchWriteCallbacks gWriteCallbacks;

static void initBle() {
  NimBLEDevice::init(DEVICE_NAME);
  NimBLEDevice::setPower(ESP_PWR_LVL_P6);
  NimBLEDevice::setMTU(185);
  // Require encrypted LE Secure Connections pairing with bonding so spoofed peers cannot inject keys.
  NimBLEDevice::setSecurityAuth(true, false, true);
  NimBLEDevice::setSecurityIOCap(BLE_HS_IO_NO_INPUT_OUTPUT);

  gBleServer = NimBLEDevice::createServer();
  gBleServer->setCallbacks(&gServerCallbacks);

  NimBLEService *svc = gBleServer->createService(SVC_UUID);

  gNotifyChar = svc->createCharacteristic(
      NOTIFY_UUID,
      NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::READ_ENC | NIMBLE_PROPERTY::NOTIFY);
  gNotifyChar->setValue("READY");

  NimBLECharacteristic *writeChar = svc->createCharacteristic(
      WRITE_UUID,
      NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_NR | NIMBLE_PROPERTY::WRITE_ENC);
  writeChar->setCallbacks(&gWriteCallbacks);

  svc->start();

  NimBLEAdvertising *adv = NimBLEDevice::getAdvertising();
  adv->addServiceUUID(SVC_UUID);
  adv->setName(DEVICE_NAME);
  adv->enableScanResponse(true);
  adv->start();

  setBleUiState(BLE_UI_ADVERTISING);
  setLastEvent("Open Mac app", 0);
  Serial.println("[BLE] Advertising as 'Vibe Watch'");
}

// Forces client disconnect, clears bonding/security state, and restarts advertising.
static void performBleReset() {
  Serial.println("[BLE] Dual-button reset triggered (3s hold)");
  gBtn1Tap.cancel();
  gBtn2Tap.cancel();

  NimBLEDevice::stopAdvertising();
  gIgnoreDisconnectUntilMs = millis() + 800;

  if (gBleServer) {
    std::vector<uint16_t> peers = gBleServer->getPeerDevices();
    for (uint16_t handle : peers) {
      gBleServer->disconnect(handle);
    }
  }
  delay(60);

  NimBLEDevice::deleteAllBonds();

  portENTER_CRITICAL(&gRxMux);
  gRxLen = 0;
  gRxQueue[0] = '\0';
  portEXIT_CRITICAL(&gRxMux);

  gBleConnected = false;
  gBleEncrypted = false;
  gLastBleConnected = false;
  gBleDisconnectedEvent = false;
  gUi.resetProgressPct = 0;

  setBleUiState(BLE_UI_ADVERTISING);
  setLastEvent("BLE Reset -> Advertising", 1);
  gDirtyCard1 = true;
  gDirtyCard2 = true;
  wakeDisplay(millis());

  NimBLEDevice::startAdvertising();
  Serial.println("[BLE] Bonds cleared; advertising restarted as 'Vibe Watch'");
}

static void emitGestureEvent(uint8_t buttonId, bool isDouble) {
  char payload[12];
  snprintf(payload, sizeof(payload), "B%u:%u", buttonId, isDouble ? 2 : 1);

  const char *legend = (buttonId == 1)
                           ? (isDouble ? gUi.b1Double : gUi.b1Tap)
                           : (isDouble ? gUi.b2Double : gUi.b2Tap);

  if (gBleConnected && gBleEncrypted && gNotifyChar) {
    gNotifyChar->setValue(reinterpret_cast<const uint8_t *>(payload), strlen(payload));
    bool ok = gNotifyChar->notify();
    char line[36];
    snprintf(line, sizeof(line), "%s: BTN%u%s (%s)",
             ok ? "Sent" : "Err", buttonId, isDouble ? "x2" : "", legend);
    setLastEvent(line, ok ? 1 : 2);
    triggerFlash(buttonId, isDouble, ok ? 0 : 2);
    Serial.printf("[BLE TX] %s (%s)\n", payload, ok ? "ok" : "notify failed");
  } else {
    setLastEvent("Open Mac app", 2);
    triggerFlash(buttonId, isDouble, 2);
    Serial.printf("[LOCAL] %s (not connected)\n", payload);
  }
  // Wake display after sending BLE notification so waking from sleep adds zero key latency.
  wakeDisplay(millis());
}

static void applyWriteLine(const char *line) {
  if (!line || line[0] == '\0') return;

  char nextVal[20];
  if (strncmp(line, "B1T=", 4) == 0) {
    copyTrimmed(nextVal, sizeof(nextVal), line + 4);
    if (strcmp(gUi.b1Tap, nextVal) != 0) {
      copyTrimmed(gUi.b1Tap, sizeof(gUi.b1Tap), nextVal);
      gDirtyCard1 = true;
    }
  } else if (strncmp(line, "B1D=", 4) == 0) {
    copyTrimmed(nextVal, sizeof(nextVal), line + 4);
    if (strcmp(gUi.b1Double, nextVal) != 0) {
      copyTrimmed(gUi.b1Double, sizeof(gUi.b1Double), nextVal);
      gDirtyCard1 = true;
    }
    if (!isDoubleEnabled(1)) gBtn1Tap.cancel();
  } else if (strncmp(line, "B2T=", 4) == 0) {
    copyTrimmed(nextVal, sizeof(nextVal), line + 4);
    if (strcmp(gUi.b2Tap, nextVal) != 0) {
      copyTrimmed(gUi.b2Tap, sizeof(gUi.b2Tap), nextVal);
      gDirtyCard2 = true;
    }
  } else if (strncmp(line, "B2D=", 4) == 0) {
    copyTrimmed(nextVal, sizeof(nextVal), line + 4);
    if (strcmp(gUi.b2Double, nextVal) != 0) {
      copyTrimmed(gUi.b2Double, sizeof(gUi.b2Double), nextVal);
      gDirtyCard2 = true;
    }
    if (!isDoubleEnabled(2)) gBtn2Tap.cancel();
  } else if (strncmp(line, "ST=", 3) == 0) {
    // Keep status badge color-coded to real BLE state unless connected
    if (gBleConnected) {
      copyTrimmed(gUi.status, sizeof(gUi.status), line + 3);
      gDirtyHeader = true;
    }
  } else if (strncmp(line, "FL=", 3) == 0) {
    // Format: FL=B1:1:ok  or  FL=B2:2:skip
    const char *p = line + 3;
    int btn = (strncmp(p, "B1", 2) == 0) ? 1 : (strncmp(p, "B2", 2) == 0 ? 2 : 0);
    bool isDouble = (strlen(p) >= 4 && p[3] == '2');
    bool isOk = (strstr(p, ":ok") != nullptr);
    if (btn != 0) {
      char msg[32];
      snprintf(msg, sizeof(msg), "Mac %s: BTN%d%s",
               isOk ? "OK" : "skip", btn, isDouble ? "x2" : "");
      setLastEvent(msg, isOk ? 1 : 2);
      triggerFlash(btn, isDouble, isOk ? 1 : 2);
      wakeDisplay(millis());
    }
  }
}

static void processRxQueue() {
  char local[1024];
  size_t len = 0;

  portENTER_CRITICAL(&gRxMux);
  if (gRxLen > 0) {
    len = gRxLen;
    memcpy(local, gRxQueue, len);
    local[len] = '\0';
    gRxLen = 0;
  }
  portEXIT_CRITICAL(&gRxMux);

  if (len == 0) return;

  char *line = local;
  while (line && *line != '\0') {
    char *nl = strchr(line, '\n');
    if (nl) *nl = '\0';
    size_t l = strlen(line);
    if (l > 0 && line[l - 1] == '\r') line[l - 1] = '\0';
    if (line[0] != '\0') {
      Serial.printf("[BLE RX] %s\n", line);
      applyWriteLine(line);
    }
    line = nl ? (nl + 1) : nullptr;
  }
}

// ============================================================================
// Physical Button Input Polling
// ============================================================================
static void pollBootButton(uint32_t now) {
  static bool lastRaw = false;
  static uint32_t lastBounceMs = 0;
  static uint32_t pressedAtMs = 0;

  bool raw = (digitalRead(BTN_BOOT_PIN) == LOW);
  if (raw != lastRaw) {
    lastRaw = raw;
    lastBounceMs = now;
  }
  if (now - lastBounceMs >= DEBOUNCE_MS) {
    if (raw && !gBootHeld) {
      gBootHeld = true;
      pressedAtMs = now;
    } else if (!raw && gBootHeld) {
      gBootHeld = false;
      if (!gSuppressUntilBothReleased && !gPwrHeld && (now - pressedAtMs < MAX_TAP_HOLD_MS)) {
        if (!isDoubleEnabled(1)) {
          gBtn1Tap.cancel();
          emitGestureEvent(1, false);
        } else {
          uint8_t ev = gBtn1Tap.feedTap(now);
          if (ev == 2) emitGestureEvent(1, true);
        }
      }
    }
  }
}

static void updateDualButtonReset(uint32_t now) {
  if (gBootHeld && gPwrHeld) {
    if (!gDualHolding) {
      gDualHolding = true;
      gDualHoldStartMs = now;
      gDualResetFired = false;
      gSuppressUntilBothReleased = true;
      gLastProgressBucket = 0;
      gBtn1Tap.cancel();
      gBtn2Tap.cancel();
    }
    uint32_t elapsed = now - gDualHoldStartMs;
    if (!gDualResetFired) {
      if (elapsed >= DUAL_RESET_MS) {
        gDualResetFired = true;
        performBleReset();
      } else if (elapsed >= DUAL_HOLD_SHOW_MS) {
        uint8_t pct = static_cast<uint8_t>((elapsed * 100) / DUAL_RESET_MS);
        uint32_t bucket = pct / 4;  // ~25 smooth steps with minimal QSPI traffic
        if (bucket != gLastProgressBucket) {
          gLastProgressBucket = bucket;
          gUi.resetProgressPct = pct;
          gDirtyFooter = true;
        }
      }
    }
  } else {
    if (gDualHolding) {
      gDualHolding = false;
      if (gUi.resetProgressPct != 0) {
        gUi.resetProgressPct = 0;
        gDirtyFooter = true;
      }
    }
    if (!gBootHeld && !gPwrHeld) {
      gSuppressUntilBothReleased = false;
      gDualResetFired = false;
    }
  }
}

// ============================================================================
// Setup & Loop
// ============================================================================
void setup() {
  Serial.begin(115200);
  Serial.setTxTimeoutMs(0);
  delay(250);

  Serial.println();
  Serial.println("=== Vibe Watch v0.2.3 (ESP32-C6 BLE Shortcut Remote) ===");

  pinMode(BTN_BOOT_PIN, INPUT_PULLUP);
  Wire.begin(IIC_SDA, IIC_SCL);
  Wire.setClock(100000);

  initExpanderAndResetPanel();
  initPmu();
  initDisplay();
  renderIfDirty();
  initBle();
  renderIfDirty();

  Serial.printf("[BOOT] Ready (freeHeap=%u B)\n", static_cast<unsigned>(ESP.getFreeHeap()));
}

void loop() {
  static uint32_t lastPmuPollMs = 0;
  static uint32_t lastBattPollMs = 0;
  uint32_t now = millis();

  bool linkSecureReady = gBleConnected && gBleEncrypted;
  if (linkSecureReady != gLastBleConnected) {
    gLastBleConnected = linkSecureReady;
    if (linkSecureReady) {
      setBleUiState(BLE_UI_CONNECTED);
      setLastEvent("Connected to Mac", 1);
      wakeDisplay(now);
    } else if (gBleDisconnectedEvent) {
      gBleDisconnectedEvent = false;
      setBleUiState(BLE_UI_RECONNECT);
      setLastEvent("Open Mac app to link", 2);
      wakeDisplay(now);
    } else {
      setBleUiState(BLE_UI_ADVERTISING);
      setLastEvent("Open Mac app", 0);
      wakeDisplay(now);
    }
  }

  processRxQueue();
  pollBootButton(now);

  if (now - lastPmuPollMs >= PMU_POLL_MS) {
    lastPmuPollMs = now;
    if (pollPwrButton(now) && !gSuppressUntilBothReleased && !gBootHeld) {
      if (!isDoubleEnabled(2)) {
        gBtn2Tap.cancel();
        emitGestureEvent(2, false);
      } else {
        uint8_t ev = gBtn2Tap.feedTap(now);
        if (ev == 2) emitGestureEvent(2, true);
      }
    }
  }

  updateDualButtonReset(now);

  if (!gSuppressUntilBothReleased) {
    if (gBtn1Tap.tick(now) == 1) emitGestureEvent(1, false);
    if (gBtn2Tap.tick(now) == 1) emitGestureEvent(2, false);
  }

  if (now - lastBattPollMs >= BATT_POLL_MS) {
    lastBattPollMs = now;
    refreshBattery(true);
  }

  updateDisplayPower(millis());
  renderIfDirty();
  delay(8);
}
