/*
 * Vibe Watch v0.0.1 — ESP32-C6 BLE Shortcut Remote Firmware
 * Target board: Waveshare ESP32-C6-Touch-AMOLED-1.8 (368x448 QSPI AMOLED)
 *
 * Features:
 *  - Auto-detects board revision V1 (SH8601 + FT3168 @ 0x38) and V2 (CO5300 + CST820 @ 0x15)
 *  - Advertises as BLE peripheral "Vibe Watch" with custom GATT service:
 *      Service: 7b8f0001-4c2a-4f38-9a6e-566962655761
 *      Notify:  7b8f0002-4c2a-4f38-9a6e-566962655761 (B1:1, B1:2, B2:1, B2:2, BAT:<pct>)
 *      Write:   7b8f0003-4c2a-4f38-9a6e-566962655761 (B1T=, B1D=, B2T=, B2D=, ST=, FL=)
 *  - Cleanly debounced single-tap & double-tap detection for:
 *      Button 1: BOOT (GPIO 9, active LOW)
 *      Button 2: PWR  (AXP2101 PMU short-press IRQ, INTSTS2 bit 3)
 *  - Capacitive touchscreen fallback buttons (tap top card = B1:1, tap bottom card = B2:1)
 *  - Live AMOLED legend updates & instant press/confirm flash feedback
 */

#include <Arduino.h>
#include <Wire.h>
#include <cstring>
#include <cstdio>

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
static constexpr uint32_t DEBOUNCE_MS      = 30;
static constexpr uint32_t DOUBLE_TAP_MS    = 320;
static constexpr uint32_t MAX_TAP_HOLD_MS  = 700;
static constexpr uint32_t PMU_POLL_MS      = 25;
static constexpr uint32_t BATT_POLL_MS     = 15000;
static constexpr uint32_t FLASH_HOLD_MS    = 360;
static constexpr uint32_t TOUCH_COOLDOWN_MS = 280;

// Colors (RGB565) — Dark AMOLED palette matching the Vibe Watch macOS app
static constexpr uint16_t C_BG          = 0x0000;  // #000000
static constexpr uint16_t C_CARD        = 0x10A2;  // #121417
static constexpr uint16_t C_CARD_FLASH  = 0x0A53;  // Deep sky tint flash
static constexpr uint16_t C_CARD_OK     = 0x0B26;  // Deep emerald tint flash
static constexpr uint16_t C_CARD_SKIP   = 0x39E2;  // Deep amber tint flash
static constexpr uint16_t C_BORDER      = 0x3186;  // Subtle hairline
static constexpr uint16_t C_BLUE        = 0x7E5F;  // Accent sky blue
static constexpr uint16_t C_GREEN       = 0x76CC;  // Confirm emerald
static constexpr uint16_t C_AMBER       = 0xFDAE;  // Warning amber
static constexpr uint16_t C_WHITE       = 0xF7BE;  // Soft white
static constexpr uint16_t C_SILVER      = 0xA535;  // Secondary text
static constexpr uint16_t C_DIM         = 0x5AEB;  // Tertiary label

// Layout (368 x 448)
static constexpr int16_t CARD_X       = 20;
static constexpr int16_t CARD_W       = 328;
static constexpr int16_t CARD_H       = 154;
static constexpr int16_t CARD_RADIUS  = 22;
static constexpr int16_t CARD1_Y      = 68;
static constexpr int16_t CARD2_Y      = 236;

// ============================================================================
// Hardware & Display State
// ============================================================================
enum BoardVariant {
  VARIANT_V1_SH8601_FT3168 = 1,
  VARIANT_V2_CO5300_CST820 = 2,
};

static BoardVariant gVariant = VARIANT_V1_SH8601_FT3168;
static uint8_t gTouchAddr = 0;
static bool gHasPmu = false;
static int gBatteryPercent = -1;

static Arduino_DataBus *gBus = nullptr;
static Arduino_SH8601 *gSh8601 = nullptr;
static Arduino_CO5300 *gCo5300 = nullptr;
static Arduino_GFX *gGfx = nullptr;

// Offscreen 368 x 156 partial canvases eliminate flicker on QSPI updates
static Arduino_Canvas *gCardCanvas = nullptr;
static Arduino_Canvas *gBarCanvas = nullptr;

