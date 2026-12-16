import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension AddVoiceView {
    func formatButton(icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(icon)
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .frame(width: 24, height: 24)
                .foregroundColor(.black)
        }
    }
    var isCommunitySource: Bool {
        voicesSourceRawValue == VoicesSource.community.rawValue
    }
    var canPublishVoice: Bool {
        let hasText = !messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasImages = !selectedPostImages.isEmpty
        return !isPublishing && (hasText || hasImages)
    }
    func applyFormatting(prefix: String, suffix: String) {
        let nsText = messageText as NSString
        let safeLocation = min(max(selectedRange.location, 0), nsText.length)
        let safeLength = min(max(selectedRange.length, 0), nsText.length - safeLocation)
        let safeRange = NSRange(location: safeLocation, length: safeLength)

        if safeRange.length > 0 {
            let selectedText = nsText.substring(with: safeRange)
            let replacement = "\(prefix)\(selectedText)\(suffix)"
            messageText = nsText.replacingCharacters(in: safeRange, with: replacement)
            selectedRange = NSRange(location: safeRange.location + replacement.count, length: 0)
        } else {
            let replacement = "\(prefix)\(suffix)"
            messageText = nsText.replacingCharacters(in: safeRange, with: replacement)

            let cursorOffset = suffix.isEmpty ? replacement.count : prefix.count
            selectedRange = NSRange(location: safeRange.location + cursorOffset, length: 0)
        }
    }
    func presentLinkSheet() {
        let nsText = messageText as NSString
        let safeRange = normalizedSelectionRange(in: nsText)

        if safeRange.length > 0 {
            linkTitleInput = nsText.substring(with: safeRange)
        } else {
            linkTitleInput = ""
        }
        linkURLInput = ""
        isShowingLinkSheet = true
    }
    func applyLinkFromSheet() {
        let trimmedURL = linkURLInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedURL.isEmpty else { return }

        let nsText = messageText as NSString
        let safeRange = normalizedSelectionRange(in: nsText)
        let selectedText = safeRange.length > 0 ? nsText.substring(with: safeRange) : ""

        let trimmedTitle = linkTitleInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let linkTitle = trimmedTitle.isEmpty ? (selectedText.isEmpty ? trimmedURL : selectedText) : trimmedTitle
        let replacement = "[\(linkTitle)](\(trimmedURL))"

        messageText = nsText.replacingCharacters(in: safeRange, with: replacement)
        selectedRange = NSRange(location: safeRange.location + replacement.count, length: 0)

        isShowingLinkSheet = false
        linkTitleInput = ""
        linkURLInput = ""
    }
    func loadSelectedPhotos(from items: [PhotosPickerItem]) async {
        var images: [SelectedPostImage] = []

        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self),
               let uiImage = UIImage(data: data) {
                images.append(SelectedPostImage(image: uiImage))
            }
        }

        await MainActor.run {
            selectedPostImages = images
        }
    }
    func removeSelectedPhoto(id: UUID) {
        guard let imageIndex = selectedPostImages.firstIndex(where: { $0.id == id }) else {
            return
        }

        selectedPostImages.remove(at: imageIndex)
        if selectedPhotoItems.indices.contains(imageIndex) {
            selectedPhotoItems.remove(at: imageIndex)
        }
    }
    func buildBaseHost() -> String {
        let dashboardHost = activeServerHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let storedHost = selectedServerHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let host = dashboardHost.isEmpty ? storedHost : dashboardHost
        return host.hasSuffix("/") ? host : "\(host)/"
    }
    func validatedBaseHost() throws -> String {
        let host = buildBaseHost()
        guard let components = URLComponents(string: host),
              ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
              components.host != nil else {
            throw NSError(
                domain: "AddVoice",
                code: NSURLErrorUnsupportedURL,
                userInfo: [NSLocalizedDescriptionKey: "No hay un servidor válido seleccionado para publicar la Voz."]
            )
        }
        return host
    }
    func timestampFileName(index: Int) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMddHHmmssSSS"
        let base = formatter.string(from: Date())
        return "post\(base)\(index).jpg"
    }
    func authorizedRequest(url: URL, method: String, contentType: String? = nil) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        if let contentType {
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        if !authSessionCookie.isEmpty {
            request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
        }
        return request
    }
    func fetchUserDocument(username: String) async throws -> [String: Any] {
        let baseHost = try validatedBaseHost()
        let userId = "org.couchdb.user:\(username)"
        let encodedUserId = userId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? userId

        guard let userURL = URL(string: "\(baseHost)db/_users/\(encodedUserId)") else {
            throw NSError(domain: "AddVoice", code: 8, userInfo: [NSLocalizedDescriptionKey: "URL de usuario inválida"])
        }

        let request = authorizedRequest(url: userURL, method: "GET")
        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw NSError(domain: "AddVoice", code: 9, userInfo: [NSLocalizedDescriptionKey: "No se pudo obtener el usuario para crear voz"])
        }

        guard let userJSON = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "AddVoice", code: 10, userInfo: [NSLocalizedDescriptionKey: "Respuesta inválida de usuario"])
        }

        return userJSON
    }
    func ensureValidPublishInput() -> Bool {
        let hasText = !messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasImages = !selectedPostImages.isEmpty
        if hasText || hasImages {
            return true
        }
        publishErrorMessage = "Debes agregar al menos texto o una imagen para publicar."
        return false
    }
    func prepareImagesForPosting() async throws -> [UploadedImageInfo] {
        let baseHost = try validatedBaseHost()
        guard let resourcesURL = URL(string: "\(baseHost)db/resources") else {
            throw NSError(domain: "AddVoice", code: 1, userInfo: [NSLocalizedDescriptionKey: "URL de recursos inválida"])
        }

        var uploaded: [UploadedImageInfo] = []

        for (index, selectedImage) in selectedPostImages.enumerated() {
            guard let imageData = selectedImage.image.jpegData(compressionQuality: 0.85) else { continue }

            let fileName = timestampFileName(index: index)
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let addedBy = profileUsername.isEmpty ? "unknown" : profileUsername

            let metadata: [String: Any] = [
                "title": fileName,
                "createdDate": nowMs,
                "filename": fileName,
                "private": false,
                "addedBy": addedBy,
                "resideOn": planetParentCode,
                "sourcePlanet": planetCode,
                "androidId": UIDevice.current.identifierForVendor?.uuidString ?? "",
                "deviceName": UIDevice.current.model,
                "customDeviceName": UIDevice.current.name,
                "mediaType": "image",
                "privateFor": "community"
            ]

            var metadataRequest = authorizedRequest(url: resourcesURL, method: "POST", contentType: "application/json")
            metadataRequest.httpBody = try JSONSerialization.data(withJSONObject: metadata)

            let (metadataData, metadataResponse) = try await URLSession.shared.data(for: metadataRequest)
            guard let metadataHTTP = metadataResponse as? HTTPURLResponse, (200...299).contains(metadataHTTP.statusCode) else {
                throw NSError(domain: "AddVoice", code: 2, userInfo: [NSLocalizedDescriptionKey: "No se pudo crear metadata de imagen"])
            }

            guard let metadataJSON = try JSONSerialization.jsonObject(with: metadataData) as? [String: Any] else {
                throw NSError(domain: "AddVoice", code: 3, userInfo: [NSLocalizedDescriptionKey: "Respuesta inválida al crear recurso"])
            }

            let resourceId = (metadataJSON["id"] as? String) ?? (metadataJSON["_id"] as? String)
            let revision = (metadataJSON["rev"] as? String) ?? (metadataJSON["_rev"] as? String)

            guard let resourceId, let revision else {
                throw NSError(domain: "AddVoice", code: 3, userInfo: [NSLocalizedDescriptionKey: "Respuesta inválida al crear recurso"])
            }

            guard let uploadURL = URL(string: "\(baseHost)db/resources/\(resourceId)/\(fileName)") else {
                throw NSError(domain: "AddVoice", code: 4, userInfo: [NSLocalizedDescriptionKey: "URL de subida inválida"])
            }

            var uploadRequest = authorizedRequest(url: uploadURL, method: "PUT", contentType: "application/octet-stream")
            uploadRequest.setValue(revision, forHTTPHeaderField: "If-Match")
            uploadRequest.httpBody = imageData

            let (uploadData, uploadResponse) = try await URLSession.shared.data(for: uploadRequest)
            guard let uploadHTTP = uploadResponse as? HTTPURLResponse, (200...299).contains(uploadHTTP.statusCode) else {
                throw NSError(domain: "AddVoice", code: 5, userInfo: [NSLocalizedDescriptionKey: "No se pudo subir imagen"])
            }

            var finalFilename = fileName
            if let uploadJSON = try? JSONSerialization.jsonObject(with: uploadData) as? [String: Any] {
                if let value = uploadJSON["filename"] as? String, !value.isEmpty {
                    finalFilename = value
                } else if let value = uploadJSON["fileName"] as? String, !value.isEmpty {
                    finalFilename = value
                } else if let value = uploadJSON["name"] as? String, !value.isEmpty {
                    finalFilename = value
                }
            }

            let markdown = "![](resources/\(resourceId)/\(finalFilename))"
            uploaded.append(UploadedImageInfo(resourceId: resourceId, filename: finalFilename, markdown: markdown))
        }

        return uploaded
    }
    func createVoice(message: String, uploadedImages: [UploadedImageInfo]) async throws {
        let baseHost = try validatedBaseHost()
        guard let newsURL = URL(string: "\(baseHost)db/news") else {
            throw NSError(domain: "AddVoice", code: 6, userInfo: [NSLocalizedDescriptionKey: "URL de creación de voz inválida"])
        }

        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let username = profileUsername.isEmpty ? "unknown" : profileUsername
        let userDocument = try await fetchUserDocument(username: username)

        let isEnterprise = voicesSourceRawValue == VoicesSource.enterprise.rawValue
        let viewIn: [[String: Any]]
        if isCommunitySource {
            viewIn = [["section": "community", "_id": "\(planetCode)@\(planetParentCode)"]]
        } else if isEnterprise {
            viewIn = [["section": "teams", "_id": selectedEnterpriseId, "public": false,
                       "name": selectedEnterpriseName, "mode": "enterprise"]]
        } else {
            var entry: [String: Any] = ["section": "teams", "mode": "team", "name": selectedTeamName]
            if !selectedTeamId.isEmpty {
                entry["_id"] = selectedTeamId
                entry["public"] = false
            }
            viewIn = [entry]
        }
        // Android posts enterprise voices with the enterprise's type and planet.
        let messageType = isEnterprise ? (selectedEnterpriseType.isEmpty ? "sync" : selectedEnterpriseType) : "sync"
        let messagePlanetCode = isEnterprise && !selectedEnterprisePlanetCode.isEmpty ? selectedEnterprisePlanetCode : planetCode

        let payload: [String: Any] = [
            "chat": false,
            "message": message,
            "time": nowMs,
            "updatedDate": nowMs,
            "createdOn": planetCode,
            "docType": "message",
            "viewIn": viewIn,
            "avatar": "",
            "messageType": messageType,
            "messagePlanetCode": messagePlanetCode,
            "replyTo": NSNull(),
            "parentCode": planetParentCode,
            "images": uploadedImages.map { ["resourceId": $0.resourceId, "filename": $0.filename, "markdown": $0.markdown] },
            "labels": [],
            "user": userDocument,
            "news": true,
            PlanetAppIdentity.fieldName: PlanetAppIdentity.appId
        ]

        var request = authorizedRequest(url: newsURL, method: "POST", contentType: "application/json")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw NSError(domain: "AddVoice", code: 7, userInfo: [NSLocalizedDescriptionKey: "No se pudo crear la voz"])
        }
    }
    @MainActor
    func handlePublishVoice() async {
        guard ensureValidPublishInput(), !isPublishing else { return }

        isPublishing = true
        defer { isPublishing = false }

        do {
            let uploadedImages = try await prepareImagesForPosting()
            let text = messageText.trimmingCharacters(in: .whitespacesAndNewlines)
            let imageMarkdown = uploadedImages.map(\.markdown).joined(separator: "\n")
            let finalMessage: String

            if text.isEmpty {
                finalMessage = imageMarkdown
            } else if imageMarkdown.isEmpty {
                finalMessage = text
            } else {
                finalMessage = "\(text)\n\n\(imageMarkdown)"
            }

            try await createVoice(message: finalMessage, uploadedImages: uploadedImages)
            onVoicePublished()
            dismiss()
        } catch {
            publishErrorMessage = error.localizedDescription
        }
    }
    func normalizedSelectionRange(in nsText: NSString) -> NSRange {
        let safeLocation = min(max(selectedRange.location, 0), nsText.length)
        let safeLength = min(max(selectedRange.length, 0), nsText.length - safeLocation)
        return NSRange(location: safeLocation, length: safeLength)
    }
    func selectedLinesRange(in nsText: NSString) -> NSRange {
        let safeRange = normalizedSelectionRange(in: nsText)
        let startLine = nsText.lineRange(for: NSRange(location: safeRange.location, length: 0))

        let endReference = safeRange.length > 0 ? max(safeRange.location, safeRange.location + safeRange.length - 1) : safeRange.location
        let endLine = nsText.lineRange(for: NSRange(location: min(endReference, nsText.length), length: 0))

        return NSRange(location: startLine.location, length: (endLine.location + endLine.length) - startLine.location)
    }
    func stripListPrefix(from line: String) -> String {
        let trimmed = line
        if trimmed.hasPrefix("- ") {
            return String(trimmed.dropFirst(2))
        }
        if trimmed.hasPrefix("* ") {
            return String(trimmed.dropFirst(2))
        }
        if let match = trimmed.range(of: #"^\d+\.\s"#, options: .regularExpression) {
            return String(trimmed[match.upperBound...])
        }
        return line
    }
    func stripQuotePrefix(from line: String) -> String {
        if line.hasPrefix("> ") {
            return String(line.dropFirst(2))
        }
        if line.hasPrefix(">") {
            return String(line.dropFirst())
        }
        return line
    }
    func applyBulletedListFormatting() {
        let nsText = messageText as NSString
        let linesRange = selectedLinesRange(in: nsText)
        let block = nsText.substring(with: linesRange)
        let hasTrailingNewline = block.hasSuffix("\n")

        var lines = block.components(separatedBy: "\n")
        if hasTrailingNewline, lines.last == "" {
            lines.removeLast()
        }

        let updatedLines = lines.map { "- " + stripListPrefix(from: $0) }
        var replacement = updatedLines.joined(separator: "\n")
        if hasTrailingNewline {
            replacement += "\n"
        }

        messageText = nsText.replacingCharacters(in: linesRange, with: replacement)

        let replacementWithoutTrailingNewline = replacement.hasSuffix("\n") ? String(replacement.dropLast()) : replacement
        selectedRange = NSRange(location: linesRange.location + replacementWithoutTrailingNewline.count, length: 0)
    }
    func applyNumberedListFormatting() {
        let nsText = messageText as NSString
        let linesRange = selectedLinesRange(in: nsText)
        let block = nsText.substring(with: linesRange)
        let hasTrailingNewline = block.hasSuffix("\n")

        var lines = block.components(separatedBy: "\n")
        if hasTrailingNewline, lines.last == "" {
            lines.removeLast()
        }

        var startNumber = 1
        if linesRange.location > 0 {
            let previousLineRange = nsText.lineRange(for: NSRange(location: max(0, linesRange.location - 1), length: 0))
            let previousLine = nsText.substring(with: previousLineRange).trimmingCharacters(in: .whitespacesAndNewlines)
            if let match = previousLine.range(of: #"^(\d+)\.\s"#, options: .regularExpression),
               let value = Int(previousLine[match].replacingOccurrences(of: ".", with: "").trimmingCharacters(in: .whitespaces)) {
                startNumber = value + 1
            }
        }

        let updatedLines = lines.enumerated().map { index, line in
            "\(startNumber + index). " + stripListPrefix(from: line)
        }

        var replacement = updatedLines.joined(separator: "\n")
        if hasTrailingNewline {
            replacement += "\n"
        }

        messageText = nsText.replacingCharacters(in: linesRange, with: replacement)

        let replacementWithoutTrailingNewline = replacement.hasSuffix("\n") ? String(replacement.dropLast()) : replacement
        selectedRange = NSRange(location: linesRange.location + replacementWithoutTrailingNewline.count, length: 0)
    }
    func applyQuoteFormatting() {
        let nsText = messageText as NSString
        let linesRange = selectedLinesRange(in: nsText)
        let block = nsText.substring(with: linesRange)
        let hasTrailingNewline = block.hasSuffix("\n")

        var lines = block.components(separatedBy: "\n")
        if hasTrailingNewline, lines.last == "" {
            lines.removeLast()
        }

        let updatedLines = lines.map { "> " + stripQuotePrefix(from: $0) }
        var replacement = updatedLines.joined(separator: "\n")
        if hasTrailingNewline {
            replacement += "\n"
        }

        messageText = nsText.replacingCharacters(in: linesRange, with: replacement)

        let replacementWithoutTrailingNewline = replacement.hasSuffix("\n") ? String(replacement.dropLast()) : replacement
        selectedRange = NSRange(location: linesRange.location + replacementWithoutTrailingNewline.count, length: 0)
    }
}
