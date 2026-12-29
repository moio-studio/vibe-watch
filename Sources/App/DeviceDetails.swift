import SwiftUI
import WatchCore

struct DeviceDetails: View {
    @ObservedObject var model: AppModel
    private var lang: AppLanguage { model.language }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(lang.text("设备与权限", "Device and access", ja: "デバイスと権限"))
                .font(.headline)

            VStack(alignment: .leading, spacing: 7) {
                line(lang.text("BLE 状态", "BLE status", ja: "BLE 状態"), model.watchStatusText)
                line(
                    lang.text("目标设备", "Target device", ja: "対象デバイス"),
                    "Waveshare ESP32-C6-Touch-AMOLED-1.8"
                )
                line(
                    lang.text("广播名称", "Device name", ja: "アドバタイズ名"),
                    WatchProtocol.advertisedName
                )
                line(
                    lang.text("按键引脚", "Button mapping", ja: "ボタン構成"),
                    "BTN1: BOOT (GPIO 9) · BTN2: PWR (AXP2101)"
                )
                if let battery = model.batteryPercent {
                    line(lang.text("电量", "Battery", ja: "バッテリー"), "\(battery)%")
                }
            }
            .font(.callout)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                permission(
                    lang.text("辅助功能", "Accessibility", ja: "アクセシビリティ"),
                    granted: model.trusted
                )
                if !model.preview && !model.trusted {
                    Button(lang.text("请求辅助功能权限…", "Allow Accessibility…", ja: "アクセシビリティを許可…")) {
                        model.requestAccess()
                    }
                    .controlSize(.small)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text(
                    lang.text(
                        "升级或覆盖 ad-hoc 签名版本后，若快捷键失效，请在「系统设置 → 隐私与安全性 → 辅助功能」中先用（-）删除 Vibe Watch，再用（+）重新添加。",
                        "After updating an ad-hoc signed build, if shortcuts stop working, open System Settings → Privacy & Security → Accessibility, remove Vibe Watch with (-), then re-add it with (+).",
                        ja: "アドホック署名版を更新したあとに動作しない場合は、「システム設定 → プライバシーとセキュリティ → アクセシビリティ」で Vibe Watch を（-）で削除し、（+）で追加し直してください。"
                    )
                )
                Text(
                    lang.text(
                        "v0.0.1 说明：macOS 应用与固件编译已通过验证；ESP32-C6 实机硬件测试待进行。",
                        "v0.0.1 status: macOS app and firmware compile cleanly; physical ESP32-C6 hardware testing is pending.",
                        ja: "v0.0.1 状況：macOS アプリとファームウェアのビルド確認済み。ESP32-C6 実機検証は未実施です。"
                    )
                )
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(width: 380)
        .environment(\.colorScheme, .dark)
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).frame(width: 100, alignment: .leading)
            Text(value).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func permission(_ title: String, granted: Bool) -> some View {
        HStack {
            Text(title)
            Spacer()
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle")
                .foregroundStyle(granted ? Studio.green : Studio.amber)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(
            granted
                ? lang.text("已允许", "Allowed", ja: "許可済み")
                : lang.text("未允许", "Not allowed", ja: "未許可")
        )
    }
}