// ============================================================================
// BLE State & Thread-Safe Write Queue
// ============================================================================
static NimBLECharacteristic *gNotifyChar = nullptr;
static volatile bool gBleConnected = false;
static volatile bool gBleNotifyReady = false;
static bool gLastBleConnected = false;

static portMUX_TYPE gRxMux = portMUX_INITIALIZER_UNLOCKED;
static char gRxQueue[1024];
static size_t gRxLen = 0;

// ============================================================================
// Shortcut Legends & UI Dirty Flags
// ============================================================================
struct WatchUiState {
  char b1Tap[20]    = "fn x2";
  char b1Double[20] = "Esc";
  char b2Tap[20]    = "Return";
  char b2Double[20] = "Cmd+Z";
  char status[16]   = "WAITING";
  char lastEvent[28] = "Ready";
  int flashBtn      = 0;       // 0=none, 1=BTN1, 2=BTN2
  int flashDouble   = 0;       // 0=tap, 1=double
  int flashTone     = 0;       // 0=local blue, 1=ok green, 2=skip amber
  uint32_t flashUntilMs = 0;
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

  // Returns 0 (none), 1 (single tap), or 2 (double tap)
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
    inten2 |= 0x08;  // PWRON short press IRQ
    i2cWriteReg(I2C_ADDR_AXP2101, 0x41, inten2);
  }
  i2cWriteReg(I2C_ADDR_AXP2101, 0x49, 0xFF);
  uint8_t pct = 0;
  if (i2cReadReg(I2C_ADDR_AXP2101, 0xA4, &pct, 1) && pct <= 100) {
    gBatteryPercent = pct;
  }
  Serial.printf("[PMU] AXP2101 ready (batt=%d%%)\n", gBatteryPercent);
}

static bool pollPwrShortPress() {
  if (!gHasPmu) return false;
  uint8_t sts2 = 0;
  if (!i2cReadReg(I2C_ADDR_AXP2101, 0x49, &sts2, 1)) return false;
  if (sts2 != 0) {
    i2cWriteReg(I2C_ADDR_AXP2101, 0x49, sts2);
    if (sts2 & 0x08) return true;
  }
  return false;
}

static void refreshBattery(bool notifyBle) {
  if (!gHasPmu) return;
  uint8_t pct = 0;
  if (i2cReadReg(I2C_ADDR_AXP2101, 0xA4, &pct, 1) && pct <= 100) {
    if (pct != gBatteryPercent) {
      gBatteryPercent = pct;
      gDirtyHeader = true;
      if (notifyBle && gBleConnected && gNotifyChar) {
        char payload[16];
        snprintf(payload, sizeof(payload), "BAT:%d", gBatteryPercent);
        gNotifyChar->setValue(reinterpret_cast<const uint8_t *>(payload), strlen(payload));
        gNotifyChar->notify();
      }
    }
  }
}

// ============================================================================
// AMOLED Display & Touch Driver
// ============================================================================
static void setPanelBrightness(uint8_t level) {
  if (gVariant == VARIANT_V2_CO5300_CST820 && gCo5300) {
    gCo5300->setBrightness(level);
  } else if (gSh8601) {
    gSh8601->setBrightness(level);
  }
}

