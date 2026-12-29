#pragma once

// Waveshare ESP32-C6-Touch-AMOLED-1.8 Official Pinout
// Reference: https://github.com/waveshareteam/ESP32-C6-Touch-AMOLED-1.8
//
// Display variants (auto-detected via touch controller I2C address at boot):
//   V1: SH8601 QSPI AMOLED (368 x 448) + FT3168 touch @ 0x38
//   V2: CO5300 QSPI AMOLED (368 x 448) + CST820 touch @ 0x15

// QSPI AMOLED Display
#define LCD_SCLK   0
#define LCD_SDIO0  1
#define LCD_SDIO1  2
#define LCD_SDIO2  3
#define LCD_SDIO3  4
#define LCD_CS     5
#define LCD_WIDTH  368
#define LCD_HEIGHT 448

// Shared I2C Bus
#define IIC_SDA    8
#define IIC_SCL    7

// Capacitive Touch Interrupt
#define TP_INT     15

// Physical Buttons
// Button 1: BOOT button directly wired to GPIO 9 (Active LOW, internal pull-up)
// Button 2: PWR button wired to AXP2101 PMU PWRON (short-press IRQ via I2C 0x34, INTSTS2 bit 3)
#define BTN_BOOT_PIN 9

// I2C 7-bit Addresses
#define I2C_ADDR_TCA9554  0x20  // IO Expander (P4: LCD_RST, P5: TOUCH_RST, P7: AUDIO_PA)
#define I2C_ADDR_AXP2101  0x34  // PMU (battery gauge + PWR button IRQ)
#define I2C_ADDR_FT3168   0x38  // V1 Touch Controller
#define I2C_ADDR_CST820   0x15  // V2 Touch Controller

// TCA9554 Expander Bits
#define EXIO_LCD_RST_BIT   4
#define EXIO_TOUCH_RST_BIT 5
#define EXIO_AUDIO_PA_BIT  7
#define EXIO_RESET_MASK    ((1 << EXIO_LCD_RST_BIT) | (1 << EXIO_TOUCH_RST_BIT))
