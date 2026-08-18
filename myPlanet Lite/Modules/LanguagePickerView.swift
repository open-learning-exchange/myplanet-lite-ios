import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct LanguagePickerView: View {
    @Binding var selectedLanguage: String
    @Environment(\.dismiss) private var dismiss

    private let languages: [LanguageOption] = [
        LanguageOption(code: "en", displayName: "English"),
        LanguageOption(code: "es", displayName: "Español"),
        LanguageOption(code: "fr", displayName: "Français"),
        LanguageOption(code: "pt", displayName: "Português"),
        LanguageOption(code: "ne", displayName: "नेपाली"),
        LanguageOption(code: "ar", displayName: "العربية"),
        LanguageOption(code: "so", displayName: "Soomaali"),
        LanguageOption(code: "hi", displayName: "हिन्दी")
    ]

    var body: some View {
        NavigationStack {
            List(languages) { language in
                Button {
                    selectedLanguage = language.code
                    UserDefaults.standard.set([language.code], forKey: "AppleLanguages")
                    dismiss()
                } label: {
                    HStack {
                        Text(language.displayName)
                            .foregroundColor(.primary)

                        Spacer()

                        if language.code == selectedLanguage {
                            Image(systemName: "checkmark")
                                .foregroundColor(.green)
                        }
                    }
                }
            }
            .navigationTitle("language_label")
        }
    }
}
