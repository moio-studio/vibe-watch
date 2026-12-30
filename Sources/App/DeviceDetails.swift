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
                if let pinned = model.pinnedWatchID {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(lang.text("已绑定设备", "Paired watch", ja: "接続先 ID"))
                            .frame(width: 100, alignment: .leading)
                        Text(String(pinned.prefix(8)) + "…")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        Button(lang.text("解除绑定", "Forget", ja: "記憶を解除")) {
                            model.forgetWatch()
                        }
                        .controlSize(.mini)
                    }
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
                if !model.preview {
                    Toggle(
                        lang.text("登录时自动打开", "Open at login", ja: "ログイン時に開く"),
                        isOn: Binding(
                            get: { model.launchAtLogin },
                            set: { model.setLaunchAtLogin($0) }
                        )
                    )
                    .toggleStyle(.checkbox)
                    .font(.callout)
                    if let err = model.launchAtLoginError {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(Studio.amber)
                    }
                }
            }

            Divider()

            Text(
                lang.text(
                    "无需在 Mac 的「蓝牙」设置中配对；只需在本应用点击「开始」。若未连接，同时按住手表两个按键 3 秒可重新广播。",
                    "No pairing in macOS Bluetooth Settings is required — press Start in this app. If stuck, hold both watch buttons for 3 seconds to restart advertising.",
                    ja: "Mac の Bluetooth 設定での操作は不要です。このアプリで「開始」を押してください。つながらない場合は時計の両ボタンを 3 秒長押しすると発信をやり直します。"
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)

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
                        "v0.2.0 说明：macOS 应用构建、测试与固件编译已通过；V2 实机已确认写入与广播启动，连接、按键与画面观感待验证。",
                        "v0.2.0 status: macOS app and firmware compile cleanly; V2 flash/boot/advertising confirmed, while connection, key sending, and visuals remain unverified.",
                        ja: "v0.2.0 状況：アプリとファームのビルド確認済み。V2 実機は書き込み・発信開始まで確認済みで、接続・キー送信・画面とタッチは未確認です。"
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