static void initDisplayAndTouch() {
  if (i2cProbe(I2C_ADDR_CST820)) {
    gVariant = VARIANT_V2_CO5300_CST820;
    gTouchAddr = I2C_ADDR_CST820;
    Serial.println("[BOARD] Detected V2: CO5300 AMOLED + CST820 Touch (0x15)");
  } else if (i2cProbe(I2C_ADDR_FT3168)) {
    gVariant = VARIANT_V1_SH8601_FT3168;
    gTouchAddr = I2C_ADDR_FT3168;
    i2cWriteReg(I2C_ADDR_FT3168, 0xA5, 0x01);
    Serial.println("[BOARD] Detected V1: SH8601 AMOLED + FT3168 Touch (0x38)");
  } else {
    gVariant = VARIANT_V1_SH8601_FT3168;
    gTouchAddr = 0;
    Serial.println("[BOARD] Touch chip not detected; defaulting to V1 SH8601");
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
  setPanelBrightness(220);

  gCardCanvas = new Arduino_Canvas(CARD_W, CARD_H, gGfx, CARD_X, 0);
  if (gCardCanvas) gCardCanvas->begin(GFX_SKIP_OUTPUT_BEGIN);
  gBarCanvas = new Arduino_Canvas(LCD_WIDTH, 56, gGfx, 0, 0);
  if (gBarCanvas) gBarCanvas->begin(GFX_SKIP_OUTPUT_BEGIN);

  Serial.println("[LCD] QSPI AMOLED initialized (368x448)");
}

static bool readTouchPoint(int16_t &x, int16_t &y) {
  if (gTouchAddr == 0) return false;
  uint8_t buf[5] = {0};
  if (!i2cReadReg(gTouchAddr, 0x02, buf, sizeof(buf))) return false;
  uint8_t fingers = buf[0] & 0x0F;
  if (fingers == 0 || fingers > 2) return false;
  x = static_cast<int16_t>(((buf[1] & 0x0F) << 8) | buf[2]);
  y = static_cast<int16_t>(((buf[3] & 0x0F) << 8) | buf[4]);
  return (x >= 0 && x < LCD_WIDTH && y >= 0 && y < LCD_HEIGHT);
}

// ============================================================================
// UI Rendering (Partial QSPI Updates)
// ============================================================================
static void copyTrimmed(char *dst, size_t dstSize, const char *src) {
  if (!dst || dstSize == 0) return;
  size_t i = 0;
  while (src[i] != '\0' && i + 1 < dstSize) {
    char c = src[i];
    // Keep printable ASCII so built-in bitmap font stays crisp
    dst[i] = (c >= 0x20 && c <= 0x7E) ? c : ' ';
    ++i;
  }
  dst[i] = '\0';
}

static void triggerFlash(int buttonId, bool isDouble, int tone) {
  gUi.flashBtn = buttonId;
  gUi.flashDouble = isDouble ? 1 : 0;
  gUi.flashTone = tone;
  gUi.flashUntilMs = millis() + FLASH_HOLD_MS;
  if (buttonId == 1) gDirtyCard1 = true;
  if (buttonId == 2) gDirtyCard2 = true;
  gDirtyFooter = true;
}

static void drawHeader() {
  if (!gGfx || !gBarCanvas) return;
  gBarCanvas->fillScreen(C_BG);

  // BLE status dot
  uint16_t dotColor = gBleConnected ? C_GREEN : C_AMBER;
  gBarCanvas->fillCircle(28, 30, 6, dotColor);

  gBarCanvas->setTextSize(2);
  gBarCanvas->setTextColor(C_WHITE);
  gBarCanvas->setCursor(44, 23);
  gBarCanvas->print("VIBE WATCH");

  // Status badge / battery on the right
  char rightText[24];
  if (gBatteryPercent >= 0) {
    snprintf(rightText, sizeof(rightText), "%s %d%%", gBleConnected ? "BLE" : "WAIT", gBatteryPercent);
  } else {
    snprintf(rightText, sizeof(rightText), "%s", gBleConnected ? gUi.status : "SCAN");
  }
  gBarCanvas->setTextSize(2);
  gBarCanvas->setTextColor(gBleConnected ? C_BLUE : C_SILVER);
  int16_t tw = static_cast<int16_t>(strlen(rightText)) * 12;
  gBarCanvas->setCursor(LCD_WIDTH - 22 - tw, 23);
  gBarCanvas->print(rightText);

  gBarCanvas->drawFastHLine(20, 52, LCD_WIDTH - 40, C_BORDER);
  gGfx->draw16bitRGBBitmap(0, 0, gBarCanvas->getFramebuffer(), LCD_WIDTH, 56);
  gDirtyHeader = false;
}

static void drawButtonCard(int buttonId, int16_t yPos, const char *hwLabel,
                           const char *tapLegend, const char *dblLegend) {
  if (!gGfx || !gCardCanvas) return;
  bool flashing = (gUi.flashBtn == buttonId) && (millis() < gUi.flashUntilMs);
  uint16_t bg = C_CARD;
  uint16_t border = C_BORDER;
  uint16_t accent = C_BLUE;
  if (flashing) {
    if (gUi.flashTone == 1) {
      bg = C_CARD_OK;
      border = C_GREEN;
      accent = C_GREEN;
    } else if (gUi.flashTone == 2) {
      bg = C_CARD_SKIP;
      border = C_AMBER;
      accent = C_AMBER;
    } else {
      bg = C_CARD_FLASH;
      border = C_BLUE;
      accent = C_BLUE;
    }
  }

  gCardCanvas->fillScreen(C_BG);
  gCardCanvas->fillRoundRect(0, 0, CARD_W, CARD_H, CARD_RADIUS, bg);
  gCardCanvas->drawRoundRect(0, 0, CARD_W, CARD_H, CARD_RADIUS, border);
  if (flashing) {
    gCardCanvas->drawRoundRect(1, 1, CARD_W - 2, CARD_H - 2, CARD_RADIUS - 1, border);
  }

  // Top label row
  gCardCanvas->setTextSize(2);
  gCardCanvas->setTextColor(flashing ? accent : C_SILVER);
  gCardCanvas->setCursor(22, 18);
  gCardCanvas->printf("BTN %d  /  %s", buttonId, hwLabel);

  if (flashing) {
    const char *tag = gUi.flashDouble ? "2x TAP" : "TAP";
    gCardCanvas->setTextColor(accent);
    int16_t tagW = static_cast<int16_t>(strlen(tag)) * 12;
    gCardCanvas->setCursor(CARD_W - 22 - tagW, 18);
    gCardCanvas->print(tag);
  }

  // Primary Tap legend
  const char *primaryText = (tapLegend[0] != '\0') ? tapLegend : "Off";
  uint8_t tapScale = (strlen(primaryText) <= 8) ? 4 : 3;
  gCardCanvas->setTextSize(tapScale);
  gCardCanvas->setTextColor(strcmp(primaryText, "Off") == 0 ? C_DIM : C_WHITE);
  int16_t py = (tapScale == 4) ? 58 : 62;
  gCardCanvas->setCursor(22, py);
  gCardCanvas->print(primaryText);

  // Subtle divider
  gCardCanvas->drawFastHLine(22, 108, CARD_W - 44, C_BORDER);

  // Secondary Double-Tap legend
  const char *dblText = (dblLegend[0] != '\0') ? dblLegend : "Off";
  gCardCanvas->setTextSize(2);
  gCardCanvas->setTextColor(C_DIM);
  gCardCanvas->setCursor(22, 121);
  gCardCanvas->print("2x:");
  gCardCanvas->setTextColor(
      (flashing && gUi.flashDouble) ? accent : (strcmp(dblText, "Off") == 0 ? C_DIM : C_SILVER));
  gCardCanvas->setCursor(66, 121);
  gCardCanvas->print(dblText);

  gGfx->draw16bitRGBBitmap(CARD_X, yPos, gCardCanvas->getFramebuffer(), CARD_W, CARD_H);
  if (buttonId == 1) gDirtyCard1 = false;
  if (buttonId == 2) gDirtyCard2 = false;
}

static void drawFooter() {
  if (!gGfx || !gBarCanvas) return;
  gBarCanvas->fillScreen(C_BG);
  gBarCanvas->drawFastHLine(20, 4, LCD_WIDTH - 40, C_BORDER);

  bool activeFlash = (gUi.flashBtn != 0) && (millis() < gUi.flashUntilMs);
  uint16_t dot = C_DIM;
  if (activeFlash) {
    dot = (gUi.flashTone == 1) ? C_GREEN : (gUi.flashTone == 2 ? C_AMBER : C_BLUE);
  } else if (gBleConnected) {
    dot = C_GREEN;
  }
  gBarCanvas->fillCircle(28, 28, 5, dot);

  gBarCanvas->setTextSize(2);
  gBarCanvas->setTextColor(activeFlash ? C_WHITE : C_SILVER);
  gBarCanvas->setCursor(44, 21);
  gBarCanvas->print(gUi.lastEvent);

  gGfx->draw16bitRGBBitmap(0, LCD_HEIGHT - 56, gBarCanvas->getFramebuffer(), LCD_WIDTH, 56);
  gDirtyFooter = false;
}

static void renderIfDirty() {
  if (gUi.flashBtn != 0 && millis() >= gUi.flashUntilMs) {
    int prev = gUi.flashBtn;
    gUi.flashBtn = 0;
    if (prev == 1) gDirtyCard1 = true;
    if (prev == 2) gDirtyCard2 = true;
    gDirtyFooter = true;
  }
  if (gDirtyHeader) drawHeader();
  if (gDirtyCard1) drawButtonCard(1, CARD1_Y, "BOOT", gUi.b1Tap, gUi.b1Double);
  if (gDirtyCard2) drawButtonCard(2, CARD2_Y, "PWR",  gUi.b2Tap, gUi.b2Double);
  if (gDirtyFooter) drawFooter();
}

// ============================================================================
// BLE Callbacks & Protocol Handling
// ============================================================================
class WatchServerCallbacks : public NimBLEServerCallbacks {
  void onConnect(NimBLEServer * /*server*/, NimBLEConnInfo & /*connInfo*/) override {
    gBleConnected = true;
    Serial.println("[BLE] Connected");
  }

  void onDisconnect(NimBLEServer * /*server*/, NimBLEConnInfo & /*connInfo*/, int reason) override {
    gBleConnected = false;
    gBleNotifyReady = false;
    Serial.printf("[BLE] Disconnected (reason=%d), restarting advertising\n", reason);
    NimBLEDevice::startAdvertising();
  }
};

class WatchWriteCallbacks : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic *chr, NimBLEConnInfo & /*connInfo*/) override {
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

