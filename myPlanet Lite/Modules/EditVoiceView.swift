import SwiftUI
import PhotosUI

struct EditVoiceView: View {
    let post: VoicePost
    let baseURL: String
    let sessionCookie: String
    let onSaved: (VoicePost) -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage("remembered_username") private var username = ""
    @AppStorage("remembered_password") private var password = ""
    @AppStorage("planet_code") private var planetCode = ""
    @AppStorage("planet_parent_code") private var parentCode = ""
    @AppStorage("app_language") private var appLanguage = "en"
    @AppStorage("planet_keys") private var planetKeysData = ""
    @AppStorage("planet_ai_models") private var planetAIModelsData = ""
    @State private var messageText: String
    @State private var selectedRange = NSRange(location: 0, length: 0)
    @State private var existingImages: [VoiceImageReference]
    @State private var newImages: [PendingImage] = []
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var isSaving = false
    @State private var isGeneratingAIText = false
    @State private var errorMessage: String?

    struct PendingImage: Identifiable {
        let id = UUID()
        let image: UIImage
    }

    init(post: VoicePost, baseURL: String, sessionCookie: String, onSaved: @escaping (VoicePost) -> Void) {
        self.post = post
        self.baseURL = baseURL
        self.sessionCookie = sessionCookie
        self.onSaved = onSaved
        _messageText = State(initialValue: Self.textWithoutResourceMarkdown(post.message))
        _existingImages = State(initialValue: Self.references(from: post))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(LocalizedStringKey("voices_add_subtitle"))
                        .font(.headline)

                    Text(LocalizedStringKey("voices_add_editor_hint"))
                        .font(.subheadline)
                        .foregroundColor(.gray)

                    MarkdownEditorTextView(
                        text: $messageText,
                        selectedRange: $selectedRange,
                        onAutoListInsertion: { prefix, location in insertAutoList(prefix, at: location) },
                        onAutoListExit: removeAutoList
                    )
                    .disabled(isSaving || isGeneratingAIText)
                    .frame(minHeight: 180)
                    .padding(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.25)))

                    editorToolbar

                    VStack(alignment: .leading, spacing: 12) {
                        Text(LocalizedStringKey("voices_add_preview_header"))
                            .font(.headline)
                        Divider()
                        if messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(LocalizedStringKey("voices_add_preview_empty"))
                                .font(.subheadline)
                                .foregroundColor(.gray)
                                .italic()
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 20)
                        } else {
                            VoiceMarkdownPreview(markdown: messageText)
                                .foregroundColor(.black)
                        }
                    }

                    if !existingImages.isEmpty || !newImages.isEmpty {
                        Text(LocalizedStringKey("voices_add_images_header"))
                            .font(.headline)
                    }
                    imageGrid
                    saveButton
                }
                .padding()
            }
            .navigationTitle(LocalizedStringKey("voices_edit_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("cancel") { dismiss() }.disabled(isSaving)
                }
            }
            .onChange(of: photoItems) { _, items in Task { await load(items) } }
            .alert(LocalizedStringKey("voices_edit_error"), isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
        }
    }

    private var hasContent: Bool {
        !messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !existingImages.isEmpty || !newImages.isEmpty
    }

    private var saveButton: some View {
        Button {
            Task { await save() }
        } label: {
            HStack(spacing: 8) {
                if isSaving { ProgressView().tint(.white) }
                Text(LocalizedStringKey("voices_edit_save"))
                    .font(.headline)
                    .foregroundColor(.white)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(hasContent && !isSaving ? Color("button_primary") : Color.gray.opacity(0.5))
            .cornerRadius(12)
        }
        .disabled(isSaving || isGeneratingAIText || !hasContent)
    }

    private var editorToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                formatButton("ic_format_bold_24") { format(prefix: "**", suffix: "**") }
                formatButton("ic_format_italic_24") { format(prefix: "*", suffix: "*") }
                formatButton("ic_format_heading_24") { format(prefix: "# ", suffix: "") }
                formatButton("ic_format_list_bulleted_24") { format(prefix: "- ", suffix: "") }
                formatButton("ic_format_list_numbered_24") { format(prefix: "1. ", suffix: "") }
                formatButton("ic_format_quote_24") { format(prefix: "> ", suffix: "") }
                formatButton("ic_insert_link_24") { format(prefix: "[", suffix: "](url)") }
                PhotosPicker(selection: $photoItems, maxSelectionCount: 10, matching: .images) {
                    toolbarIcon("ic_insert_photo_24")
                }
                if isGeneratingAIText {
                    ProgressView().controlSize(.small).frame(width: 24, height: 24)
                } else {
                    formatButton("ic_generate_ia") { Task { await generateWithAI() } }
                        .disabled(messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .frame(height: 40)
    }

    @ViewBuilder private var imageGrid: some View {
        if !existingImages.isEmpty || !newImages.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92))], spacing: 12) {
                ForEach(existingImages) { reference in
                    ZStack(alignment: .topTrailing) {
                        AsyncImage(url: VoiceUIHelper.resourceURL(for: "resources/\(reference.resourceId)/\(reference.filename)", serverHost: baseURL)) { image in
                            image.resizable().scaledToFill()
                        } placeholder: { ProgressView() }
                        .frame(height: 92).clipShape(RoundedRectangle(cornerRadius: 8))
                        removeButton { existingImages.removeAll { $0.id == reference.id } }
                    }
                }
                ForEach(newImages) { pending in
                    ZStack(alignment: .topTrailing) {
                        Image(uiImage: pending.image).resizable().scaledToFill()
                            .frame(height: 92).clipShape(RoundedRectangle(cornerRadius: 8))
                        removeButton { newImages.removeAll { $0.id == pending.id } }
                    }
                }
            }
        }
    }

    private func formatButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { toolbarIcon(icon) }
    }

    private func toolbarIcon(_ name: String) -> some View {
        Image(name).resizable().renderingMode(.template).scaledToFit()
            .frame(width: 24, height: 24).foregroundColor(.black)
    }

    private func removeButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill").foregroundStyle(.white, .red).padding(4)
        }
    }

    private func normalizedRange(in text: NSString) -> NSRange {
        let location = min(max(selectedRange.location, 0), text.length)
        return NSRange(location: location, length: min(max(selectedRange.length, 0), text.length - location))
    }

    private func format(prefix: String, suffix: String) {
        let text = messageText as NSString
        let range = normalizedRange(in: text)
        let selected = range.length > 0 ? text.substring(with: range) : ""
        let replacement = "\(prefix)\(selected)\(suffix)"
        messageText = text.replacingCharacters(in: range, with: replacement)
        selectedRange = NSRange(location: range.location + (replacement as NSString).length, length: 0)
    }

    private func insertAutoList(_ prefix: String, at location: Int) {
        let text = messageText as NSString
        let safe = min(max(location, 0), text.length)
        let insertion = "\n\(prefix)"
        messageText = text.replacingCharacters(in: NSRange(location: safe, length: 0), with: insertion)
        selectedRange = NSRange(location: safe + (insertion as NSString).length, length: 0)
    }

    private func removeAutoList(_ range: NSRange) {
        let text = messageText as NSString
        guard range.location <= text.length else { return }
        let safe = NSRange(location: range.location, length: min(range.length, text.length - range.location))
        messageText = text.replacingCharacters(in: safe, with: "")
        selectedRange = NSRange(location: safe.location, length: 0)
    }

    @MainActor private func load(_ items: [PhotosPickerItem]) async {
        var loaded: [PendingImage] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                loaded.append(PendingImage(image: image))
            }
        }
        newImages = loaded
    }

    @MainActor private func generateWithAI() async {
        guard !isGeneratingAIText else { return }
        let original = messageText as NSString
        let range = normalizedRange(in: original)
        let selected = range.length > 0
        let instruction = selected ? original.substring(with: range) : messageText
        guard !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        isGeneratingAIText = true
        defer { isGeneratingAIText = false }
        do {
            let generated = try await VoiceAITextGenerator.generate(
                instruction: instruction, language: appLanguage,
                keysJSON: planetKeysData, modelsJSON: planetAIModelsData
            )
            messageText = selected ? original.replacingCharacters(in: range, with: generated) : generated
            selectedRange = NSRange(location: selected ? range.location : 0, length: (generated as NSString).length)
        } catch { errorMessage = error.localizedDescription }
    }

    @MainActor private func save() async {
        guard !isSaving, let revision = post.originalDocument.rev, !revision.isEmpty else {
            errorMessage = VoiceEditingError.missingRevision.localizedDescription
            return
        }
        isSaving = true
        defer { isSaving = false }
        do {
            var finalImages = existingImages
            let client = VoiceEditingClient()
            for (index, pending) in newImages.enumerated() {
                guard let jpeg = pending.image.jpegData(compressionQuality: 0.85) else { throw VoiceEditingError.invalidImage }
                let filename = Self.filename(index)
                let metadata = resourceMetadata(filename: filename)
                let uploaded = try await client.uploadImage(
                    jpegData: jpeg, filename: filename, metadata: metadata, baseURL: baseURL,
                    username: username, password: password
                )
                if !finalImages.contains(where: { $0.id == uploaded.id }) { finalImages.append(uploaded) }
            }
            finalImages = Array(Dictionary(grouping: finalImages, by: \.id).compactMap(\.value.first))
            let cleanText = Self.textWithoutResourceMarkdown(messageText).trimmingCharacters(in: .whitespacesAndNewlines)
            let markdown = finalImages.map(\.markdown).joined(separator: "\n")
            let finalMessage = [cleanText, markdown].filter { !$0.isEmpty }.joined(separator: "\n\n")
            let result = try await client.update(
                document: post.originalDocument, message: finalMessage, images: finalImages,
                baseURL: baseURL, sessionCookie: sessionCookie
            )
            var document = post.originalDocument
            document.rev = result.rev
            document.message = finalMessage
            document.images = finalImages.isEmpty ? nil : finalImages
            let updated = VoicePost(
                id: post.id, rev: result.rev, message: finalMessage, displayName: post.displayName,
                username: post.username, timestamp: post.timestamp, commentCount: post.commentCount,
                docType: post.docType, createdOn: post.createdOn, originalDocument: document
            )
            onSaved(updated)
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }

    private func resourceMetadata(filename: String) -> VoiceResourceMetadata {
        VoiceResourceMetadata(
            title: filename, createdDate: Int64(Date().timeIntervalSince1970 * 1000), filename: filename,
            isPrivate: false, addedBy: username, resideOn: parentCode, sourcePlanet: planetCode,
            androidId: UIDevice.current.identifierForVendor?.uuidString ?? "", deviceName: UIDevice.current.model,
            customDeviceName: UIDevice.current.name, mediaType: "image", privateFor: "community"
        )
    }

    private static func references(from post: VoicePost) -> [VoiceImageReference] {
        var references = post.originalDocument.images ?? []
        let messageReferences: [VoiceImageReference] = post.imagePaths().compactMap { path in
            let parts = path.split(separator: "/")
            guard parts.count >= 3, parts[0] == "resources" else { return nil }
            return VoiceImageReference(resourceId: String(parts[1]), filename: String(parts[2]), markdown: "![](\(path))")
        }
        for reference in messageReferences where !references.contains(where: { $0.id == reference.id }) {
            references.append(reference)
        }
        return references
    }

    private static func textWithoutResourceMarkdown(_ text: String) -> String {
        let pattern = #"!\[\]\(resources/[^\)]+\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        return regex.stringByReplacingMatches(
            in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: ""
        ).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func filename(_ index: Int) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMddHHmmssSSS"
        return "post\(formatter.string(from: Date()))\(index).jpg"
    }
}
