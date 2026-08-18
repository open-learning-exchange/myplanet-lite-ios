import Foundation

enum VoiceAITextGenerator {
    enum GenerationError: LocalizedError {
        case missingAPIKey
        case invalidRequest
        case serverRejectedRequest(Int)
        case emptyResponse

        var errorDescription: String? {
            switch self {
            case .missingAPIKey:
                return "No hay una clave de OpenAI configurada."
            case .invalidRequest:
                return "No se pudo crear la solicitud para OpenAI."
            case .serverRejectedRequest(let statusCode):
                return "OpenAI rechazó la solicitud (código \(statusCode))."
            case .emptyResponse:
                return "OpenAI devolvió una respuesta vacía."
            }
        }
    }

    static func generate(
        instruction: String,
        language: String,
        keysJSON: String,
        modelsJSON: String
    ) async throws -> String {
        let trimmedInstruction = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedInstruction.isEmpty else { throw GenerationError.emptyResponse }
        guard let apiKey = openAIKey(from: keysJSON), !apiKey.isEmpty else {
            throw GenerationError.missingAPIKey
        }
        guard let url = URL(string: "https://api.openai.com/v1/chat/completions") else {
            throw GenerationError.invalidRequest
        }

        let systemPrompt = """
        You are a writing assistant for a social post editor.
        Follow the user's instruction and return only the final text, without a preamble or explanation.
        Write entirely in the language identified by this app language code: \(language).
        Return valid Markdown. Use formatting only when it improves the response. You may use headings, numbered lists, bullet lists, block quotes, links, bold text, and italic text.
        Every Markdown link must contain a complete absolute URL beginning with https:// or http://.
        Never use placeholders or relative destinations such as link, url, source, example.com, or /path.
        Never invent a source URL. If you do not know the exact URL, write the source name as plain text without a link.
        Do not imply that you have live or real-time information when it was not supplied by the user.
        Do not wrap the response in a Markdown code fence.
        """
        let payload = OpenAIChatCompletionRequest(
            model: openAIModel(from: modelsJSON),
            messages: [
                .init(role: "system", content: systemPrompt),
                .init(role: "user", content: trimmedInstruction)
            ],
            temperature: 0.7
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw GenerationError.invalidRequest
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            throw GenerationError.serverRejectedRequest(httpResponse.statusCode)
        }
        guard let content = try JSONDecoder()
            .decode(OpenAIChatCompletionResponse.self, from: data)
            .choices.first?.message.content
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !content.isEmpty else {
            throw GenerationError.emptyResponse
        }
        return sanitizeMarkdownLinks(in: content)
    }

    private static func openAIKey(from json: String) -> String? {
        guard let data = json.data(using: .utf8),
              let keys = try? JSONDecoder().decode(StoredPlanetKeys.self, from: data) else {
            return nil
        }
        return keys.openai?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func openAIModel(from json: String) -> String {
        guard let data = json.data(using: .utf8),
              let models = try? JSONDecoder().decode(StoredPlanetAIModels.self, from: data),
              let model = models.openai?.trimmingCharacters(in: .whitespacesAndNewlines),
              !model.isEmpty else {
            return "gpt-3.5-turbo"
        }
        return model
    }

    static func sanitizeMarkdownLinks(in markdown: String) -> String {
        let pattern = #"\[([^\]]+)\]\(([^\)]+)\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return markdown }
        let original = markdown as NSString
        var result = markdown
        let matches = regex.matches(in: markdown, range: NSRange(location: 0, length: original.length))

        for match in matches.reversed() {
            let fullRange = match.range(at: 0)
            if fullRange.location > 0,
               original.substring(with: NSRange(location: fullRange.location - 1, length: 1)) == "!" {
                continue
            }
            guard let labelRange = Range(match.range(at: 1), in: markdown),
                  let destinationRange = Range(match.range(at: 2), in: markdown) else { continue }
            let label = String(markdown[labelRange])
            var destination = String(markdown[destinationRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            if destination.lowercased().hasPrefix("www.") {
                destination = "https://\(destination)"
            }
            let components = URLComponents(string: destination)
            let scheme = components?.scheme?.lowercased()
            let isAbsoluteWebURL = (scheme == "https" || scheme == "http") && components?.host?.isEmpty == false
            let replacement = isAbsoluteWebURL ? "[\(label)](\(destination))" : label
            if let swiftRange = Range(fullRange, in: result) {
                result.replaceSubrange(swiftRange, with: replacement)
            }
        }
        return result
    }
}
