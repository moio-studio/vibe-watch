import Foundation
import WatchCore

extension MenuApp {
    static func checkLanguage() {
        precondition(AppLanguage.preferred(["ja-JP"]) == .japanese)
        precondition(AppLanguage.preferred(["zh-Hans-CN"]) == .chinese)
        precondition(AppLanguage.preferred(["en-US"]) == .english)
        precondition(AppLanguage.preferred(["fr-FR"]) == .english)
        for state in WatchStatus.allCases {
            for lang in AppLanguage.allCases {
                precondition(!state.text(in: lang).isEmpty)
            }
        }
        for action in TapAction.allCases {
            let en = action.title(.english)
            let ja = action.title(.japanese)
            let zh = action.title(.chinese)
            precondition(!en.isEmpty && !ja.isEmpty && !zh.isEmpty)
            precondition(en != ja && en != zh)
        }
        for category in ActionCategory.allCases {
            for lang in AppLanguage.allCases {
                precondition(!category.title(in: lang).isEmpty)
            }
        }
        for purpose in ActionPurpose.allCases {
            for lang in AppLanguage.allCases {
                precondition(!purpose.title(in: lang).isEmpty)
                precondition(!purpose.hint(in: lang).isEmpty)
            }
        }
        for preset in ActionPreset.allCases {
            let en = preset.title(in: .english)
            let ja = preset.title(in: .japanese)
            let zh = preset.title(in: .chinese)
            precondition(!en.isEmpty && !ja.isEmpty && !zh.isEmpty)
            precondition(en != ja && en != zh)
        }
        print("PASS language detection and all 3-language status/action/purpose/preset strings")
    }
}
