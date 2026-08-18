import Foundation

extension VoiceDetailView {
    @MainActor
    func generateCommentTextWithAI() async {
        guard !isGeneratingAIText else { return }

        let originalText = commentDraft
        let nsText = originalText as NSString
        let selection = normalizedCommentSelectionRange(in: nsText)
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
                commentDraft = nsText.replacingCharacters(in: selection, with: generatedText)
                commentSelectedRange = NSRange(location: selection.location, length: (generatedText as NSString).length)
            } else {
                commentDraft = generatedText
                commentSelectedRange = NSRange(location: 0, length: (generatedText as NSString).length)
            }
        } catch {
            aiGenerationError = error.localizedDescription
        }
    }
}
