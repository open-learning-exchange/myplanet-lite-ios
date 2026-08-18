import Foundation

extension AddVoiceView {
    @MainActor
    func generateVoiceTextWithAI() async {
        guard !isGeneratingAIText else { return }

        let originalText = messageText
        let nsText = originalText as NSString
        let selection = normalizedSelectionRange(in: nsText)
        let hasSelection = selection.length > 0
        let instruction = hasSelection ? nsText.substring(with: selection) : originalText
        guard !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        isGeneratingAIText = true
        defer { isGeneratingAIText = false }

        do {
            let generatedText = try await VoiceAITextGenerator.generate(
                instruction: instruction,
                language: appLanguage,
                keysJSON: planetKeysData,
                modelsJSON: planetAIModelsData
            )
            if hasSelection {
                messageText = nsText.replacingCharacters(in: selection, with: generatedText)
                selectedRange = NSRange(location: selection.location, length: (generatedText as NSString).length)
            } else {
                messageText = generatedText
                selectedRange = NSRange(location: 0, length: (generatedText as NSString).length)
            }
        } catch {
            publishErrorMessage = error.localizedDescription
        }
    }
}
