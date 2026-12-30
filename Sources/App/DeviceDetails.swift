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
                line(
                    lang.text("版本", "Version", ja: "バージョン"),
                    "\(AppModel.appVersion) (build \(AppModel.appBuild))"
                )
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
                permission(
                    lang.text("按键发送 (PostEvent)", "Key sending (PostEvent)", ja: "キー送信権限 (PostEvent)"),
                    granted: model.postEventAllowed
                )
                if !model.preview && !model.permitted {
                    Button(lang.text("请求权限…", "Allow access…", ja: "権限を許可…")) {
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
                        "升级或覆盖 ad-hoc 签名版本后，若按键未触发快捷键，请在「系统设置 → 隐私与安全性 → 辅助功能」（以及如有显示的「输入监控」）中先用（-）删除 Vibe Watch，再用（+）重新添加。仅物理按键（BOOT / PWR）触发操作。",
                        "After updating an ad-hoc signed build, if shortcuts stop firing, open System Settings → Privacy & Security → Accessibility (and Input Monitoring if listed), remove Vibe Watch with (-), then re-add it with (+). Physical buttons only (BOOT / PWR).",
                        ja: "アドホック署名版を更新したあとにキーが入力されない場合は、「システム設定 → プライバシーとセキュリティ → アクセシビリティ」（および表示があれば「入力監視」）で Vibe Watch を（-）で削除し、（+）で追加し直してください。反応するのは物理ボタン（BOOT / PWR）のみです。"
                    )
                )
                Text(
                    lang.text(
                        "v0.2.3 说明：已修复按下按键后因 millis 无符号下溢导致屏幕立即熄灭的缺陷，并将 CO5300 局部高亮改为偶数对齐矩形及正确 SLPOUT→DISPON 唤醒顺序。",
                        "v0.2.3 status: Fixed instant LCD off bug from millis() unsigned underflow; CO5300 partial indicator uses even-aligned fillRect and SLPOUT→DISPON wake order.",
                        ja: "v0.2.3 状況：ボタン押下直後に millis() のアンダーフローで画面が即消灯する不具合を修正。CO5300 局所バーの偶数 fillRect 化と SLPOUT→DISPON 復帰順に対応しました。"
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