  NimBLEServer *server = NimBLEDevice::createServer();
  server->setCallbacks(&gServerCallbacks);

  NimBLEService *svc = server->createService(SVC_UUID);

  gNotifyChar = svc->createCharacteristic(
      NOTIFY_UUID, NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::NOTIFY);
  gNotifyChar->setValue("READY");

  NimBLECharacteristic *writeChar = svc->createCharacteristic(
      WRITE_UUID, NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_NR);
  writeChar->setCallbacks(&gWriteCallbacks);

  svc->start();

  NimBLEAdvertising *adv = NimBLEDevice::getAdvertising();
  adv->addServiceUUID(SVC_UUID);
  adv->setName(DEVICE_NAME);
  adv->enableScanResponse(true);
  adv->start();

  Serial.println("[BLE] Advertising as 'Vibe Watch'");
}

static void emitGestureEvent(uint8_t buttonId, bool isDouble) {
  char payload[12];
  snprintf(payload, sizeof(payload), "B%u:%u", buttonId, isDouble ? 2 : 1);

  if (buttonId == 1) {
    snprintf(gUi.lastEvent, sizeof(gUi.lastEvent), "BTN1%s -> %s",
             isDouble ? " x2" : "", isDouble ? gUi.b1Double : gUi.b1Tap);
  } else {
    snprintf(gUi.lastEvent, sizeof(gUi.lastEvent), "BTN2%s -> %s",
             isDouble ? " x2" : "", isDouble ? gUi.b2Double : gUi.b2Tap);
  }
  triggerFlash(buttonId, isDouble, 0);

  if (gBleConnected && gNotifyChar) {
    gNotifyChar->setValue(reinterpret_cast<const uint8_t *>(payload), strlen(payload));
    gNotifyChar->notify();
    Serial.printf("[BLE TX] %s\n", payload);
  } else {
    Serial.printf("[LOCAL] %s (not connected)\n", payload);
  }
}

static void applyWriteLine(const char *line) {
  if (!line || line[0] == '\0') return;

  if (strncmp(line, "B1T=", 4) == 0) {
    copyTrimmed(gUi.b1Tap, sizeof(gUi.b1Tap), line + 4);
    gDirtyCard1 = true;
  } else if (strncmp(line, "B1D=", 4) == 0) {
    copyTrimmed(gUi.b1Double, sizeof(gUi.b1Double), line + 4);
    gDirtyCard1 = true;
  } else if (strncmp(line, "B2T=", 4) == 0) {
    copyTrimmed(gUi.b2Tap, sizeof(gUi.b2Tap), line + 4);
    gDirtyCard2 = true;
  } else if (strncmp(line, "B2D=", 4) == 0) {
    copyTrimmed(gUi.b2Double, sizeof(gUi.b2Double), line + 4);
    gDirtyCard2 = true;
  } else if (strncmp(line, "ST=", 3) == 0) {
    copyTrimmed(gUi.status, sizeof(gUi.status), line + 3);
    gDirtyHeader = true;
  } else if (strncmp(line, "FL=", 3) == 0) {
    // Format: FL=B1:1:ok  or  FL=B2:2:skip
    const char *p = line + 3;
    int btn = (strncmp(p, "B1", 2) == 0) ? 1 : (strncmp(p, "B2", 2) == 0 ? 2 : 0);
    bool isDouble = (strlen(p) >= 4 && p[3] == '2');
    bool isOk = (strstr(p, ":ok") != nullptr);
    if (btn != 0) {
      snprintf(gUi.lastEvent, sizeof(gUi.lastEvent), "%s BTN%d%s",
               isOk ? "Sent" : "Skip", btn, isDouble ? " x2" : "");
      triggerFlash(btn, isDouble, isOk ? 1 : 2);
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
    // Strip trailing CR if present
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
// Physical & Touch Input Polling
// ============================================================================
static void pollBootButton(uint32_t now) {
  static bool lastRaw = false;
  static bool stablePressed = false;
  static uint32_t lastBounceMs = 0;
  static uint32_t pressedAtMs = 0;

  bool raw = (digitalRead(BTN_BOOT_PIN) == LOW);
  if (raw != lastRaw) {
    lastRaw = raw;
    lastBounceMs = now;
  }
  if (now - lastBounceMs >= DEBOUNCE_MS) {
    if (raw && !stablePressed) {
      stablePressed = true;
      pressedAtMs = now;
    } else if (!raw && stablePressed) {
      stablePressed = false;
      if (now - pressedAtMs < MAX_TAP_HOLD_MS) {
        uint8_t ev = gBtn1Tap.feedTap(now);
        if (ev == 2) emitGestureEvent(1, true);
      }
    }
  }
}

static void pollTouchButtons(uint32_t now) {
  static bool touchDown = false;
  static uint32_t lastTouchEmitMs = 0;
  int16_t tx = 0, ty = 0;

  bool pressed = readTouchPoint(tx, ty);
  if (pressed && !touchDown && (now - lastTouchEmitMs >= TOUCH_COOLDOWN_MS)) {
    touchDown = true;
    lastTouchEmitMs = now;
    if (ty >= CARD1_Y && ty <= CARD1_Y + CARD_H) {
      uint8_t ev = gBtn1Tap.feedTap(now);
      if (ev == 2) emitGestureEvent(1, true);
    } else if (ty >= CARD2_Y && ty <= CARD2_Y + CARD_H) {
      uint8_t ev = gBtn2Tap.feedTap(now);
      if (ev == 2) emitGestureEvent(2, true);
    }
  } else if (!pressed) {
    touchDown = false;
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
  Serial.println("=== Vibe Watch v0.0.1 (ESP32-C6 BLE Shortcut Remote) ===");

  pinMode(BTN_BOOT_PIN, INPUT_PULLUP);
  Wire.begin(IIC_SDA, IIC_SCL);
  Wire.setClock(100000);

  initExpanderAndResetPanel();
  initPmu();
  initDisplayAndTouch();
  renderIfDirty();
  initBle();

  Serial.printf("[BOOT] Ready (freeHeap=%u B)\n", static_cast<unsigned>(ESP.getFreeHeap()));
}

void loop() {
  static uint32_t lastPmuPollMs = 0;
  static uint32_t lastBattPollMs = 0;
  uint32_t now = millis();

  if (gBleConnected != gLastBleConnected) {
    gLastBleConnected = gBleConnected;
    copyTrimmed(gUi.status, sizeof(gUi.status), gBleConnected ? "LINK" : "SCAN");
    copyTrimmed(gUi.lastEvent, sizeof(gUi.lastEvent), gBleConnected ? "Connected" : "Advertising...");
    gDirtyHeader = true;
    gDirtyFooter = true;
  }

  processRxQueue();
  pollBootButton(now);
  pollTouchButtons(now);

  if (now - lastPmuPollMs >= PMU_POLL_MS) {
    lastPmuPollMs = now;
    if (pollPwrShortPress()) {
      uint8_t ev = gBtn2Tap.feedTap(now);
      if (ev == 2) emitGestureEvent(2, true);
    }
  }

  if (gBtn1Tap.tick(now) == 1) emitGestureEvent(1, false);
  if (gBtn2Tap.tick(now) == 1) emitGestureEvent(2, false);

  if (now - lastBattPollMs >= BATT_POLL_MS) {
    lastBattPollMs = now;
    refreshBattery(true);
  }

  renderIfDirty();
  delay(8);
}
